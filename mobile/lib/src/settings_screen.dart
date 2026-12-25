import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Simplified E4 in docs/UI_DESIGN_BRIEF.md: in-memory theme choice and static forwarding text.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.themeMode, required this.onThemeModeChanged});

  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;

    const options = [
      (ThemeMode.light, LucideIcons.sun, 'สว่าง'),
      (ThemeMode.dark, LucideIcons.moon, 'มืด'),
      (ThemeMode.system, LucideIcons.smartphone, 'ตามเครื่อง'),
    ];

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
                  Semantics(
                    header: true,
                    child: Text('ตั้งค่า', textAlign: TextAlign.center, style: text.headlineLarge),
                  ),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      border: Border.all(color: colors.border),
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Column(
                      spacing: 12,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('ธีมหน้าจอ', style: text.titleLarge),
                        for (final (mode, icon, label) in options)
                          _ThemeOption(
                            icon: icon,
                            label: label,
                            selected: themeMode == mode,
                            onTap: () => onThemeModeChanged(mode),
                          ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      border: Border.all(color: colors.border),
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Row(
                      spacing: 12,
                      children: [
                        Icon(LucideIcons.phoneForwarded, size: 24, color: colors.action),
                        Expanded(child: Text('การโอนสาย: ยังไม่ได้ตั้ง', style: text.bodyLarge)),
                      ],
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
      child: Material(
        color: selected ? colors.info : colors.background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: selected ? colors.primary : colors.border),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              spacing: 12,
              children: [
                Icon(icon, size: 22, color: selected ? colors.action : colors.textMuted),
                Expanded(child: Text(label, style: text.bodyLarge)),
                Icon(
                  selected ? LucideIcons.circleCheck : LucideIcons.circle,
                  size: 22,
                  color: selected ? colors.action : colors.textMuted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
