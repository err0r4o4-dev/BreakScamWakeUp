import 'package:breakscamwakeup/src/intro_screen.dart';
import 'package:breakscamwakeup/src/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _harness({
  required Brightness brightness,
  required Widget child,
  double textScale = 1.0,
  bool disableAnimations = false,
}) {
  return MaterialApp(
    theme: appTheme(brightness),
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(320, 640),
        textScaler: TextScaler.linear(textScale),
        disableAnimations: disableAnimations,
      ),
      child: child,
    ),
  );
}

void main() {
  testWidgets('navigates all 3 slides with buttons and announces page position', (tester) async {
    var finished = 0;

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: IntroScreen(onFinish: () => finished++),
      ),
    );

    expect(find.text('AI ช่วยฟังสายที่น่าสงสัย'), findsOneWidget);
    expect(find.bySemanticsLabel('หน้า 1 จาก 3'), findsOneWidget);
    expect(find.text('ถัดไป'), findsOneWidget);
    expect(find.text('ข้าม'), findsOneWidget);

    await tester.tap(find.text('ถัดไป'));
    await tester.pumpAndSettle();

    expect(find.text('เตือนทันทีเมื่ออาจถูกหลอก'), findsOneWidget);
    expect(find.bySemanticsLabel('หน้า 2 จาก 3'), findsOneWidget);

    await tester.tap(find.text('ถัดไป'));
    await tester.pumpAndSettle();

    expect(find.text('พาคุณไปคุยกับคนที่ไว้ใจ'), findsOneWidget);
    expect(find.bySemanticsLabel('หน้า 3 จาก 3'), findsOneWidget);
    expect(find.text('เริ่มใช้งาน'), findsOneWidget);
    expect(find.text('ข้าม'), findsNothing);
    expect(find.text('ถัดไป'), findsNothing);

    await tester.tap(find.text('เริ่มใช้งาน'));
    await tester.pump();
    expect(finished, 1);
  });

  testWidgets('skip button invokes onSkip callback', (tester) async {
    var skipped = 0;
    var finished = 0;

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: IntroScreen(onFinish: () => finished++, onSkip: () => skipped++),
      ),
    );

    await tester.tap(find.text('ข้าม'));
    await tester.pump();

    expect(skipped, 1);
    expect(finished, 0);
  });

  testWidgets('back navigation returns to previous slide and respects disableAnimations', (tester) async {
    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        disableAnimations: true,
        child: IntroScreen(onFinish: () {}),
      ),
    );

    await tester.tap(find.text('ถัดไป'));
    await tester.pumpAndSettle();
    expect(find.text('เตือนทันทีเมื่ออาจถูกหลอก'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('AI ช่วยฟังสายที่น่าสงสัย'), findsOneWidget);
  });

  testWidgets('swiping advances to the next slide', (tester) async {
    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: IntroScreen(onFinish: () {}),
      ),
    );

    await tester.drag(find.byType(PageView), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(find.text('เตือนทันทีเมื่ออาจถูกหลอก'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('width 320 at 200% text scale ($brightness) has no overflow and meets guidelines', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _harness(
          brightness: brightness,
          textScale: 2.0,
          child: IntroScreen(onFinish: () {}),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets('A1 Splash ($brightness) renders app name and tagline immediately without overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_harness(brightness: brightness, textScale: 2.0, child: const SplashScreen()));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('BreakScamWakeUp'), findsOneWidget);
      expect(find.text('Detect. Intervene. Protect.'), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });
  }
}
