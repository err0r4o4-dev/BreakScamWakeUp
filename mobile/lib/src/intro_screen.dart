import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'screen_parts.dart';
import 'theme.dart';

class _IntroSlideData {
  const _IntroSlideData({required this.icon, required this.title, required this.description});

  final IconData icon;
  final String title;
  final String description;
}

const _introSlides = [
  _IntroSlideData(
    icon: LucideIcons.audioLines,
    title: 'AI ช่วยฟังสายที่น่าสงสัย',
    description: 'ระหว่างคุยโทรศัพท์ ระบบช่วยฟังทั้งสองฝั่งแบบสด และไม่เก็บไฟล์เสียงของคุณ',
  ),
  _IntroSlideData(
    icon: LucideIcons.triangleAlert,
    title: 'เตือนทันทีเมื่ออาจถูกหลอก',
    description: 'เมื่อพบพฤติกรรมเสี่ยง แอปจะสั่นและขึ้นคำเตือนเป็นภาษาไทยที่เข้าใจง่าย',
  ),
  _IntroSlideData(
    icon: LucideIcons.users,
    title: 'พาคุณไปคุยกับคนที่ไว้ใจ',
    description: 'คุณกดขอความช่วยเหลือเพื่อแยกสายเดิมและโทรหาคนในครอบครัวได้ทันที',
  ),
];

/// A2: 3-slide app introduction (PF3).
///
/// Supports swipe navigation via [PageView] while keeping every action
/// reachable by button. Device back returns to the previous slide.
class IntroScreen extends StatefulWidget {
  const IntroScreen({super.key, required this.onFinish, this.onSkip});

  final VoidCallback onFinish;
  final VoidCallback? onSkip;

  @override
  State<IntroScreen> createState() => _IntroScreenState();
}

class _IntroScreenState extends State<IntroScreen> {
  final PageController _pageController = PageController();
  int _index = 0;

  bool get _isLastSlide => _index == _introSlides.length - 1;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goToPage(int target) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      _pageController.jumpToPage(target);
    } else {
      _pageController.animateToPage(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
  }

  void _next() {
    if (_isLastSlide) {
      widget.onFinish();
      return;
    }
    _goToPage(_index + 1);
  }

  void _previous() {
    if (_index > 0) {
      _goToPage(_index - 1);
    }
  }

  void _skip() {
    if (widget.onSkip != null) {
      widget.onSkip!();
    } else {
      widget.onFinish();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final pageLabel = 'หน้า ${_index + 1} จาก ${_introSlides.length}';

    return PopScope(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _index > 0) {
          _previous();
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                children: [
                  Expanded(
                    child: PageView.builder(
                      controller: _pageController,
                      itemCount: _introSlides.length,
                      onPageChanged: (value) => setState(() => _index = value),
                      itemBuilder: (context, index) {
                        final slide = _introSlides[index];
                        return SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(20, 48, 20, 24),
                          child: Column(
                            spacing: 20,
                            children: [
                              CircleAvatar(
                                radius: 52,
                                backgroundColor: colors.info,
                                child: Icon(slide.icon, size: 48, color: colors.action),
                              ),
                              Semantics(
                                header: true,
                                child: Text(
                                  slide.title,
                                  textAlign: TextAlign.center,
                                  style: text.headlineLarge,
                                ),
                              ),
                              Text(slide.description, textAlign: TextAlign.center, style: text.bodyLarge),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 12,
                      children: [
                        Semantics(
                          label: pageLabel,
                          liveRegion: true,
                          excludeSemantics: true,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            spacing: 8,
                            children: List.generate(_introSlides.length, (i) {
                              final active = i == _index;
                              return AnimatedContainer(
                                duration: disableAnimations
                                    ? Duration.zero
                                    : const Duration(milliseconds: 200),
                                width: active ? 28 : 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: active ? colors.primary : colors.border,
                                  borderRadius: BorderRadius.circular(5),
                                ),
                              );
                            }),
                          ),
                        ),
                        if (_isLastSlide)
                          PrimaryButton(label: 'เริ่มใช้งาน', icon: LucideIcons.arrowRight, onPressed: _next)
                        else ...[
                          PrimaryButton(label: 'ถัดไป', icon: LucideIcons.arrowRight, onPressed: _next),
                          QuietTextButton(label: 'ข้าม', onPressed: _skip),
                        ],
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

/// A1: Splash screen (PF7).
///
/// Renders immediately with no artificial delay. Accepts [logo] from outside
/// so it reuses the logo asset added by F15 without duplicating logo files.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key, this.logo});

  final Widget? logo;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 48),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 16,
                children: [
                  logo ??
                      Image.asset(
                        isDark ? 'assets/images/logo_dark.png' : 'assets/images/logo.png',
                        width: 72,
                        height: 82,
                        semanticLabel: 'โลโก้ BreakScamWakeUp',
                      ),
                  Semantics(
                    header: true,
                    child: Text('BreakScamWakeUp', textAlign: TextAlign.center, style: text.headlineLarge),
                  ),
                  Text('Detect. Intervene. Protect.', textAlign: TextAlign.center, style: text.bodyMedium),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
