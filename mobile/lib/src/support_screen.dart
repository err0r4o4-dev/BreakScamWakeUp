import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'screen_parts.dart';
import 'theme.dart';

/// E4-12: Support links screen (PF13).
///
/// Named [SupportScreen] because `HelpScreen` already exists in `screens.dart`
/// for the in-call assistance screen (D4).
class SupportScreen extends StatelessWidget {
  const SupportScreen({
    super.key,
    required this.onCheckForwarding,
    required this.onHowToEnableAnalysis,
    required this.onManageContacts,
    required this.onHowToDisableForwarding,
    this.onBack,
  });

  final VoidCallback onCheckForwarding;
  final VoidCallback onHowToEnableAnalysis;
  final VoidCallback onManageContacts;
  final VoidCallback onHowToDisableForwarding;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;

    return ScreenPage(
      appBar: onBack == null
          ? null
          : AppBar(
              backgroundColor: colors.background,
              elevation: 0,
              scrolledUnderElevation: 0,
              leading: IconButton(
                tooltip: 'ย้อนกลับ',
                icon: Icon(LucideIcons.arrowLeft, color: colors.action),
                onPressed: onBack,
              ),
            ),
      children: [
        Semantics(header: true, child: Text('ช่วยเหลือ', style: text.headlineLarge)),
        Text('เลือกหัวข้อที่คุณต้องการตรวจสอบหรือตั้งค่า', style: text.bodyLarge),
        _SupportLinkTile(
          icon: LucideIcons.phoneForwarded,
          title: 'ตรวจสอบการโอนสาย',
          subtitle: 'ดูสถานะและทดสอบว่าสายเข้ามาที่แอปได้',
          onTap: onCheckForwarding,
        ),
        _SupportLinkTile(
          icon: LucideIcons.audioLines,
          title: 'วิธีเปิดการวิเคราะห์',
          subtitle: 'ขั้นตอนอนุญาตไมโครโฟนและเริ่มให้ AI ช่วยฟัง',
          onTap: onHowToEnableAnalysis,
        ),
        _SupportLinkTile(
          icon: LucideIcons.users,
          title: 'จัดการคนที่ไว้ใจ',
          subtitle: 'เพิ่ม แก้ไข หรือเรียงลำดับคนที่ติดต่อได้เมื่อเกิดเหตุ',
          onTap: onManageContacts,
        ),
        _SupportLinkTile(
          icon: LucideIcons.phoneOff,
          title: 'วิธีปิดการโอนสาย',
          subtitle: 'กลับมารับสายในแอปโทรศัพท์ปกติได้ทุกเมื่อ',
          onTap: onHowToDisableForwarding,
        ),
      ],
    );
  }
}

class _SupportLinkTile extends StatelessWidget {
  const _SupportLinkTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: colors.border),
        ),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          leading: CircleAvatar(
            radius: 22,
            backgroundColor: colors.info,
            child: Icon(icon, size: 22, color: colors.action),
          ),
          title: Text(title, style: text.titleLarge),
          subtitle: Text(subtitle, style: text.bodyMedium),
          trailing: Icon(LucideIcons.chevronRight, color: colors.action),
          onTap: onTap,
        ),
      ),
    );
  }
}
