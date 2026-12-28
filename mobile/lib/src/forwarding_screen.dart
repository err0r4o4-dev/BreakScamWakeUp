import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'screen_parts.dart';
import 'theme.dart';

/// Supported mobile carriers in step 1 of A5.
enum MobileCarrier {
  ais('AIS'),
  trueMove('True'),
  dtac('dtac'),
  other('อื่น ๆ');

  const MobileCarrier(this.label);
  final String label;
}

/// Test-call result supplied from outside. Never simulated with a timer.
enum ForwardingTestStatus { idle, testing, succeeded, failed }

/// A5: Call-forwarding setup wizard (PF5).
///
/// Forwarding codes and test results come from outside via constructor.
/// The "ให้คนในครอบครัวช่วย" action is intentionally hidden until defined.
class ForwardingScreen extends StatefulWidget {
  const ForwardingScreen({
    super.key,
    required this.onCopyCode,
    required this.onOpenForwarding,
    required this.onRunTest,
    required this.onFinish,
    required this.onDoLater,
    this.forwardingCodes = const {},
    this.testStatus = ForwardingTestStatus.idle,
    this.initialStep = 0,
    this.initialCarrier,
  });

  final ValueChanged<String> onCopyCode;
  final ValueChanged<String> onOpenForwarding;
  final VoidCallback onRunTest;
  final VoidCallback onFinish;
  final VoidCallback onDoLater;
  final Map<MobileCarrier, String> forwardingCodes;
  final ForwardingTestStatus testStatus;
  final int initialStep;
  final MobileCarrier? initialCarrier;

  @override
  State<ForwardingScreen> createState() => _ForwardingScreenState();
}

class _ForwardingScreenState extends State<ForwardingScreen> {
  late int _step;
  MobileCarrier? _carrier;

  @override
  void initState() {
    super.initState();
    _step = widget.initialStep.clamp(0, 3);
    _carrier = widget.initialCarrier;
  }

  String? get _currentCode {
    final carrier = _carrier;
    if (carrier == null) return null;
    final code = widget.forwardingCodes[carrier]?.trim();
    return (code == null || code.isEmpty) ? null : code;
  }

  void _back() {
    if (_step > 0) setState(() => _step--);
  }

  void _next() {
    if (_step < 3) setState(() => _step++);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final stepText = 'ขั้นที่ ${_step + 1} จาก 4';

    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _step > 0) _back();
      },
      child: ScreenPage(
        actions: [
          switch (_step) {
            0 => PrimaryButton(
              label: 'ถัดไป',
              icon: LucideIcons.arrowRight,
              onPressed: _carrier == null ? null : _next,
            ),
            1 => PrimaryButton(label: 'ถัดไป', icon: LucideIcons.arrowRight, onPressed: _next),
            2 => PrimaryButton(
              label: 'เปิดการโอนสาย',
              icon: LucideIcons.phoneForwarded,
              onPressed: _currentCode == null ? null : () => widget.onOpenForwarding(_currentCode!),
            ),
            _ => switch (widget.testStatus) {
              ForwardingTestStatus.succeeded => PrimaryButton(
                label: 'เสร็จสิ้น',
                icon: LucideIcons.check,
                onPressed: widget.onFinish,
              ),
              ForwardingTestStatus.testing => const PrimaryButton(
                label: 'กำลังทดสอบ',
                loading: true,
                onPressed: null,
              ),
              _ => PrimaryButton(label: 'โทรทดสอบ', icon: LucideIcons.phoneCall, onPressed: widget.onRunTest),
            },
          },
          QuietTextButton(label: 'ทำทีหลัง', onPressed: widget.onDoLater),
        ],
        children: [
          Semantics(liveRegion: true, child: Text(stepText, style: text.bodyMedium)),
          switch (_step) {
            0 => _CarrierStep(selected: _carrier, onSelected: (value) => setState(() => _carrier = value)),
            1 => const _ExplainStep(),
            2 => _CodeStep(carrier: _carrier, code: _currentCode, onCopyCode: widget.onCopyCode),
            _ => _TestStep(status: widget.testStatus),
          },
          if (_step == 2) SecondaryButton(label: 'ไปขั้นทดสอบ', onPressed: _next),
          if (_step > 0) SecondaryButton(label: 'ย้อนกลับ', icon: LucideIcons.arrowLeft, onPressed: _back),
        ],
      ),
    );
  }
}

class _CarrierStep extends StatelessWidget {
  const _CarrierStep({required this.selected, required this.onSelected});

  final MobileCarrier? selected;
  final ValueChanged<MobileCarrier> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Semantics(header: true, child: Text('เลือกค่ายมือถือของคุณ', style: text.headlineLarge)),
        Text('เพื่อแสดงขั้นตอนการตั้งค่าโอนสายที่ตรงกับซิมของคุณ', style: text.bodyLarge),
        for (final carrier in MobileCarrier.values)
          Semantics(
            button: true,
            selected: selected == carrier,
            child: Material(
              color: colors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(
                  color: selected == carrier ? colors.primary : colors.border,
                  width: selected == carrier ? 2 : 1,
                ),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => onSelected(carrier),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  child: Row(
                    spacing: 12,
                    children: [
                      Icon(
                        selected == carrier ? LucideIcons.circleDot : LucideIcons.circle,
                        color: selected == carrier ? colors.primary : colors.textMuted,
                      ),
                      Expanded(child: Text(carrier.label, style: text.titleLarge)),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _ExplainStep extends StatelessWidget {
  const _ExplainStep();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        Semantics(header: true, child: Text('สิ่งที่จะเกิดขึ้นหลังตั้งค่า', style: text.headlineLarge)),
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
              Text('ทุกสายจะมาดังในแอปนี้', style: text.titleLarge),
              Text(
                'เมื่อมีคนโทรเข้าเบอร์เดิม ค่ายมือถือจะโอนสายมาที่ระบบเพื่อให้ AI ช่วยฟังระหว่างคุณคุย',
                style: text.bodyLarge,
              ),
              Text('ค่ายมือถืออาจคิดค่าโอนสายตามแพ็กเกจของคุณ', style: text.bodyMedium),
            ],
          ),
        ),
      ],
    );
  }
}

class _CodeStep extends StatelessWidget {
  const _CodeStep({required this.carrier, required this.code, required this.onCopyCode});

  final MobileCarrier? carrier;
  final String? code;
  final ValueChanged<String> onCopyCode;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final carrierName = carrier?.label ?? 'ค่ายที่เลือก';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        Semantics(header: true, child: Text('เปิดการโอนสายกับ $carrierName', style: text.headlineLarge)),
        if (code == null)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: colors.mediumFill,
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
                    Icon(LucideIcons.triangleAlert, color: colors.medium),
                    Expanded(
                      child: Text(
                        'ยังไม่มีรหัสของค่ายนี้',
                        style: text.titleLarge?.copyWith(color: colors.medium),
                      ),
                    ),
                  ],
                ),
                Text('กรุณาตรวจสอบรหัสโอนสายกับค่ายมือถือของคุณโดยตรง', style: text.bodyLarge),
              ],
            ),
          )
        else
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
                Text('รหัสเปิดการโอนสาย', style: text.bodyMedium),
                SelectableText(code!, style: text.headlineLarge),
                SecondaryButton(label: 'คัดลอก', icon: LucideIcons.copy, onPressed: () => onCopyCode(code!)),
              ],
            ),
          ),
        if (code == null) const SecondaryButton(label: 'คัดลอก', icon: LucideIcons.copy, onPressed: null),
      ],
    );
  }
}

class _TestStep extends StatelessWidget {
  const _TestStep({required this.status});

  final ForwardingTestStatus status;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;

    final (icon, title, detail, ink, fill) = switch (status) {
      ForwardingTestStatus.idle => (
        LucideIcons.phoneCall,
        'โทรทดสอบการโอนสาย',
        'กดปุ่มด้านล่างเพื่อตรวจว่าสายที่โอนมาถึงแอปนี้จริง',
        colors.action,
        colors.info,
      ),
      ForwardingTestStatus.testing => (
        LucideIcons.loader,
        'กำลังทดสอบการโอนสาย',
        'รอระบบยืนยันผลการเชื่อมต่อสักครู่',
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
        LucideIcons.circleAlert,
        'ทดสอบยังไม่สำเร็จ',
        'ลองตรวจรหัสโอนสายของค่ายมือถือ แล้วกดโทรทดสอบอีกครั้ง',
        colors.high,
        colors.highFill,
      ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        Semantics(header: true, child: Text('ตรวจสอบว่าพร้อมใช้งาน', style: text.headlineLarge)),
        Container(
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
        ),
      ],
    );
  }
}
