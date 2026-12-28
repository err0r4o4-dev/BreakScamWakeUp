import 'package:breakscamwakeup/src/about_screen.dart';
import 'package:breakscamwakeup/src/support_screen.dart';
import 'package:breakscamwakeup/src/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _harness({required Brightness brightness, required Widget child, double textScale = 1.0}) {
  return MaterialApp(
    theme: appTheme(brightness),
    home: MediaQuery(
      data: MediaQueryData(size: const Size(320, 640), textScaler: TextScaler.linear(textScale)),
      child: child,
    ),
  );
}

void main() {
  testWidgets('SupportScreen calls each topic callback', (tester) async {
    var check = 0;
    var enable = 0;
    var contacts = 0;
    var disable = 0;

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: SupportScreen(
          onCheckForwarding: () => check++,
          onHowToEnableAnalysis: () => enable++,
          onManageContacts: () => contacts++,
          onHowToDisableForwarding: () => disable++,
        ),
      ),
    );

    await tester.tap(find.text('ตรวจสอบการโอนสาย'));
    await tester.tap(find.text('วิธีเปิดการวิเคราะห์'));
    await tester.tap(find.text('จัดการคนที่ไว้ใจ'));
    await tester.ensureVisible(find.text('วิธีปิดการโอนสาย'));
    await tester.tap(find.text('วิธีปิดการโอนสาย'));
    await tester.pump();

    expect(check, 1);
    expect(enable, 1);
    expect(contacts, 1);
    expect(disable, 1);
  });

  testWidgets('AboutScreen shows version only when provided', (tester) async {
    await tester.pumpWidget(_harness(brightness: Brightness.light, child: const AboutScreen()));
    expect(find.textContaining('เวอร์ชัน'), findsNothing);
    expect(find.textContaining('AI อาจประเมินผิดได้'), findsOneWidget);

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: const AboutScreen(version: '0.1.0'),
      ),
    );
    expect(find.text('เวอร์ชัน 0.1.0'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('E4-12 & E4-13 ($brightness) fit width 320 at 200% text scale and meet guidelines', (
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
          child: SupportScreen(
            onCheckForwarding: () {},
            onHowToEnableAnalysis: () {},
            onManageContacts: () {},
            onHowToDisableForwarding: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      await tester.pumpWidget(
        _harness(
          brightness: brightness,
          textScale: 2.0,
          child: const AboutScreen(version: '0.1.0'),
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
}
