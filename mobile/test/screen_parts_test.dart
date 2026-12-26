import 'package:breakscamwakeup/src/screen_parts.dart';
import 'package:breakscamwakeup/src/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _harness({
  required Brightness brightness,
  required Widget child,
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: appTheme(brightness),
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(320, 640),
        textScaler: TextScaler.linear(textScale),
      ),
      child: child,
    ),
  );
}

void main() {
  testWidgets('buttons call their callbacks and loading disables PrimaryButton', (tester) async {
    var primaryTaps = 0;
    var secondaryTaps = 0;
    var textTaps = 0;

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: ScreenPage(
          actions: [
            PrimaryButton(label: 'ยืนยัน', onPressed: () => primaryTaps++),
            SecondaryButton(label: 'ยกเลิก', onPressed: () => secondaryTaps++),
            QuietTextButton(label: 'ข้ามไปก่อน', onPressed: () => textTaps++),
          ],
          children: const [Text('เนื้อหาทดสอบ')],
        ),
      ),
    );

    await tester.tap(find.text('ยืนยัน'));
    await tester.tap(find.text('ยกเลิก'));
    await tester.tap(find.text('ข้ามไปก่อน'));
    await tester.pump();

    expect(primaryTaps, 1);
    expect(secondaryTaps, 1);
    expect(textTaps, 1);

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: ScreenPage(
          actions: [
            PrimaryButton(label: 'ยืนยัน', loading: true, onPressed: () => primaryTaps++),
          ],
          children: const [Text('กำลังโหลด')],
        ),
      ),
    );

    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.onPressed, isNull);
    expect(primaryTaps, 1);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      'width 320 at 200% text scale ($brightness) has no overflow and meets guidelines',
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
            child: ScreenPage(
              actions: [
                PrimaryButton(label: 'ถัดไป', onPressed: () {}),
                SecondaryButton(label: 'ย้อนกลับ', onPressed: () {}),
                QuietTextButton(label: 'ทำทีหลัง', onPressed: () {}),
              ],
              children: List.generate(
                10,
                (i) => Text('ข้อความยาวเพื่อทดสอบการเลื่อน บรรทัดที่ ${i + 1}'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        // Primary button stays visible within the viewport.
        final primaryRect = tester.getRect(find.byType(PrimaryButton));
        expect(primaryRect.bottom, lessThanOrEqualTo(640));
        expect(primaryRect.top, greaterThanOrEqualTo(0));

        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      },
    );
  }
}
