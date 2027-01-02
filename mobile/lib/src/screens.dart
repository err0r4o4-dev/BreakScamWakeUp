import 'dart:async';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'after_call_screen.dart';
import 'analysis_view.dart';
import 'app_pages.dart';
import 'auth_api.dart';
import 'auth_session.dart';
import 'call_api.dart';
import 'call_controller.dart';
import 'consent_screen.dart';
import 'contacts_screen.dart';
import 'home_screen.dart';
import 'intro_screen.dart';
import 'login_screen.dart';
import 'settings_screen.dart';
import 'theme.dart';

class CallApp extends StatefulWidget {
  const CallApp(
    this.controller, {
    super.key,
    this.authApi,
    this.session,
    this.onboarding = false,
    this.startup,
  });

  final CallController controller;
  final AuthApi? authApi;
  final AuthSession? session;

  /// Shows the introduction before sign-in and the setup steps after it. Nothing is stored on the device yet,
  /// so this happens every time the app starts.
  final bool onboarding;

  /// Work to finish before the first screen. The splash shows meanwhile.
  final Future<void> Function(BuildContext context)? startup;

  @override
  State<CallApp> createState() => _CallAppState();
}

class _CallAppState extends State<CallApp> {
  int _tabIndex = 0;
  ThemeMode _themeMode = ThemeMode.system;
  final _navigator = GlobalKey<NavigatorState>();
  late bool _starting = widget.startup != null;
  late bool _introduced = !widget.onboarding;
  SetupStep _setup = SetupStep.consent;
  ConsentChoices _consent = const ConsentChoices();
  late CallPhase _phase = widget.controller.phase;

  @override
  void initState() {
    super.initState();
    if (widget.startup case final startup?) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        try {
          if (mounted) await startup(context);
        } catch (_) {
          // The app works without whatever did not load.
        }
        if (mounted) setState(() => _starting = false);
      });
    }
    widget.controller.addListener(_onControllerChanged);
    widget.session?.addListener(_onSessionChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    widget.session?.removeListener(_onSessionChanged);
    super.dispose();
  }

  /// Pages and dialogs sit above the call screens, so they must go before a call can be seen.
  void _closePages() => _navigator.currentState?.popUntil((route) => route.isFirst);

  void _onControllerChanged() {
    final phase = widget.controller.phase;
    if (_phase == CallPhase.idle && phase != CallPhase.idle) _closePages();
    _phase = phase;
    if (_setup == SetupStep.contact && (widget.controller.homeContacts?.isNotEmpty ?? false)) {
      setState(() => _setup = SetupStep.done);
    }
    final session = widget.session;
    if (session != null && session.expiredWhileBusy && widget.controller.phase == CallPhase.idle) {
      session.finishDeferredSignOut();
    }
  }

  void _onSessionChanged() {
    final session = widget.session;
    if (session != null && !session.isSignedIn) {
      widget.controller.stop();
      _closePages();
      if (mounted) {
        setState(() {
          _tabIndex = 0;
          _setup = SetupStep.consent;
          _consent = const ConsentChoices();
        });
      }
    }
  }

  void _finishForwarding() {
    final hasContact = widget.controller.homeContacts?.isNotEmpty ?? false;
    setState(() => _setup = hasContact ? SetupStep.done : SetupStep.contact);
  }

  /// What shows before the home screen, or null when nothing is left. A call always comes before these.
  Widget? _beforeHome() {
    final session = widget.session, authApi = widget.authApi;
    if (_starting) return const SplashScreen();
    if (session != null && authApi != null && !session.isSignedIn) {
      if (!_introduced) return IntroScreen(onFinish: () => setState(() => _introduced = true));
      return LoginScreen(authApi: authApi, session: session, onSignedIn: widget.controller.start);
    }
    if (widget.controller.ended case final ended?) return _AfterCall(widget.controller, ended);
    if (!widget.onboarding || session == null) return null;
    return switch (_setup) {
      SetupStep.consent => ConsentSetupStep(
        onChoices: (choices) => _consent = choices,
        onDone: () => setState(() => _setup = SetupStep.forwarding),
      ),
      SetupStep.forwarding => ForwardingStep(onDone: _finishForwarding),
      SetupStep.contact => FirstContactStep(
        controller: widget.controller,
        onSkip: () => setState(() => _setup = SetupStep.done),
      ),
      SetupStep.done => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final listenable = session == null ? widget.controller : Listenable.merge([widget.controller, session]);

    return MaterialApp(
      title: 'BreakScamWakeUp',
      navigatorKey: _navigator,
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      themeMode: _themeMode,
      home: ListenableBuilder(
        listenable: listenable,
        builder: (context, _) {
          if (widget.controller.phase == CallPhase.idle) {
            if (_beforeHome() case final page?) {
              return AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 200),
                switchInCurve: Curves.easeOut,
                child: KeyedSubtree(key: ValueKey(page.runtimeType), child: page),
              );
            }
          }
          return switch (widget.controller.phase) {
            CallPhase.idle => _IdleShell(
              controller: widget.controller,
              tabIndex: _tabIndex,
              themeMode: _themeMode,
              onThemeModeChanged: (mode) => setState(() => _themeMode = mode),
              onTabSelected: (index) => setState(() => _tabIndex = index),
              onLogout: session?.logout,
              consentGranted: _consent.analyzeCalls,
            ),
            CallPhase.incoming => IncomingScreen(widget.controller),
            CallPhase.connecting || CallPhase.talking => TalkingScreen(widget.controller),
            CallPhase.helping => HelpScreen(widget.controller),
          };
        },
      ),
    );
  }
}

/// D5. Leaving it forgets the call.
class _AfterCall extends StatelessWidget {
  const _AfterCall(this.controller, this.ended);

  final CallController controller;
  final EndedCall ended;

  Future<void> _callHotline(BuildContext context) async {
    final opened = await controller.callHotline('1441');
    if (!opened && context.mounted) await showNote(context, 'เปิดแอปโทรศัพท์ แล้วกด 1441 เพื่อโทรออก');
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) controller.dismissEnded();
      },
      child: AfterCallScreen(
        callerNumber: ended.callerPhone,
        reasons: reasonLabels(ended.tactics),
        trustedContactName: ended.contactName,
        onCallHotline1441: () => _callHotline(context),
        onBackHome: controller.dismissEnded,
      ),
    );
  }
}

/// Shows the 3 main tabs only while there is no call (F1 in docs/tasks/F-Todo.md).
class _IdleShell extends StatelessWidget {
  const _IdleShell({
    required this.controller,
    required this.tabIndex,
    required this.themeMode,
    required this.onThemeModeChanged,
    required this.onTabSelected,
    required this.consentGranted,
    this.onLogout,
  });

  final CallController controller;
  final int tabIndex;
  final bool consentGranted;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final ValueChanged<int> onTabSelected;
  final Future<void> Function()? onLogout;

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 200);
    return Scaffold(
      body: AnimatedSwitcher(
        duration: duration,
        child: KeyedSubtree(
          key: ValueKey(tabIndex),
          child: switch (tabIndex) {
            0 => HomeScreen(
              controller: controller,
              onOpenContacts: () => onTabSelected(1),
              onOpenOutage: () => openOutagePage(context, controller),
            ),
            1 => ContactsScreen(controller: controller, onTabSelected: onTabSelected),
            _ => SettingsScreen(
              themeMode: themeMode,
              onThemeModeChanged: onThemeModeChanged,
              onLogout: onLogout,
              onOpenPage: (page) => openSettingsPage(
                context,
                page,
                consentGranted: consentGranted,
                onManageContacts: () => onTabSelected(1),
              ),
            ),
          },
        ),
      ),
      bottomNavigationBar: AppBottomBar(selectedIndex: tabIndex, onDestinationSelected: onTabSelected),
    );
  }
}

/// Shared 3-tab bottom navigation bar so pushed contact forms can keep it visible.
class AppBottomBar extends StatelessWidget {
  const AppBottomBar({super.key, required this.selectedIndex, required this.onDestinationSelected});

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: NavigationBar(
        backgroundColor: colors.surface,
        indicatorColor: colors.info,
        selectedIndex: selectedIndex,
        onDestinationSelected: onDestinationSelected,
        destinations: const [
          NavigationDestination(icon: Icon(LucideIcons.house), label: 'หน้าหลัก'),
          NavigationDestination(icon: Icon(LucideIcons.users), label: 'คนที่ไว้ใจ'),
          NavigationDestination(icon: Icon(LucideIcons.settings), label: 'ตั้งค่า'),
        ],
      ),
    );
  }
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
    if (controller.warning && controller.call?.risk == Risk.critical) return EmergencyScreen(controller);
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
          if (controller.canGetHelp)
            TextButton.icon(
              onPressed: controller.requestHelp,
              icon: const Icon(LucideIcons.lifeBuoy, size: 20),
              label: const Text('ขอความช่วยเหลือ'),
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 56),
                foregroundColor: colors.action,
                textStyle: Theme.of(context).textTheme.labelLarge,
              ),
            ),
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

/// D2 in docs/UI_DESIGN_BRIEF.md. It never calls anyone by itself: only the user's tap starts help.
class EmergencyScreen extends StatelessWidget {
  const EmergencyScreen(this.controller, {super.key});

  final CallController controller;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context), text = Theme.of(context).textTheme;
    final name = controller.contactName;
    final canHelp = controller.canGetHelp && name != null;
    return _Page(
      actions: [
        if (canHelp)
          _WideButton(
            icon: LucideIcons.phoneForwarded,
            label: 'ออกจากสายและโทรหา$name',
            fill: AppColors.criticalBorder,
            ink: const Color(0xFFFFFFFF),
            onPressed: controller.requestHelp,
          ),
        _WideButton(
          icon: LucideIcons.phoneOff,
          label: 'วางสาย',
          fill: colors.hangUp,
          ink: colors.onHangUp,
          onPressed: controller.hangUp,
        ),
      ],
      children: [
        CircleAvatar(
          radius: 43,
          backgroundColor: colors.criticalFill,
          child: Icon(LucideIcons.octagonAlert, size: 40, color: colors.critical),
        ),
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(
            'หยุดก่อน สายนี้อาจอันตราย',
            textAlign: TextAlign.center,
            style: text.headlineLarge!.copyWith(color: colors.critical),
          ),
        ),
        Text('อาจมีคนกำลังหลอกคุณ', textAlign: TextAlign.center, style: text.bodyLarge),
        if (controller.tactics.contains('impersonate_relative'))
          Text(
            'วางสาย แล้วโทรกลับเบอร์ที่คุณบันทึกไว้',
            textAlign: TextAlign.center,
            style: text.bodyLarge!.copyWith(fontWeight: FontWeight.w600),
          ),
        if (!canHelp) Text('ยังไม่ได้เพิ่มคนที่ไว้ใจ', textAlign: TextAlign.center, style: text.bodyMedium),
        TextButton(
          onPressed: controller.dismissWarning,
          style: _quietLink(context, colors.action),
          child: const Text('ฉันปลอดภัย คุยต่อ'),
        ),
        _Hotline(controller),
      ],
    );
  }
}

ButtonStyle _quietLink(BuildContext context, Color ink) => TextButton.styleFrom(
  minimumSize: const Size(48, 56),
  foregroundColor: ink,
  textStyle: Theme.of(context).textTheme.labelLarge!.copyWith(decoration: TextDecoration.underline),
);

/// Opens the phone's own dialer with the number typed in. The user presses call, never the app.
/// 191 is offered only when help could not be reached (D4); the first warning (D2) offers 1441 alone.
class _Hotline extends StatelessWidget {
  const _Hotline(this.controller, {this.police = false});

  final CallController controller;
  final bool police;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context), text = Theme.of(context).textTheme;
    Widget button(String label, String number) => OutlinedButton.icon(
      onPressed: () => controller.callHotline(number),
      icon: const Icon(LucideIcons.phoneOutgoing, size: 20),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        foregroundColor: colors.action,
        side: BorderSide(color: colors.action),
        textStyle: text.labelLarge,
      ),
    );
    return Column(
      spacing: 8,
      children: [
        button('โทรสายด่วน 1441', '1441'),
        if (police) button('โทร 191 (ตำรวจ)', '191'),
        Text('เปิดแป้นโทรของเครื่อง คุณกดโทรเอง', textAlign: TextAlign.center, style: text.bodyMedium),
      ],
    );
  }
}

/// D3 and D4 in docs/UI_DESIGN_BRIEF.md, without the countdown (calling a contact by itself is off) and
/// without a spoken briefing, which does not exist yet.
class HelpScreen extends StatelessWidget {
  const HelpScreen(this.controller, {super.key});

  final CallController controller;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final name = controller.contactName ?? 'คนที่ไว้ใจ';
    final help = controller.help, status = help?.status;
    final talking = status == HelpStatus.connected && controller.talkingSince != null;
    final failed = status == HelpStatus.failed;
    final (icon, title, detail) = switch ((status, controller.helpUnreachable)) {
      (null, true) => (LucideIcons.wifiOff, 'ยังส่งคำขอไม่สำเร็จ', 'คุณออกจากสายเดิมแล้ว กดลองอีกครั้ง'),
      (null, _) || (HelpStatus.isolating, _) => (LucideIcons.loader, 'กำลังแยกสายเดิมออก', 'รอสักครู่'),
      (HelpStatus.calling, _) => (LucideIcons.phoneCall, 'กำลังโทรหา$name', 'คนในสายเดิมไม่ได้ยินคุณแล้ว'),
      (HelpStatus.briefing, _) => (
        LucideIcons.phoneCall,
        '$nameรับสายแล้ว กำลังรอกด 1',
        'คนในสายเดิมไม่ได้ยินคุณแล้ว',
      ),
      (HelpStatus.connected, _) when talking => (
        LucideIcons.phoneCall,
        'คุณกำลังคุยกับ$name',
        'คนในสายเดิมไม่ได้ยินคุณแล้ว',
      ),
      (HelpStatus.connected, _) => (
        LucideIcons.loader,
        'กำลังเชื่อมต่อกับ$name',
        'คนในสายเดิมไม่ได้ยินคุณแล้ว',
      ),
      (HelpStatus.failed, _) => (
        LucideIcons.phoneOff,
        'ยังติดต่อคนที่ไว้ใจไม่ได้',
        'คนในสายเดิมไม่ได้ยินคุณแล้ว',
      ),
      _ => (LucideIcons.info, 'สายช่วยเหลือจบแล้ว', ''),
    };
    return _Page(
      actions: [
        if (failed || status == null && controller.helpUnreachable)
          _WideButton(
            icon: LucideIcons.refreshCw,
            label: 'ลองอีกครั้ง',
            fill: colors.primary,
            ink: colors.onPrimary,
            onPressed: controller.requestHelp,
          ),
        _WideButton(
          icon: LucideIcons.phoneOff,
          label: 'วางสาย',
          fill: colors.hangUp,
          ink: colors.onHangUp,
          onPressed: controller.hangUp,
        ),
      ],
      children: [
        _Avatar(icon),
        _Title(title),
        if (talking) _Elapsed(controller.talkingSince!),
        if (detail.isNotEmpty)
          _StatusCard(icon: LucideIcons.info, title: detail, detail: _hint(status), warning: failed),
        if (failed) _Hotline(controller, police: true),
        if (talking)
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
    );
  }

  static String _hint(HelpStatus? status) => switch (status) {
    HelpStatus.failed => 'ถ้ายังกังวล ให้วางสายนี้ได้เลย',
    HelpStatus.calling || HelpStatus.briefing => 'ถ้าไม่มีใครรับ ระบบจะโทรหาคนถัดไป',
    _ => 'อย่าโอนเงินหรือให้ข้อมูลกับสายเดิม',
  };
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
