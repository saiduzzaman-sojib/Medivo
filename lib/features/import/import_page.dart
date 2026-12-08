import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth/auth_controller.dart';
import '../../core/theme/app_colors.dart';
import '../../shared/widgets/medivo_card.dart';
import '../../shared/widgets/status_chip.dart';
import '../admin/admin_providers.dart';
import '../home/offline_banner.dart';
import '../stock/data/stock_models.dart';
import '../stock/stock_controller.dart';
import '../stock/widgets/stock_style.dart';
import 'data/import_access.dart';
import 'data/import_mapping.dart';
import 'data/import_repository.dart';
import 'data/table_reader.dart';

enum _Step { kind, file, map, review, done }

/// Imports sales, opening stock or the medicine list from an Excel or CSV file.
class ImportPage extends ConsumerStatefulWidget {
  const ImportPage({super.key, this.initialKind});

  final DataKind? initialKind;

  @override
  ConsumerState<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends ConsumerState<ImportPage> {
  _Step _step = _Step.kind;
  DataKind? _kind;
  RawTable? _table;
  String _fileName = '';
  int _tableId = 0;
  Map<ImportField, int?> _mapping = {};
  DateOrder _order = DateOrder.dayFirst;
  BuiltImport? _built;
  ImportOutcome? _outcome;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final kind = widget.initialKind;
    if (kind != null && importKindsFor(ref.read(authControllerProvider).user).contains(kind)) {
      _kind = kind;
      _step = _Step.file;
    }
  }

  void _close() => context.canPop() ? context.pop() : context.go('/home');

  void _start() => setState(() {
        _step = _Step.kind;
        _kind = null;
        _table = null;
        _built = null;
        _outcome = null;
        _error = null;
      });

  Future<void> _pick() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['xlsx', 'csv'],
        withData: true,
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not open the file picker.';
        });
      }
      return;
    }
    if (!mounted) return;
    if (result == null || result.files.isEmpty) {
      setState(() => _busy = false);
      return;
    }
    final file = result.files.first;
    final bytes = file.bytes;
    if (bytes == null) {
      setState(() {
        _busy = false;
        _error = 'Could not read the file.';
      });
      return;
    }

    await Future<void>.delayed(const Duration(milliseconds: 30)); // let the spinner show
    try {
      final table = readTable(file.name, bytes);
      final mapping = autoMap(_kind!, table.headers);
      final dateColumn = mapping[ImportField.date] ?? mapping[ImportField.expiry];
      final order = dateColumn == null
          ? DateOrder.dayFirst
          : detectDateOrder(table.rows.map((r) => r[dateColumn]));
      if (!mounted) return;
      setState(() {
        _table = table;
        _fileName = file.name;
        _tableId++;
        _mapping = mapping;
        _order = order;
        _busy = false;
        _step = _Step.map;
      });
    } on TableProblem catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  bool get _mappedAll {
    final kind = _kind;
    if (kind == null) return false;
    return kind.fields.where((f) => f.required).every((f) => _mapping[f.field] != null);
  }

  void _check() {
    final kind = _kind!;
    final data = ref.read(stockControllerProvider).valueOrNull;
    if (kind != DataKind.medicines && data == null) {
      setState(() => _error = 'Your stock list is still loading. Wait a moment and try again.');
      return;
    }
    final built = buildImport(
      kind: kind,
      table: _table!,
      mapping: _mapping,
      dateOrder: _order,
      medicines: [
        for (final m in data?.medicines ?? const <Medicine>[]) (code: m.productCode, name: m.name),
      ],
      branches: [for (final b in data?.branches ?? const <Branch>[]) b.name],
      today: DateTime.now(),
    );
    setState(() {
      _built = built;
      _error = null;
      _step = _Step.review;
    });
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final outcome = await ref.read(importRepositoryProvider).run(_kind!, _built!);
    if (!mounted) return;
    refreshEverything(ref);
    refreshAdmin(ref);
    if (!outcome.ok) {
      setState(() {
        _busy = false;
        _error = outcome.message ?? 'The import failed.';
      });
      return;
    }
    setState(() {
      _busy = false;
      _outcome = outcome;
      _step = _Step.done;
    });
  }

  // ------------------------------------------------------------------ screens

  @override
  Widget build(BuildContext context) {
    final c = context.mc;
    final user = ref.watch(authControllerProvider).user;
    final allowed = importKindsFor(user);

    final List<Widget> body;
    switch (_step) {
      case _Step.kind:
        body = _kindStep(c, allowed);
      case _Step.file:
        body = _fileStep(c);
      case _Step.map:
        body = _mapStep(c);
      case _Step.review:
        body = _reviewStep(c);
      case _Step.done:
        body = _doneStep(c);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Import data'),
        leading: IconButton(icon: const Icon(Icons.close_rounded), onPressed: _close),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: body,
            ),
          ),
        ),
      ),
    );
  }

  Widget _stepLabel(MedivoColors c, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(text, style: TextStyle(color: c.muted, fontSize: 12.5, fontWeight: FontWeight.w700)),
      );

  Widget _busyButton(String label, VoidCallback? onPressed, {IconData? icon}) {
    final c = context.mc;
    final child = _busy
        ? SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.6, color: c.muted))
        : Text(label);
    if (icon != null && !_busy) {
      return FilledButton.icon(onPressed: _busy ? null : onPressed, icon: Icon(icon), label: Text(label));
    }
    return FilledButton(onPressed: _busy ? null : onPressed, child: child);
  }

  IconData _icon(DataKind k) => switch (k) {
        DataKind.sales => Icons.show_chart_rounded,
        DataKind.stock => Icons.inventory_2_rounded,
        DataKind.medicines => Icons.medication_rounded,
      };

  List<Widget> _kindStep(MedivoColors c, List<DataKind> allowed) {
    return [
      _stepLabel(c, 'Step 1 of 4'),
      Text('What do you want to import?',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      Text('Use an Excel (.xlsx) or CSV file. Your column names can be in any order.',
          style: TextStyle(color: c.muted, height: 1.4)),
      const SizedBox(height: 18),
      if (allowed.isEmpty)
        const MedivoCard(child: Text('Your role cannot import data.'))
      else
        for (final k in allowed)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: MedivoCard(
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => setState(() {
                  _kind = k;
                  _step = _Step.file;
                  _error = null;
                }),
                child: Row(
                  children: [
                    Icon(_icon(k), color: c.primary, size: 28),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(k.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                          const SizedBox(height: 2),
                          Text(k.summary, style: TextStyle(color: c.muted, fontSize: 12.5, height: 1.35)),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: c.muted),
                  ],
                ),
              ),
            ),
          ),
    ];
  }

  List<Widget> _fileStep(MedivoColors c) {
    final kind = _kind!;
    return [
      _stepLabel(c, 'Step 2 of 4'),
      Text(kind.title,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: 14),
      MedivoCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('What the file needs', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(height: 8),
            Text('The first row must hold the column names. You match them in the next step.',
                style: TextStyle(color: c.muted, height: 1.4)),
            const SizedBox(height: 12),
            for (final f in kind.fields)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(f.required ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                        size: 18, color: f.required ? c.primary : c.muted),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text.rich(TextSpan(children: [
                        TextSpan(text: f.label, style: const TextStyle(fontWeight: FontWeight.w700)),
                        TextSpan(
                          text: '${f.required ? '' : ' (optional)'}: ${f.hint}',
                          style: TextStyle(color: c.muted),
                        ),
                      ])),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 12)],
      _busyButton('Choose a file (.xlsx or .csv)', _pick, icon: Icons.upload_file_rounded),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: () async {
          final messenger = ScaffoldMessenger.of(context);
          await Clipboard.setData(ClipboardData(text: kind.example));
          messenger.showSnackBar(const SnackBar(content: Text('Example copied. Paste it into a spreadsheet.')));
        },
        icon: const Icon(Icons.copy_rounded),
        label: const Text('Copy an example'),
      ),
      TextButton(onPressed: _start, child: const Text('Back')),
    ];
  }

  List<Widget> _mapStep(MedivoColors c) {
    final kind = _kind!;
    final table = _table!;
    return [
      _stepLabel(c, 'Step 3 of 4'),
      Text('Match your columns',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      Text('$_fileName · ${table.rows.length} rows. We matched what we could. Check each one.',
          style: TextStyle(color: c.muted, height: 1.4)),
      const SizedBox(height: 16),
      MedivoCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final f in kind.fields) _fieldRow(c, f, table),
            if (kind.hasDates) ...[
              const SizedBox(height: 4),
              Text('If a date is written 03/04/2026, which number is the day?',
                  style: TextStyle(color: c.muted, fontSize: 12.5)),
              const SizedBox(height: 8),
              SegmentedButton<DateOrder>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: DateOrder.dayFirst, label: Text('Day first')),
                  ButtonSegment(value: DateOrder.monthFirst, label: Text('Month first')),
                ],
                selected: {_order},
                onSelectionChanged: (s) => setState(() => _order = s.first),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 14),
      if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 12)],
      FilledButton(
        onPressed: _mappedAll ? _check : null,
        child: Text(_mappedAll ? 'Check the file' : 'Match every required column'),
      ),
      TextButton(
        onPressed: () => setState(() {
          _step = _Step.file;
          _error = null;
        }),
        child: const Text('Choose another file'),
      ),
    ];
  }

  Widget _fieldRow(MedivoColors c, FieldSpec f, RawTable table) {
    final idx = _mapping[f.field];
    String? example;
    if (idx != null) {
      for (final r in table.rows) {
        if (r[idx].isNotEmpty) {
          example = r[idx];
          break;
        }
      }
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownMenu<int>(
            key: ValueKey('${f.field.name}-$idx-$_tableId'),
            expandedInsets: EdgeInsets.zero,
            requestFocusOnTap: false,
            label: Text('${f.label}${f.required ? ' *' : ''}'),
            initialSelection: idx ?? (f.required ? null : -1),
            dropdownMenuEntries: [
              if (!f.required) const DropdownMenuEntry<int>(value: -1, label: 'Not in my file'),
              for (var i = 0; i < table.headers.length; i++)
                DropdownMenuEntry<int>(value: i, label: table.headers[i]),
            ],
            onSelected: (v) => setState(() => _mapping[f.field] = (v == null || v < 0) ? null : v),
          ),
          if (example != null)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 4),
              child: Text('Example from your file: $example', style: TextStyle(color: c.muted, fontSize: 12.5)),
            ),
        ],
      ),
    );
  }

  List<Widget> _reviewStep(MedivoColors c) {
    final kind = _kind!;
    final built = _built!;
    final ready = built.rows.length;
    final label = switch (kind) {
      DataKind.sales => 'Import $ready sales rows',
      DataKind.stock => 'Add $ready batches',
      DataKind.medicines => 'Save $ready medicines',
    };
    return [
      _stepLabel(c, 'Step 4 of 4'),
      Text('Check before you import',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: 14),
      MedivoCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                StatusChip(label: '$ready ready', color: c.primary),
                if (built.problems.isNotEmpty)
                  StatusChip(label: '${built.problems.length} left out', color: c.warning),
                StatusChip(label: '${built.totalRows} rows in the file', color: c.secondary),
              ],
            ),
            if (ready > 0) ...[
              const SizedBox(height: 14),
              Text('First rows that will be imported',
                  style: TextStyle(color: c.muted, fontSize: 12.5, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              for (final r in built.rows.take(4))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text(describeRow(kind, r), style: const TextStyle(height: 1.35)),
                ),
            ],
          ],
        ),
      ),
      if (built.problems.isNotEmpty) ...[
        const SizedBox(height: 14),
        MedivoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Rows that will be left out',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              const SizedBox(height: 4),
              Text('Fix them in your file and import again, or go on without them.',
                  style: TextStyle(color: c.muted, height: 1.4)),
              const SizedBox(height: 10),
              for (final p in built.problems.take(15))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text(p.text, style: TextStyle(color: c.warning, height: 1.35)),
                ),
              if (built.problems.length > 15)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('and ${built.problems.length - 15} more',
                      style: TextStyle(color: c.muted)),
                ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 14),
      if (ready == 0) const ErrorBanner('No row is ready to import. Go back and check the columns.'),
      if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 12)],
      _busyButton(label, ready == 0 ? null : _send),
      TextButton(
        onPressed: _busy
            ? null
            : () => setState(() {
                  _step = _Step.map;
                  _error = null;
                }),
        child: const Text('Back to columns'),
      ),
    ];
  }

  List<Widget> _doneStep(MedivoColors c) {
    final outcome = _outcome!;
    return [
      Row(
        children: [
          Icon(Icons.check_circle_rounded, color: c.primary, size: 30),
          const SizedBox(width: 10),
          Expanded(
            child: Text('Import finished',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
      const SizedBox(height: 14),
      MedivoCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final l in outcome.lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Expanded(child: Text(l.label, style: TextStyle(color: c.muted))),
                    Text('${l.count}',
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                            color: (!l.good && l.count > 0) ? c.warning : c.ink)),
                  ],
                ),
              ),
            if (outcome.message != null) ...[
              const SizedBox(height: 8),
              Text(outcome.message!, style: TextStyle(color: c.muted, height: 1.4)),
            ],
          ],
        ),
      ),
      if (outcome.problems.isNotEmpty) ...[
        const SizedBox(height: 14),
        MedivoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Refused by the database', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              const SizedBox(height: 8),
              for (final p in outcome.problems)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text(p, style: TextStyle(color: c.warning, height: 1.35)),
                ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 16),
      FilledButton(onPressed: _close, child: const Text('Done')),
      TextButton(onPressed: _start, child: const Text('Import something else')),
    ];
  }
}