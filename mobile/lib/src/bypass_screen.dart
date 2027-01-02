import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'contacts_screen.dart' show toThaiE164;
import 'screen_parts.dart';
import 'theme.dart';

/// A trusted bypass entry shown in E3 (phone is already masked by the caller).
class BypassEntry {
  const BypassEntry({required this.id, required this.name, required this.maskedPhone});

  final String id;
  final String name;
  final String maskedPhone;
}

/// Loading/saving state supplied from outside for E3.
enum BypassLoadState { ready, loading, loadFailed }

/// Form draft emitted when adding a new bypass number in E3-05.
class BypassDraft {
  const BypassDraft({required this.name, required this.phoneE164});

  final String name;
  final String phoneE164;
}

const _spoofWarning = 'เบอร์ที่แสดงอาจถูกปลอมได้ แม้จะเป็นเบอร์ที่คุณรู้จัก';

/// E3: Bypass numbers screen (PF10).
///
/// Reuses [toThaiE164] from `contacts_screen.dart`. All data and loading/saving
/// states come from outside through constructor arguments.
class BypassScreen extends StatefulWidget {
  const BypassScreen({
    super.key,
    required this.entries,
    required this.onRetryLoad,
    required this.onAdd,
    required this.onRemove,
    this.onBack,
    this.loadState = BypassLoadState.ready,
    this.saving = false,
    this.saveFailed = false,
    this.initialShowForm = false,
    this.initialQuery = '',
    this.unavailableNote,
  });

  final List<BypassEntry> entries;
  final VoidCallback onRetryLoad;
  final ValueChanged<BypassDraft> onAdd;
  final ValueChanged<BypassEntry> onRemove;
  final VoidCallback? onBack;
  final BypassLoadState loadState;
  final bool saving;
  final bool saveFailed;
  final bool initialShowForm;
  final String initialQuery;

  /// Why numbers cannot be added now. Shown on the list, and turns the add button off.
  final String? unavailableNote;

  @override
  State<BypassScreen> createState() => _BypassScreenState();
}

class _BypassScreenState extends State<BypassScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  late final TextEditingController _searchController;
  late bool _showForm;
  late String _query;

  @override
  void initState() {
    super.initState();
    _showForm = widget.initialShowForm;
    _query = widget.initialQuery;
    _searchController = TextEditingController(text: _query);
  }

  @override
  void didUpdateWidget(covariant BypassScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_showForm && oldWidget.saving && !widget.saving && !widget.saveFailed) {
      _nameController.clear();
      _phoneController.clear();
      _showForm = false;
    }
  }

  void _openForm() {
    _nameController.clear();
    _phoneController.clear();
    setState(() => _showForm = true);
  }

  void _closeForm() {
    if (widget.saving) return;
    _nameController.clear();
    _phoneController.clear();
    setState(() => _showForm = false);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  List<BypassEntry> get _filtered {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return widget.entries;
    return widget.entries.where((e) {
      return e.name.toLowerCase().contains(q) || e.maskedPhone.toLowerCase().contains(q);
    }).toList();
  }

  void _clearSearch() {
    setState(() {
      _query = '';
      _searchController.clear();
    });
  }

  void _submitForm() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final name = _nameController.text.trim();
    final e164 = toThaiE164(_phoneController.text.trim())!;
    widget.onAdd(BypassDraft(name: name, phoneE164: e164));
  }

  Future<void> _confirmRemove(BypassEntry entry) async {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.surface,
        title: Text('นำ ${entry.name} ออกไหม', style: text.titleLarge),
        content: Text(
          'เบอร์ ${entry.maskedPhone} จะกลับมาได้รับการวิเคราะห์ตามปกติเมื่อโทรเข้ามา',
          style: text.bodyLarge,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('ยกเลิก')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: colors.primary, foregroundColor: colors.onPrimary),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('นำออก'),
          ),
        ],
      ),
    );
    if (confirmed == true) widget.onRemove(entry);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;

    if (_showForm) {
      InputDecoration fieldDecoration({required IconData icon, String? hint}) {
        final border = OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colors.outline),
        );
        return InputDecoration(
          hintText: hint,
          errorStyle: text.bodyLarge?.copyWith(color: colors.critical),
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

      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _closeForm();
        },
        child: ScreenPage(
          appBar: AppBar(
            backgroundColor: colors.background,
            elevation: 0,
            scrolledUnderElevation: 0,
            leading: IconButton(
              tooltip: 'ย้อนกลับ',
              icon: Icon(LucideIcons.arrowLeft, color: colors.action),
              onPressed: widget.saving ? null : _closeForm,
            ),
          ),
          actions: [
            PrimaryButton(
              label: widget.saving ? 'กำลังบันทึก...' : 'บันทึกเบอร์',
              icon: LucideIcons.check,
              loading: widget.saving,
              onPressed: widget.saving ? null : _submitForm,
            ),
            QuietTextButton(label: 'ยกเลิก', onPressed: widget.saving ? null : _closeForm),
          ],
          children: [
            Semantics(header: true, child: Text('เพิ่มเบอร์ที่ไม่ต้องวิเคราะห์', style: text.headlineLarge)),
            const _SpoofWarningBanner(),
            if (widget.saveFailed)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colors.highFill,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.highBorder),
                ),
                child: Row(
                  spacing: 10,
                  children: [
                    Icon(LucideIcons.circleAlert, color: colors.high),
                    Expanded(
                      child: Text(
                        'บันทึกไม่สำเร็จ กรุณาลองอีกครั้ง',
                        style: text.bodyLarge?.copyWith(color: colors.high),
                      ),
                    ),
                  ],
                ),
              ),
            Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 6,
                    children: [
                      Text('ชื่อ', style: text.bodyLarge),
                      TextFormField(
                        key: const ValueKey('bypass_name'),
                        controller: _nameController,
                        enabled: !widget.saving,
                        textInputAction: TextInputAction.next,
                        decoration: fieldDecoration(icon: LucideIcons.user, hint: 'เช่น นิด'),
                        validator: (v) {
                          final trimmed = v?.trim() ?? '';
                          if (trimmed.isEmpty) return 'กรุณากรอกชื่อ';
                          if (trimmed.length > 80) return 'ชื่อต้องไม่เกิน 80 ตัวอักษร';
                          return null;
                        },
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 6,
                    children: [
                      Text('เบอร์โทรศัพท์', style: text.bodyLarge),
                      TextFormField(
                        key: const ValueKey('bypass_phone'),
                        controller: _phoneController,
                        enabled: !widget.saving,
                        keyboardType: TextInputType.phone,
                        textInputAction: TextInputAction.done,
                        decoration: fieldDecoration(icon: LucideIcons.phone, hint: '081-234-5678'),
                        validator: (v) {
                          final trimmed = v?.trim() ?? '';
                          if (trimmed.isEmpty) return 'กรุณากรอกเบอร์โทรศัพท์';
                          if (toThaiE164(trimmed) == null) {
                            return 'กรุณากรอกเบอร์โทรศัพท์ไทยให้ถูกต้อง';
                          }
                          return null;
                        },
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

    final filtered = _filtered;
    final hasQuery = _query.trim().isNotEmpty;

    return ScreenPage(
      appBar: widget.onBack == null
          ? null
          : AppBar(
              backgroundColor: colors.background,
              elevation: 0,
              scrolledUnderElevation: 0,
              leading: IconButton(
                tooltip: 'ย้อนกลับ',
                icon: Icon(LucideIcons.arrowLeft, color: colors.action),
                onPressed: widget.onBack,
              ),
            ),
      actions: [
        PrimaryButton(
          label: 'เพิ่มเบอร์',
          icon: LucideIcons.plus,
          onPressed:
              widget.unavailableNote == null && widget.loadState == BypassLoadState.ready && !widget.saving
              ? _openForm
              : null,
        ),
      ],
      children: [
        Semantics(header: true, child: Text('เบอร์ที่ไม่ต้องวิเคราะห์', style: text.headlineLarge)),
        const _SpoofWarningBanner(),
        if (widget.unavailableNote case final note?)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colors.info,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: colors.border),
            ),
            child: Row(
              spacing: 12,
              children: [
                Icon(LucideIcons.info, color: colors.action),
                Expanded(child: Text(note, style: text.bodyLarge)),
              ],
            ),
          ),
        if (widget.saving)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colors.info,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: colors.border),
            ),
            child: Row(
              spacing: 12,
              children: [
                SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5, color: colors.action),
                ),
                Expanded(child: Text('กำลังบันทึก...', style: text.bodyLarge)),
              ],
            ),
          )
        else if (widget.saveFailed)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colors.highFill,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.highBorder),
            ),
            child: Row(
              spacing: 10,
              children: [
                Icon(LucideIcons.circleAlert, color: colors.high),
                Expanded(
                  child: Text(
                    'บันทึกไม่สำเร็จ กรุณาลองอีกครั้ง',
                    style: text.bodyLarge?.copyWith(color: colors.high),
                  ),
                ),
              ],
            ),
          ),
        if (widget.loadState == BypassLoadState.loading)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Column(
              spacing: 12,
              children: [
                CircularProgressIndicator(color: colors.primary),
                Text('กำลังโหลดรายชื่อ...', style: text.bodyMedium),
              ],
            ),
          )
        else if (widget.loadState == BypassLoadState.loadFailed)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: colors.highFill,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: colors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    Icon(LucideIcons.circleAlert, color: colors.high),
                    Expanded(
                      child: Text(
                        'โหลดรายชื่อไม่สำเร็จ',
                        style: text.titleLarge?.copyWith(color: colors.high),
                      ),
                    ),
                  ],
                ),
                Text('กรุณาตรวจสอบอินเทอร์เน็ตแล้วลองอีกครั้ง', style: text.bodyLarge),
                SecondaryButton(label: 'ลองใหม่', icon: LucideIcons.refreshCw, onPressed: widget.onRetryLoad),
              ],
            ),
          )
        else ...[
          if (widget.entries.isNotEmpty)
            TextField(
              controller: _searchController,
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: 'ค้นหาชื่อหรือเบอร์',
                prefixIcon: Icon(LucideIcons.search, color: colors.textMuted),
                suffixIcon: hasQuery
                    ? IconButton(
                        tooltip: 'ล้างการค้นหา',
                        onPressed: _clearSearch,
                        icon: const Icon(LucideIcons.x),
                      )
                    : null,
                filled: true,
                fillColor: colors.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: colors.outline),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: colors.outline),
                ),
              ),
            ),
          if (widget.entries.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: colors.border),
              ),
              child: Column(
                spacing: 8,
                children: [
                  Icon(LucideIcons.phone, size: 32, color: colors.textMuted),
                  Text('ยังไม่มีเบอร์ที่ยกเว้น', style: text.titleLarge, textAlign: TextAlign.center),
                  Text(
                    'ทุกสายที่โอนเข้ามาจะได้รับการวิเคราะห์ตามปกติ',
                    style: text.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            )
          else if (filtered.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: colors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  Text('ไม่พบเบอร์ที่ค้นหา', style: text.titleLarge, textAlign: TextAlign.center),
                  SecondaryButton(label: 'ล้างการค้นหา', onPressed: _clearSearch),
                ],
              ),
            )
          else
            for (final entry in filtered)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: colors.border),
                ),
                child: Row(
                  spacing: 12,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Text(entry.name, style: text.titleLarge),
                          Text(entry.maskedPhone, style: text.bodyMedium),
                        ],
                      ),
                    ),
                    Semantics(
                      container: true,
                      button: true,
                      enabled: !widget.saving,
                      label: 'นำ ${entry.name} ออก',
                      onTap: widget.saving ? null : () => _confirmRemove(entry),
                      child: IconButton(
                        tooltip: 'นำ ${entry.name} ออก',
                        onPressed: widget.saving ? null : () => _confirmRemove(entry),
                        icon: Icon(LucideIcons.trash2, color: colors.action),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ],
    );
  }
}

class _SpoofWarningBanner extends StatelessWidget {
  const _SpoofWarningBanner();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.mediumFill,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Icon(LucideIcons.triangleAlert, size: 22, color: colors.medium),
          Expanded(
            child: Text(_spoofWarning, style: text.bodyLarge?.copyWith(color: colors.medium)),
          ),
        ],
      ),
    );
  }
}
