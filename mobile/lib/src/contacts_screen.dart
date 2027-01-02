import 'package:flutter/semantics.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'call_api.dart';
import 'call_controller.dart';
import 'screens.dart';
import 'theme.dart';

const _maxFieldLength = 80;

/// Converts a Thai phone number like `0812345678` or `081-234-5678` to E.164 (`+66812345678`).
/// Returns null if the format is invalid.
String? toThaiE164(String input) {
  final cleaned = input.replaceAll(RegExp(r'[\s\-]'), '');
  final e164 = cleaned.startsWith('0') ? '+66${cleaned.substring(1)}' : cleaned;
  if (RegExp(r'^\+66(?:[1-9][0-9]{8}|[123457][0-9]{7})$').hasMatch(e164)) {
    return e164;
  }
  return null;
}

String _displayThaiPhone(String e164) => e164.startsWith('+66') ? '0${e164.substring(3)}' : e164;

/// Masks a Thai phone number for the list view, e.g. `+66812341428` -> `08X-XXX-1428`.
String maskThaiPhone(String e164) {
  final local = _displayThaiPhone(e164);
  if (local.length >= 9) {
    final prefix = local.substring(0, 2);
    final tail = local.substring(local.length - 4);
    final middle = local.length == 10 ? 'XXX' : 'XX';
    return '${prefix}X-$middle-$tail';
  }
  return local;
}

/// E1 in docs/UI_DESIGN_BRIEF.md. Ordered list of trusted contacts with explicit up/down buttons.
class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key, required this.controller, this.onTabSelected});

  final CallController controller;
  final ValueChanged<int>? onTabSelected;

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> {
  final _errorKey = GlobalKey();
  String? _error;
  bool _reordering = false;

  List<Contact> get _sorted =>
      [...?widget.controller.homeContacts]..sort((a, b) => a.priority.compareTo(b.priority));

  Future<void> _move(int index, int delta) async {
    final list = _sorted;
    final target = index + delta;
    if (_reordering || target < 0 || target >= list.length) return;
    final moved = list[index];
    final next = [...list];
    final item = next.removeAt(index);
    next.insert(target, item);
    setState(() {
      _reordering = true;
      _error = null;
    });
    try {
      await widget.controller.reorderContacts([for (final c in next) c.id]);
      if (mounted) {
        final view = View.of(context);
        final message = 'ย้าย${moved.name}ไปลำดับที่ ${target + 1} แล้ว';
        SemanticsService.sendAnnouncement(view, message, Directionality.of(context));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'เปลี่ยนลำดับไม่สำเร็จ กรุณาลองอีกครั้ง');
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final ctx = _errorKey.currentContext;
          if (ctx != null) Scrollable.ensureVisible(ctx);
        });
      }
    } finally {
      if (mounted) setState(() => _reordering = false);
    }
  }

  Future<void> _openForm([Contact? contact]) async {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final duration = disableAnimations ? Duration.zero : const Duration(milliseconds: 200);
    await Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        transitionDuration: duration,
        reverseTransitionDuration: duration,
        pageBuilder: (_, _, _) => ContactFormScreen(
          controller: widget.controller,
          contact: contact,
          onTabSelected: widget.onTabSelected,
        ),
        transitionsBuilder: (_, animation, _, child) =>
            disableAnimations ? child : FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final items = _sorted;
    final isEmpty =
        !widget.controller.homeContactsError && widget.controller.homeContacts != null && items.isEmpty;

    return Scaffold(
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Column(
              children: [
                Expanded(
                  child: isEmpty
                      ? Padding(
                          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Semantics(
                                header: true,
                                child: Text(
                                  'คนที่ไว้ใจ',
                                  textAlign: TextAlign.start,
                                  style: text.headlineLarge,
                                ),
                              ),
                              Expanded(
                                child: Center(
                                  child: SingleChildScrollView(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      spacing: 12,
                                      children: [
                                        Container(
                                          width: 88,
                                          height: 88,
                                          decoration: BoxDecoration(
                                            color: colors.info,
                                            shape: BoxShape.circle,
                                          ),
                                          child: Icon(LucideIcons.users, size: 40, color: colors.action),
                                        ),
                                        const SizedBox(height: 4),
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
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      : SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                          child: Column(
                            spacing: 16,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Semantics(
                                header: true,
                                child: Text(
                                  'คนที่ไว้ใจ',
                                  textAlign: TextAlign.start,
                                  style: text.headlineLarge,
                                ),
                              ),
                              if (_error case final message?)
                                Semantics(
                                  key: _errorKey,
                                  liveRegion: true,
                                  child: Container(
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
                              else ...[
                                Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: colors.info,
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                  child: Row(
                                    spacing: 12,
                                    children: [
                                      CircleAvatar(
                                        radius: 22,
                                        backgroundColor: colors.surface,
                                        child: Icon(
                                          LucideIcons.phoneForwarded,
                                          size: 20,
                                          color: colors.action,
                                        ),
                                      ),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          spacing: 2,
                                          children: [
                                            Text(
                                              'ลำดับการโทร',
                                              style: text.titleMedium!.copyWith(color: colors.action),
                                            ),
                                            Text(
                                              'ถ้าคนแรกไม่รับสาย ระบบจะโทรหาคนถัดไป',
                                              style: text.bodyLarge!.copyWith(color: colors.text),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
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
                            ],
                          ),
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                  child: FilledButton(
                    onPressed: () => _openForm(),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(60),
                      backgroundColor: colors.primary,
                      foregroundColor: colors.onPrimary,
                      textStyle: text.labelLarge,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: [
                        Icon(LucideIcons.userPlus, size: 22),
                        Flexible(child: Text('เพิ่มคนที่ไว้ใจ', textAlign: TextAlign.center)),
                      ],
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
    final initial = contact.name.trim().isNotEmpty ? contact.name.trim().characters.first : '?';
    final displayTitle = contact.relationship.isEmpty
        ? contact.name
        : '${contact.name} (${contact.relationship})';
    final roleLabel = index == 0 ? 'โทรคนแรก' : 'โทรถัดไป';

    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
              child: Row(
                spacing: 12,
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: colors.info,
                    foregroundColor: colors.action,
                    child: Text(initial, style: text.titleLarge!.copyWith(color: colors.action)),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text(displayTitle, style: text.titleLarge),
                        if (contact.phone.isNotEmpty)
                          Text(maskThaiPhone(contact.phone), style: text.bodyMedium),
                      ],
                    ),
                  ),
                  Icon(LucideIcons.chevronRight, size: 22, color: colors.textMuted),
                ],
              ),
            ),
          ),
          Divider(height: 1, thickness: 1, color: colors.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(color: colors.info, borderRadius: BorderRadius.circular(12)),
                      child: Text('${index + 1}', style: text.titleSmall!.copyWith(color: colors.action)),
                    ),
                    Flexible(
                      child: Text(roleLabel, style: text.titleSmall!.copyWith(color: colors.text)),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (index > 0)
                      Semantics(
                        button: true,
                        label: 'เลื่อน${contact.name}ขึ้น',
                        excludeSemantics: true,
                        child: TextButton.icon(
                          onPressed: busy ? null : onMoveUp,
                          icon: const Icon(LucideIcons.arrowUp, size: 18),
                          label: const Text('เลื่อนขึ้น'),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(48, 48),
                            foregroundColor: colors.action,
                            textStyle: text.titleSmall,
                          ),
                        ),
                      ),
                    if (index < total - 1)
                      Semantics(
                        button: true,
                        label: 'เลื่อน${contact.name}ลง',
                        excludeSemantics: true,
                        child: TextButton.icon(
                          onPressed: busy ? null : onMoveDown,
                          icon: const Icon(LucideIcons.arrowDown, size: 18),
                          label: const Text('เลื่อนลง'),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(48, 48),
                            foregroundColor: colors.action,
                            textStyle: text.titleSmall,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// E2 in docs/UI_DESIGN_BRIEF.md. Create, edit, or delete (with confirmation popup) a trusted contact.
class ContactFormScreen extends StatefulWidget {
  const ContactFormScreen({super.key, required this.controller, this.contact, this.onTabSelected});

  final CallController controller;
  final Contact? contact;
  final ValueChanged<int>? onTabSelected;

  @override
  State<ContactFormScreen> createState() => _ContactFormScreenState();
}

class _ContactFormScreenState extends State<ContactFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _errorKey = GlobalKey();
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _relationship;
  bool _saving = false;
  bool _deleting = false;
  String? _submitError;

  bool get _isEditing => widget.contact != null;
  bool get _busy => _saving || _deleting;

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

  /// An arriving call may have closed the form already, and another pop would close the screen below it.
  void _close() {
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) Navigator.of(context).pop();
  }

  void _showError(String message) {
    setState(() => _submitError = message);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _errorKey.currentContext;
      if (ctx != null) Scrollable.ensureVisible(ctx);
    });
  }

  Future<void> _save() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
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
      _close();
    } on ContactConflict {
      if (mounted) _showError('เบอร์นี้มีอยู่ในรายชื่อแล้ว กรุณาใช้เบอร์อื่น');
    } on ContactInvalid {
      if (mounted) _showError('ข้อมูลไม่ถูกต้อง กรุณาตรวจสอบชื่อ เบอร์ และความสัมพันธ์');
    } on ContactNotFound {
      if (mounted) _showError('ไม่พบรายชื่อนี้แล้ว กรุณากลับไปหน้าคนที่ไว้ใจ');
    } catch (_) {
      if (mounted) _showError('บันทึกไม่สำเร็จ กรุณาลองอีกครั้ง');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmDelete() async {
    final target = widget.contact;
    if (target == null || _busy) return;
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: colors.border),
        ),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 14,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(color: colors.criticalFill, shape: BoxShape.circle),
                  child: Icon(LucideIcons.trash2, size: 28, color: colors.critical),
                ),
                Text(
                  'ลบ${target.name}ออกจากรายชื่อไหม',
                  textAlign: TextAlign.center,
                  style: text.headlineSmall,
                ),
                Text(
                  'ระบบจะไม่โทรหา${target.name}เมื่อคุณขอความช่วยเหลือ',
                  textAlign: TextAlign.center,
                  style: text.bodyMedium,
                ),
                const SizedBox(height: 4),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => Navigator.of(dialogContext).pop(true),
                    icon: const Icon(LucideIcons.trash2, size: 20),
                    label: const Text('ลบรายชื่อ'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(56),
                      backgroundColor: AppColors.dangerFill,
                      foregroundColor: Colors.white,
                      textStyle: text.labelLarge,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
                    ),
                  ),
                ),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(dialogContext).pop(false),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(56),
                      foregroundColor: colors.text,
                      side: BorderSide(color: colors.outline),
                      textStyle: text.labelLarge,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
                    ),
                    child: const Text('ยกเลิก'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _deleting = true;
      _submitError = null;
    });
    try {
      await widget.controller.deleteContact(target.id);
      _close();
    } on ContactNotFound {
      if (mounted) _showError('ไม่พบรายชื่อนี้แล้ว กรุณากลับไปหน้าคนที่ไว้ใจ');
    } catch (_) {
      if (mounted) _showError('ลบไม่สำเร็จ กรุณาลองอีกครั้ง');
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  InputDecoration _fieldDecoration({
    required AppColors colors,
    required TextTheme text,
    required IconData icon,
    String? hint,
    String? helper,
  }) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: colors.outline),
    );
    return InputDecoration(
      hintText: hint,
      helperText: helper,
      helperStyle: text.bodySmall!.copyWith(fontSize: 15),
      errorStyle: text.bodyLarge!.copyWith(color: colors.critical),
      errorMaxLines: 3,
      filled: true,
      fillColor: colors.surface,
      prefixIcon: Icon(icon, size: 22, color: colors.action),
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(borderSide: BorderSide(color: colors.primary, width: 2)),
      errorBorder: border.copyWith(borderSide: BorderSide(color: colors.critical, width: 1.5)),
      focusedErrorBorder: border.copyWith(borderSide: BorderSide(color: colors.critical, width: 2)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEditing ? 'แก้ไขคนที่ไว้ใจ' : 'เพิ่มคนที่ไว้ใจ',
          style: text.headlineSmall!.copyWith(fontSize: 24.5),
        ),
        backgroundColor: colors.background,
        foregroundColor: colors.text,
        iconTheme: IconThemeData(color: colors.action),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      bottomNavigationBar: widget.onTabSelected == null
          ? null
          : AppBottomBar(
              selectedIndex: 1,
              onDestinationSelected: (index) {
                Navigator.of(context).pop();
                if (index != 1) widget.onTabSelected!(index);
              },
            ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                      child: Column(
                        spacing: 16,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_submitError case final message?)
                            Semantics(
                              key: _errorKey,
                              liveRegion: true,
                              child: Container(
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
                            ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 6,
                            children: [
                              Text('ชื่อ', style: text.titleMedium!.copyWith(color: colors.text)),
                              TextFormField(
                                controller: _name,
                                style: text.bodyLarge,
                                decoration: _fieldDecoration(
                                  colors: colors,
                                  text: text,
                                  icon: LucideIcons.user,
                                  hint: 'กรอกชื่อ',
                                  helper: 'ไม่เกิน $_maxFieldLength ตัวอักษร',
                                ),
                                textInputAction: TextInputAction.next,
                                validator: (v) {
                                  final trimmed = v?.trim() ?? '';
                                  if (trimmed.isEmpty) return 'กรุณากรอกชื่อ';
                                  if (trimmed.length > _maxFieldLength) {
                                    return 'ชื่อต้องไม่เกิน $_maxFieldLength ตัวอักษร';
                                  }
                                  return null;
                                },
                              ),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 6,
                            children: [
                              Text('เบอร์โทรศัพท์', style: text.titleMedium!.copyWith(color: colors.text)),
                              TextFormField(
                                controller: _phone,
                                style: text.bodyLarge,
                                decoration: _fieldDecoration(
                                  colors: colors,
                                  text: text,
                                  icon: LucideIcons.phone,
                                  hint: 'เช่น 0812345678',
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
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 6,
                            children: [
                              Text('ความสัมพันธ์', style: text.titleMedium!.copyWith(color: colors.text)),
                              TextFormField(
                                controller: _relationship,
                                style: text.bodyLarge,
                                decoration: _fieldDecoration(
                                  colors: colors,
                                  text: text,
                                  icon: LucideIcons.users,
                                  hint: 'เช่น ลูกสาว หรือหลานชาย',
                                  helper: 'ไม่เกิน $_maxFieldLength ตัวอักษร',
                                ),
                                textInputAction: TextInputAction.done,
                                validator: (v) {
                                  final trimmed = v?.trim() ?? '';
                                  if (trimmed.isEmpty) return 'กรุณากรอกความสัมพันธ์';
                                  if (trimmed.length > _maxFieldLength) {
                                    return 'ความสัมพันธ์ต้องไม่เกิน $_maxFieldLength ตัวอักษร';
                                  }
                                  return null;
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                    child: Column(
                      spacing: 8,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilledButton.icon(
                          onPressed: _busy ? null : _save,
                          icon: _saving
                              ? SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2.5, color: colors.onPrimary),
                                )
                              : const Icon(LucideIcons.check, size: 22),
                          label: Text(_saving ? 'กำลังบันทึก...' : 'บันทึก'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(60),
                            backgroundColor: colors.primary,
                            foregroundColor: colors.onPrimary,
                            textStyle: text.labelLarge,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
                          ),
                        ),
                        if (_isEditing)
                          TextButton.icon(
                            onPressed: _busy ? null : _confirmDelete,
                            icon: _deleting
                                ? SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                      color: colors.critical,
                                    ),
                                  )
                                : const Icon(LucideIcons.trash2, size: 20),
                            label: Text(_deleting ? 'กำลังลบ...' : 'ลบรายชื่อ'),
                            style: TextButton.styleFrom(
                              minimumSize: const Size.fromHeight(56),
                              foregroundColor: colors.critical,
                              textStyle: text.labelLarge,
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
