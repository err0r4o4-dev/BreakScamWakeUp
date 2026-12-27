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
/// Uses `AppColors.textMuted` for input borders until the `outline` token lands.
class FirstContactScreen extends StatefulWidget {
  const FirstContactScreen({
    super.key,
    required this.onSave,
    required this.onSkip,
    this.initialShowSkipWarning = false,
  });

  final ValueChanged<FirstContactDraft> onSave;
  final VoidCallback onSkip;
  final bool initialShowSkipWarning;

  @override
  State<FirstContactScreen> createState() => _FirstContactScreenState();
}

class _FirstContactScreenState extends State<FirstContactScreen> {
  final _formKey = GlobalKey<FormState>();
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

    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: colors.textMuted),
    );

    return ScreenPage(
      actions: [
        PrimaryButton(label: 'เพิ่มคนที่ไว้ใจ', icon: LucideIcons.userPlus, onPressed: _submit),
        QuietTextButton(label: 'ข้ามไปก่อน', onPressed: () => setState(() => _showSkipWarning = true)),
      ],
      children: [
        Semantics(header: true, child: Text('เพิ่มคนที่ไว้ใจคนแรก', style: text.headlineLarge)),
        Text('เมื่อสายดูน่าสงสัย คุณจะกดออกจากสายและโทรหาคนนี้ได้ทันที', style: text.bodyLarge),
        Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              TextFormField(
                controller: _name,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(labelText: 'ชื่อ', border: border, enabledBorder: border),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'กรุณากรอกชื่อ' : null,
              ),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: 'เบอร์โทรศัพท์',
                  hintText: '081-234-5678',
                  border: border,
                  enabledBorder: border,
                ),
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
              TextFormField(
                controller: _relation,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: 'ความสัมพันธ์',
                  hintText: 'เช่น ลูกสาว, หลานชาย',
                  border: border,
                  enabledBorder: border,
                ),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'กรุณากรอกความสัมพันธ์' : null,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
