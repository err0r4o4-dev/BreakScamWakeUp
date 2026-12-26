import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'call_api.dart';
import 'call_controller.dart';
import 'theme.dart';

/// Converts a Thai phone number like `0812345678` or `081-234-5678` to E.164 (`+66812345678`).
/// Returns null if the format is invalid.
String? toThaiE164(String input) {
  final cleaned = input.replaceAll(RegExp(r'[\s\-]'), '');
  final e164 = cleaned.startsWith('0') ? '+66${cleaned.substring(1)}' : cleaned;
  if (RegExp(r'^\+66(?:[689][0-9]{8}|[123457][0-9]{7,8})$').hasMatch(e164)) {
    return e164;
  }
  return null;
}

String _displayThaiPhone(String e164) => e164.startsWith('+66') ? '0${e164.substring(3)}' : e164;

/// E1 in docs/UI_DESIGN_BRIEF.md. Ordered list of trusted contacts with explicit up/down buttons.
class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key, required this.controller});

  final CallController controller;

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> {
  String? _error;
  bool _reordering = false;

  List<Contact> get _sorted =>
      [...?widget.controller.homeContacts]..sort((a, b) => a.priority.compareTo(b.priority));

  Future<void> _move(int index, int delta) async {
    final list = _sorted;
    final target = index + delta;
    if (_reordering || target < 0 || target >= list.length) return;
    final next = [...list];
    final item = next.removeAt(index);
    next.insert(target, item);
    setState(() {
      _reordering = true;
      _error = null;
    });
    try {
      await widget.controller.reorderContacts([for (final c in next) c.id]);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'เปลี่ยนลำดับไม่สำเร็จ กรุณาลองอีกครั้ง');
      }
    } finally {
      if (mounted) setState(() => _reordering = false);
    }
  }

  Future<void> _openForm([Contact? contact]) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ContactFormScreen(controller: widget.controller, contact: contact),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final items = _sorted;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 32, 20, 24),
                    child: Column(
                      spacing: 16,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Semantics(
                          header: true,
                          child: Text('คนที่ไว้ใจ', textAlign: TextAlign.center, style: text.headlineLarge),
                        ),
                        if (_error case final message?)
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: colors.criticalFill,
                              border: Border.all(color: colors.border),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Row(
                              spacing: 8,
                              children: [
                                Icon(LucideIcons.circleAlert, size: 20, color: colors.critical),
                                Expanded(
                                  child: Text(
                                    message,
                                    style: text.bodyLarge!.copyWith(color: colors.critical),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (widget.controller.homeContactsError)
                          Container(
                            padding: const EdgeInsets.all(24),
                            decoration: BoxDecoration(
                              color: colors.surface,
                              border: Border.all(color: colors.border),
                              borderRadius: BorderRadius.circular(22),
                            ),
                            child: Column(
                              spacing: 10,
                              children: [
                                Icon(LucideIcons.circleAlert, size: 40, color: colors.critical),
                                Text(
                                  'อ่านรายชื่อไม่ได้',
                                  textAlign: TextAlign.center,
                                  style: text.titleLarge!.copyWith(color: colors.critical),
                                ),
                                Text(
                                  'กรุณารอสักครู่หรือตรวจสอบการเชื่อมต่อ',
                                  textAlign: TextAlign.center,
                                  style: text.bodyMedium,
                                ),
                              ],
                            ),
                          )
                        else if (widget.controller.homeContacts == null)
                          Container(
                            padding: const EdgeInsets.all(24),
                            decoration: BoxDecoration(
                              color: colors.surface,
                              border: Border.all(color: colors.border),
                              borderRadius: BorderRadius.circular(22),
                            ),
                            child: Column(
                              spacing: 10,
                              children: [
                                Icon(LucideIcons.loader, size: 40, color: colors.action),
                                Text(
                                  'กำลังโหลดรายชื่อ...',
                                  textAlign: TextAlign.center,
                                  style: text.titleLarge,
                                ),
                              ],
                            ),
                          )
                        else if (items.isEmpty)
                          Container(
                            padding: const EdgeInsets.all(24),
                            decoration: BoxDecoration(
                              color: colors.surface,
                              border: Border.all(color: colors.border),
                              borderRadius: BorderRadius.circular(22),
                            ),
                            child: Column(
                              spacing: 10,
                              children: [
                                Icon(LucideIcons.users, size: 40, color: colors.action),
                                Text(
                                  'ยังไม่มีคนที่ไว้ใจ',
                                  textAlign: TextAlign.center,
                                  style: text.titleLarge,
                                ),
                                Text(
                                  'เพิ่มคนที่คุณอยากให้ช่วยรับสายเมื่อเจอสายที่น่าสงสัย',
                                  textAlign: TextAlign.center,
                                  style: text.bodyMedium,
                                ),
                              ],
                            ),
                          )
                        else
                          for (var i = 0; i < items.length; i++)
                            _ContactTile(
                              contact: items[i],
                              index: i,
                              total: items.length,
                              busy: _reordering,
                              onTap: () => _openForm(items[i]),
                              onMoveUp: () => _move(i, -1),
                              onMoveDown: () => _move(i, 1),
                            ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                  child: FilledButton.icon(
                    onPressed: () => _openForm(),
                    icon: const Icon(LucideIcons.userPlus, size: 22),
                    label: const Text('เพิ่มคนที่ไว้ใจ'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(56),
                      backgroundColor: colors.primary,
                      foregroundColor: colors.onPrimary,
                      textStyle: text.labelLarge,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ContactTile extends StatelessWidget {
  const _ContactTile({
    required this.contact,
    required this.index,
    required this.total,
    required this.busy,
    required this.onTap,
    required this.onMoveUp,
    required this.onMoveDown,
  });

  final Contact contact;
  final int index;
  final int total;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.border),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: colors.info,
                foregroundColor: colors.action,
                child: Text('${index + 1}', style: text.labelLarge!.copyWith(color: colors.action)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(contact.name, style: text.titleLarge),
                    if (contact.relationship.isNotEmpty) Text(contact.relationship, style: text.bodyMedium),
                  ],
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'เลื่อนขึ้น',
                    onPressed: busy || index == 0 ? null : onMoveUp,
                    icon: const Icon(LucideIcons.arrowUp, size: 20),
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  ),
                  IconButton(
                    tooltip: 'เลื่อนลง',
                    onPressed: busy || index == total - 1 ? null : onMoveDown,
                    icon: const Icon(LucideIcons.arrowDown, size: 20),
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// E2 in docs/UI_DESIGN_BRIEF.md. Create, edit, or delete (with confirmation popup) a trusted contact.
class ContactFormScreen extends StatefulWidget {
  const ContactFormScreen({super.key, required this.controller, this.contact});

  final CallController controller;
  final Contact? contact;

  @override
  State<ContactFormScreen> createState() => _ContactFormScreenState();
}

class _ContactFormScreenState extends State<ContactFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _relationship;
  bool _saving = false;
  String? _submitError;

  bool get _isEditing => widget.contact != null;

  @override
  void initState() {
    super.initState();
    final c = widget.contact;
    _name = TextEditingController(text: c?.name ?? '');
    _phone = TextEditingController(text: c == null ? '' : _displayThaiPhone(c.phone));
    _relationship = TextEditingController(text: c?.relationship ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _relationship.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !(_formKey.currentState?.validate() ?? false)) return;
    final e164 = toThaiE164(_phone.text.trim())!;
    setState(() {
      _saving = true;
      _submitError = null;
    });
    try {
      if (widget.contact case final existing?) {
        await widget.controller.updateContact(
          existing.id,
          name: _name.text.trim(),
          relationship: _relationship.text.trim(),
          phone: e164,
        );
      } else {
        await widget.controller.createContact(
          name: _name.text.trim(),
          relationship: _relationship.text.trim(),
          phone: e164,
        );
      }
      if (mounted &&
          widget.controller.phase == CallPhase.idle &&
          (ModalRoute.of(context)?.isCurrent ?? false)) {
        Navigator.of(context).pop();
      }
    } on ContactConflict {
      if (mounted) setState(() => _submitError = 'เบอร์นี้มีอยู่ในรายชื่อแล้ว กรุณาใช้เบอร์อื่น');
    } on ContactInvalid {
      if (mounted) setState(() => _submitError = 'ข้อมูลไม่ถูกต้อง กรุณาตรวจสอบชื่อ เบอร์ และความสัมพันธ์');
    } on ContactNotFound {
      if (mounted) setState(() => _submitError = 'ไม่พบรายชื่อนี้แล้ว กรุณากลับไปหน้าคนที่ไว้ใจ');
    } catch (_) {
      if (mounted) setState(() => _submitError = 'บันทึกไม่สำเร็จ กรุณาลองอีกครั้ง');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmDelete() async {
    final target = widget.contact;
    if (target == null || _saving) return;
    final colors = AppColors.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('ลบรายชื่อนี้ไหม'),
        content: Text('ระบบจะไม่สามารถโทรหา${target.name}ได้'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('ยกเลิก')),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: colors.critical,
              foregroundColor: colors.onPrimary,
            ),
            child: const Text('ลบรายชื่อ'),
          ),
        ],
      ),
    );
    if (confirmed != true ||
        !mounted ||
        widget.controller.phase != CallPhase.idle ||
        !(ModalRoute.of(context)?.isCurrent ?? false)) {
      return;
    }
    setState(() {
      _saving = true;
      _submitError = null;
    });
    try {
      await widget.controller.deleteContact(target.id);
      if (mounted &&
          widget.controller.phase == CallPhase.idle &&
          (ModalRoute.of(context)?.isCurrent ?? false)) {
        Navigator.of(context).pop();
      }
    } on ContactNotFound {
      if (mounted) setState(() => _submitError = 'ไม่พบรายชื่อนี้แล้ว กรุณากลับไปหน้าคนที่ไว้ใจ');
    } catch (_) {
      if (mounted) setState(() => _submitError = 'ลบไม่สำเร็จ กรุณาลองอีกครั้ง');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'แก้ไขคนที่ไว้ใจ' : 'เพิ่มคนที่ไว้ใจ'),
        backgroundColor: colors.surface,
        foregroundColor: colors.text,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                      child: Column(
                        spacing: 16,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_submitError case final message?)
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: colors.criticalFill,
                                border: Border.all(color: colors.border),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Row(
                                spacing: 8,
                                children: [
                                  Icon(LucideIcons.circleAlert, size: 20, color: colors.critical),
                                  Expanded(
                                    child: Text(
                                      message,
                                      style: text.bodyLarge!.copyWith(color: colors.critical),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          TextFormField(
                            controller: _name,
                            decoration: const InputDecoration(
                              labelText: 'ชื่อ',
                              border: OutlineInputBorder(),
                            ),
                            textInputAction: TextInputAction.next,
                            validator: (v) => (v == null || v.trim().isEmpty) ? 'กรุณากรอกชื่อ' : null,
                          ),
                          TextFormField(
                            controller: _phone,
                            decoration: const InputDecoration(
                              labelText: 'เบอร์โทรศัพท์',
                              hintText: 'เช่น 0812345678',
                              border: OutlineInputBorder(),
                            ),
                            keyboardType: TextInputType.phone,
                            textInputAction: TextInputAction.next,
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) return 'กรุณากรอกเบอร์โทรศัพท์';
                              if (toThaiE164(v.trim()) == null) {
                                return 'รูปแบบเบอร์โทรไม่ถูกต้อง กรอกเช่น 0812345678';
                              }
                              return null;
                            },
                          ),
                          TextFormField(
                            controller: _relationship,
                            decoration: const InputDecoration(
                              labelText: 'ความสัมพันธ์',
                              hintText: 'เช่น ลูก, แม่, พี่สาว',
                              border: OutlineInputBorder(),
                            ),
                            textInputAction: TextInputAction.done,
                            validator: (v) =>
                                (v == null || v.trim().isEmpty) ? 'กรุณากรอกความสัมพันธ์' : null,
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                    child: Column(
                      spacing: 12,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilledButton.icon(
                          onPressed: _saving ? null : _save,
                          icon: const Icon(LucideIcons.check, size: 22),
                          label: const Text('บันทึก'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(56),
                            backgroundColor: colors.primary,
                            foregroundColor: colors.onPrimary,
                            textStyle: text.labelLarge,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                          ),
                        ),
                        if (_isEditing)
                          OutlinedButton.icon(
                            onPressed: _saving ? null : _confirmDelete,
                            icon: const Icon(LucideIcons.trash2, size: 20),
                            label: const Text('ลบรายชื่อ'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(56),
                              foregroundColor: colors.critical,
                              side: BorderSide(color: colors.critical),
                              textStyle: text.labelLarge,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
