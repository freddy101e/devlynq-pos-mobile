import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import 'data_list_screen.dart';

/// A form built from the store's own form definition, so the same fields,
/// choices and rules apply as on the website. Field types the app can't edit
/// keep their current value and are marked "Change on the website".
class DataFormScreen extends ConsumerStatefulWidget {
  const DataFormScreen({super.key, required this.module, this.id});

  final AppModule module;
  final int? id;

  @override
  ConsumerState<DataFormScreen> createState() => _DataFormScreenState();
}

class _FormField {
  _FormField(this.tab, Map<String, dynamic> json)
      : name = json['name'].toString(),
        label = cleanValue(json['label'] ?? json['name']),
        type = json['type']?.toString() ?? 'text',
        description = cleanValue(json['description']),
        required = json['validation']?.toString().contains('required') ?? false,
        options = [
          for (final o in (json['options'] as List? ?? const []))
            if (o is Map) (value: o['value'], label: cleanValue(o['label'])),
        ],
        value = json['value'];

  final String? tab;
  final String name;
  final String label;
  final String type;
  final String description;
  final bool required;
  final List<({Object? value, String label})> options;
  Object? value;

  static const editable = {'text', 'email', 'number', 'tel', 'textarea', 'password', 'select', 'search-select', 'switch', 'date', 'datetime', 'datetimepicker', 'daterangepicker'};
  bool get canEdit => editable.contains(type) && (!['select', 'search-select', 'switch'].contains(type) || options.isNotEmpty);
  bool get hidden => type == 'hidden';
}

class _DataFormScreenState extends ConsumerState<DataFormScreen> {
  bool _loading = true;
  bool _saving = false;
  Object? _loadError;
  String? _title;
  _FormField? _main;
  final Map<String, String> _tabLabels = {};
  final List<_FormField> _fields = [];
  Map<String, String> _errors = const {};
  String? _saveError;
  final _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final path = 'crud/${widget.module.crud}/form-config${widget.id == null ? '' : '/${widget.id}'}';
      final data = Map<String, dynamic>.from(await ref.read(apiProvider).get<Map>(path));
      final form = Map<String, dynamic>.from(data['form'] as Map? ?? const {});
      _title = cleanValue(data['title']);
      if (form['main'] is Map) _main = _FormField(null, Map<String, dynamic>.from(form['main'] as Map));
      final tabs = Map<String, dynamic>.from(form['tabs'] as Map? ?? const {});
      for (final tab in tabs.entries) {
        if (tab.value is! Map) continue;
        _tabLabels[tab.key] = cleanValue((tab.value as Map)['label'] ?? tab.key);
        for (final f in ((tab.value as Map)['fields'] as List? ?? const [])) {
          if (f is Map && f['name'] != null) _fields.add(_FormField(tab.key, Map<String, dynamic>.from(f)));
        }
      }
    } catch (error) {
      _loadError = error;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? true)) return;
    final body = <String, dynamic>{};
    if (_main != null) body[_main!.name] = _main!.value;
    for (final f in _fields) {
      (body[f.tab!] ??= <String, dynamic>{}) as Map<String, dynamic>;
      (body[f.tab!] as Map<String, dynamic>)[f.name] = f.value;
    }
    setState(() {
      _saving = true;
      _errors = const {};
      _saveError = null;
    });
    try {
      final api = ref.read(apiProvider);
      if (widget.id == null) {
        await api.post('crud/${widget.module.crud}', body);
      } else {
        await api.put('crud/${widget.module.crud}/${widget.id}', body);
      }
      if (mounted) {
        showMessage(context, 'Saved.');
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      final e = ApiException.from(error);
      setState(() {
        _errors = {for (final entry in e.fields.entries) entry.key.split('.').last: entry.value.replaceAll(RegExp(r'\b[a-z_]+\.(?=[a-z])'), '')};
        _saveError = e.message.replaceAll(RegExp(r'\b[a-z_]+\.(?=[a-z])'), '');
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final grouped = <String, List<_FormField>>{};
    for (final f in _fields.where((f) => !f.hidden)) {
      grouped.putIfAbsent(f.tab!, () => []).add(f);
    }

    return Scaffold(
      appBar: AppBar(title: Text(_title?.isNotEmpty ?? false ? _title! : (widget.id == null ? 'New' : 'Edit'))),
      body: _loading
          ? const LoadingView()
          : _loadError != null
              ? MessageView.error(_loadError!, onRetry: () {
                  setState(() {
                    _loading = true;
                    _loadError = null;
                    _fields.clear();
                  });
                  _load();
                })
              : Form(
                  key: _formKey,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
                    children: [
                      if (_main != null) _input(_main!, pos),
                      for (final g in grouped.entries) ...[
                        if (grouped.length > 1 || _tabLabels[g.key] != 'General')
                          Padding(
                            padding: const EdgeInsets.fromLTRB(2, 22, 2, 4),
                            child: Text(_tabLabels[g.key] ?? g.key, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                          ),
                        for (final f in g.value) Padding(padding: const EdgeInsets.only(top: 12), child: _input(f, pos)),
                      ],
                    ],
                  ),
                ),
      bottomNavigationBar: _loading || _loadError != null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_saveError != null)
                      Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_saveError!, style: TextStyle(color: pos.danger, height: 1.35))),
                    FilledButton(
                      onPressed: _saving ? null : _save,
                      child: _saving ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: pos.accentInk)) : const Text('Save'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _input(_FormField f, Pos pos) {
    final error = _errors[f.name];
    final helper = f.description.isEmpty ? null : f.description;
    final label = f.required ? '${f.label} *' : f.label;
    String? validate(String? v) => f.required && (v == null || v.trim().isEmpty) ? '${f.label} is required.' : null;

    if (!f.canEdit) {
      final shown = f.options.where((o) => o.value?.toString() == f.value?.toString()).map((o) => o.label).firstOrNull ?? cleanValue(f.value);
      final emptyChoice = ['select', 'search-select', 'switch'].contains(f.type) && f.options.isEmpty;
      return InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          enabled: false,
          helperText: emptyChoice ? 'Nothing to choose from yet. Add one on the website first.' : 'Change this on the website.',
          helperMaxLines: 2,
          errorText: error ?? (emptyChoice && f.required ? 'Required, but there is nothing to choose. Add one on the website first.' : null),
          errorMaxLines: 3,
        ),
        child: Text(shown.isEmpty ? '—' : shown, style: TextStyle(color: pos.muted)),
      );
    }

    switch (f.type) {
      case 'select':
      case 'search-select':
      case 'switch':
        final current = f.options.where((o) => o.value?.toString() == f.value?.toString()).firstOrNull;
        return DropdownButtonFormField<String>(
          initialValue: current?.value?.toString(),
          isExpanded: true,
          decoration: InputDecoration(labelText: label, helperText: helper, helperMaxLines: 3, errorText: error),
          items: [for (final o in f.options) DropdownMenuItem(value: o.value?.toString(), child: Text(o.label, overflow: TextOverflow.ellipsis))],
          validator: (v) => f.required && v == null ? '${f.label} is required.' : null,
          onChanged: (v) => setState(() => f.value = f.options.firstWhere((o) => o.value?.toString() == v).value),
        );
      case 'date':
      case 'datetime':
      case 'datetimepicker':
      case 'daterangepicker':
        final date = DateTime.tryParse(f.value?.toString() ?? '');
        return InkWell(
          onTap: () async {
            final picked = await showDatePicker(context: context, initialDate: date ?? DateTime.now(), firstDate: DateTime(2000), lastDate: DateTime(2100));
            if (picked != null) setState(() => f.value = DateFormat('yyyy-MM-dd HH:mm:ss').format(picked));
          },
          child: InputDecorator(
            decoration: InputDecoration(labelText: label, helperText: helper, errorText: error, suffixIcon: const Icon(Icons.calendar_today_outlined)),
            child: Text(date == null ? 'Choose a date' : DateFormat.yMMMd().format(date)),
          ),
        );
      default:
        return TextFormField(
          initialValue: f.value?.toString() ?? '',
          obscureText: f.type == 'password',
          minLines: f.type == 'textarea' ? 3 : 1,
          maxLines: f.type == 'textarea' ? 6 : 1,
          keyboardType: switch (f.type) {
            'number' => const TextInputType.numberWithOptions(decimal: true),
            'email' => TextInputType.emailAddress,
            'tel' => TextInputType.phone,
            _ => TextInputType.text,
          },
          decoration: InputDecoration(labelText: label, helperText: helper, helperMaxLines: 3, errorText: error),
          validator: validate,
          onChanged: (v) => f.value = v,
        );
    }
  }
}
