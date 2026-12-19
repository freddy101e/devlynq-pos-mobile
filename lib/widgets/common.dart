import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/theme.dart';

/// A category sticker: a disc in the category's fixed hue with a two-letter code.
class Sticker extends StatelessWidget {
  const Sticker({super.key, required this.categoryId, required this.label, this.size = 28});

  final int? categoryId;
  final String? label;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: Stickers.hue(categoryId), shape: BoxShape.circle),
      child: Text(
        Stickers.code(label),
        style: TextStyle(color: Stickers.ink, fontSize: size * 0.39, fontWeight: FontWeight.w800, letterSpacing: 0.2, height: 1),
      ),
    );
  }
}

/// The store's logo, or its initials on the accent when it has none.
class StoreMark extends StatelessWidget {
  const StoreMark({super.key, required this.name, this.logo, this.size = 56});

  final String name;
  final String? logo;
  final double size;

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final initials = Stickers.code(name);
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: pos.accent, borderRadius: BorderRadius.circular(pos.radius)),
      child: Text(initials, style: TextStyle(color: pos.accentInk, fontWeight: FontWeight.w800, fontSize: size * 0.34)),
    );
    if (logo == null || logo!.isEmpty) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(pos.radius),
      child: Container(
        width: size,
        height: size,
        color: pos.panel,
        child: Image.network(devUrl(logo!), headers: devHeaders, fit: BoxFit.contain, errorBuilder: (_, _, _) => fallback),
      ),
    );
  }
}

class LoadingView extends StatelessWidget {
  const LoadingView({super.key, this.label});

  final String? label;

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.5, color: pos.accent)),
          if (label != null) ...[
            const SizedBox(height: 14),
            Text(label!, style: TextStyle(color: pos.muted)),
          ],
        ],
      ),
    );
  }
}

/// A plain-language problem with one way forward.
class MessageView extends StatelessWidget {
  const MessageView({super.key, required this.icon, required this.title, this.body, this.action, this.onAction});

  final IconData icon;
  final String title;
  final String? body;
  final String? action;
  final VoidCallback? onAction;

  factory MessageView.error(Object error, {VoidCallback? onRetry}) => MessageView(
        icon: Icons.cloud_off_outlined,
        title: 'Couldn\'t load this',
        body: ApiException.from(error).message,
        action: onRetry == null ? null : 'Try again',
        onAction: onRetry,
      );

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 36, color: pos.muted),
              const SizedBox(height: 14),
              Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium?.copyWith(color: pos.ink)),
              if (body != null) ...[
                const SizedBox(height: 6),
                Text(body!, textAlign: TextAlign.center, style: TextStyle(color: pos.muted, height: 1.4)),
              ],
              if (action != null) ...[
                const SizedBox(height: 18),
                OutlinedButton(onPressed: onAction, child: Text(action!)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A titled group of rows on a Panel, ruled by hairlines (not a card in a card).
class PanelSection extends StatelessWidget {
  const PanelSection({super.key, this.title, this.trailing, required this.children, this.padding = EdgeInsets.zero});

  final String? title;
  final Widget? trailing;
  final List<Widget> children;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
            child: Row(
              children: [
                Expanded(child: Text(title!, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
                ?trailing,
              ],
            ),
          ),
        // A Material (not a coloured box) so list rows inside show their tap ripple.
        Material(
          color: pos.panel,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: pos.hairline),
            borderRadius: BorderRadius.circular(pos.radius),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: padding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: pos.softHairline),
                  children[i],
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Label on the left, value right-aligned in tabular figures.
class ValueRow extends StatelessWidget {
  const ValueRow({super.key, required this.label, required this.value, this.strong = false, this.valueColor, this.onTap});

  final String label;
  final String value;
  final bool strong;
  final Color? valueColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            Expanded(child: Text(label, style: TextStyle(color: strong ? pos.ink : pos.muted, fontWeight: strong ? FontWeight.w600 : FontWeight.w500))),
            const SizedBox(width: 12),
            Expanded(child: Text(
              value, textAlign: TextAlign.end,
              style: TextStyle(
                color: valueColor ?? pos.ink,
                fontWeight: strong ? FontWeight.w700 : FontWeight.w600,
                fontSize: strong ? 16 : 14,
                fontFeatures: tabular,
              ),
            )),
            if (onTap != null) ...[const SizedBox(width: 6), Icon(Icons.chevron_right, size: 20, color: pos.muted)],
          ],
        ),
      ),
    );
  }
}

/// A status pill for an order: tint and text from the state, never the accent.
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.status, required this.label});

  final String status;
  final String label;

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final color = switch (status) {
      'paid' => pos.positive,
      'hold' || 'unpaid' || 'partially_paid' || 'due' || 'partially_due' => const Color(0xFFD08A1E),
      'order_void' || 'refunded' || 'partially_refunded' => pos.danger,
      _ => pos.muted,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: Color.alphaBlend(color.withValues(alpha: 0.14), pos.panel),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(label, style: TextStyle(color: Color.lerp(color, pos.ink, 0.25), fontSize: 12, fontWeight: FontWeight.w700)),
    );
  }
}

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Icons for the areas the store sends (one outlined family throughout).
IconData moduleIcon(String name) => switch (name) {
      'dashboard' => Icons.insights_outlined,
      'pos' => Icons.point_of_sale_outlined,
      'orders' => Icons.receipt_long_outlined,
      'register' => Icons.account_balance_wallet_outlined,
      'clock' => Icons.schedule_outlined,
      'reports' => Icons.bar_chart_outlined,
      'products' => Icons.local_cafe_outlined,
      'categories' => Icons.category_outlined,
      'units' => Icons.straighten_outlined,
      'history' => Icons.history_outlined,
      'customers' => Icons.people_alt_outlined,
      'groups' => Icons.groups_2_outlined,
      'coupons' => Icons.confirmation_number_outlined,
      'rewards' => Icons.card_giftcard_outlined,
      'instalments' => Icons.event_repeat_outlined,
      'payments' => Icons.payments_outlined,
      'providers' => Icons.local_shipping_outlined,
      'procurements' => Icons.inventory_2_outlined,
      'transactions' => Icons.swap_horiz_outlined,
      'accounts' => Icons.account_tree_outlined,
      'taxes' => Icons.percent_outlined,
      'users' => Icons.badge_outlined,
      _ => Icons.folder_outlined,
    };
