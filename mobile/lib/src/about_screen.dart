import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'screen_parts.dart';
import 'theme.dart';

/// E4-13: About app screen (PF13).
///
/// Accepts [logo] from outside (same pattern as `SplashScreen`) so F15's logo
/// asset can be reused without duplicating files. [version] is shown only when
/// provided.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key, this.logo, this.version});

  final Widget? logo;
  final String? version;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final hasVersion = version != null && version!.trim().isNotEmpty;

    return ScreenPage(
      children: [
        Center(
          child:
              logo ??
              CircleAvatar(
                radius: 44,
                backgroundColor: colors.info,
                child: Icon(LucideIcons.shield, size: 44, color: colors.action),
              ),
        ),
        Semantics(
          header: true,
          child: Text('BreakScamWakeUp', textAlign: TextAlign.center, style: text.headlineLarge),
        ),
        Text('Detect. Intervene. Protect.', textAlign: TextAlign.center, style: text.bodyMedium),
        if (hasVersion) Text('เวอร์ชัน $version', textAlign: TextAlign.center, style: text.bodyMedium),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: colors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              Text('ขอบเขตการป้องกัน', style: text.titleLarge),
              Text(
                'รองรับเฉพาะสายโทรศัพท์ที่โอนเข้ามาในแอปนี้เท่านั้น ไม่รวม LINE, Messenger หรือ WhatsApp และไม่วิเคราะห์วิดีโอ',
                style: text.bodyLarge,
              ),
              Text(
                'AI อาจประเมินผิดได้ กรุณาตรวจสอบข้อมูลกับคนที่ไว้ใจหรือหน่วยงานที่เกี่ยวข้องก่อนโอนเงินหรือให้ข้อมูลสำคัญ',
                style: text.bodyLarge,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
