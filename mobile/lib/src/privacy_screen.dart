import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'consent_screen.dart' show PermissionStatusView;
import 'screen_parts.dart';
import 'theme.dart';

/// Whether call forwarding has been confirmed off before revoking/deleting.
enum ForwardingOffStatus { confirmedOff, stillOn, unknown }

/// External action state for revoking consent or deleting account.
enum PrivacyActionState { idle, working, failed }

/// E5: Privacy, permissions, consent withdrawal, and account deletion (PF12).
///
/// Omits call-history storage and "ลบประวัติทั้งหมด" per ADR-0004.
class PrivacyScreen extends StatefulWidget {
  const PrivacyScreen({
    super.key,
    required this.onOpenSettings,
    required this.onViewDisableForwarding,
    required this.onWithdrawConsent,
    required this.onDeleteAccount,
    this.onBack,
    this.microphoneStatus = PermissionStatusView.notGranted,
    this.notificationsStatus = PermissionStatusView.notGranted,
    this.contactsStatus = PermissionStatusView.notGranted,
    this.consentGranted = false,
    this.forwardingOffStatus = ForwardingOffStatus.unknown,
    this.actionState = PrivacyActionState.idle,
  });

  final PermissionStatusView microphoneStatus;
  final PermissionStatusView notificationsStatus;
  final PermissionStatusView contactsStatus;
  final bool consentGranted;
  final ForwardingOffStatus forwardingOffStatus;
  final PrivacyActionState actionState;
  final VoidCallback onOpenSettings;
  final VoidCallback onViewDisableForwarding;
  final VoidCallback onWithdrawConsent;
  final VoidCallback onDeleteAccount;
  final VoidCallback? onBack;

  @override
  State<PrivacyScreen> createState() => _PrivacyScreenState();
}

class _PrivacyScreenState extends State<PrivacyScreen> {
  bool get _canDelete =>
      widget.forwardingOffStatus == ForwardingOffStatus.confirmedOff &&
      widget.actionState != PrivacyActionState.working;

  bool get _canWithdraw => _canDelete && widget.consentGranted;

  Future<void> _confirmWithdraw(BuildContext context) async {
    if (!_canWithdraw) return;
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.surface,
        title: Text('ถอนความยินยอมไหม', style: text.titleLarge),
        content: Text('หลังถอนความยินยอม แอปจะหยุดวิเคราะห์สายจนกว่าคุณจะยินยอมใหม่', style: text.bodyLarge),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('ยกเลิก')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: colors.primary, foregroundColor: colors.onPrimary),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('ถอนความยินยอม'),
          ),
        ],
      ),
    );
    // Re-check latest widget state after dialog closes.
    if (ok == true && mounted && _canWithdraw) widget.onWithdrawConsent();
  }

  Future<void> _confirmDelete(BuildContext context) async {
    if (!_canDelete) return;
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.surface,
        title: Text('ลบบัญชีไหม', style: text.titleLarge),
        content: Text(
          'รายชื่อที่ไว้ใจและเบอร์ที่ยกเว้นจะถูกลบออก และไม่สามารถย้อนกลับได้',
          style: text.bodyLarge,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('ยกเลิก')),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.criticalBorder,
              foregroundColor: const Color(0xFFFFFFFF),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('ลบบัญชี'),
          ),
        ],
      ),
    );
    // Re-check latest widget state after dialog closes.
    if (ok == true && mounted && _canDelete) widget.onDeleteAccount();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final micNeedsSettings = widget.microphoneStatus != PermissionStatusView.granted;
    final forwardingBlocks = widget.forwardingOffStatus != ForwardingOffStatus.confirmedOff;
    final actionState = widget.actionState;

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
      children: [
        Semantics(header: true, child: Text('ความเป็นส่วนตัวและสิทธิ์', style: text.headlineLarge)),
        if (actionState == PrivacyActionState.working)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colors.info,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: colors.border),
            ),
            child: Row(
              spacing: 12,
              children: [
                SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5, color: colors.action),
                ),
                Expanded(child: Text('กำลังดำเนินการ...', style: text.bodyLarge)),
              ],
            ),
          )
        else if (actionState == PrivacyActionState.failed)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colors.highFill,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.highBorder),
            ),
            child: Row(
              spacing: 10,
              children: [
                Icon(LucideIcons.circleAlert, color: colors.high),
                Expanded(
                  child: Text(
                    'ดำเนินการไม่สำเร็จ กรุณาลองอีกครั้ง',
                    style: text.bodyLarge?.copyWith(color: colors.high),
                  ),
                ),
              ],
            ),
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
            spacing: 12,
            children: [
              Text('สิทธิ์ของเครื่อง', style: text.titleLarge),
              _PermissionLine(label: 'ไมโครโฟน', status: widget.microphoneStatus),
              _PermissionLine(label: 'การแจ้งเตือน', status: widget.notificationsStatus),
              _PermissionLine(label: 'รายชื่อ', status: widget.contactsStatus),
              if (micNeedsSettings)
                SecondaryButton(
                  label: 'ไปตั้งค่าเครื่อง',
                  icon: LucideIcons.settings,
                  onPressed: widget.onOpenSettings,
                ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: colors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Text('ข้อมูลที่เก็บ', style: text.titleLarge),
              Text('• รายชื่อคนที่ไว้ใจ', style: text.bodyLarge),
              Text('• รายชื่อเบอร์ที่ยกเว้นการวิเคราะห์', style: text.bodyLarge),
              const SizedBox(height: 4),
              Text('แอปไม่เก็บไฟล์เสียง และไม่เก็บประวัติสายหลังวางสาย', style: text.bodyMedium),
            ],
          ),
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
            spacing: 12,
            children: [
              Text('ความยินยอมและบัญชี', style: text.titleLarge),
              Text(
                widget.consentGranted ? 'สถานะความยินยอม: ยินยอมแล้ว' : 'สถานะความยินยอม: ยังไม่ได้ยินยอม',
                style: text.bodyLarge,
              ),
              if (forwardingBlocks) ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.mediumFill,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: colors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 10,
                    children: [
                      Text(
                        'กรุณาปิดการโอนสายก่อนถอนความยินยอมหรือลบบัญชี เพื่อไม่ให้พลาดสายสำคัญ',
                        style: text.bodyLarge?.copyWith(color: colors.medium),
                      ),
                      SecondaryButton(
                        label: 'ดูวิธีปิดการโอนสาย',
                        icon: LucideIcons.phoneOff,
                        onPressed: widget.onViewDisableForwarding,
                      ),
                    ],
                  ),
                ),
              ],
              SecondaryButton(
                label: 'ถอนความยินยอม',
                onPressed: _canWithdraw ? () => _confirmWithdraw(context) : null,
              ),
              FilledButton(
                onPressed: _canDelete ? () => _confirmDelete(context) : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(56),
                  backgroundColor: AppColors.criticalBorder,
                  foregroundColor: const Color(0xFFFFFFFF),
                  textStyle: text.labelLarge,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
                ),
                child: const Text('ลบบัญชี'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PermissionLine extends StatelessWidget {
  const _PermissionLine({required this.label, required this.status});

  final String label;
  final PermissionStatusView status;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final (icon, statusText, ink) = switch (status) {
      PermissionStatusView.granted => (LucideIcons.circleCheck, 'อนุญาตแล้ว', colors.safe),
      PermissionStatusView.denied => (LucideIcons.circleX, 'ถูกปฏิเสธ', colors.high),
      PermissionStatusView.notGranted => (LucideIcons.circleDashed, 'ยังไม่อนุญาต', colors.medium),
      PermissionStatusView.unknown => (LucideIcons.info, 'ดูในตั้งค่าเครื่อง', colors.textMuted),
    };

    return Row(
      spacing: 10,
      children: [
        Expanded(child: Text(label, style: text.bodyLarge)),
        Icon(icon, size: 18, color: ink),
        Flexible(
          child: Text(statusText, style: text.bodyLarge?.copyWith(color: ink)),
        ),
      ],
    );
  }
}
