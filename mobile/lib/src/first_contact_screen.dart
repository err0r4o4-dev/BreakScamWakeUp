import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'contacts_screen.dart' show toThaiE164;
import 'screen_parts.dart';
import 'theme.dart';

/// Input emitted when saving the first trusted contact in A6-01.
class FirstContactDraft {
  const FirstContactDraft({required this.name, required this.phoneE164, required this.relation});

  final String name;
  final String phoneE164;
  final String relation;
}

/// A6: Add the first trusted contact (PF8).
///
/// Reuses [toThaiE164] from `contacts_screen.dart` without duplicating the rule.
/// "เลือกจากรายชื่อ" is intentionally hidden because it requires extra permission.
class FirstContactScreen extends StatefulWidget {
  const FirstContactScreen({
    super.key,
    required this.onSave,
    required this.onSkip,
    this.initialShowSkipWarning = false,
    this.saving = false,
    this.error,
  });

  final ValueChanged<FirstContactDraft> onSave;
  final VoidCallback onSkip;
  final bool initialShowSkipWarning;
  final bool saving;

  /// Why the last save failed.
  final String? error;

  @override
  State<FirstContactScreen> createState() => _FirstContactScreenState();
}

class _FirstContactScreenState extends State<FirstContactScreen> {
  final _formKey = GlobalKey<FormState>();
  final _errorKey = GlobalKey();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _relation = TextEditingController();
  late bool _showSkipWarning;

  @override
  void initState() {
    super.initState();
    _showSkipWarning = widget.initialShowSkipWarning;
  }

  @override
  void didUpdateWidget(covariant FirstContactScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.error == null || widget.error == oldWidget.error) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_errorKey.currentContext case final shown?) Scrollable.ensureVisible(shown);
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _relation.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final e164 = toThaiE164(_phone.text.trim())!;
    widget.onSave(
      FirstContactDraft(name: _name.text.trim(), phoneE164: e164, relation: _relation.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;

    if (_showSkipWarning) {
      return ScreenPage(
        actions: [
          PrimaryButton(
            label: 'เพิ่มคนที่ไว้ใจ',
            icon: LucideIcons.userPlus,
            onPressed: () => setState(() => _showSkipWarning = false),
          ),
          SecondaryButton(label: 'ข้ามไปก่อน', onPressed: widget.onSkip),
        ],
        children: [
          Center(
            child: CircleAvatar(
              radius: 40,
              backgroundColor: colors.mediumFill,
              child: Icon(LucideIcons.triangleAlert, size: 36, color: colors.medium),
            ),
          ),
          Semantics(
            header: true,
            child: Text('ยังไม่มีคนที่ไว้ใจ', textAlign: TextAlign.center, style: text.headlineLarge),
          ),
          Text(
            'หากเกิดเหตุฉุกเฉินระหว่างสาย แอปจะยังโทรหาคนในครอบครัวช่วยคุณไม่ได้ คุณสามารถเพิ่มภายหลังได้ที่แท็บคนที่ไว้ใจ',
            textAlign: TextAlign.center,
            style: text.bodyLarge,
          ),
        ],
      );
    }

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

    return ScreenPage(
      actions: [
        PrimaryButton(
          label: widget.saving ? 'กำลังบันทึก...' : 'เพิ่มคนที่ไว้ใจ',
          icon: LucideIcons.userPlus,
          loading: widget.saving,
          onPressed: widget.saving ? null : _submit,
        ),
        QuietTextButton(
          label: 'ข้ามไปก่อน',
          onPressed: widget.saving ? null : () => setState(() => _showSkipWarning = true),
        ),
      ],
      children: [
        Semantics(header: true, child: Text('เพิ่มคนที่ไว้ใจคนแรก', style: text.headlineLarge)),
        Text('เมื่อสายดูน่าสงสัย คุณจะกดออกจากสายและโทรหาคนนี้ได้ทันที', style: text.bodyLarge),
        if (widget.error case final error?)
          Semantics(
            key: _errorKey,
            liveRegion: true,
            child: Row(
              spacing: 10,
              children: [
                Icon(LucideIcons.circleAlert, color: colors.critical),
                Expanded(
                  child: Text(error, style: text.bodyLarge?.copyWith(color: colors.critical)),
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
                    key: const ValueKey('first_contact_name'),
                    controller: _name,
                    textInputAction: TextInputAction.next,
                    decoration: fieldDecoration(icon: LucideIcons.user, hint: 'เช่น นิด'),
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'กรุณากรอกชื่อ' : null,
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 6,
                children: [
                  Text('เบอร์โทรศัพท์', style: text.bodyLarge),
                  TextFormField(
                    key: const ValueKey('first_contact_phone'),
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    textInputAction: TextInputAction.next,
                    decoration: fieldDecoration(icon: LucideIcons.phone, hint: '081-234-5678'),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) {
                        return 'กรุณากรอกเบอร์โทรศัพท์';
                      }
                      if (toThaiE164(v.trim()) == null) {
                        return 'กรุณากรอกเบอร์โทรศัพท์ไทยให้ถูกต้อง';
                      }
                      return null;
                    },
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 6,
                children: [
                  Text('ความสัมพันธ์', style: text.bodyLarge),
                  TextFormField(
                    key: const ValueKey('first_contact_relation'),
                    controller: _relation,
                    textInputAction: TextInputAction.done,
                    decoration: fieldDecoration(icon: LucideIcons.users, hint: 'เช่น ลูกสาว, หลานชาย'),
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'กรุณากรอกความสัมพันธ์' : null,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
