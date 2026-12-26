import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'call_api.dart';
import 'call_controller.dart';
import 'screens.dart';
import 'theme.dart';

/// B1 in docs/UI_DESIGN_BRIEF.md. Shows active protection only when online and confirmed by the backend.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.controller, required this.onOpenContacts});

  final CallController controller;
  final VoidCallback onOpenContacts;

  @override
  Widget build(BuildContext context) {
    final online = controller.online;
    final protection = controller.protection;
    final status = online ? protection?.status : null;
    final issues = protection?.issues ?? const <String>[];
    final contacts = controller.homeContacts;
    final firstContact = contacts?.where((c) => c.priority == 1).firstOrNull;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 32, 20, 24),
              child: Column(
                spacing: 16,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _ProtectionCard(status: status, issues: issues, onOpenContacts: onOpenContacts),
                  if (!online) const _OfflineCard(),
                  if (controller.notice case final notice?) CallNoticeCard(notice),
                  _FirstContactCard(
                    contact: firstContact,
                    loading: contacts == null && !controller.homeContactsError,
                    error: controller.homeContactsError,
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

class _ProtectionCard extends StatelessWidget {
  const _ProtectionCard({required this.status, required this.issues, required this.onOpenContacts});

  final ProtectionStatus? status;
  final List<String> issues;
  final VoidCallback onOpenContacts;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;

    final (icon, title, detail, fg, bg) = switch (status) {
      ProtectionStatus.active => (
        LucideIcons.shieldCheck,
        'คุณได้รับการปกป้อง',
        'ระบบกำลังช่วยดูแลสายเรียกเข้าของคุณ',
        colors.safe,
        colors.safeFill,
      ),
      ProtectionStatus.setupIncomplete => (
        LucideIcons.shieldOff,
        'ยังไม่ได้เปิดการป้องกัน',
        'ตั้งค่าให้ครบก่อนเริ่มใช้งาน',
        colors.medium,
        colors.mediumFill,
      ),
      _ => (
        LucideIcons.shieldAlert,
        'ตอนนี้เราปกป้องคุณไม่ได้',
        'กรุณารอสักครู่หรือตรวจสอบการเชื่อมต่อ',
        colors.critical,
        colors.criticalFill,
      ),
    };

    return Semantics(
      container: true,
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: bg,
          border: Border.all(color: colors.border),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          spacing: 10,
          children: [
            Icon(icon, size: 40, color: fg),
            Text(
              title,
              textAlign: TextAlign.center,
              style: text.headlineLarge!.copyWith(color: fg),
            ),
            Text(detail, textAlign: TextAlign.center, style: text.bodyLarge),
            if (status == ProtectionStatus.setupIncomplete && issues.isNotEmpty) ...[
              const SizedBox(height: 4),
              for (final issue in issues)
                Text('• ${_issueLabel(issue)}', textAlign: TextAlign.center, style: text.bodyLarge),
              if (issues.contains('no_trusted_contact'))
                FilledButton.icon(
                  onPressed: onOpenContacts,
                  icon: const Icon(LucideIcons.userPlus, size: 20),
                  label: const Text('เพิ่มคนที่ไว้ใจ'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                    backgroundColor: colors.primary,
                    foregroundColor: colors.onPrimary,
                    textStyle: text.labelLarge,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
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

class _OfflineCard extends StatelessWidget {
  const _OfflineCard();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colors.mediumFill,
          border: Border.all(color: colors.border),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          spacing: 4,
          children: [
            Icon(LucideIcons.wifiOff, size: 24, color: colors.medium),
            Text(
              'ตอนนี้รับสายไม่ได้',
              textAlign: TextAlign.center,
              style: text.titleLarge!.copyWith(color: colors.medium),
            ),
            Text('กำลังลองเชื่อมต่อใหม่', textAlign: TextAlign.center, style: text.bodyLarge),
          ],
        ),
      ),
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
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        spacing: 8,
        children: [
          Icon(
            error ? LucideIcons.circleAlert : LucideIcons.users,
            size: 24,
            color: error ? colors.critical : colors.action,
          ),
          Text('คนที่จะโทรหาคนแรก', textAlign: TextAlign.center, style: text.titleLarge),
          if (error) ...[
            Text(
              'อ่านรายชื่อไม่ได้',
              textAlign: TextAlign.center,
              style: text.bodyLarge!.copyWith(color: colors.critical),
            ),
            Text(
              'กรุณารอสักครู่หรือตรวจสอบการเชื่อมต่อ',
              textAlign: TextAlign.center,
              style: text.bodyMedium,
            ),
          ] else if (loading)
            Text('กำลังโหลดรายชื่อ...', textAlign: TextAlign.center, style: text.bodyMedium)
          else if (contact case final c?)
            Text(
              c.relationship.isEmpty ? c.name : '${c.name} (${c.relationship})',
              textAlign: TextAlign.center,
              style: text.bodyLarge,
            )
          else ...[
            Text('ยังไม่มีคนที่ไว้ใจ', textAlign: TextAlign.center, style: text.bodyMedium),
            TextButton(
              onPressed: onOpenContacts,
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 56),
                foregroundColor: colors.action,
                textStyle: text.labelLarge,
              ),
              child: const Text('ไปหน้าคนที่ไว้ใจ'),
            ),
          ],
        ],
      ),
    );
  }
}
