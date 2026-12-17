import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'pos_models.dart';

/// What the cashier chose in the Make free sheet: a reason (null = charge the
/// regular price again) and, for a line that wasn't free yet, how many units.
class FreeChoice {
  const FreeChoice(this.reason, this.quantity);

  final String? reason;
  final double? quantity;
}

/// Store Settings → Features → Rewards: give a line (or part of it) free.
Future<FreeChoice?> showFreeItemSheet(BuildContext context, {required CartLine line}) {
  return showModalBottomSheet<FreeChoice>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _FreeItemSheet(line: line),
  );
}

class _FreeItemSheet extends StatefulWidget {
  const _FreeItemSheet({required this.line});

  final CartLine line;

  @override
  State<_FreeItemSheet> createState() => _FreeItemSheetState();
}

class _FreeItemSheetState extends State<_FreeItemSheet> {
  int _quantity = 1;

  /// Whole units only: a line of 2.5 can give 2 free.
  int get _max => widget.line.quantity.floor().clamp(1, 9999);

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final line = widget.line;
    final current = line.freeReason;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(line.name, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 2),
          Text(current == null ? 'Give this item free' : 'This item is free', style: TextStyle(color: pos.muted)),
          if (current == null && _max > 1) ...[
            const SizedBox(height: 18),
            const Text('How many are free?', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Row(
              children: [
                IconButton.outlined(
                  tooltip: 'One less',
                  onPressed: _quantity <= 1 ? null : () => setState(() => _quantity--),
                  icon: const Icon(Icons.remove),
                ),
                SizedBox(
                  width: 72,
                  child: Text('$_quantity of $_max', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: tabular)),
                ),
                IconButton.outlined(
                  tooltip: 'One more',
                  onPressed: _quantity >= _max ? null : () => setState(() => _quantity++),
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            if (_quantity < line.quantity)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'The other ${_fmt(line.quantity - _quantity)} stay at the regular price.',
                  style: TextStyle(color: pos.muted, fontSize: 13),
                ),
              ),
          ],
          const SizedBox(height: 18),
          Text(current == null ? 'Why is it free?' : 'Change the reason', style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final entry in freeReasons.entries) ...[
                if (entry.key != freeReasons.keys.first) const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 56,
                    child: current == entry.key
                        ? FilledButton(onPressed: () => Navigator.of(context).pop(FreeChoice(entry.key, null)), child: Text(entry.value))
                        : OutlinedButton(
                            onPressed: () => Navigator.of(context).pop(FreeChoice(entry.key, current == null ? _quantity.toDouble() : null)),
                            child: Text(entry.value),
                          ),
                  ),
                ),
              ],
            ],
          ),
          if (current != null) ...[
            const SizedBox(height: 10),
            TextButton(
              onPressed: () => Navigator.of(context).pop(const FreeChoice(null, null)),
              child: const Text('Charge the regular price'),
            ),
          ],
        ],
      ),
    );
  }

  static String _fmt(double q) => q == q.roundToDouble() ? q.toStringAsFixed(0) : q.toStringAsFixed(2);
}
