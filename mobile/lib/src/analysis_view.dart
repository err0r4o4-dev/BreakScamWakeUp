import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'call_api.dart';
import 'call_controller.dart';
import 'theme.dart';

/// How one risk level looks, from section 5 of docs/DESIGN_SYSTEM.md.
(IconData, String, Color, Color) _riskStyle(Risk risk, AppColors colors) => switch (risk) {
  Risk.unknown => (LucideIcons.minus, 'ยังวิเคราะห์ไม่ได้', colors.textMuted, colors.background),
  Risk.low => (LucideIcons.circleCheck, 'ยังไม่พบความเสี่ยง', colors.safe, colors.safeFill),
  Risk.medium => (LucideIcons.eye, 'ควรระวัง', colors.medium, colors.mediumFill),
  Risk.high => (LucideIcons.triangleAlert, 'อาจเป็นการหลอกลวง', colors.high, colors.highFill),
  Risk.critical => (LucideIcons.octagonAlert, 'อาจอันตราย หยุดก่อน', colors.critical, colors.criticalFill),
};

const _reasons = {
  'impersonate_authority': 'อาจแอบอ้างเป็นเจ้าหน้าที่',
  'impersonate_relative': 'อาจแอบอ้างเป็นคนรู้จัก',
  'fear': 'ทำให้คุณตกใจกลัว',
  'urgency': 'เร่งให้ตัดสินใจ',
  'secrecy': 'ห้ามบอกคนอื่น',
  'isolation': 'ไม่ให้คุณปรึกษาใคร',
  'trust_building': 'ตีสนิทให้คุณไว้ใจ',
  'money_request': 'ขอให้โอนหรือจ่ายเงิน',
  'credential_request': 'ขอรหัสหรือข้อมูลส่วนตัว',
  'remote_access': 'ให้ติดตั้งแอปหรือกดลิงก์',
  'investment_offer': 'ชวนลงทุน',
};

/// The reasons that fit on screen. What the caller asks for helps the user most, so it comes first.
List<String> _topReasons(List<String> tactics, int count) {
  const asks = ['money_request', 'credential_request', 'remote_access'];
  final ordered = [...asks.where(tactics.contains), ...tactics.where((t) => !asks.contains(t))];
  return ordered.map((t) => _reasons[t]).nonNulls.take(count).toList();
}

/// Every known reason in plain Thai, most useful first.
List<String> reasonLabels(List<String> tactics) => _topReasons(tactics, tactics.length);

/// Whether the AI listens, what it found, and the button to start or stop it.
class AnalysisCard extends StatelessWidget {
  const AnalysisCard(this.controller, {super.key});

  final CallController controller;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context), text = Theme.of(context).textTheme;
    final analysis = controller.call?.analysis ?? Analysis.off, risk = controller.call?.risk ?? Risk.unknown;
    // Without the backend the last known state may be wrong, so it is not shown as true.
    final online = controller.online;
    final running = analysis == Analysis.active || analysis == Analysis.starting;
    final (headerIcon, header) = switch (analysis) {
      Analysis.active => (LucideIcons.audioLines, 'AI กำลังฟัง'),
      Analysis.starting => (LucideIcons.timer, 'AI กำลังเริ่มทำงาน'),
      _ => (LucideIcons.micOff, 'AI ไม่ได้ฟัง'),
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        spacing: 12,
        children: [
          if (online) _IconText(headerIcon, header, text.bodyLarge!, colors.action),
          if (!online)
            _Level((
              LucideIcons.wifiOff,
              'ตรวจสอบ AI ไม่ได้',
              colors.medium,
              colors.mediumFill,
            ), 'ยังคุยสายได้ แต่แอปอาจเตือนคุณไม่ได้')
          else if (analysis == Analysis.unavailable)
            _Level((
              LucideIcons.cloudOff,
              'AI ขัดข้อง',
              colors.medium,
              colors.mediumFill,
            ), 'ยังคุยสายได้ แต่ประเมินไม่ได้')
          else if (analysis == Analysis.starting)
            _Level((
              LucideIcons.loader,
              'กำลังเริ่มวิเคราะห์',
              colors.textMuted,
              colors.background,
            ), 'รอสักครู่เพื่อประเมินสายนี้')
          else if (!running)
            Text(
              'เมื่อกดเริ่ม AI จะฟังทั้งสองฝั่งเพื่อหาสัญญาณหลอกลวง',
              textAlign: TextAlign.center,
              style: text.bodyMedium,
            ),
          // A serious level stays visible even after the analysis ends. An open warning already shows it.
          if (!controller.warning && (online && analysis == Analysis.active || risk.index >= Risk.high.index))
            _Level(
              _riskStyle(risk, colors),
              risk == Risk.unknown ? 'กำลังฟังบทสนทนา' : _topReasons(controller.tactics, 1).firstOrNull,
            ),
          if (online)
            TextButton.icon(
              onPressed: controller.changingAnalysis ? null : () => controller.setAnalyzing(!running),
              icon: Icon(running ? LucideIcons.pause : LucideIcons.play, size: 20),
              label: Text(running ? 'หยุดวิเคราะห์' : 'เริ่มวิเคราะห์'),
              style: _quietButton(context, running ? colors.textMuted : colors.action),
            ),
        ],
      ),
    );
  }
}

/// D1 in docs/UI_DESIGN_BRIEF.md. Hanging up stays in its usual place at the bottom of the screen.
class RiskWarning extends StatelessWidget {
  const RiskWarning(this.controller, {super.key});

  final CallController controller;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context), text = Theme.of(context).textTheme;
    final risk = controller.call?.risk ?? Risk.high;
    final (icon, title, ink, fill) = _riskStyle(risk, colors);
    final critical = risk == Risk.critical;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: fill,
          border: Border.all(color: critical ? AppColors.criticalBorder : AppColors.highBorder, width: 2),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          spacing: 12,
          children: [
            _IconText(icon, title, text.titleLarge!, ink),
            if (critical) Text('อาจมีคนกำลังหลอกคุณ', textAlign: TextAlign.center, style: text.bodyLarge),
            Text(
              controller.tactics.contains('impersonate_relative')
                  ? 'วางสาย แล้วโทรกลับเบอร์ที่คุณบันทึกไว้'
                  : 'อย่าเพิ่งโอนเงิน ให้รหัส หรือติดตั้งแอป',
              textAlign: TextAlign.center,
              style: text.bodyLarge!.copyWith(fontWeight: FontWeight.w600),
            ),
            for (final reason in _topReasons(controller.tactics, 2))
              Text('• $reason', textAlign: TextAlign.center, style: text.bodyLarge),
            TextButton(
              onPressed: controller.dismissWarning,
              style: _quietButton(context, colors.text),
              child: const Text('คุยต่อ'),
            ),
          ],
        ),
      ),
    );
  }
}

ButtonStyle _quietButton(BuildContext context, Color ink) => TextButton.styleFrom(
  minimumSize: const Size(48, 56),
  foregroundColor: ink,
  textStyle: Theme.of(context).textTheme.labelLarge,
);

class _Level extends StatelessWidget {
  const _Level(this.style, this.detail);

  final (IconData, String, Color, Color) style;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final (icon, title, ink, fill) = style;
    return Semantics(
      container: true,
      liveRegion: true, // announced when it changes
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(18)),
        child: Column(
          spacing: 4,
          children: [
            _IconText(icon, title, text.titleLarge!, ink),
            if (detail case final detail?) Text(detail, textAlign: TextAlign.center, style: text.bodyLarge),
          ],
        ),
      ),
    );
  }
}

class _IconText extends StatelessWidget {
  const _IconText(this.icon, this.text, this.style, this.color);

  final IconData icon;
  final String text;
  final TextStyle style;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    spacing: 8,
    children: [
      Icon(icon, size: 24, color: color),
      Flexible(
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: style.copyWith(color: color),
        ),
      ),
    ],
  );
}
