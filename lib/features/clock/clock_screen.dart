import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';

final clockProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  return Map<String, dynamic>.from(await ref.watch(apiProvider).get<Map>('clock'));
});

/// My shift: clock in and out and take breaks, for the signed-in person only.
class ClockScreen extends ConsumerStatefulWidget {
  const ClockScreen({super.key});

  @override
  ConsumerState<ClockScreen> createState() => _ClockScreenState();
}

class _ClockScreenState extends ConsumerState<ClockScreen> {
  Timer? _tick;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _punch(String action) async {
    setState(() => _busy = true);
    try {
      await ref.read(apiProvider).post('clock', {'action': action});
      ref.invalidate(clockProvider);
      if (mounted) {
        showMessage(context, switch (action) {
          'in' => 'Clocked in.',
          'out' => 'Clocked out.',
          'break' => 'Break started.',
          _ => 'Back from break.',
        });
      }
    } catch (error) {
      if (mounted) showMessage(context, ApiException.from(error).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final data = ref.watch(clockProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('My shift')),
      body: data.when(
        loading: () => const LoadingView(),
        error: (e, _) => MessageView.error(e, onRetry: () => ref.invalidate(clockProvider)),
        data: (d) {
          final member = d['member'] as Map?;
          if (member == null) {
            return const MessageView(
              icon: Icons.badge_outlined,
              title: 'Your account isn\'t linked to a person in Team',
              body: 'Ask a manager to link your login to your Team profile, or clock in at the store\'s time clock station.',
            );
          }
          final open = d['open'] is Map ? Map<String, dynamic>.from(d['open'] as Map) : null;
          final recent = [for (final r in (d['recent'] as List? ?? const [])) Map<String, dynamic>.from(r as Map)];
          final onBreak = open?['on_break'] == true;
          final since = DateTime.tryParse(open?['clock_in']?.toString() ?? '')?.toLocal();
          final worked = since == null ? Duration.zero : DateTime.now().difference(since) - Duration(seconds: (toDouble(open?['break_minutes']) * 60).round());

          return RefreshIndicator(
            onRefresh: () => ref.refresh(clockProvider.future),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 32),
              children: [
                Text(member['name'].toString(), style: TextStyle(color: pos.muted, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Text(
                  open == null ? 'Not clocked in' : (onBreak ? 'On a break' : 'Working'),
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                if (open != null) ...[
                  const SizedBox(height: 18),
                  Text(_duration(worked), style: TextStyle(fontSize: 44, height: 1, fontWeight: FontWeight.w700, letterSpacing: -1, fontFeatures: tabular, color: pos.ink)),
                  const SizedBox(height: 6),
                  Text('Since ${since == null ? '' : DateFormat.jm().format(since)}', style: TextStyle(color: pos.muted)),
                ],
                const SizedBox(height: 28),
                if (open == null)
                  SizedBox(height: 64, child: FilledButton.icon(onPressed: _busy ? null : () => _punch('in'), icon: const Icon(Icons.login), label: const Text('Clock in')))
                else ...[
                  SizedBox(
                    height: 64,
                    child: FilledButton.icon(
                      onPressed: _busy ? null : () => _punch(onBreak ? 'resume' : 'break'),
                      icon: Icon(onBreak ? Icons.play_arrow : Icons.free_breakfast_outlined),
                      label: Text(onBreak ? 'End break' : 'Start a break'),
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(onPressed: _busy ? null : () => _punch('out'), icon: const Icon(Icons.logout), label: const Text('Clock out')),
                ],
                if (recent.isNotEmpty)
                  PanelSection(
                    title: 'Recent shifts',
                    children: [
                      for (final r in recent)
                        ValueRow(
                          label: _shiftLabel(r),
                          value: _duration(Duration(seconds: (toDouble(r['minutes']) * 60).round())),
                        ),
                    ],
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  static String _duration(Duration d) {
    final h = d.inHours, m = d.inMinutes.remainder(60);
    return h == 0 ? '${m}m' : '${h}h ${m.toString().padLeft(2, '0')}m';
  }

  static String _shiftLabel(Map<String, dynamic> r) {
    final a = DateTime.tryParse(r['clock_in']?.toString() ?? '')?.toLocal();
    final b = DateTime.tryParse(r['clock_out']?.toString() ?? '')?.toLocal();
    if (a == null) return '';
    return '${DateFormat('EEE d MMM').format(a)} · ${DateFormat.jm().format(a)}–${b == null ? '' : DateFormat.jm().format(b)}';
  }
}
