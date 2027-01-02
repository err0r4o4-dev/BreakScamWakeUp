import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'forwarding_screen.dart' show ForwardingTestStatus;
import 'screen_parts.dart';
import 'theme.dart';

/// Current call-forwarding state supplied from outside.
enum ForwardingState { notSet, active, unavailable }

/// E4-06 to E4-10: Call-forwarding status and disable guide (PF11).
///
/// All statuses, carrier name, masked phone, and test results are provided via
/// constructor. Never simulates a test timer or invents carrier codes.
class ForwardingStatusScreen extends StatefulWidget {
  const ForwardingStatusScreen({
    super.key,
    required this.state,
    required this.onRunTest,
    required this.onCopyCancelCode,
    required this.onOpenCancelForwarding,
    this.onBack,
    this.testStatus = ForwardingTestStatus.idle,
    this.carrierLabel,
    this.maskedPhone,
    this.cancelForwardingCode,
    this.initialShowDisableGuide = false,
  });

  final ForwardingState state;
  final ForwardingTestStatus testStatus;
  final String? carrierLabel;
  final String? maskedPhone;
  final String? cancelForwardingCode;
  final VoidCallback onRunTest;
  final ValueChanged<String> onCopyCancelCode;
  final ValueChanged<String> onOpenCancelForwarding;
  final VoidCallback? onBack;
  final bool initialShowDisableGuide;

  @override
  State<ForwardingStatusScreen> createState() => _ForwardingStatusScreenState();
}

class _ForwardingStatusScreenState extends State<ForwardingStatusScreen> {
  late bool _showDisableGuide;

  @override
  void initState() {
    super.initState();
    _showDisableGuide = widget.initialShowDisableGuide;
  }

  String? get _code {
    final value = widget.cancelForwardingCode?.trim();
    return (value == null || value.isEmpty) ? null : value;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;

    if (_showDisableGuide) {
      final code = _code;
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) setState(() => _showDisableGuide = false);
        },
        child: ScreenPage(
          appBar: AppBar(
            backgroundColor: colors.background,
            elevation: 0,
            scrolledUnderElevation: 0,
            leading: IconButton(
              tooltip: 'ย้อนกลับ',
              icon: Icon(LucideIcons.arrowLeft, color: colors.action),
              onPressed: () => setState(() => _showDisableGuide = false),
            ),
          ),
          actions: [
            PrimaryButton(
              label: 'ปิดการโอนสาย',
              icon: LucideIcons.phoneOff,
              onPressed: code == null ? null : () => widget.onOpenCancelForwarding(code),
            ),
            QuietTextButton(
              label: 'กลับไปหน้าสถานะ',
              onPressed: () => setState(() => _showDisableGuide = false),
            ),
          ],
          children: [
            Semantics(header: true, child: Text('วิธีปิดการโอนสาย', style: text.headlineLarge)),
            Text(
              'อ่านและทำตามได้แม้ไม่มีอินเทอร์เน็ต เพื่อกลับมารับสายในแอปโทรศัพท์ปกติ',
              style: text.bodyLarge,
            ),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: colors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 14,
                children: [
                  const _StepRow(number: '1', text: 'เปิดแอปโทรศัพท์ปกติของเครื่อง'),
                  const _StepRow(number: '2', text: 'กดรหัสยกเลิกการโอนสายของค่ายมือถือ'),
                  const _StepRow(number: '3', text: 'รอข้อความยืนยันจากค่าย แล้วลองโทรเข้าเบอร์ตัวเอง'),
                  if (code == null) ...[
                    Text(
                      'ยังไม่มีรหัสของค่ายนี้ กรุณาตรวจสอบรหัสยกเลิกการโอนสายกับค่ายมือถือของคุณโดยตรง',
                      style: text.bodyLarge?.copyWith(color: colors.medium),
                    ),
                    const SecondaryButton(label: 'คัดลอก', icon: LucideIcons.copy, onPressed: null),
                  ] else ...[
                    SelectableText(code, style: text.headlineLarge),
                    SecondaryButton(
                      label: 'คัดลอก',
                      icon: LucideIcons.copy,
                      onPressed: () => widget.onCopyCancelCode(code),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    }

    final (stateIcon, stateTitle, stateDetail, stateInk, stateFill) = switch (widget.state) {
      ForwardingState.active => (
        LucideIcons.circleCheck,
        'เปิดการโอนสายอยู่',
        'สายที่โทรเข้าจะถูกโอนมาดังในแอปนี้',
        colors.safe,
        colors.safeFill,
      ),
      ForwardingState.notSet => (
        LucideIcons.circleDashed,
        'ยังไม่ได้ตั้ง',
        'กรุณาตั้งค่าการโอนสายเพื่อให้ระบบช่วยรับและวิเคราะห์สายได้',
        colors.medium,
        colors.mediumFill,
      ),
      ForwardingState.unavailable => (
        LucideIcons.circleAlert,
        'ตรวจสอบไม่ได้',
        'ตอนนี้ยืนยันสถานะการโอนสายไม่ได้',
        colors.high,
        colors.highFill,
      ),
    };

    final testButton = switch (widget.testStatus) {
      ForwardingTestStatus.testing => const PrimaryButton(
        label: 'กำลังทดสอบ',
        loading: true,
        onPressed: null,
      ),
      ForwardingTestStatus.failed => PrimaryButton(
        label: 'ทดสอบอีกครั้ง',
        icon: LucideIcons.refreshCw,
        onPressed: widget.onRunTest,
      ),
      _ => PrimaryButton(label: 'ทดสอบการโอนสาย', icon: LucideIcons.phoneCall, onPressed: widget.onRunTest),
    };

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
        testButton,
        // Always accessible in every state including testing and unavailable.
        SecondaryButton(
          label: 'ปิดการโอนสาย',
          icon: LucideIcons.phoneOff,
          onPressed: () => setState(() => _showDisableGuide = true),
        ),
      ],
      children: [
        Semantics(header: true, child: Text('การโอนสาย', style: text.headlineLarge)),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: stateFill,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: colors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Row(
                spacing: 8,
                children: [
                  Icon(stateIcon, color: stateInk),
                  Expanded(
                    child: Text(stateTitle, style: text.titleLarge?.copyWith(color: stateInk)),
                  ),
                ],
              ),
              Text(stateDetail, style: text.bodyLarge),
              if (widget.carrierLabel != null && widget.carrierLabel!.trim().isNotEmpty)
                Text('ค่ายมือถือ: ${widget.carrierLabel}', style: text.bodyMedium),
              if (widget.maskedPhone != null && widget.maskedPhone!.trim().isNotEmpty)
                Text('เบอร์: ${widget.maskedPhone}', style: text.bodyMedium),
            ],
          ),
        ),
        if (widget.testStatus != ForwardingTestStatus.idle) _TestResultCard(status: widget.testStatus),
      ],
    );
  }
}

class _TestResultCard extends StatelessWidget {
  const _TestResultCard({required this.status});

  final ForwardingTestStatus status;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;

    final (icon, title, detail, ink, fill) = switch (status) {
      ForwardingTestStatus.testing => (
        LucideIcons.loader,
        'กำลังทดสอบการโอนสาย',
        'รอระบบยืนยันผลการทดสอบสักครู่',
        colors.action,
        colors.info,
      ),
      ForwardingTestStatus.succeeded => (
        LucideIcons.circleCheck,
        'ทดสอบสำเร็จ',
        'สายทดสอบเข้ามาที่แอปได้เรียบร้อยแล้ว',
        colors.safe,
        colors.safeFill,
      ),
      ForwardingTestStatus.failed => (
        LucideIcons.triangleAlert,
        'ทดสอบไม่สำเร็จ',
        'ลองตรวจรหัสโอนสายกับค่ายมือถือ และตรวจสอบว่าเปิดอินเทอร์เน็ตอยู่',
        colors.high,
        colors.highFill,
      ),
      ForwardingTestStatus.idle => (LucideIcons.info, '', '', colors.action, colors.info),
    };

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Row(
            spacing: 8,
            children: [
              Icon(icon, color: ink),
              Expanded(
                child: Text(title, style: text.titleLarge?.copyWith(color: ink)),
              ),
            ],
          ),
          Text(detail, style: text.bodyLarge),
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.number, required this.text});

  final String number;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final style = Theme.of(context).textTheme.bodyLarge;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        CircleAvatar(
          radius: 14,
          backgroundColor: colors.info,
          child: Text(
            number,
            style: style?.copyWith(color: colors.action, fontWeight: FontWeight.w600),
          ),
        ),
        Expanded(child: Text(text, style: style)),
      ],
    );
  }
}
