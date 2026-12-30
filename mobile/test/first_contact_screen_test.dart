import 'package:breakscamwakeup/src/first_contact_screen.dart';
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
  testWidgets('A6-01 validates phone with toThaiE164 and hides pick from contacts', (tester) async {
    FirstContactDraft? saved;

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: FirstContactScreen(onSave: (draft) => saved = draft, onSkip: () {}),
      ),
    );

    expect(find.text('เลือกจากรายชื่อ'), findsNothing);

    await tester.enterText(find.byKey(const ValueKey('first_contact_name')), 'นิด');
    await tester.enterText(find.byKey(const ValueKey('first_contact_phone')), '123');
    await tester.enterText(find.byKey(const ValueKey('first_contact_relation')), 'ลูกสาว');
    await tester.tap(find.text('เพิ่มคนที่ไว้ใจ'));
    await tester.pump();

    expect(saved, isNull);
    expect(find.text('กรุณากรอกเบอร์โทรศัพท์ไทยให้ถูกต้อง'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('first_contact_phone')), '081-234-5678');
    await tester.tap(find.text('เพิ่มคนที่ไว้ใจ'));
    await tester.pump();

    expect(saved?.name, 'นิด');
    expect(saved?.phoneE164, '+66812345678');
    expect(saved?.relation, 'ลูกสาว');
  });

  testWidgets('tapping skip on form shows warning before calling onSkip', (tester) async {
    var skipped = 0;

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: FirstContactScreen(onSave: (_) {}, onSkip: () => skipped++),
      ),
    );

    await tester.tap(find.text('ข้ามไปก่อน'));
    await tester.pumpAndSettle();
    expect(find.text('ยังไม่มีคนที่ไว้ใจ'), findsOneWidget);
    expect(skipped, 0);
  });

  testWidgets('A6-02 skip warning shows add as primary and skip as secondary', (tester) async {
    var skipped = 0;

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: FirstContactScreen(initialShowSkipWarning: true, onSave: (_) {}, onSkip: () => skipped++),
      ),
    );

    expect(find.text('ยังไม่มีคนที่ไว้ใจ'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'เพิ่มคนที่ไว้ใจ'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'ข้ามไปก่อน'), findsOneWidget);

    await tester.tap(find.text('ข้ามไปก่อน'));
    await tester.pump();
    expect(skipped, 1);
  });

  for (final brightness in Brightness.values) {
    for (final warning in [false, true]) {
      testWidgets(
        'A6 (warning: $warning, $brightness) fits width 320 at 200% text scale and meets guidelines',
        (tester) async {
          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final handle = tester.ensureSemantics();
          await tester.pumpWidget(
            _harness(
              brightness: brightness,
              textScale: 2.0,
              child: FirstContactScreen(initialShowSkipWarning: warning, onSave: (_) {}, onSkip: () {}),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          handle.dispose();
        },
      );
    }
  }
}
