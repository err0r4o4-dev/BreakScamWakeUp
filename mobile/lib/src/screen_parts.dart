import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Shared page frame that scrolls its content while keeping primary actions
/// visible on screen and limiting content width to 600 on tablets.
class ScreenPage extends StatelessWidget {
  const ScreenPage({super.key, required this.children, this.actions = const [], this.appBar});

  final List<Widget> children;
  final List<Widget> actions;
  final PreferredSizeWidget? appBar;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: appBar,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: LayoutBuilder(
              builder: (context, constraints) => Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 16,
                        children: children,
                      ),
                    ),
                  ),
                  if (actions.isNotEmpty)
                    // Large text on a small screen can make the actions taller than the screen, so they scroll too.
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: constraints.maxHeight * 0.8),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 12,
                          children: actions,
                        ),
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

/// Primary action button (height >= 60, corner radius 17).
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final style = FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(60),
      backgroundColor: colors.primary,
      foregroundColor: colors.onPrimary,
      disabledBackgroundColor: loading ? colors.primary : null,
      disabledForegroundColor: loading ? colors.onPrimary : null,
      iconColor: colors.onPrimary,
      textStyle: text.labelLarge,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
    );
    final effectiveOnPressed = loading ? null : onPressed;
    final labelWidget = Text(label, textAlign: TextAlign.center);

    if (loading) {
      return Semantics(
        liveRegion: true,
        child: FilledButton(
          onPressed: null,
          style: style,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5, color: colors.onPrimary),
              ),
              Flexible(child: labelWidget),
            ],
          ),
        ),
      );
    }
    if (icon != null) {
      return FilledButton.icon(
        onPressed: effectiveOnPressed,
        style: style,
        icon: Icon(icon, size: 22),
        label: labelWidget,
      );
    }
    return FilledButton(onPressed: effectiveOnPressed, style: style, child: labelWidget);
  }
}

/// Secondary outlined button (height >= 56, corner radius 17).
class SecondaryButton extends StatelessWidget {
  const SecondaryButton({super.key, required this.label, required this.onPressed, this.icon});

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final style = OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(56),
      foregroundColor: colors.text,
      iconColor: colors.text,
      side: BorderSide(color: colors.outline, width: 1.5),
      textStyle: text.labelLarge,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
    );
    final labelWidget = Text(label, textAlign: TextAlign.center);

    if (icon != null) {
      return OutlinedButton.icon(
        onPressed: onPressed,
        style: style,
        icon: Icon(icon, size: 22),
        label: labelWidget,
      );
    }
    return OutlinedButton(onPressed: onPressed, style: style, child: labelWidget);
  }
}

/// Quiet text button for tertiary actions (height >= 56).
class QuietTextButton extends StatelessWidget {
  const QuietTextButton({super.key, required this.label, required this.onPressed, this.icon});

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final style = TextButton.styleFrom(
      minimumSize: const Size(48, 56),
      foregroundColor: colors.action,
      iconColor: colors.action,
      textStyle: text.labelLarge,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
    );
    final labelWidget = Text(label, textAlign: TextAlign.center);

    if (icon != null) {
      return TextButton.icon(
        onPressed: onPressed,
        style: style,
        icon: Icon(icon, size: 20),
        label: labelWidget,
      );
    }
    return TextButton(onPressed: onPressed, style: style, child: labelWidget);
  }
}
