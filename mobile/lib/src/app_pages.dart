import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'about_screen.dart';
import 'bypass_screen.dart';
import 'call_api.dart';
import 'call_controller.dart';
import 'consent_screen.dart';
import 'first_contact_screen.dart';
import 'forwarding_screen.dart';
import 'forwarding_status_screen.dart';
import 'outage_screen.dart';
import 'privacy_screen.dart';
import 'support_screen.dart';
import 'theme.dart';

/// Pages opened from the settings tab.
enum SettingsPage { forwardingSetup, forwarding, bypass, privacy, support, about }

/// The setup after sign-in, in the order of section 7 of docs/UI_DESIGN_BRIEF.md.
enum SetupStep { consent, forwarding, contact, done }

/// Pages above the home screen. CallApp closes all of them when a call arrives.
Future<void> _push(BuildContext context, WidgetBuilder builder) {
  final still = MediaQuery.disableAnimationsOf(context);
  return Navigator.of(context).push<void>(
    PageRouteBuilder<void>(
      transitionDuration: still ? Duration.zero : const Duration(milliseconds: 200),
      reverseTransitionDuration: still ? Duration.zero : const Duration(milliseconds: 150),
      pageBuilder: (context, _, _) => builder(context),
      transitionsBuilder: (_, animation, _, child) => still
          ? child
          : FadeTransition(
              opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
              child: child,
            ),
    ),
  );
}

/// A dialog, because a snack bar would cover the buttons at the bottom of these pages.
Future<void> showNote(BuildContext context, String title, [String? detail]) {
  final colors = AppColors.of(context), text = Theme.of(context).textTheme;
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: colors.surface,
      scrollable: true,
      title: Text(title, style: text.titleLarge),
      content: detail == null ? null : Text(detail, style: text.bodyLarge),
      actions: [
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: colors.primary, foregroundColor: colors.onPrimary),
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('เข้าใจแล้ว'),
        ),
      ],
    ),
  );
}

// The backend has no forwarding endpoints yet, so there is no code to show and no test to run.
void _testUnavailable(BuildContext context) => showNote(context, 'เวอร์ชันนี้ยังทดสอบการโอนสายไม่ได้');

void _dialByHand(BuildContext context) => showNote(context, 'เปิดแอปโทรศัพท์ แล้วกดรหัสนี้เพื่อโทรออก');

Future<void> _copy(BuildContext context, String code) async {
  await Clipboard.setData(ClipboardData(text: code));
  if (context.mounted) await showNote(context, 'คัดลอกแล้ว');
}

void openSettingsPage(
  BuildContext context,
  SettingsPage page, {
  required bool consentGranted,
  required VoidCallback onManageContacts,
}) {
  void back(BuildContext context) => Navigator.of(context).pop();

  void openForwarding(BuildContext context, {bool disableGuide = false}) => _push(
    context,
    (context) => ForwardingStatusScreen(
      state: ForwardingState.notSet,
      initialShowDisableGuide: disableGuide,
      onRunTest: () => _testUnavailable(context),
      onCopyCancelCode: (code) => _copy(context, code),
      onOpenCancelForwarding: (_) => _dialByHand(context),
      onBack: () => back(context),
    ),
  );

  void unavailable(BuildContext context) => showNote(context, 'เวอร์ชันนี้ยังทำรายการนี้ไม่ได้');

  switch (page) {
    case SettingsPage.forwardingSetup:
      _push(context, (context) => ForwardingStep(onDone: () => back(context)));
    case SettingsPage.forwarding:
      openForwarding(context);
    case SettingsPage.bypass:
      _push(
        context,
        (context) => BypassScreen(
          entries: const [],
          unavailableNote: 'เวอร์ชันนี้ยังเพิ่มเบอร์ไม่ได้ ทุกสายจึงวิเคราะห์ได้ตามปกติ',
          onRetryLoad: () {},
          onAdd: (_) => unavailable(context),
          onRemove: (_) => unavailable(context),
          onBack: () => back(context),
        ),
      );
    case SettingsPage.privacy:
      _push(
        context,
        (context) => PrivacyScreen(
          microphoneStatus: PermissionStatusView.unknown,
          notificationsStatus: PermissionStatusView.unknown,
          contactsStatus: PermissionStatusView.unknown,
          consentGranted: consentGranted,
          onOpenSettings: () =>
              showNote(context, 'เปิดตั้งค่าเครื่อง แล้วเลือก แอป > BreakScamWakeUp > สิทธิ์'),
          onViewDisableForwarding: () => openForwarding(context, disableGuide: true),
          // Both stay disabled while nobody can confirm that forwarding is off.
          onWithdrawConsent: () => unavailable(context),
          onDeleteAccount: () => unavailable(context),
          onBack: () => back(context),
        ),
      );
    case SettingsPage.support:
      _push(
        context,
        (context) => SupportScreen(
          onCheckForwarding: () => openForwarding(context),
          onHowToEnableAnalysis: () => _showAnalysisSteps(context),
          onManageContacts: () {
            back(context);
            onManageContacts();
          },
          onHowToDisableForwarding: () => openForwarding(context, disableGuide: true),
          onBack: () => back(context),
        ),
      );
    case SettingsPage.about:
      _push(context, (context) => AboutScreen(onBack: () => back(context)));
  }
}

Future<void> _showAnalysisSteps(BuildContext context) => showNote(
  context,
  'วิธีเปิดการวิเคราะห์',
  '1. รับสายในแอปนี้ และอนุญาตให้ใช้ไมโครโฟน\n'
      '2. ระหว่างคุย กดปุ่ม "เริ่มวิเคราะห์"\n'
      '3. เมื่อเห็นคำว่า "AI กำลังฟัง" แปลว่าเริ่มแล้ว',
);

void openOutagePage(BuildContext context, CallController controller) =>
    _push(context, (_) => _OutagePage(controller));

/// F1. Leaves by itself once the app reaches the backend again.
class _OutagePage extends StatefulWidget {
  const _OutagePage(this.controller);

  final CallController controller;

  @override
  State<_OutagePage> createState() => _OutagePageState();
}

class _OutagePageState extends State<_OutagePage> {
  bool _retrying = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_closeWhenOnline);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_closeWhenOnline);
    super.dispose();
  }

  void _closeWhenOnline() {
    // Not current means it is closing already, and another pop would close the page below.
    if (mounted && widget.controller.online && (ModalRoute.of(context)?.isCurrent ?? false)) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _retry() async {
    setState(() => _retrying = true);
    await widget.controller.refresh();
    if (mounted) setState(() => _retrying = false);
  }

  @override
  Widget build(BuildContext context) => OutageScreen(
    // The app cannot tell a missing connection from a backend that is down.
    kind: OutageKind.systemOutage,
    retrying: _retrying,
    onRetry: _retry,
    onBack: () => Navigator.of(context).pop(),
    onCopyCancelCode: (code) => _copy(context, code),
    onOpenCancelForwarding: (_) => _dialByHand(context),
  );
}

/// A4. The choices stay in memory because the backend cannot store consents yet.
class ConsentSetupStep extends StatelessWidget {
  const ConsentSetupStep({super.key, required this.onChoices, required this.onDone});

  final ValueChanged<ConsentChoices> onChoices;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => ConsentScreen(
    onContinue: onChoices,
    microphoneStatus: PermissionStatusView.unknown,
    notificationsStatus: PermissionStatusView.unknown,
    contactsStatus: PermissionStatusView.unknown,
    // No request buttons show while a status is unknown: Android asks at launch and when the first call is answered.
    onRequestMicrophone: () {},
    onRequestNotifications: () {},
    onRequestContacts: () {},
    onOpenSettings: () {},
    onNext: onDone,
    onDoLater: onDone,
  );
}

/// A5.
class ForwardingStep extends StatelessWidget {
  const ForwardingStep({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => ForwardingScreen(
    onCopyCode: (code) => _copy(context, code),
    onOpenForwarding: (_) => _dialByHand(context),
    onRunTest: () => _testUnavailable(context),
    onFinish: onDone,
    onDoLater: onDone,
  );
}

/// A6. CallApp moves on by itself as soon as the account has a contact.
class FirstContactStep extends StatefulWidget {
  const FirstContactStep({super.key, required this.controller, required this.onSkip});

  final CallController controller;
  final VoidCallback onSkip;

  @override
  State<FirstContactStep> createState() => _FirstContactStepState();
}

class _FirstContactStepState extends State<FirstContactStep> {
  bool _saving = false;
  String? _error;

  Future<void> _save(FirstContactDraft draft) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    String? error;
    try {
      await widget.controller.createContact(
        name: draft.name,
        relationship: draft.relation,
        phone: draft.phoneE164,
      );
    } on ContactConflict {
      error = 'เบอร์นี้มีอยู่ในรายชื่อแล้ว กรุณาใช้เบอร์อื่น';
    } on ContactInvalid {
      error = 'ข้อมูลไม่ถูกต้อง กรุณาตรวจสอบชื่อ เบอร์ และความสัมพันธ์';
    } catch (_) {
      error = 'บันทึกไม่สำเร็จ กรุณาลองอีกครั้ง';
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _error = error;
    });
    // Saved, but the list could not be read back, so CallApp does not know yet.
    if (error == null) widget.onSkip();
  }

  @override
  Widget build(BuildContext context) =>
      FirstContactScreen(onSave: _save, onSkip: widget.onSkip, saving: _saving, error: _error);
}
