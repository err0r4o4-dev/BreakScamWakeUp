import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'screen_parts.dart';
import 'theme.dart';

/// Permission status supplied by the caller (no real OS permission requests).
/// [unknown] means that nobody checked, so the screens must not say either way.
enum PermissionStatusView { notGranted, granted, denied, unknown }

/// Values of the 3 separate consent checkboxes in A4-01.
class ConsentChoices {
  const ConsentChoices({this.analyzeCalls = false, this.noAudioOrHistory = false, this.callerNotice = false});

  final bool analyzeCalls;
  final bool noAudioOrHistory;
  final bool callerNotice;

  ConsentChoices copyWith({bool? analyzeCalls, bool? noAudioOrHistory, bool? callerNotice}) {
    return ConsentChoices(
      analyzeCalls: analyzeCalls ?? this.analyzeCalls,
      noAudioOrHistory: noAudioOrHistory ?? this.noAudioOrHistory,
      callerNotice: callerNotice ?? this.callerNotice,
    );
  }
}

/// Which view inside A4 to render.
enum ConsentStep { consents, permissions }

/// A4: Consent and permission screen (PF4).
///
/// All 3 consents start unchecked and are emitted via [onContinue]. Permission
/// statuses are passed in from outside; this widget never requests permissions.
class ConsentScreen extends StatefulWidget {
  const ConsentScreen({
    super.key,
    required this.onContinue,
    required this.onRequestMicrophone,
    required this.onRequestNotifications,
    required this.onRequestContacts,
    required this.onOpenSettings,
    required this.onDoLater,
    this.onNext,
    this.microphoneStatus = PermissionStatusView.notGranted,
    this.notificationsStatus = PermissionStatusView.notGranted,
    this.contactsStatus = PermissionStatusView.notGranted,
    this.initialStep = ConsentStep.consents,
    this.initialChoices = const ConsentChoices(),
  });

  final ValueChanged<ConsentChoices> onContinue;
  final VoidCallback onRequestMicrophone;
  final VoidCallback onRequestNotifications;
  final VoidCallback onRequestContacts;
  final VoidCallback onOpenSettings;
  final VoidCallback onDoLater;
  final VoidCallback? onNext;
  final PermissionStatusView microphoneStatus;
  final PermissionStatusView notificationsStatus;
  final PermissionStatusView contactsStatus;
  final ConsentStep initialStep;
  final ConsentChoices initialChoices;

  @override
  State<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends State<ConsentScreen> {
  late ConsentStep _step;
  late ConsentChoices _choices;

  @override
  void initState() {
    super.initState();
    _step = widget.initialStep;
    _choices = widget.initialChoices;
  }

  void _handleConsentContinue() {
    // Project owner has not yet decided whether refusing AI analysis blocks
    // progress; until confirmed, allow continuing while emitting exact choices.
    widget.onContinue(_choices);
    setState(() => _step = ConsentStep.permissions);
  }

  @override
  Widget build(BuildContext context) {
    return switch (_step) {
      ConsentStep.consents => _ConsentsView(
        choices: _choices,
        onChanged: (next) => setState(() => _choices = next),
        onContinue: _handleConsentContinue,
      ),
      ConsentStep.permissions => _PermissionsView(
        microphoneStatus: widget.microphoneStatus,
        notificationsStatus: widget.notificationsStatus,
        contactsStatus: widget.contactsStatus,
        onRequestMicrophone: widget.onRequestMicrophone,
        onRequestNotifications: widget.onRequestNotifications,
        onRequestContacts: widget.onRequestContacts,
        onOpenSettings: widget.onOpenSettings,
        onDoLater: widget.onDoLater,
        onNext: widget.onNext,
        onBack: () => setState(() => _step = ConsentStep.consents),
      ),
    };
  }
}

class _ConsentsView extends StatelessWidget {
  const _ConsentsView({required this.choices, required this.onChanged, required this.onContinue});

  final ConsentChoices choices;
  final ValueChanged<ConsentChoices> onChanged;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return ScreenPage(
      actions: [PrimaryButton(label: 'ดำเนินการต่อ', icon: LucideIcons.arrowRight, onPressed: onContinue)],
      children: [
        Semantics(header: true, child: Text('ความยินยอมก่อนใช้งาน', style: text.headlineLarge)),
        Text(
          'AI จะช่วยวิเคราะห์เสียงของสายที่โอนเข้าระบบ ไม่เก็บไฟล์เสียง และคุณหยุดได้ทุกเมื่อ',
          style: text.bodyLarge,
        ),
        _ConsentTile(
          value: choices.analyzeCalls,
          title: 'ยินยอมให้ AI วิเคราะห์เสียงสายโทรศัพท์',
          detail: 'เพื่อช่วยสังเกตพฤติกรรมที่อาจเป็นการหลอกลวงระหว่างคุย',
          onChanged: (v) => onChanged(choices.copyWith(analyzeCalls: v)),
        ),
        _ConsentTile(
          value: choices.noAudioOrHistory,
          title: 'เข้าใจว่าแอปไม่เก็บไฟล์เสียงและไม่เก็บประวัติสาย',
          detail: 'ข้อมูลของสายจะไม่ถูกเก็บไว้หลังวางสาย',
          onChanged: (v) => onChanged(choices.copyWith(noAudioOrHistory: v)),
        ),
        _ConsentTile(
          value: choices.callerNotice,
          title: 'เข้าใจว่าต้นสายจะมีเสียงแจ้งการวิเคราะห์',
          detail: 'คู่สนทนาจะได้ยินข้อความแจ้งก่อนเริ่มคุย',
          onChanged: (v) => onChanged(choices.copyWith(callerNotice: v)),
        ),
      ],
    );
  }
}

class _ConsentTile extends StatelessWidget {
  const _ConsentTile({
    required this.value,
    required this.title,
    required this.detail,
    required this.onChanged,
  });

  final bool value;
  final String title;
  final String detail;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;

    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: value ? colors.primary : colors.border, width: value ? 1.5 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              ExcludeSemantics(
                child: Checkbox(
                  value: value,
                  onChanged: (next) => onChanged(next ?? false),
                  side: BorderSide(color: colors.outline, width: 1.5),
                  activeColor: colors.primary,
                  checkColor: colors.onPrimary,
                ),
              ),
              Expanded(
                child: Semantics(
                  checked: value,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(title, style: text.titleLarge),
                      Text(detail, style: text.bodyMedium),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PermissionsView extends StatelessWidget {
  const _PermissionsView({
    required this.microphoneStatus,
    required this.notificationsStatus,
    required this.contactsStatus,
    required this.onRequestMicrophone,
    required this.onRequestNotifications,
    required this.onRequestContacts,
    required this.onOpenSettings,
    required this.onDoLater,
    this.onNext,
    required this.onBack,
  });

  final PermissionStatusView microphoneStatus;
  final PermissionStatusView notificationsStatus;
  final PermissionStatusView contactsStatus;
  final VoidCallback onRequestMicrophone;
  final VoidCallback onRequestNotifications;
  final VoidCallback onRequestContacts;
  final VoidCallback onOpenSettings;
  final VoidCallback onDoLater;
  final VoidCallback? onNext;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final micDenied = microphoneStatus == PermissionStatusView.denied;
    final canGoOn =
        microphoneStatus == PermissionStatusView.granted || microphoneStatus == PermissionStatusView.unknown;

    return ScreenPage(
      actions: [
        if (canGoOn) PrimaryButton(label: 'ถัดไป', icon: LucideIcons.arrowRight, onPressed: onNext),
        if (micDenied)
          PrimaryButton(label: 'ไปตั้งค่าเครื่อง', icon: LucideIcons.settings, onPressed: onOpenSettings),
        QuietTextButton(label: 'ทำทีหลัง', onPressed: onDoLater),
      ],
      children: [
        Semantics(header: true, child: Text('อนุญาตสิทธิ์ที่จำเป็น', style: text.headlineLarge)),
        Text(
          'แต่ละสิทธิ์ใช้เฉพาะหน้าที่ของมัน คุณเปลี่ยนกลับได้ทุกเมื่อในตั้งค่าเครื่อง',
          style: text.bodyLarge,
        ),
        _PermissionCard(
          icon: LucideIcons.mic,
          title: 'ไมโครโฟน',
          detail: 'ใช้สำหรับคุยโทรศัพท์ในแอป',
          status: microphoneStatus,
          deniedImpact: 'ถ้าไม่อนุญาต คุณจะยังรับสายและพูดคุยในแอปไม่ได้',
          unknownNote: 'แอปจะขอสิทธิ์นี้เมื่อคุณรับสายครั้งแรก',
          onRequest: onRequestMicrophone,
          onOpenSettings: onOpenSettings,
        ),
        _PermissionCard(
          icon: LucideIcons.bell,
          title: 'การแจ้งเตือน',
          detail: 'เพื่อให้เครื่องแจ้งเตือนเมื่อมีสายเข้าหรือพบความเสี่ยง',
          status: notificationsStatus,
          deniedImpact: 'ถ้าไม่อนุญาต อาจไม่เห็นสายเรียกเข้าหรือคำเตือนทันที',
          unknownNote: 'แอปขอสิทธิ์นี้ตอนเปิดแอป ดูได้ในตั้งค่าเครื่อง',
          onRequest: onRequestNotifications,
          onOpenSettings: onOpenSettings,
        ),
        _PermissionCard(
          icon: LucideIcons.users,
          title: 'รายชื่อ (ไม่บังคับ)',
          detail: 'เพื่อช่วยแสดงชื่อคนที่คุณรู้จักเมื่อมีสายเข้า',
          status: contactsStatus,
          deniedImpact: 'ยังใช้งานต่อได้ แต่จะเห็นเฉพาะเบอร์โทรเมื่อมีสายเข้า',
          unknownNote: 'เวอร์ชันนี้ยังไม่ใช้รายชื่อในเครื่อง',
          onRequest: onRequestContacts,
          onOpenSettings: onOpenSettings,
        ),
        SecondaryButton(label: 'กลับไปดูความยินยอม', icon: LucideIcons.arrowLeft, onPressed: onBack),
      ],
    );
  }
}

class _PermissionCard extends StatelessWidget {
  const _PermissionCard({
    required this.icon,
    required this.title,
    required this.detail,
    required this.status,
    required this.deniedImpact,
    required this.unknownNote,
    required this.onRequest,
    required this.onOpenSettings,
  });

  final IconData icon;
  final String title;
  final String detail;
  final PermissionStatusView status;
  final String deniedImpact;
  final String unknownNote;
  final VoidCallback onRequest;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;

    final (badgeIcon, badgeLabel, badgeInk, badgeFill) = switch (status) {
      PermissionStatusView.notGranted => (
        LucideIcons.circleDashed,
        'ยังไม่อนุญาต',
        colors.medium,
        colors.mediumFill,
      ),
      PermissionStatusView.granted => (LucideIcons.circleCheck, 'อนุญาตแล้ว', colors.safe, colors.safeFill),
      PermissionStatusView.denied => (LucideIcons.circleX, 'ถูกปฏิเสธ', colors.high, colors.highFill),
      PermissionStatusView.unknown => (LucideIcons.info, unknownNote, colors.action, colors.info),
    };

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            spacing: 12,
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: colors.info,
                child: Icon(icon, size: 22, color: colors.action),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(title, style: text.titleLarge),
                    Text(detail, style: text.bodyMedium),
                  ],
                ),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(color: badgeFill, borderRadius: BorderRadius.circular(12)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  Icon(badgeIcon, size: 18, color: badgeInk),
                  Flexible(
                    child: Text(badgeLabel, style: text.bodyLarge?.copyWith(color: badgeInk)),
                  ),
                ],
              ),
            ),
          ),
          if (status == PermissionStatusView.denied) ...[
            Text(deniedImpact, style: text.bodyMedium),
            SecondaryButton(
              label: 'เปิดตั้งค่าเครื่อง',
              icon: LucideIcons.settings,
              onPressed: onOpenSettings,
            ),
          ] else if (status == PermissionStatusView.notGranted)
            SecondaryButton(label: 'อนุญาต$title', onPressed: onRequest),
        ],
      ),
    );
  }
}
