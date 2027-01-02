import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'screen_parts.dart';
import 'theme.dart';

/// Outage mode rendered by F1.
enum OutageKind { offline, systemOutage }

/// F1: Full-screen outage / offline notice (PF6).
///
/// Separate from the home-screen offline card in F15. Always provides a way
/// to view/use the carrier code to turn off forwarding without internet.
class OutageScreen extends StatelessWidget {
  const OutageScreen({
    super.key,
    required this.kind,
    required this.onRetry,
    required this.onCopyCancelCode,
    required this.onOpenCancelForwarding,
    this.retrying = false,
    this.cancelForwardingCode,
    this.onBack,
  });

  final OutageKind kind;
  final VoidCallback onRetry;
  final ValueChanged<String> onCopyCancelCode;
  final ValueChanged<String> onOpenCancelForwarding;
  final bool retrying;
  final String? cancelForwardingCode;
  final VoidCallback? onBack;

  String? get _code {
    final value = cancelForwardingCode?.trim();
    return (value == null || value.isEmpty) ? null : value;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final code = _code;

    final (icon, title, detail) = switch (kind) {
      OutageKind.offline => (
        LucideIcons.wifiOff,
        'ไม่มีอินเทอร์เน็ต',
        'ตอนนี้การป้องกันไม่ทำงาน และคุณอาจไม่ได้รับสายที่โอนเข้ามา',
      ),
      OutageKind.systemOutage => (
        LucideIcons.serverOff,
        'ตอนนี้ระบบขัดข้อง',
        'ตอนนี้เราปกป้องคุณไม่ได้ และคุณอาจไม่ได้รับสายที่โอนเข้ามา',
      ),
    };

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
      actions: [
        PrimaryButton(
          label: retrying ? 'กำลังลองเชื่อมต่อ...' : 'ลองเชื่อมต่ออีกครั้ง',
          icon: LucideIcons.refreshCw,
          loading: retrying,
          onPressed: retrying ? null : onRetry,
        ),
      ],
      children: [
        Center(
          child: CircleAvatar(
            radius: 40,
            backgroundColor: colors.highFill,
            child: Icon(icon, size: 36, color: colors.high),
          ),
        ),
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(title, textAlign: TextAlign.center, style: text.headlineLarge),
        ),
        Text(detail, textAlign: TextAlign.center, style: text.bodyLarge),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: colors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text('วิธีปิดการโอนสายโดยไม่ใช้อินเทอร์เน็ต', style: text.titleLarge),
              if (code == null) ...[
                Text(
                  'ยังไม่มีรหัสของค่ายนี้ กรุณาตรวจสอบรหัสยกเลิกการโอนสายกับค่ายมือถือของคุณโดยตรง',
                  style: text.bodyLarge,
                ),
                const SecondaryButton(label: 'คัดลอก', icon: LucideIcons.copy, onPressed: null),
                const SecondaryButton(label: 'ปิดการโอนสาย', icon: LucideIcons.phoneOff, onPressed: null),
              ] else ...[
                Text('กดรหัสด้านล่างในแอปโทรศัพท์ เพื่อกลับมารับสายตามปกติ', style: text.bodyLarge),
                SelectableText(code, style: text.headlineLarge),
                SecondaryButton(
                  label: 'คัดลอก',
                  icon: LucideIcons.copy,
                  onPressed: () => onCopyCancelCode(code),
                ),
                SecondaryButton(
                  label: 'ปิดการโอนสาย',
                  icon: LucideIcons.phoneOff,
                  onPressed: () => onOpenCancelForwarding(code),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
