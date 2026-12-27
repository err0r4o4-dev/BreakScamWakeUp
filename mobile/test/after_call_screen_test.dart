import 'package:breakscamwakeup/src/after_call_screen.dart';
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
  testWidgets('D5-01 switches to D5-02 and calls 1441 / back home callbacks', (tester) async {
    var hotlineCalls = 0;
    var homeCalls = 0;

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: AfterCallScreen(onCallHotline1441: () => hotlineCalls++, onBackHome: () => homeCalls++),
      ),
    );

    expect(find.text('คุณออกจากสายแล้ว'), findsOneWidget);
    expect(find.text('คุณโอนเงินหรือให้ข้อมูลไปแล้วหรือไม่'), findsOneWidget);
    expect(find.text('เตือนถูกต้อง'), findsNothing);
    expect(find.text('เตือนผิด'), findsNothing);

    await tester.tap(find.text('ใช่ ให้ไปแล้ว'));
    await tester.pumpAndSettle();

    expect(find.text('รีบแจ้งตอนนี้ยิ่งเร็วยิ่งดี'), findsOneWidget);
    expect(find.text('ไม่ใช่ความผิดของคุณ ทำทีละข้อได้เลย'), findsOneWidget);
    expect(find.text('เปิดแป้นโทรของเครื่อง คุณกดโทรเอง'), findsOneWidget);

    await tester.tap(find.text('โทรสายด่วน 1441'));
    await tester.ensureVisible(find.text('กลับหน้าหลัก'));
    await tester.tap(find.text('กลับหน้าหลัก'));
    await tester.pump();

    expect(hotlineCalls, 1);
    expect(homeCalls, 1);

    await tester.ensureVisible(find.text('เปลี่ยนคำตอบ'));
    await tester.tap(find.text('เปลี่ยนคำตอบ'));
    await tester.pumpAndSettle();
    expect(find.text('คุณโอนเงินหรือให้ข้อมูลไปแล้วหรือไม่'), findsOneWidget);
  });

  testWidgets('D5-03 hides optional metadata when absent and uses fallback text', (tester) async {
    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: AfterCallScreen(
          initialAnswer: AfterCallAnswer.didNotShare,
          onCallHotline1441: () {},
          onBackHome: () {},
        ),
      ),
    );

    expect(find.text('อาจอันตราย'), findsOneWidget);
    expect(find.text('สรุปสายล่าสุด'), findsNothing);
    expect(find.text('คุยกับคนที่ไว้ใจก่อนตัดสินใจ'), findsOneWidget);
    expect(find.text('เตือนถูกต้อง'), findsNothing);
    expect(find.text('เตือนผิด'), findsNothing);
  });

  testWidgets('D5-03 shows optional metadata when provided', (tester) async {
    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: AfterCallScreen(
          initialAnswer: AfterCallAnswer.didNotShare,
          callerNumber: '02-XXX-XXXX',
          duration: '03:42',
          reasons: const ['อ้างเป็นเจ้าหน้าที่'],
          trustedContactName: 'นิด',
          onCallHotline1441: () {},
          onBackHome: () {},
        ),
      ),
    );

    expect(find.text('สรุปสายล่าสุด'), findsOneWidget);
    expect(find.textContaining('02-XXX-XXXX'), findsOneWidget);
    expect(find.textContaining('03:42'), findsOneWidget);
    expect(find.text('อ้างเป็นเจ้าหน้าที่'), findsOneWidget);
    expect(find.textContaining('นิด'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    for (final answer in [null, AfterCallAnswer.sharedInfo, AfterCallAnswer.didNotShare]) {
      testWidgets('D5 ($answer, $brightness) fits width 320 at 200% text scale and meets guidelines', (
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
            child: AfterCallScreen(
              initialAnswer: answer,
              callerNumber: '02-XXX-XXXX',
              duration: '03:42',
              reasons: const ['เร่งให้โอนเงิน'],
              trustedContactName: 'นิด',
              onCallHotline1441: () {},
              onBackHome: () {},
            ),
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
}
