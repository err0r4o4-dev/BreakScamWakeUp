import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Simplified E4 in docs/UI_DESIGN_BRIEF.md: in-memory theme choice and static forwarding text.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.themeMode, required this.onThemeModeChanged, this.onLogout});

  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final Future<void> Function()? onLogout;

  Future<void> _confirmLogout(BuildContext context) async {
    final callback = onLogout;
    if (callback == null) return;
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: colors.border),
        ),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 14,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(color: colors.criticalFill, shape: BoxShape.circle),
                  child: Icon(LucideIcons.logOut, size: 28, color: colors.critical),
                ),
                Text('ออกจากระบบไหม', textAlign: TextAlign.center, style: text.headlineSmall),
                Text(
                  'คุณต้องเข้าสู่ระบบใหม่เพื่อรับสายและใช้การป้องกัน',
                  textAlign: TextAlign.center,
                  style: text.bodyMedium,
                ),
                const SizedBox(height: 4),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.of(dialogContext).pop(true),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(56),
                      backgroundColor: AppColors.dangerFill,
                      foregroundColor: Colors.white,
                      textStyle: text.labelLarge,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
                    ),
                    child: const Text('ออกจากระบบ'),
                  ),
                ),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(dialogContext).pop(false),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(56),
                      foregroundColor: colors.text,
                      side: BorderSide(color: colors.outline),
                      textStyle: text.labelLarge,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
                    ),
                    child: const Text('ยกเลิก'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (confirmed == true) await callback();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;

    const options = [
      (ThemeMode.system, LucideIcons.smartphone, 'ตามระบบ'),
      (ThemeMode.light, LucideIcons.sun, 'สว่าง'),
      (ThemeMode.dark, LucideIcons.moon, 'มืด'),
    ];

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
                  Semantics(
                    header: true,
                    child: Text('ตั้งค่า', textAlign: TextAlign.start, style: text.headlineLarge),
                  ),
                  Text('ธีม', style: text.titleMedium!.copyWith(color: colors.text)),
                  Container(
                    decoration: BoxDecoration(
                      color: colors.surface,
                      border: Border.all(color: colors.border),
                      borderRadius: BorderRadius.circular(22),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (var i = 0; i < options.length; i++) ...[
                          if (i > 0) Divider(height: 1, thickness: 1, color: colors.border),
                          _ThemeOption(
                            icon: options[i].$2,
                            label: options[i].$3,
                            selected: themeMode == options[i].$1,
                            onTap: () => onThemeModeChanged(options[i].$1),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      border: Border.all(color: colors.border),
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Row(
                      spacing: 12,
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: colors.info,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(LucideIcons.phoneForwarded, size: 20, color: colors.action),
                        ),
                        Expanded(
                          child: Text('การโอนสาย', style: text.titleMedium!.copyWith(color: colors.text)),
                        ),
                        Text('ยังไม่ได้ตั้ง', style: text.bodyMedium),
                      ],
                    ),
                  ),
                  if (onLogout != null)
                    OutlinedButton.icon(
                      onPressed: () => _confirmLogout(context),
                      icon: const Icon(LucideIcons.logOut, size: 20),
                      label: const Text('ออกจากระบบ'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(56),
                        foregroundColor: colors.critical,
                        side: BorderSide(color: colors.outline),
                        textStyle: text.labelLarge,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
                      ),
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

class _ThemeOption extends StatelessWidget {
  const _ThemeOption({required this.icon, required this.label, required this.selected, required this.onTap});

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            spacing: 12,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: colors.info, borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, size: 20, color: colors.action),
              ),
              Expanded(child: Text(label, style: text.bodyLarge)),
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? colors.primary : colors.outline,
                    width: selected ? 7 : 2,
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
