import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import 'data_form_screen.dart';

/// Tables whose forms only work on the website (variations, item lists, roles).
const webOnlyForms = {'ns.products', 'ns.procurements', 'ns.users'};

String cleanValue(Object? value) {
  if (value == null) return '';
  if (value is bool) return value ? 'Yes' : 'No';
  final text = value.toString().replaceAll(RegExp(r'<[^>]*>'), ' ').replaceAll('&nbsp;', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  return text == 'Not Defined' ? '' : text;
}

/// Any of the store's data tables: the same list, columns and permissions as the website.
class DataListScreen extends ConsumerStatefulWidget {
  const DataListScreen({super.key, required this.module, this.showAppBar = true});

  final AppModule module;
  final bool showAppBar;

  @override
  ConsumerState<DataListScreen> createState() => _DataListScreenState();
}

class _DataListScreenState extends ConsumerState<DataListScreen> {
  final _scroll = ScrollController();
  Timer? _debounce;
  String _search = '';
  List<MapEntry<String, String>> _columns = const [];
  final List<Map<String, dynamic>> _rows = [];
  int _page = 0;
  int _lastPage = 1;
  int _total = 0;
  bool _loading = false;
  Object? _error;

  String get _ns => widget.module.crud!;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 400) _loadMore();
    });
    _reload();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() {
      _rows.clear();
      _page = 0;
      _lastPage = 1;
      _error = null;
    });
    try {
      if (_columns.isEmpty) {
        final cols = Map<String, dynamic>.from(await ref.read(apiProvider).get<Map>('crud/$_ns/columns'));
        if (!mounted) return;
        _columns = [
          for (final e in cols.entries)
            if (e.value is Map) MapEntry(e.key, cleanValue((e.value as Map)['label'] ?? e.key)),
        ];
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
      return;
    }
    await _loadMore();
  }

  Future<void> _loadMore() async {
    if (_loading || _page >= _lastPage) return;
    setState(() => _loading = true);
    try {
      final data = Map<String, dynamic>.from(await ref.read(apiProvider).get<Map>('crud/$_ns', query: {
        'page': _page + 1,
        'per_page': 25,
        if (_search.isNotEmpty) 'search': _search,
      }));
      if (!mounted) return;
      setState(() {
        _rows.addAll([for (final r in (data['data'] as List? ?? const [])) Map<String, dynamic>.from(r as Map)]);
        _page = toInt(data['current_page']) ?? _page + 1;
        _lastPage = toInt(data['last_page']) ?? _page;
        _total = toInt(data['total']) ?? _rows.length;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openForm({int? id}) async {
    if (webOnlyForms.contains(_ns)) {
      showMessage(context, 'Add and change ${widget.module.label.toLowerCase()} on the website. This form is too detailed for the app.');
      return;
    }
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => DataFormScreen(module: widget.module, id: id)));
    if (mounted && saved == true) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final m = widget.module;

    return Scaffold(
      appBar: widget.showAppBar ? AppBar(title: Text(m.label)) : null,
      floatingActionButton: m.canCreate && !webOnlyForms.contains(_ns)
          ? FloatingActionButton.extended(
              backgroundColor: pos.accent,
              foregroundColor: pos.accentInk,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(pos.radius)),
              onPressed: () => _openForm(),
              icon: const Icon(Icons.add),
              label: const Text('New'),
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
            child: TextField(
              textInputAction: TextInputAction.search,
              onChanged: (value) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 350), () {
                  _search = value.trim();
                  _reload();
                });
              },
              decoration: InputDecoration(hintText: 'Search ${m.label.toLowerCase()}', prefixIcon: const Icon(Icons.search)),
            ),
          ),
          Divider(height: 1, color: pos.hairline),
          Expanded(
            child: _error != null && _rows.isEmpty
                ? MessageView.error(_error!, onRetry: _reload)
                : _rows.isEmpty && (_loading || _columns.isEmpty)
                    ? const LoadingView()
                    : _rows.isEmpty
                        ? MessageView(icon: moduleIcon(m.icon), title: _search.isEmpty ? 'Nothing here yet' : 'Nothing matches "$_search"')
                        : RefreshIndicator(
                            onRefresh: _reload,
                            child: ListView.separated(
                              controller: _scroll,
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.only(bottom: 88),
                              itemCount: _rows.length + 1,
                              separatorBuilder: (_, _) => Divider(height: 1, color: pos.softHairline, indent: 16),
                              itemBuilder: (context, i) {
                                if (i == _rows.length) {
                                  return Padding(
                                    padding: const EdgeInsets.all(18),
                                    child: Center(
                                      child: _loading
                                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                                          : Text('$_total in total', style: TextStyle(color: pos.muted)),
                                    ),
                                  );
                                }
                                return _Row(row: _rows[i], columns: _columns, onTap: () => _openDetail(_rows[i]));
                              },
                            ),
                          ),
          ),
        ],
      ),
    );
  }

  Future<void> _openDetail(Map<String, dynamic> row) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => _DataDetail(module: widget.module, row: row, columns: _columns, onEdit: () => _openForm(id: toInt(row['id'])))),
    );
    if (mounted && changed == true) _reload();
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.row, required this.columns, required this.onTap});

  final Map<String, dynamic> row;
  final List<MapEntry<String, String>> columns;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final values = [for (final c in columns) (c.value, cleanValue(row[c.key]))].where((v) => v.$2.isNotEmpty).toList();
    final title = values.isEmpty ? '#${row['id']}' : values.first.$2;
    final rest = values.skip(1).take(3).map((v) => '${v.$1}: ${v.$2}').join(' · ');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                  if (rest.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(rest, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: pos.muted, fontSize: 13, fontFeatures: tabular)),
                  ],
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: pos.muted),
          ],
        ),
      ),
    );
  }
}

class _DataDetail extends ConsumerStatefulWidget {
  const _DataDetail({required this.module, required this.row, required this.columns, required this.onEdit});

  final AppModule module;
  final Map<String, dynamic> row;
  final List<MapEntry<String, String>> columns;
  final VoidCallback onEdit;

  @override
  ConsumerState<_DataDetail> createState() => _DataDetailState();
}

class _DataDetailState extends ConsumerState<_DataDetail> {
  bool _busy = false;

  Future<void> _delete() async {
    final actions = widget.row[r'$actions'];
    final confirm = actions is Map && actions['delete'] is Map ? (actions['delete'] as Map)['confirm'] as Map? : null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(confirm?['title']?.toString() ?? 'Delete this?'),
        content: const Text('It is removed for everyone. This can\'t be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep it')),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: Text('Delete', style: TextStyle(color: Pos.of(context).danger))),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await ref.read(apiProvider).delete('crud/${widget.module.crud}/${widget.row['id']}');
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) showMessage(context, ApiException.from(error).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final m = widget.module;
    final values = [for (final c in widget.columns) (c.value, cleanValue(widget.row[c.key]))].where((v) => v.$2.isNotEmpty).toList();
    final actions = widget.row[r'$actions'];
    final canDelete = m.canDelete && actions is Map && actions.containsKey('delete');
    final canEdit = m.canUpdate && !webOnlyForms.contains(m.crud);

    return Scaffold(
      appBar: AppBar(title: Text(values.isEmpty ? m.label : values.first.$2, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          PanelSection(children: [for (final v in values) _Field(label: v.$1, value: v.$2)]),
          const SizedBox(height: 18),
          if (canEdit)
            FilledButton.icon(
              onPressed: _busy
                  ? null
                  : () {
                      Navigator.of(context).pop();
                      widget.onEdit();
                    },
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Edit'),
            ),
          if (canDelete) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: pos.danger),
              onPressed: _busy ? null : _delete,
              icon: const Icon(Icons.delete_outline),
              label: const Text('Delete'),
            ),
          ],
          if (m.canUpdate && webOnlyForms.contains(m.crud))
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text('Change ${m.label.toLowerCase()} on the website.', textAlign: TextAlign.center, style: TextStyle(color: pos.muted)),
            ),
        ],
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: pos.muted, fontSize: 13)),
          const SizedBox(height: 3),
          SelectableText(value, style: const TextStyle(fontWeight: FontWeight.w500, fontFeatures: tabular)),
        ],
      ),
    );
  }
}
