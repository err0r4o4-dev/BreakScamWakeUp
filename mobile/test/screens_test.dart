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
    await show(tester);
    expect(find.text('ตอนนี้รับสายไม่ได้'), findsOneWidget);
    api.calls = [ringing];
    await controller.refresh();
    await tester.pump();
    expect(find.text('02-XXX-XXXX'), findsOneWidget);
    await tester.tap(find.text('รับสาย'));
    await tester.pump();
    expect(find.text('AI ไม่ได้ฟังสายนี้'), findsOneWidget);
    await tester.tap(find.text('ปิดไมค์'));
    await tester.pump();
    expect(controller.muted, isTrue);
    expect(find.text('เปิดไมค์'), findsOneWidget);
    await tester.tap(find.text('วางสาย'));
    await tester.pump();
    expect(api.log, ['answer call-1', 'end call-1']);
    expect(find.text('รอสายทดสอบ'), findsOneWidget);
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
      expect(find.text('วางสาย').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
