import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'call_api.dart';
import 'call_controller.dart';
import 'screen_parts.dart';
import 'theme.dart';

/// B1 in docs/UI_DESIGN_BRIEF.md. Shows active protection only when online and confirmed by the backend.
class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.controller,
    required this.onOpenContacts,
    required this.onOpenOutage,
  });

  final CallController controller;
  final VoidCallback onOpenContacts;
  final VoidCallback onOpenOutage;

  @override
  Widget build(BuildContext context) {
    final checked = controller.checked;
    final online = controller.online;
    final protection = controller.protection;
    final status = online ? protection?.status : null;
    final issues = protection?.issues ?? const <String>[];
    final mode = online ? protection?.mode : null;
    final contacts = controller.homeContacts;
    final firstContact = contacts?.where((c) => c.priority == 1).firstOrNull ?? contacts?.firstOrNull;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
              child: Column(
                spacing: 16,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    spacing: 10,
                    children: [
                      Image.asset(
                        isDark ? 'assets/images/logo_dark.png' : 'assets/images/logo.png',
                        width: 28,
                        height: 32,
                        semanticLabel: 'โลโก้ BreakScamWakeUp',
                      ),
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text.rich(
                            TextSpan(
                              style: text.titleLarge!.copyWith(fontSize: 21, fontWeight: FontWeight.w600),
                              children: [
                                TextSpan(
                                  text: 'BreakScam',
                                  style: TextStyle(color: colors.text),
                                ),
                                TextSpan(
                                  text: 'WakeUp',
                                  style: TextStyle(color: colors.action),
                                ),
                              ],
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (!checked)
                    const _LoadingCard()
                  else if (!online)
                    _ProtectionCard(
                      status: null,
                      issues: const [],
                      offline: true,
                      onOpenContacts: null,
                      onOpenOutage: onOpenOutage,
                    )
                  else
                    _ProtectionCard(
                      status: status,
                      issues: issues,
                      offline: false,
                      onOpenContacts: onOpenContacts,
                    ),
                  if (checked && online && mode != null) _ModeRow(mode: mode),
                  _FirstContactCard(
                    contact: firstContact,
                    loading: (!checked || online) && contacts == null && !controller.homeContactsError,
                    error: checked && (!online || controller.homeContactsError),
                    onOpenContacts: onOpenContacts,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LoadingCard extends StatelessWidget {
  const _LoadingCard();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: colors.surface,
          border: Border.all(color: colors.border),
          borderRadius: BorderRadius.circular(28),
        ),
        child: Column(
          spacing: 12,
          children: [
            Icon(LucideIcons.loader, size: 40, color: colors.action),
            Text(
              'กำลังเชื่อมต่อ...',
              textAlign: TextAlign.center,
              style: text.headlineLarge!.copyWith(color: colors.text),
            ),
            Text('กำลังตรวจสอบสถานะการป้องกัน', textAlign: TextAlign.center, style: text.bodyMedium),
          ],
        ),
      ),
    );
  }
}

class _ProtectionCard extends StatelessWidget {
  const _ProtectionCard({
    required this.status,
    required this.issues,
    required this.offline,
    required this.onOpenContacts,
    this.onOpenOutage,
  });

  final ProtectionStatus? status;
  final List<String> issues;
  final bool offline;
  final VoidCallback? onOpenContacts;
  final VoidCallback? onOpenOutage;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;

    final (icon, title, detail, fg, bg) = offline
        ? (
            LucideIcons.cloudOff,
            'ตอนนี้เราปกป้องคุณไม่ได้',
            'เชื่อมต่อไม่ได้ อาจพลาดสายเข้า',
            colors.medium,
            colors.mediumFill,
          )
        : switch (status) {
            ProtectionStatus.active => (
              LucideIcons.shieldCheck,
              'คุณได้รับการปกป้อง',
              'ระบบกำลังช่วยดูแลสายเรียกเข้าของคุณ',
              colors.safe,
              colors.safeFill,
            ),
            ProtectionStatus.setupIncomplete => (
              LucideIcons.listChecks,
              'ยังไม่ได้เปิดการป้องกัน',
              'ตั้งค่าให้ครบก่อนเริ่มใช้งาน',
              colors.medium,
              colors.mediumFill,
            ),
            _ => (
              LucideIcons.cloudOff,
              'ตอนนี้เราปกป้องคุณไม่ได้',
              'เชื่อมต่อไม่ได้ อาจพลาดสายเข้า',
              colors.medium,
              colors.mediumFill,
            ),
          };

    return Semantics(
      container: true,
      liveRegion: offline,
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: bg,
          border: Border.all(color: colors.border),
          borderRadius: BorderRadius.circular(28),
        ),
        child: Column(
          spacing: 10,
          children: [
            Icon(icon, size: 44, color: fg),
            Text(
              title,
              textAlign: TextAlign.center,
              style: text.headlineLarge!.copyWith(color: colors.text),
            ),
            Text(
              detail,
              textAlign: TextAlign.center,
              style: text.bodyLarge!.copyWith(color: colors.textMuted),
            ),
            if (onOpenOutage != null)
              SecondaryButton(label: 'ดูวิธีแก้ไข', icon: LucideIcons.info, onPressed: onOpenOutage),
            if (!offline && status == ProtectionStatus.setupIncomplete && issues.isNotEmpty) ...[
              const SizedBox(height: 4),
              for (final issue in issues)
                Text('• ${_issueLabel(issue)}', textAlign: TextAlign.center, style: text.bodyLarge),
              if (issues.contains('no_trusted_contact') && onOpenContacts != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: onOpenContacts,
                      icon: const Icon(LucideIcons.userPlus, size: 20),
                      label: const Text('เพิ่มคนที่ไว้ใจ'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(60),
                        backgroundColor: colors.primary,
                        foregroundColor: colors.onPrimary,
                        textStyle: text.labelLarge,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
                      ),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  static String _issueLabel(String code) => switch (code) {
    'consent_missing' => 'ยังไม่ได้ยอมรับเงื่อนไข',
    'forwarding_unverified' => 'ยังไม่ได้ตั้งการโอนสาย',
    'push_unavailable' => 'การแจ้งเตือนยังไม่พร้อมใช้งาน',
    'app_offline' => 'แอปยังไม่ได้เชื่อมต่อ',
    'analysis_unavailable' => 'บริการช่วยวิเคราะห์ยังไม่พร้อม',
    'no_trusted_contact' => 'ยังไม่มีคนที่ไว้ใจ',
    _ => 'ยังมีขั้นตอนที่ต้องตั้งค่า',
  };
}

class _ModeRow extends StatelessWidget {
  const _ModeRow({required this.mode});

  final ProtectionMode mode;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final label = mode == ProtectionMode.automatic ? 'อัตโนมัติ' : 'เลือกเอง';
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 8,
      children: [
        Icon(LucideIcons.shield, size: 18, color: colors.textMuted),
        Flexible(
          child: Text('รูปแบบการป้องกัน • $label', textAlign: TextAlign.center, style: text.bodyMedium),
        ),
      ],
    );
  }
}

class _FirstContactCard extends StatelessWidget {
  const _FirstContactCard({
    required this.contact,
    required this.loading,
    required this.error,
    required this.onOpenContacts,
  });

  final Contact? contact;
  final bool loading;
  final bool error;
  final VoidCallback onOpenContacts;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final initial = switch (contact?.name.trim()) {
      final n? when n.isNotEmpty => n.characters.first,
      _ => null,
    };

    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: colors.border),
      ),
      child: InkWell(
        onTap: onOpenContacts,
        borderRadius: BorderRadius.circular(22),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            spacing: 14,
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: error ? colors.criticalFill : colors.info,
                foregroundColor: error ? colors.critical : colors.action,
                child: initial != null && !error
                    ? Text(initial, style: text.titleLarge!.copyWith(color: colors.action))
                    : Icon(
                        error ? LucideIcons.circleAlert : LucideIcons.users,
                        size: 22,
                        color: error ? colors.critical : colors.action,
                      ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text('คนที่จะโทรหาคนแรก', style: text.bodySmall!.copyWith(fontSize: 15)),
                    if (contact case final c?)
                      Text(
                        c.relationship.isEmpty ? c.name : '${c.name} (${c.relationship})',
                        style: text.titleMedium!.copyWith(color: colors.text),
                      )
                    else if (error)
                      Text('อ่านรายชื่อไม่ได้', style: text.titleMedium!.copyWith(color: colors.critical))
                    else if (loading)
                      Text('กำลังโหลดรายชื่อ...', style: text.bodyMedium)
                    else
                      Text('ยังไม่มีคนที่ไว้ใจ', style: text.bodyMedium),
                  ],
                ),
              ),
              Icon(LucideIcons.chevronRight, size: 22, color: colors.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}
