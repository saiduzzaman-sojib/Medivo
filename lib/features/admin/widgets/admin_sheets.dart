import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/permission_key.dart';
import '../../../core/models/role.dart';
import '../../../core/theme/app_colors.dart';
import '../../stock/data/stock_models.dart';
import '../../stock/widgets/stock_style.dart';
import '../admin_providers.dart';
import '../data/admin_models.dart';

InputDecoration _dec(MedivoColors c, String label, {String? hint}) {
  OutlineInputBorder b(Color color, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color, width: w),
      );
  return InputDecoration(
    labelText: label,
    hintText: hint,
    filled: true,
    fillColor: c.raised,
    labelStyle: TextStyle(color: c.muted),
    border: b(c.line),
    enabledBorder: b(c.line),
    focusedBorder: b(c.primary, 1.6),
  );
}

Widget _busy(MedivoColors c) =>
    SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.6, color: c.muted));

// ------------------------------------------------------------------ person

Future<void> showPersonSheet(
  BuildContext context, {
  PersonRecord? person,
  required List<Branch> branches,
}) =>
    showMedivoSheet<void>(context, (_) => PersonSheet(person: person, branches: branches));

class PersonSheet extends ConsumerStatefulWidget {
  const PersonSheet({super.key, this.person, required this.branches});

  /// Null when adding a person.
  final PersonRecord? person;
  final List<Branch> branches;

  @override
  ConsumerState<PersonSheet> createState() => _PersonSheetState();
}

class _PersonSheetState extends ConsumerState<PersonSheet> {
  late final TextEditingController _email =
      TextEditingController(text: widget.person?.email ?? '');
  late final TextEditingController _name =
      TextEditingController(text: widget.person?.name ?? '');
  late Role _role = widget.person?.role ?? Role.pharmacist;
  late bool _active = widget.person?.active ?? true;
  late bool _all = widget.person?.allBranches ?? true;
  late final Set<String> _picked = {...?widget.person?.branchIds};
  bool _saving = false;
  String? _error;

  bool get _isNew => widget.person == null;
  bool get _isMe => widget.person?.isMe ?? false;
  bool get _adminRole => _role == Role.admin;

  @override
  void dispose() {
    _email.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final all = _all || _adminRole;
    final problem = checkPersonForm(
      isNew: _isNew,
      email: _email.text,
      name: _name.text,
      allBranches: all,
      branchCount: _picked.length,
    );
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() {
      _saving = true;
      _error = null;
    });
    final repo = ref.read(adminRepositoryProvider);
    final r = _isNew
        ? await repo.linkPerson(
            email: _email.text,
            fullName: _name.text,
            roleKey: _role.key,
            allBranches: all,
            branchIds: all ? const [] : _picked.toList(),
          )
        : await repo.updatePerson(
            userId: widget.person!.userId,
            fullName: _name.text,
            roleKey: _role.key,
            active: _active,
            allBranches: all,
            branchIds: all ? const [] : _picked.toList(),
          );
    if (!mounted) return;
    refreshAdmin(ref);
    if (r.ok) {
      navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text(_isNew ? 'Person added' : 'Changes saved')));
    } else {
      setState(() {
        _saving = false;
        _error = r.userMessage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mc;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Text(_isNew ? 'Add a person' : 'Edit person',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19)),
          const SizedBox(height: 4),
          Text(
            _isNew
                ? 'The sign-in account must already exist in Supabase (Authentication, Users). Here you give it a role and branches.'
                : 'Changes apply the next time the person opens the app.',
            style: TextStyle(color: c.muted, height: 1.4),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _email,
            enabled: _isNew,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            decoration: _dec(c, 'Email of the sign-in account'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            maxLength: 80,
            decoration: _dec(c, 'Full name'),
          ),
          Text('Role', style: TextStyle(color: c.muted, fontSize: 12.5)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final r in Role.values)
                ChoiceChip(
                  label: Text(r.label),
                  selected: _role == r,
                  onSelected: _isMe ? null : (_) => setState(() => _role = r),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(_role.summary, style: TextStyle(color: c.muted, fontSize: 12.5)),
          if (_isMe)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('You cannot change your own role. Ask another administrator.',
                  style: TextStyle(color: c.warning, fontSize: 12.5)),
            ),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Can see every branch'),
            subtitle: Text(
              _adminRole
                  ? 'Administrators always work at head-office level.'
                  : 'Turn off to limit this person to some branches.',
              style: TextStyle(color: c.muted, fontSize: 12.5),
            ),
            value: _all || _adminRole,
            onChanged: _adminRole ? null : (v) => setState(() => _all = v),
          ),
          if (!(_all || _adminRole)) ...[
            const SizedBox(height: 6),
            if (widget.branches.isEmpty)
              Text('No branches yet. Add a branch first.', style: TextStyle(color: c.warning))
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final b in widget.branches)
                    FilterChip(
                      label: Text(b.name),
                      selected: _picked.contains(b.id),
                      onSelected: (on) => setState(() {
                        if (on) {
                          _picked.add(b.id);
                        } else {
                          _picked.remove(b.id);
                        }
                      }),
                    ),
                ],
              ),
          ],
          if (!_isNew) ...[
            const SizedBox(height: 6),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Active'),
              subtitle: Text(
                _isMe
                    ? 'You cannot switch yourself off.'
                    : 'A person who is not active is locked out at once.',
                style: TextStyle(color: c.muted, fontSize: 12.5),
              ),
              value: _active,
              onChanged: _isMe ? null : (v) => setState(() => _active = v),
            ),
          ],
          const SizedBox(height: 10),
          if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 12)],
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving ? _busy(c) : Text(_isNew ? 'Add person' : 'Save changes'),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ branch

Future<void> showBranchSheet(BuildContext context, {Branch? branch}) =>
    showMedivoSheet<void>(context, (_) => BranchSheet(branch: branch));

class BranchSheet extends ConsumerStatefulWidget {
  const BranchSheet({super.key, this.branch});

  final Branch? branch;

  @override
  ConsumerState<BranchSheet> createState() => _BranchSheetState();
}

class _BranchSheetState extends ConsumerState<BranchSheet> {
  late final TextEditingController _name = TextEditingController(text: widget.branch?.name ?? '');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final problem = checkBranchName(_name.text);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() {
      _saving = true;
      _error = null;
    });
    final r = await ref
        .read(adminRepositoryProvider)
        .saveBranch(name: _name.text, id: widget.branch?.id);
    if (!mounted) return;
    refreshAdmin(ref);
    if (r.ok) {
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(content: Text(widget.branch == null ? 'Branch added' : 'Branch renamed')),
      );
    } else {
      setState(() {
        _saving = false;
        _error = r.userMessage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mc;
    final isNew = widget.branch == null;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Text(isNew ? 'Add a branch' : 'Rename branch',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19)),
          const SizedBox(height: 4),
          Text(
            isNew
                ? 'People who can see every branch get the new branch at once. Limited people need it added to their access.'
                : 'The name in your sales files must match the new name.',
            style: TextStyle(color: c.muted, height: 1.4),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            maxLength: 60,
            decoration: _dec(c, 'Branch name'),
          ),
          if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 12)],
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving ? _busy(c) : Text(isNew ? 'Add branch' : 'Save'),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- medicine

Future<void> showMedicineSheet(BuildContext context, {Medicine? medicine}) =>
    showMedivoSheet<void>(context, (_) => MedicineSheet(medicine: medicine));

class MedicineSheet extends ConsumerStatefulWidget {
  const MedicineSheet({super.key, this.medicine});

  final Medicine? medicine;

  @override
  ConsumerState<MedicineSheet> createState() => _MedicineSheetState();
}

class _MedicineSheetState extends ConsumerState<MedicineSheet> {
  late final TextEditingController _code =
      TextEditingController(text: widget.medicine?.productCode ?? '');
  late final TextEditingController _name = TextEditingController(text: widget.medicine?.name ?? '');
  late final TextEditingController _pack =
      TextEditingController(text: widget.medicine?.packSize.toString() ?? '');
  late final TextEditingController _price =
      TextEditingController(text: widget.medicine?.unitPrice.toString() ?? '');
  late final TextEditingController _lead =
      TextEditingController(text: widget.medicine?.leadTimeDays.toString() ?? '3');
  bool _saving = false;
  String? _error;

  bool get _isNew => widget.medicine == null;

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    _pack.dispose();
    _price.dispose();
    _lead.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final read = readMedicine(
      code: _code.text,
      name: _name.text,
      pack: _pack.text,
      price: _price.text,
      lead: _lead.text,
    );
    if (read.error != null) {
      setState(() => _error = read.error);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() {
      _saving = true;
      _error = null;
    });
    final r = await ref
        .read(adminRepositoryProvider)
        .saveMedicine(draft: read.draft!, id: widget.medicine?.id);
    if (!mounted) return;
    refreshAdmin(ref);
    if (r.ok) {
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(content: Text(_isNew ? 'Medicine added' : 'Medicine updated')),
      );
    } else {
      setState(() {
        _saving = false;
        _error = r.userMessage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mc;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Text(_isNew ? 'Add a medicine' : 'Edit medicine',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19)),
          const SizedBox(height: 4),
          Text(
            _isNew
                ? 'The product code is what your sales files use. It cannot be changed later.'
                : 'The product code cannot be changed. Add a new medicine if the code is wrong.',
            style: TextStyle(color: c.muted, height: 1.4),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _code,
            enabled: _isNew,
            textCapitalization: TextCapitalization.characters,
            decoration: _dec(c, 'Product code', hint: 'for example NAPA500'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _name,
            maxLength: 80,
            decoration: _dec(c, 'Medicine name'),
          ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _pack,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: _dec(c, 'Pack size'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _lead,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: _dec(c, 'Lead time (days)'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _price,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: _dec(c, 'Price per unit (taka)', hint: 'for example 1.20'),
          ),
          const SizedBox(height: 14),
          if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 12)],
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving ? _busy(c) : Text(_isNew ? 'Add medicine' : 'Save changes'),
          ),
        ],
      ),
    );
  }
}