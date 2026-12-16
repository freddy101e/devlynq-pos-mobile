import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/app_state.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import 'addons.dart';
import 'pos_models.dart';

/// A product's add-on groups: from the catalog when it sent them, else asked for.
/// Null when they could not be loaded (the reason is shown).
Future<List<AddonGroup>?> addonGroupsFor(
  WidgetRef ref,
  PosProduct product, {
  BuildContext? context,
}) async {
  final known = product.addonGroups;
  if (known != null) return known;
  return addonGroupsForId(ref, product.id, context: context);
}

Future<List<AddonGroup>?> addonGroupsForId(
  WidgetRef ref,
  int productId, {
  BuildContext? context,
}) async {
  try {
    final data = await ref
        .read(apiProvider)
        .get<List>('catalog/products/$productId/addons');
    return AddonGroup.listFrom(data);
  } catch (error) {
    final api = ApiException.from(error);
    // An older store has no add-ons at all.
    if (api.status == 404) return const [];
    if (context != null && context.mounted) showMessage(context, api.message);
    return null;
  }
}

/// Asks for a drink's add-ons. Returns the picks, or null when cancelled.
/// [current] preselects the picks of a line being changed.
Future<List<CartAddon>?> showAddonsSheet(
  BuildContext context, {
  required String title,
  required List<AddonGroup> groups,
  List<CartAddon>? current,
  bool editing = false,
}) {
  return showModalBottomSheet<List<CartAddon>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _AddonsSheet(
      title: title,
      groups: groups,
      current: current,
      editing: editing,
    ),
  );
}

class _AddonsSheet extends ConsumerStatefulWidget {
  const _AddonsSheet({
    required this.title,
    required this.groups,
    this.current,
    this.editing = false,
  });

  final String title;
  final List<AddonGroup> groups;
  final List<CartAddon>? current;
  final bool editing;

  @override
  ConsumerState<_AddonsSheet> createState() => _AddonsSheetState();
}

class _AddonsSheetState extends ConsumerState<_AddonsSheet> {
  /// Option id → how many times it is picked.
  final Map<int, int> _picked = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    final current = widget.current;
    if (current != null) {
      for (final a in current) {
        _picked[a.optionId] = a.quantity;
      }
    } else {
      for (final g in widget.groups) {
        for (final o in g.options) {
          if (o.isDefault) {
            if (!g.many) _clearGroup(g);
            _picked[o.id] = 1;
          }
        }
      }
    }
  }

  void _clearGroup(AddonGroup g) {
    for (final o in g.options) {
      _picked.remove(o.id);
    }
  }

  int _groupCount(AddonGroup g) =>
      g.options.fold(0, (sum, o) => sum + (_picked[o.id] ?? 0));

  void _tap(AddonGroup g, AddonChoice o) {
    setState(() {
      _error = null;
      final now = _picked[o.id] ?? 0;
      if (!g.many) {
        final wasPicked = now > 0;
        _clearGroup(g);
        // Tapping the picked one again clears an optional group.
        if (!wasPicked || g.required) _picked[o.id] = 1;
        return;
      }
      if (now >= g.maxPerOption) {
        _error =
            '${o.name} can be added at most ${g.maxPerOption} ${g.maxPerOption == 1 ? 'time' : 'times'}.';
        return;
      }
      if (g.maxChoices > 0 && _groupCount(g) >= g.maxChoices) {
        _error = 'Choose at most ${g.maxChoices} of ${g.name}.';
        return;
      }
      _picked[o.id] = now + 1;
    });
  }

  void _less(AddonChoice o) {
    setState(() {
      _error = null;
      final now = _picked[o.id] ?? 0;
      if (now <= 1) {
        _picked.remove(o.id);
      } else {
        _picked[o.id] = now - 1;
      }
    });
  }

  List<CartAddon> get _result => [
    for (final g in widget.groups)
      for (final o in g.options)
        if ((_picked[o.id] ?? 0) > 0)
          CartAddon(
            optionId: o.id,
            name: o.name,
            price: o.price,
            quantity: _picked[o.id]!,
            group: g.name,
          ),
  ];

  void _done() {
    for (final g in widget.groups) {
      if (_groupCount(g) < g.minChoices) {
        setState(
          () => _error = g.minChoices == 1
              ? 'Choose ${g.name}.'
              : 'Choose at least ${g.minChoices} of ${g.name}.',
        );
        return;
      }
    }
    Navigator.of(context).pop(_result);
  }

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    final total = addonsPrice(_result);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text(
            widget.title,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            children: [
              for (final g in widget.groups) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        g.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    Text(
                      [
                        if (g.required) 'Required',
                        g.many
                            ? (g.maxChoices > 0
                                  ? 'Up to ${g.maxChoices}'
                                  : 'Any')
                            : 'Pick one',
                      ].join(' · '),
                      style: TextStyle(
                        color: pos.muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final o in g.options)
                      _OptionChip(
                        name: o.name,
                        price: o.price > 0 ? '+${money.format(o.price)}' : null,
                        count: _picked[o.id] ?? 0,
                        showCount: g.many,
                        onTap: () => _tap(g, o),
                        onLess: g.many ? () => _less(o) : null,
                      ),
                  ],
                ),
                const SizedBox(height: 20),
              ],
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              _error!,
              style: TextStyle(color: pos.danger, fontWeight: FontWeight.w600),
            ),
          ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    total > 0
                        ? 'Add-ons +${money.format(total)}'
                        : 'No extra charge',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontFeatures: tabular,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _done,
                  child: Text(widget.editing ? 'Save' : 'Add to cart'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _OptionChip extends StatelessWidget {
  const _OptionChip({
    required this.name,
    required this.count,
    required this.showCount,
    required this.onTap,
    this.price,
    this.onLess,
  });

  final String name;
  final String? price;
  final int count;
  final bool showCount;
  final VoidCallback onTap;
  final VoidCallback? onLess;

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final on = count > 0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          selected: on,
          child: InkWell(
            borderRadius: BorderRadius.circular(pos.radius),
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minWidth: 88, minHeight: 56),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: on ? pos.tint : null,
                border: Border.all(
                  color: on ? pos.accent : pos.hairline,
                  width: on ? 2 : 1,
                ),
                borderRadius: BorderRadius.circular(pos.radius),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    showCount && count > 1 ? '$name ×$count' : name,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (price != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      price!,
                      style: TextStyle(
                        color: pos.muted,
                        fontSize: 12,
                        fontFeatures: tabular,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        if (on && onLess != null)
          IconButton(
            tooltip: 'One less $name',
            onPressed: onLess,
            icon: const Icon(Icons.remove_circle_outline),
          ),
      ],
    );
  }
}
