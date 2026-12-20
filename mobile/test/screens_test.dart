import 'package:breakscamwakeup/src/call_api.dart';
import 'package:breakscamwakeup/src/call_controller.dart';
import 'package:breakscamwakeup/src/screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

void main() {
  late FakeApi api;
  late CallController controller;

  setUp(() {
    api = FakeApi();
    controller = CallController(api, FakeRoom.new, FakeBackground());
  });

  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(CallApp(controller));
    addTearDown(() => tester.pumpWidget(const SizedBox()));
  }

  testWidgets('answers, mutes and hangs up', (tester) async {
    tester
        .view // the size the screens are designed for: every control is in view without scrolling
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await show(tester);
    expect(find.text('ตอนนี้รับสายไม่ได้'), findsOneWidget);
    api.calls = [ringing];
    await controller.refresh();
    await tester.pump();
    expect(find.text('02-XXX-XXXX'), findsOneWidget);
    await tester.tap(find.text('รับสาย'));
    await tester.pump();
    expect(find.text('AI ไม่ได้ฟัง'), findsOneWidget);
    await tester.tap(find.text('ปิดไมค์'));
    await tester.pump();
    expect(controller.muted, isTrue);
    expect(find.text('เปิดไมค์'), findsOneWidget);
    await tester.tap(find.text('วางสาย'));
    await tester.pump();
    expect(api.log, ['answer call-1', 'end call-1']);
    expect(find.text('รอสายทดสอบ'), findsOneWidget);
  });

  Future<void> see(WidgetTester tester, Call call) async {
    api.calls = [call];
    await controller.refresh();
    await tester.pump();
  }

  Future<void> talk(WidgetTester tester) async {
    await show(tester);
    await see(tester, ringing);
    await controller.answer();
    await tester.pump();
  }

  testWidgets('only an analysis that runs is shown as listening', (tester) async {
    await talk(tester);
    for (final (analysis, shown) in [
      (Analysis.off, 'เริ่มวิเคราะห์'),
      (Analysis.starting, 'กำลังเริ่มวิเคราะห์'),
      (Analysis.stopped, 'เริ่มวิเคราะห์'),
      (Analysis.unavailable, 'AI ขัดข้อง'),
    ]) {
      await see(tester, analyzed(Risk.unknown, analysis));
      expect(find.text(shown), findsOneWidget, reason: '$analysis');
      expect(find.text('AI กำลังฟัง'), findsNothing, reason: '$analysis');
      expect(find.text('ยังไม่พบความเสี่ยง'), findsNothing);
    }
    await see(tester, analyzed(Risk.low));
    expect(find.text('AI กำลังฟัง'), findsOneWidget);
    expect(find.text('ยังไม่พบความเสี่ยง'), findsOneWidget);
    api.listError = Exception('offline');
    await controller.refresh();
    await tester.pump();
    expect(find.text('AI กำลังฟัง'), findsNothing);
    expect(find.text('ยังไม่พบความเสี่ยง'), findsNothing);
    expect(find.text('ตรวจสอบ AI ไม่ได้'), findsOneWidget);
  });

  testWidgets('shows a warning with at most two reasons, and lets the user go on', (tester) async {
    await talk(tester);
    api.reasons = ['fear', 'urgency', 'money_request'];
    await see(tester, analyzed(Risk.high));
    expect(find.text('อย่าเพิ่งโอนเงิน ให้รหัส หรือติดตั้งแอป'), findsOneWidget);
    expect(find.text('• ขอให้โอนหรือจ่ายเงิน'), findsOneWidget);
    expect(find.text('• ทำให้คุณตกใจกลัว'), findsOneWidget);
    expect(find.text('• เร่งให้ตัดสินใจ'), findsNothing);
    await tester.tap(find.text('คุยต่อ'));
    await tester.pump();
    expect(find.text('คุยต่อ'), findsNothing);
    expect(find.text('อาจเป็นการหลอกลวง'), findsOneWidget);
  });

  testWidgets('a caller who claims to be family is called back on the saved number', (tester) async {
    await talk(tester);
    api.reasons = ['impersonate_relative'];
    await see(tester, analyzed(Risk.critical));
    expect(find.text('วางสาย แล้วโทรกลับเบอร์ที่คุณบันทึกไว้'), findsOneWidget);
    expect(find.text('อาจมีคนกำลังหลอกคุณ'), findsOneWidget);
  });

  testWidgets('never claims protection is on', (tester) async {
    await show(tester);
    await controller.refresh();
    await tester.pump();
    expect(find.text('ยังไม่ได้เปิดการป้องกัน'), findsOneWidget);
    expect(find.textContaining('ได้รับการปกป้อง'), findsNothing);
  });

  for (final brightness in Brightness.values) {
    testWidgets('main buttons stay visible at 320 px and 200% text, ${brightness.name}', (tester) async {
      tester.view
        ..physicalSize = const Size(320, 568)
        ..devicePixelRatio = 1;
      tester.platformDispatcher
        ..textScaleFactorTestValue = 2
        ..platformBrightnessTestValue = brightness;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await show(tester);
      api.calls = [ringing];
      await controller.refresh();
      await tester.pump();
      expect(find.text('รับสาย').hitTestable(), findsOneWidget);
      expect(find.text('ปฏิเสธ').hitTestable(), findsOneWidget);
      await tester.tap(find.text('รับสาย'));
      await tester.pump();
      api.reasons = ['money_request', 'fear'];
      for (final risk in Risk.values) {
        await see(tester, analyzed(risk));
        expect(find.text('วางสาย').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  }
}
