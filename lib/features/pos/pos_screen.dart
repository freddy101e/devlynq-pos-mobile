import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/app_state.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import 'addons.dart';
import 'addons_sheet.dart';
import 'cart_view.dart';
import 'open_orders_sheet.dart';
import 'pos_actions.dart';
import 'pos_models.dart';
import 'scan_code_screen.dart';

final posCategoriesProvider = FutureProvider.autoDispose<List<PosCategory>>((ref) async {
  final data = Map<String, dynamic>.from(await ref.watch(apiProvider).get<Map>('catalog/categories'));
  return [for (final c in (data['categories'] as List? ?? const [])) PosCategory.fromJson(Map<String, dynamic>.from(c as Map))];
});

/// Category names by id, so an item wears its category's sticker everywhere.
final categoryNamesProvider = Provider.autoDispose<Map<int, String>>((ref) {
  final list = ref.watch(posCategoriesProvider).value ?? const <PosCategory>[];
  return {for (final c in list) c.id: c.name};
});

final posProductsProvider =FutureProvider.autoDispose.family<List<PosProduct>, int>((ref, categoryId) async {
  final base = ref.watch(appProvider.select((s) => s.store!.address));
  final data = Map<String, dynamic>.from(await ref.watch(apiProvider).get<Map>('catalog/categories/$categoryId'));
  final products = [for (final p in (data['products'] as List? ?? const [])) PosProduct.fromJson(Map<String, dynamic>.from(p as Map), baseUrl: base)];
  // Sub-categories show as chips too; their products load when tapped.
  ref.keepAlive();
  return products;
});

final posSearchProvider = FutureProvider.autoDispose.family<List<PosProduct>, String>((ref, query) async {
  final base = ref.watch(appProvider.select((s) => s.store!.address));
  final data = await ref.watch(apiProvider).post<List>('catalog/products/search', {'search': query});
  return [for (final p in data) PosProduct.fromJson(Map<String, dynamic>.from(p as Map), baseUrl: base)];
});

/// The till: categories, products and the cart. Phones get a cart bar and a
/// cart sheet; tablets show the cart beside the products.
class PosScreen extends ConsumerStatefulWidget {
  const PosScreen({super.key});

  @override
  ConsumerState<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends ConsumerState<PosScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  int? _category;
  String _query = '';
  String? _flashKey;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onSearch(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 280), () => setState(() => _query = value.trim()));
  }

  Future<void> _add(PosProduct product) async {
    if (product.units.isEmpty) {
      showMessage(context, '${product.name} has no price for sale yet.');
      return;
    }
    UnitOption? unit = product.units.length == 1 ? product.units.first : await _pickUnit(product);
    if (unit == null || !mounted) return;
    await _addUnit(product, unit);
  }

  /// Adds a product in a size, asking for its add-ons first when it has any.
  Future<void> _addUnit(PosProduct product, UnitOption unit) async {
    var addons = const <CartAddon>[];
    if (ref.read(appProvider).session?.addonsOn == true) {
      final groups = await addonGroupsFor(ref, product, context: context);
      if (groups == null || !mounted) return;
      if (groups.isNotEmpty) {
        final picked = await showAddonsSheet(
          context,
          title: unit.name.isEmpty || product.units.length < 2 ? product.name : '${product.name} · ${unit.name}',
          groups: groups,
        );
        if (picked == null || !mounted) return;
        addons = picked;
      }
    }
    HapticFeedback.selectionClick();
    ref.read(cartProvider.notifier).add(product, unit, addons: addons);
    setState(() => _flashKey = '${product.id}');
    Future.delayed(const Duration(milliseconds: 450), () {
      if (mounted && _flashKey == '${product.id}') setState(() => _flashKey = null);
    });
  }

  Future<UnitOption?> _pickUnit(PosProduct product) {
    final money = ref.read(currencyProvider);
    return showModalBottomSheet<UnitOption>(
      context: context,
      builder: (context) {
        final pos = Pos.of(context);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Sticker(categoryId: product.categoryId, label: ref.read(categoryNamesProvider)[product.categoryId] ?? product.name),
                    const SizedBox(width: 12),
                    Expanded(child: Text(product.name, style: Theme.of(context).textTheme.titleLarge)),
                  ],
                ),
                const SizedBox(height: 6),
                Text('Choose a size', style: TextStyle(color: pos.muted)),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final u in product.units)
                      InkWell(
                        borderRadius: BorderRadius.circular(99),
                        onTap: () => Navigator.of(context).pop(u),
                        child: Container(
                          constraints: const BoxConstraints(minWidth: 96, minHeight: 56),
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                          decoration: BoxDecoration(border: Border.all(color: pos.hairline), borderRadius: BorderRadius.circular(99)),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(u.name, style: TextStyle(color: pos.muted, fontSize: 12, fontWeight: FontWeight.w600)),
                              const SizedBox(height: 2),
                              Text(money.format(u.price), style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: tabular)),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _scan() async {
    final code = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const ScanCodeScreen(title: 'Scan a product')));
    if (code == null || !mounted) return;
    try {
      final base = ref.read(appProvider).store!.address;
      final data = await ref.read(apiProvider).get<Map>('catalog/products/barcode/${Uri.encodeComponent(code)}');
      final map = Map<String, dynamic>.from(data);
      final productJson = map['product'] is Map ? Map<String, dynamic>.from(map['product'] as Map) : map;
      final product = PosProduct.fromJson(productJson, baseUrl: base);
      if (map['unitQuantity'] is Map) {
        final unit = UnitOption.fromJson(Map<String, dynamic>.from(map['unitQuantity'] as Map));
        if (mounted) await _addUnit(product, unit);
      } else {
        await _add(product);
      }
    } catch (error) {
      if (mounted) showMessage(context, ApiException.from(error).status == 404 ? 'No product has the code $code.' : ApiException.from(error).message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final categories = ref.watch(posCategoriesProvider);
    // Load payment types early so the pay screen opens ready.
    ref.watch(paymentTypesProvider);
    final cart = ref.watch(cartProvider);
    final money = ref.watch(currencyProvider);
    final wide = MediaQuery.sizeOf(context).width >= 900;

    final catalog = categories.when(
      loading: () => const LoadingView(),
      error: (e, _) => MessageView.error(e, onRetry: () => ref.invalidate(posCategoriesProvider)),
      data: (list) {
        if (list.isEmpty) {
          return const MessageView(
            icon: Icons.local_cafe_outlined,
            title: 'No products for sale yet',
            body: 'Add categories and products on the website, and mark them to show on the POS.',
          );
        }
        final selected = _category ?? list.first.id;
        final selectedName = list.firstWhere((c) => c.id == selected, orElse: () => list.first).name;
        return Column(
          children: [
            _SearchBar(controller: _search, onChanged: _onSearch, onScan: _scan),
            if (_query.isEmpty)
              SizedBox(
                height: 60,
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                  scrollDirection: Axis.horizontal,
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, i) {
                    final c = list[i];
                    final current = c.id == selected;
                    return _CategoryChip(category: c, current: current, onTap: () => setState(() => _category = c.id));
                  },
                ),
              ),
            Expanded(
              child: _ProductGrid(
                products: _query.isEmpty ? ref.watch(posProductsProvider(selected)) : ref.watch(posSearchProvider(_query)),
                categoryNames: {for (final c in list) c.id: c.name},
                emptyText: _query.isEmpty ? 'No products in $selectedName.' : 'Nothing matches "$_query".',
                flashKey: _flashKey,
                onTap: _add,
                onRetry: () => _query.isEmpty ? ref.invalidate(posProductsProvider(selected)) : ref.invalidate(posSearchProvider(_query)),
              ),
            ),
          ],
        );
      },
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(cart.orderCode == null ? 'POS' : 'Order ${cart.orderCode}'),
        actions: [
          TextButton.icon(
            onPressed: () => showOpenOrdersSheet(context),
            icon: const Icon(Icons.pending_actions_outlined, size: 20),
            label: const Text('Open orders'),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: wide
          ? Row(
              children: [
                Expanded(child: catalog),
                VerticalDivider(width: 1, color: pos.hairline),
                SizedBox(width: 380, child: ColoredBox(color: pos.panel, child: const CartView())),
              ],
            )
          : catalog,
      bottomNavigationBar: wide || cart.isEmpty
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                child: Material(
                  color: pos.accent,
                  borderRadius: BorderRadius.circular(pos.radius),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(pos.radius),
                    onTap: () => showCartSheet(context),
                    child: SizedBox(
                      height: 60,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                              decoration: BoxDecoration(color: pos.accentInk.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(99)),
                              child: Text(_qty(cart.count), style: TextStyle(color: pos.accentInk, fontWeight: FontWeight.w800, fontFeatures: tabular)),
                            ),
                            const SizedBox(width: 12),
                            Text('View order', style: TextStyle(color: pos.accentInk, fontWeight: FontWeight.w700, fontSize: 16)),
                            const Spacer(),
                            Text(money.format(cart.due), style: TextStyle(color: pos.accentInk, fontWeight: FontWeight.w700, fontSize: 18, fontFeatures: tabular)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  static String _qty(double q) => q == q.roundToDouble() ? q.toStringAsFixed(0) : q.toStringAsFixed(1);
}

class _SearchBar extends StatelessWidget {
  const _SearchBar({required this.controller, required this.onChanged, required this.onScan});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onScan;

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: 'Search products or scan a code',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ValueListenableBuilder(
                valueListenable: controller,
                builder: (_, value, _) => value.text.isEmpty
                    ? const SizedBox.shrink()
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          controller.clear();
                          onChanged('');
                        },
                      ),
              ),
              Container(width: 1, height: 24, color: pos.hairline),
              IconButton(tooltip: 'Scan a barcode', icon: const Icon(Icons.qr_code_scanner), onPressed: onScan),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({required this.category, required this.current, required this.onTap});

  final PosCategory category;
  final bool current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    return Material(
      color: current ? pos.panel : Colors.transparent,
      shape: StadiumBorder(side: BorderSide(color: current ? pos.ink.withValues(alpha: 0.35) : pos.hairline)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
          child: Row(
            children: [
              Sticker(categoryId: category.id, label: category.name, size: 30),
              const SizedBox(width: 8),
              Text(
                category.name,
                style: TextStyle(color: current ? pos.ink : pos.muted, fontWeight: current ? FontWeight.w700 : FontWeight.w500),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProductGrid extends ConsumerWidget {
  const _ProductGrid({
    required this.products,
    required this.categoryNames,
    required this.emptyText,
    required this.onTap,
    required this.onRetry,
    this.flashKey,
  });

  final AsyncValue<List<PosProduct>> products;
  final Map<int, String> categoryNames;
  final String emptyText;
  final ValueChanged<PosProduct> onTap;
  final VoidCallback onRetry;
  final String? flashKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return products.when(
      loading: () => const LoadingView(),
      error: (e, _) => MessageView.error(e, onRetry: onRetry),
      data: (list) {
        if (list.isEmpty) return MessageView(icon: Icons.search_off, title: emptyText);
        return LayoutBuilder(
          builder: (context, box) {
            final columns = (box.maxWidth / 170).floor().clamp(2, 6);
            return GridView.builder(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.82,
              ),
              itemCount: list.length,
              itemBuilder: (context, i) => _ProductTile(
                product: list[i],
                categoryName: categoryNames[list[i].categoryId],
                flash: flashKey == '${list[i].id}',
                onTap: () => onTap(list[i]),
              ),
            );
          },
        );
      },
    );
  }
}

class _ProductTile extends ConsumerWidget {
  const _ProductTile({required this.product, required this.onTap, this.categoryName, this.flash = false});

  final PosProduct product;
  final String? categoryName;
  final bool flash;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    final label = categoryName ?? product.name;
    final outOfStock = product.stockManaged && product.units.every((u) => u.stock <= 0);
    final sticker = Sticker(categoryId: product.categoryId, label: label, size: 28);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(pos.radius),
        boxShadow: flash ? [BoxShadow(color: pos.accent.withValues(alpha: 0.4), spreadRadius: 2)] : const [],
      ),
      child: Material(
        color: pos.panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(pos.radius), side: BorderSide(color: pos.hairline)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: 4 / 3,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (product.image != null)
                      Image.network(headers: devHeaders,
                        devUrl(product.image!),
                        fit: BoxFit.cover,
                        // The small sticker sits on the photo only once it shows; a missing
                        // photo falls back to the large sticker alone.
                        frameBuilder: (_, child, frame, sync) => frame == null && !sync
                            ? _Placeholder(categoryId: product.categoryId, label: label)
                            : Stack(fit: StackFit.expand, children: [child, Positioned(left: 8, top: 8, child: sticker)]),
                        errorBuilder: (_, _, _) => _Placeholder(categoryId: product.categoryId, label: label),
                      )
                    else
                      _Placeholder(categoryId: product.categoryId, label: label),
                    if (outOfStock)
                      Positioned(
                        right: 8,
                        top: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(color: pos.panel, borderRadius: BorderRadius.circular(99)),
                          child: Text('Out of stock', style: TextStyle(color: pos.danger, fontSize: 11, fontWeight: FontWeight.w700)),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(product.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, height: 1.25)),
                      ),
                      Row(
                        children: [
                          Text(
                            product.units.length > 1 ? 'from ${money.format(product.fromPrice)}' : money.format(product.fromPrice),
                            style: TextStyle(color: pos.ink, fontWeight: FontWeight.w700, fontFeatures: tabular),
                          ),
                          if (product.units.length > 1) ...[
                            const Spacer(),
                            Text('${product.units.length} sizes', style: TextStyle(color: pos.muted, fontSize: 12)),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.categoryId, required this.label});

  final int? categoryId;
  final String label;

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    return ColoredBox(
      color: pos.raised.withValues(alpha: 0.5),
      child: Center(child: Sticker(categoryId: categoryId, label: label, size: 52)),
    );
  }
}
