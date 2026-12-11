import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth/auth_controller.dart';
import '../../core/models/role.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/expiry.dart';
import '../../core/utils/format.dart';
import '../../shared/widgets/medivo_card.dart';
import '../../shared/widgets/status_chip.dart';
import '../home/offline_banner.dart';
import 'data/bulk_validate_repository.dart';
import 'data/stock_models.dart';
import 'data/validate_selection.dart';
import 'stock_controller.dart';
import 'widgets/stock_style.dart';

String _batches(int n) => '$n batch${n == 1 ? '' : 'es'}';

/// The pharmacist counts the shelf, picks the batches whose numbers match
/// and validates them together.
class ValidateStockPage extends ConsumerStatefulWidget {
  const ValidateStockPage({super.key});

  @override
  ConsumerState<ValidateStockPage> createState() => _ValidateStockPageState();
}

class _ValidateStockPageState extends ConsumerState<ValidateStockPage> {
  final Set<String> _picked = <String>{};
  final TextEditingController _note = TextEditingController();
  bool _confirmed = false;
  bool _busy = false;
  String? _error;
  ValidationTotals? _last;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _close() => context.canPop() ? context.pop() : context.go('/stock');

  Future<void> _send(List<String> ids) async {
    final messenger = ScaffoldMessenger.of(context);
    final note = _note.text.trim();
    setState(() {
      _busy = true;
      _error = null;
    });

    var total = const ValidationTotals();
    String? failure;
    for (final part in chunks(ids, 200)) {
      final r = await ref
          .read(bulkValidateRepositoryProvider)
          .validate(part, note: note.isEmpty ? null : note);
      if (!mounted) return;
      if (r.ok) {
        total = total.plus(ValidationTotals(
          validated: (r.data['validated'] as num?)?.toInt() ?? 0,
          skipped: (r.data['skipped'] as num?)?.toInt() ?? 0,
        ));
      } else {
        failure = r.userMessage;
        break;
      }
    }

    refreshEverything(ref);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = failure;
      if (total.validated > 0) _last = total;
      _picked.clear();
      _confirmed = false;
    });
    if (total.validated > 0) {
      messenger.showSnackBar(SnackBar(content: Text('${_batches(total.validated)} validated')));
    }
  }

  void _toggleGroup(BranchGroup g) => setState(() {
        final ids = g.items.map((i) => i.id).toList();
        if (ids.every(_picked.contains)) {
          _picked.removeAll(ids);
        } else {
          _picked.addAll(ids);
        }
      });

  Widget _row(MedivoColors c, StockItem it, bool picked) {
    final days = it.daysLeft();
    final color = levelColor(c, expiryLevel(days));
    void toggle() => setState(() {
          if (picked) {
            _picked.remove(it.id);
          } else {
            _picked.add(it.id);
          }
        });
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: _busy ? null : toggle,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Checkbox(value: picked, onChanged: _busy ? null : (_) => toggle()),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(it.medicine.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text('${it.batchCode} · ${it.quantity} units · ${formatTaka(it.value)}',
                      style: TextStyle(color: c.muted, fontSize: 12.5)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            StatusChip(label: expiryLabel(days), color: color),
          ],
        ),
      ),
    );
  }

  Widget _group(MedivoColors c, BranchGroup g, Set<String> picked) {
    final inGroup = g.items.where((i) => picked.contains(i.id)).length;
    final bool? all = inGroup == 0 ? false : (inGroup == g.items.length ? true : null);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: MedivoCard(
        padding: const EdgeInsets.fromLTRB(10, 8, 12, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Checkbox(
                  tristate: true,
                  value: all,
                  onChanged: _busy ? null : (_) => _toggleGroup(g),
                ),
                Expanded(
                  child: Text(g.branch.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                ),
                Text('$inGroup / ${g.items.length}', style: TextStyle(color: c.muted, fontWeight: FontWeight.w700)),
              ],
            ),
            Divider(height: 8, color: c.line),
            for (final it in g.items) _row(c, it, picked.contains(it.id)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mc;
    final user = ref.watch(authControllerProvider).user;

    PreferredSizeWidget bar() => AppBar(
          title: const Text('Validate stock counts'),
          leading: IconButton(icon: const Icon(Icons.close_rounded), onPressed: _close),
        );

    if (user == null || !user.can(Permission.validateStock)) {
      return Scaffold(
        appBar: bar(),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('Your role cannot validate stock.'),
          ),
        ),
      );
    }

    final async = ref.watch(stockControllerProvider);
    final data = async.valueOrNull;
    final candidates = data == null ? <StockItem>[] : batchesToValidate(data.items);
    final ids = {for (final i in candidates) i.id};
    final picked = _picked.where(ids.contains).toSet();
    final groups = groupByBranch(candidates);

    final List<Widget> body;
    if (data == null) {
      body = [
        if (async.isLoading)
          const Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: CircularProgressIndicator()),
          )
        else
          MedivoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const ErrorBanner('Could not load stock. Check your connection.'),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => ref.invalidate(stockControllerProvider),
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
      ];
    } else {
      body = [
        Text('Count the shelf, then validate',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(
          'Tick the batches whose number on the shelf matches the number here. '
          'Leave out any batch that does not match and check it on its own.',
          style: TextStyle(color: c.muted, height: 1.4),
        ),
        const SizedBox(height: 14),
        if (_last != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: MedivoCard(
              child: Row(
                children: [
                  Icon(Icons.check_circle_rounded, color: c.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '${_batches(_last!.validated)} validated'
                      '${_last!.skipped > 0 ? '. ${_batches(_last!.skipped)} could not be validated (already done, expired, recalled or outside your branches).' : '.'}',
                      style: TextStyle(color: c.ink, height: 1.35),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (candidates.isEmpty)
          MedivoCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Column(
                children: [
                  Icon(Icons.verified_rounded, color: c.primary, size: 36),
                  const SizedBox(height: 10),
                  const Text('Every batch has been counted.', style: TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text('New batches will appear here.', style: TextStyle(color: c.muted)),
                  const SizedBox(height: 14),
                  FilledButton(onPressed: _close, child: const Text('Back to stock')),
                ],
              ),
            ),
          )
        else ...[
          Row(
            children: [
              StatusChip(label: '${candidates.length} waiting', color: c.secondary),
              const SizedBox(width: 8),
              StatusChip(label: '${picked.length} chosen', color: picked.isEmpty ? c.muted : c.primary),
              const Spacer(),
              TextButton(
                onPressed: _busy ? null : () => setState(() => _picked.addAll(ids)),
                child: const Text('Choose all'),
              ),
              TextButton(
                onPressed: _busy || picked.isEmpty ? null : () => setState(_picked.clear),
                child: const Text('Clear'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _note,
            maxLength: 200,
            decoration: InputDecoration(
              labelText: 'Note (optional)',
              hintText: 'for example monthly shelf count',
              filled: true,
              fillColor: c.raised,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: c.line),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: c.line),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: c.primary, width: 1.6),
              ),
            ),
          ),
          const SizedBox(height: 6),
          for (final g in groups) _group(c, g, picked),
        ],
      ];
    }

    Widget? bottom;
    if (candidates.isNotEmpty) {
      bottom = Container(
        decoration: BoxDecoration(
          color: c.surface,
          border: Border(top: BorderSide(color: c.line)),
        ),
        child: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      dense: true,
                      value: _confirmed,
                      onChanged: _busy ? null : (v) => setState(() => _confirmed = v ?? false),
                      title: Text(
                        'I counted these batches on the shelf and the numbers match.',
                        style: TextStyle(color: c.ink, fontSize: 13, height: 1.3),
                      ),
                    ),
                    if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 8)],
                    FilledButton(
                      onPressed: (_busy || picked.isEmpty || !_confirmed) ? null : () => _send(picked.toList()),
                      child: _busy
                          ? SizedBox(
                              height: 22,
                              width: 22,
                              child: CircularProgressIndicator(strokeWidth: 2.6, color: c.muted),
                            )
                          : Text(picked.isEmpty ? 'Choose batches to validate' : 'Validate ${_batches(picked.length)}'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: bar(),
      bottomNavigationBar: bottom,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(stockControllerProvider);
                try {
                  await ref.read(stockControllerProvider.future);
                } catch (_) {}
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                children: body,
              ),
            ),
          ),
        ),
      ),
    );
  }
}