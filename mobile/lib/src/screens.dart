import 'dart:async';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'analysis_view.dart';
import 'call_api.dart';
import 'call_controller.dart';
import 'theme.dart';

class CallApp extends StatelessWidget {
  const CallApp(this.controller, {super.key});

  final CallController controller;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'BreakScamWakeUp',
    theme: appTheme(Brightness.light),
    darkTheme: appTheme(Brightness.dark),
    home: ListenableBuilder(
      listenable: controller,
      builder: (context, _) => switch (controller.phase) {
        CallPhase.idle => WaitingScreen(controller),
        CallPhase.incoming => IncomingScreen(controller),
        CallPhase.connecting || CallPhase.talking => TalkingScreen(controller),
      },
    ),
  );
}

/// Stands in for the home screen (B1) until Phase 5. It never claims protection is on.
class WaitingScreen extends StatelessWidget {
  const WaitingScreen(this.controller, {super.key});

  final CallController controller;

  @override
  Widget build(BuildContext context) => _Page(
    children: [
      const _Avatar(LucideIcons.shieldOff),
      const _Title('ยังไม่ได้เปิดการป้องกัน'),
      controller.online
          ? const _StatusCard(
              icon: LucideIcons.phone,
              title: 'รอสายทดสอบ',
              detail: 'เปิดแอปค้างไว้เพื่อรับสาย',
            )
          : const _StatusCard(
              icon: LucideIcons.wifiOff,
              title: 'ตอนนี้รับสายไม่ได้',
              detail: 'กำลังลองเชื่อมต่อใหม่',
              warning: true,
            ),
      if (controller.notice case final notice?) _Notice(notice),
    ],
  );
}

/// C1 in docs/UI_DESIGN_BRIEF.md.
class IncomingScreen extends StatefulWidget {
  const IncomingScreen(this.controller, {super.key});

  final CallController controller;

  @override
  State<IncomingScreen> createState() => _IncomingScreenState();
}

class _IncomingScreenState extends State<IncomingScreen> {
  late final Timer _vibrate;

  @override
  void initState() {
    super.initState();
    _ring();
    _vibrate = Timer.periodic(const Duration(seconds: 2), (_) => _ring());
  }

  void _ring() {
    if (widget.controller.call?.active == false) unawaited(HapticFeedback.vibrate());
  }

  @override
  void dispose() {
    _vibrate.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller, colors = AppColors.of(context);
    final active = controller.call?.active ?? false;
    return _Page(
      actions: [
        _WideButton(
          icon: LucideIcons.phone,
          label: active ? 'กลับเข้าสาย' : 'รับสาย',
          fill: colors.primary,
          ink: colors.onPrimary,
          onPressed: controller.answer,
        ),
        _WideButton(
          icon: LucideIcons.phoneOff,
          label: active ? 'วางสาย' : 'ปฏิเสธ',
          fill: colors.hangUp,
          ink: colors.onHangUp,
          onPressed: controller.decline,
        ),
      ],
      children: [
        const _Avatar(LucideIcons.user),
        _Title(_callerName(controller)),
        _Subtitle(LucideIcons.phoneCall, active ? 'สายนี้ยังคุยค้างอยู่' : 'สายเรียกเข้า'),
        if (controller.call?.analysis case Analysis.starting || Analysis.active)
          const _StatusCard(
            icon: LucideIcons.audioLines,
            title: 'AI ยังฟังสายนี้อยู่',
            detail: 'กลับเข้าสายเพื่อหยุดวิเคราะห์',
          )
        else
          const _StatusCard(
            icon: LucideIcons.micOff,
            title: 'AI ไม่ได้ฟังสายนี้',
            detail: 'เริ่มวิเคราะห์ได้หลังรับสาย',
          ),
        if (controller.notice case final notice?) _Notice(notice),
      ],
    );
  }
}

/// C2 in docs/UI_DESIGN_BRIEF.md, with only the controls that work today, and D1 at the top when the risk is serious.
class TalkingScreen extends StatelessWidget {
  const TalkingScreen(this.controller, {super.key});

  final CallController controller;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return _Page(
      key: ValueKey(controller.warning), // a new warning is in view, wherever the user had scrolled
      actions: [
        _WideButton(
          icon: LucideIcons.phoneOff,
          label: 'วางสาย',
          fill: colors.hangUp,
          ink: colors.onHangUp,
          onPressed: controller.hangUp,
        ),
      ],
      children: [
        if (controller.warning) RiskWarning(controller) else const _Avatar(LucideIcons.user),
        _Title(_callerName(controller)),
        if (controller.talkingSince case final since?)
          _Elapsed(since)
        else
          const _Subtitle(LucideIcons.phoneCall, 'กำลังเชื่อมต่อ'),
        if (controller.weak)
          const _StatusCard(
            icon: LucideIcons.wifiOff,
            title: 'สัญญาณอ่อน',
            detail: 'กำลังเชื่อมต่อใหม่',
            warning: true,
          ),
        if (controller.phase == CallPhase.talking) ...[
          AnalysisCard(controller),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Toggle(
                icon: LucideIcons.micOff,
                label: controller.muted ? 'เปิดไมค์' : 'ปิดไมค์',
                on: controller.muted,
                onPressed: () => controller.setMuted(!controller.muted),
              ),
              _Toggle(
                icon: LucideIcons.volume2,
                label: controller.speaker ? 'ปิดลำโพง' : 'ลำโพง',
                on: controller.speaker,
                onPressed: () => controller.setSpeaker(!controller.speaker),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

String _callerName(CallController controller) => controller.call?.callerPhone ?? 'ไม่แสดงเบอร์';

/// Scrolls its content and keeps the actions on screen at any text size.
class _Page extends StatelessWidget {
  const _Page({super.key, required this.children, this.actions = const []});

  final List<Widget> children, actions;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 48, 20, 24),
                  child: Column(spacing: 16, children: children),
                ),
              ),
              if (actions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                  child: Column(spacing: 12, children: actions),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) => CircleAvatar(
    radius: 43,
    backgroundColor: AppColors.of(context).info,
    child: Icon(icon, size: 40, color: AppColors.of(context).action),
  );
}

class _Title extends StatelessWidget {
  const _Title(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineLarge),
  );
}

class _Subtitle extends StatelessWidget {
  const _Subtitle(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final color = AppColors.of(context).action;
    return Text.rich(
      TextSpan(
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Icon(icon, size: 20, color: color),
            ),
          ),
          TextSpan(text: text),
        ],
      ),
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.titleLarge!
          .copyWith(color: color, fontFeatures: const [FontFeature.tabularFigures()]),
    );
  }
}

class _Elapsed extends StatefulWidget {
  const _Elapsed(this.since);

  final DateTime since;

  @override
  State<_Elapsed> createState() => _ElapsedState();
}

class _ElapsedState extends State<_Elapsed> {
  late final _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final seconds = DateTime.now().difference(widget.since).inSeconds;
    String two(int n) => '$n'.padLeft(2, '0');
    return _Subtitle(LucideIcons.phoneCall, '${two(seconds ~/ 60)}:${two(seconds % 60)}');
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.notice);

  final CallNotice notice;

  @override
  Widget build(BuildContext context) {
    final (title, detail) = switch (notice) {
      CallNotice.microphone => ('ยังรับสายไม่ได้', 'อนุญาตให้แอปใช้ไมโครโฟน แล้วกดรับสายอีกครั้ง'),
      CallNotice.failed => ('เชื่อมต่อสายไม่สำเร็จ', 'กดรับสายเพื่อลองอีกครั้ง'),
      CallNotice.ended => ('สายนี้จบแล้ว', 'ไม่มีใครได้ยินคุณแล้ว'),
      CallNotice.moved => ('คุณคุยสายนี้อยู่ที่อีกเครื่อง', 'กดกลับเข้าสายถ้าต้องการย้ายมาเครื่องนี้'),
      CallNotice.lost => ('สายหลุด', 'เชื่อมต่อใหม่ไม่สำเร็จ'),
    };
    return _StatusCard(
      icon: LucideIcons.info,
      title: title,
      detail: detail,
      warning: notice != CallNotice.ended,
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.icon, required this.title, required this.detail, this.warning = false});

  final IconData icon;
  final String title, detail;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context), text = Theme.of(context).textTheme;
    final ink = warning ? colors.medium : colors.text;
    return Semantics(
      container: true,
      liveRegion: warning,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: warning ? colors.mediumFill : colors.surface,
          border: Border.all(color: colors.border),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          spacing: 4,
          children: [
            Icon(icon, size: 24, color: warning ? colors.medium : colors.action),
            Text(
              title,
              textAlign: TextAlign.center,
              style: text.titleLarge!.copyWith(color: ink),
            ),
            Text(detail, textAlign: TextAlign.center, style: warning ? text.bodyLarge : text.bodyMedium),
          ],
        ),
      ),
    );
  }
}

class _WideButton extends StatelessWidget {
  const _WideButton({
    required this.icon,
    required this.label,
    required this.fill,
    required this.ink,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final Color fill, ink;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: onPressed,
    icon: Icon(icon, size: 24),
    label: Text(label),
    style: FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(72),
      backgroundColor: fill,
      foregroundColor: ink,
      iconColor: ink,
      textStyle: Theme.of(context).textTheme.titleLarge,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
  );
}

class _Toggle extends StatelessWidget {
  const _Toggle({required this.icon, required this.label, required this.on, required this.onPressed});

  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Expanded(
      child: Semantics(
        button: true,
        toggled: on,
        label: label,
        onTap: onPressed,
        excludeSemantics: true,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(20),
          child: Column(
            spacing: 8,
            children: [
              Container(
                width: 70,
                height: 70,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: on ? colors.primary : colors.surface,
                  border: Border.all(color: colors.border),
                ),
                child: Icon(icon, size: 28, color: on ? colors.onPrimary : colors.text),
              ),
              Text(label, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
            ],
          ),
        ),
      ),
    );
  }
}
