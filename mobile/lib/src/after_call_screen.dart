import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'screen_parts.dart';
import 'theme.dart';

/// Answer selected in D5-01. Kept in widget memory only (ADR-0004).
enum AfterCallAnswer { sharedInfo, didNotShare }

/// D5: Post-call screen (PF2).
///
/// Pure UI widget: receives optional call metadata through the constructor and
/// emits user actions through callbacks. Does not persist any answer or call
/// information after the screen closes (ADR-0004).
class AfterCallScreen extends StatefulWidget {
  const AfterCallScreen({
    super.key,
    required this.onCallHotline1441,
    required this.onBackHome,
    this.callerNumber,
    this.duration,
    this.reasons = const [],
    this.trustedContactName,
    this.initialAnswer,
  });

  final VoidCallback onCallHotline1441;
  final VoidCallback onBackHome;
  final String? callerNumber;
  final String? duration;
  final List<String> reasons;
  final String? trustedContactName;
  final AfterCallAnswer? initialAnswer;

  @override
  State<AfterCallScreen> createState() => _AfterCallScreenState();
}

class _AfterCallScreenState extends State<AfterCallScreen> {
  AfterCallAnswer? _answer;

  @override
  void initState() {
    super.initState();
    _answer = widget.initialAnswer;
  }

  void _selectAnswer(AfterCallAnswer answer) {
    setState(() => _answer = answer);
  }

  void _resetAnswer() {
    setState(() => _answer = null);
  }

  @override
  Widget build(BuildContext context) {
    return switch (_answer) {
      null => _QuestionView(
        onSharedInfo: () => _selectAnswer(AfterCallAnswer.sharedInfo),
        onDidNotShare: () => _selectAnswer(AfterCallAnswer.didNotShare),
        onBackHome: widget.onBackHome,
      ),
      AfterCallAnswer.sharedInfo => _SharedInfoView(
        onCallHotline1441: widget.onCallHotline1441,
        onChangeAnswer: _resetAnswer,
        onBackHome: widget.onBackHome,
      ),
      AfterCallAnswer.didNotShare => _DidNotShareView(
        callerNumber: widget.callerNumber,
        duration: widget.duration,
        reasons: widget.reasons,
        trustedContactName: widget.trustedContactName,
        onChangeAnswer: _resetAnswer,
        onBackHome: widget.onBackHome,
      ),
    };
  }
}

/// D5-01: Question right after leaving the call.
class _QuestionView extends StatelessWidget {
  const _QuestionView({required this.onSharedInfo, required this.onDidNotShare, required this.onBackHome});

  final VoidCallback onSharedInfo;
  final VoidCallback onDidNotShare;
  final VoidCallback onBackHome;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;

    return ScreenPage(
      actions: [
        PrimaryButton(label: 'ใช่ ให้ไปแล้ว', icon: LucideIcons.circleAlert, onPressed: onSharedInfo),
        SecondaryButton(label: 'ไม่ได้ให้', icon: LucideIcons.shieldCheck, onPressed: onDidNotShare),
        QuietTextButton(label: 'กลับหน้าหลัก', onPressed: onBackHome),
      ],
      children: [
        Center(
          child: CircleAvatar(
            radius: 40,
            backgroundColor: colors.info,
            child: Icon(LucideIcons.phoneOff, size: 36, color: colors.action),
          ),
        ),
        Semantics(
          header: true,
          child: Text('คุณออกจากสายแล้ว', textAlign: TextAlign.center, style: text.headlineLarge),
        ),
        Text(
          'ปลอดภัยขึ้นแล้วครับ ตอนนี้ค่อย ๆ ดูทีละขั้นได้เลย',
          textAlign: TextAlign.center,
          style: text.bodyMedium,
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: colors.border),
          ),
          child: Text(
            'คุณโอนเงินหรือให้ข้อมูลไปแล้วหรือไม่',
            textAlign: TextAlign.center,
            style: text.titleLarge,
          ),
        ),
      ],
    );
  }
}

/// D5-02: User transferred money or shared sensitive info.
class _SharedInfoView extends StatelessWidget {
  const _SharedInfoView({
    required this.onCallHotline1441,
    required this.onChangeAnswer,
    required this.onBackHome,
  });

  final VoidCallback onCallHotline1441;
  final VoidCallback onChangeAnswer;
  final VoidCallback onBackHome;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;

    return ScreenPage(
      actions: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            FilledButton.icon(
              onPressed: onCallHotline1441,
              icon: const Icon(LucideIcons.phoneOutgoing, size: 24),
              label: const Text('โทรสายด่วน 1441', textAlign: TextAlign.center),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(76),
                backgroundColor: AppColors.criticalBorder,
                foregroundColor: const Color(0xFFFFFFFF),
                iconColor: const Color(0xFFFFFFFF),
                textStyle: text.titleLarge,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              ),
            ),
            Text('เปิดแป้นโทรของเครื่อง คุณกดโทรเอง', textAlign: TextAlign.center, style: text.bodyMedium),
          ],
        ),
      ],
      children: [
        Center(
          child: CircleAvatar(
            radius: 40,
            backgroundColor: colors.criticalFill,
            child: Icon(LucideIcons.heartHandshake, size: 36, color: colors.critical),
          ),
        ),
        Semantics(
          header: true,
          child: Text(
            'รีบแจ้งตอนนี้ยิ่งเร็วยิ่งดี',
            textAlign: TextAlign.center,
            style: text.headlineLarge?.copyWith(color: colors.critical),
          ),
        ),
        Text('ไม่ใช่ความผิดของคุณ ทำทีละข้อได้เลย', textAlign: TextAlign.center, style: text.bodyLarge),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: colors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Text('ขั้นตอนที่ควรทำทันที', style: text.titleLarge),
              const _BulletLine(
                icon: LucideIcons.phoneCall,
                text: 'โทรสายด่วน 1441 เพื่อแจ้งเหตุและอายัดบัญชี',
              ),
              const _BulletLine(
                icon: LucideIcons.building2,
                text: 'ติดต่อธนาคารของคุณโดยตรงผ่านเบอร์หลังบัตรหรือแอปธนาคาร',
              ),
              const _BulletLine(
                icon: LucideIcons.lock,
                text: 'เปลี่ยนรหัสผ่านที่อาจเปิดเผยไปแล้ว และไม่ต้องโอนเงินเพิ่ม',
              ),
            ],
          ),
        ),
        SecondaryButton(label: 'เปลี่ยนคำตอบ', icon: LucideIcons.arrowLeft, onPressed: onChangeAnswer),
        QuietTextButton(label: 'กลับหน้าหลัก', onPressed: onBackHome),
      ],
    );
  }
}

/// D5-03: User did not transfer money or share sensitive info.
class _DidNotShareView extends StatelessWidget {
  const _DidNotShareView({
    required this.callerNumber,
    required this.duration,
    required this.reasons,
    required this.trustedContactName,
    required this.onChangeAnswer,
    required this.onBackHome,
  });

  final String? callerNumber;
  final String? duration;
  final List<String> reasons;
  final String? trustedContactName;
  final VoidCallback onChangeAnswer;
  final VoidCallback onBackHome;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final hasNumber = callerNumber != null && callerNumber!.trim().isNotEmpty;
    final hasDuration = duration != null && duration!.trim().isNotEmpty;
    final hasReasons = reasons.isNotEmpty;
    final hasSummary = hasNumber || hasDuration || hasReasons;
    final hasTrustedName = trustedContactName != null && trustedContactName!.trim().isNotEmpty;
    final trustedAdvice = hasTrustedName
        ? 'ถ้าไม่แน่ใจ ให้คุยกับ$trustedContactNameก่อนตัดสินใจ'
        : 'คุยกับคนที่ไว้ใจก่อนตัดสินใจ';

    return ScreenPage(
      actions: [
        PrimaryButton(label: 'กลับหน้าหลัก', icon: LucideIcons.house, onPressed: onBackHome),
        SecondaryButton(label: 'เปลี่ยนคำตอบ', icon: LucideIcons.arrowLeft, onPressed: onChangeAnswer),
      ],
      children: [
        Center(
          child: CircleAvatar(
            radius: 40,
            backgroundColor: colors.safeFill,
            child: Icon(LucideIcons.shieldCheck, size: 36, color: colors.safe),
          ),
        ),
        Semantics(
          header: true,
          child: Text(
            'ดีแล้วครับที่คุณยังไม่ให้ข้อมูล',
            textAlign: TextAlign.center,
            style: text.headlineLarge,
          ),
        ),
        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: colors.highFill,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.highBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                Icon(LucideIcons.triangleAlert, size: 18, color: colors.high),
                Flexible(
                  child: Text('อาจอันตราย', style: text.labelLarge?.copyWith(color: colors.high)),
                ),
              ],
            ),
          ),
        ),
        if (hasSummary)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: colors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Text('สรุปสายล่าสุด', style: text.titleLarge),
                if (hasNumber) _BulletLine(icon: LucideIcons.phone, text: 'เบอร์ที่โทรมา: $callerNumber'),
                if (hasDuration) _BulletLine(icon: LucideIcons.clock, text: 'เวลาที่คุย: $duration'),
                if (hasReasons) ...[
                  Text('สิ่งที่ตรวจพบ', style: text.bodyMedium),
                  for (final reason in reasons) _BulletLine(icon: LucideIcons.info, text: reason),
                ],
              ],
            ),
          ),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: colors.info,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: colors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Text('ถ้าเขาโทรกลับมา', style: text.titleLarge),
              const _BulletLine(icon: LucideIcons.phoneOff, text: 'ไม่ต้องรับสาย หรือวางสายได้ทันที'),
              const _BulletLine(
                icon: LucideIcons.shieldAlert,
                text: 'อย่าโอนเงิน ให้รหัส หรือติดตั้งแอปตามที่เขาบอก',
              ),
              _BulletLine(icon: LucideIcons.users, text: trustedAdvice),
            ],
          ),
        ),
      ],
    );
  }
}

class _BulletLine extends StatelessWidget {
  const _BulletLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final style = Theme.of(context).textTheme.bodyLarge;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Icon(icon, size: 20, color: colors.action),
        ),
        Expanded(child: Text(text, style: style)),
      ],
    );
  }
}
