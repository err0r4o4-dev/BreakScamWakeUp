import 'package:breakscamwakeup/src/forwarding_screen.dart';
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
  testWidgets('step 1 blocks next until carrier selected and preserves choice on back', (tester) async {
    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: ForwardingScreen(
          onCopyCode: (_) {},
          onOpenForwarding: (_) {},
          onRunTest: () {},
          onFinish: () {},
          onDoLater: () {},
        ),
      ),
    );

    expect(find.text('ขั้นที่ 1 จาก 4'), findsOneWidget);
    expect(find.text('ให้คนในครอบครัวช่วย'), findsNothing);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);

    await tester.tap(find.text('AIS'));
    await tester.pump();
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNotNull);

    await tester.tap(find.text('ถัดไป'));
    await tester.pumpAndSettle();
    expect(find.text('ขั้นที่ 2 จาก 4'), findsOneWidget);

    await tester.ensureVisible(find.text('ย้อนกลับ'));
    await tester.tap(find.text('ย้อนกลับ'));
    await tester.pumpAndSettle();
    expect(find.text('ขั้นที่ 1 จาก 4'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNotNull);
  });

  testWidgets('step 3 disables copy and open when carrier code is missing', (tester) async {
    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: ForwardingScreen(
          initialStep: 2,
          initialCarrier: MobileCarrier.trueMove,
          onCopyCode: (_) {},
          onOpenForwarding: (_) {},
          onRunTest: () {},
          onFinish: () {},
          onDoLater: () {},
        ),
      ),
    );

    expect(find.text('ยังไม่มีรหัสของค่ายนี้'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    final copyButton = tester.widget<OutlinedButton>(
      find.ancestor(of: find.text('คัดลอก'), matching: find.byType(OutlinedButton)),
    );
    expect(copyButton.onPressed, isNull);
  });

  testWidgets('step 4 renders external test status and invokes callbacks', (tester) async {
    var finished = 0;

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: ForwardingScreen(
          initialStep: 3,
          testStatus: ForwardingTestStatus.succeeded,
          onCopyCode: (_) {},
          onOpenForwarding: (_) {},
          onRunTest: () {},
          onFinish: () => finished++,
          onDoLater: () {},
        ),
      ),
    );

    expect(find.text('ทดสอบสำเร็จ'), findsOneWidget);
    await tester.tap(find.text('เสร็จสิ้น'));
    await tester.pump();
    expect(finished, 1);
  });

  testWidgets('system back steps back one step and preserves selected carrier', (tester) async {
    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: ForwardingScreen(
          onCopyCode: (_) {},
          onOpenForwarding: (_) {},
          onRunTest: () {},
          onFinish: () {},
          onDoLater: () {},
        ),
      ),
    );

    await tester.tap(find.text('AIS'));
    await tester.pump();
    await tester.tap(find.text('ถัดไป'));
    await tester.pumpAndSettle();
    expect(find.text('ขั้นที่ 2 จาก 4'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('ขั้นที่ 1 จาก 4'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNotNull);
  });

  testWidgets('step 3 copy/open/later and step 4 runTest/testing/failed callbacks and copy', (tester) async {
    String? copied;
    String? opened;
    var testsRun = 0;
    var laterCalls = 0;

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: ForwardingScreen(
          initialStep: 2,
          initialCarrier: MobileCarrier.ais,
          forwardingCodes: const {MobileCarrier.ais: 'รหัสจากค่าย'},
          onCopyCode: (c) => copied = c,
          onOpenForwarding: (c) => opened = c,
          onRunTest: () => testsRun++,
          onFinish: () {},
          onDoLater: () => laterCalls++,
        ),
      ),
    );

    await tester.ensureVisible(find.text('คัดลอก'));
    await tester.tap(find.text('คัดลอก'));
    await tester.tap(find.text('เปิดการโอนสาย'));
    await tester.tap(find.text('ทำทีหลัง'));
    await tester.pump();
    expect(copied, 'รหัสจากค่าย');
    expect(opened, 'รหัสจากค่าย');
    expect(laterCalls, 1);

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: ForwardingScreen(
          key: const ValueKey('testing'),
          initialStep: 3,
          testStatus: ForwardingTestStatus.testing,
          onCopyCode: (_) {},
          onOpenForwarding: (_) {},
          onRunTest: () => testsRun++,
          onFinish: () {},
          onDoLater: () {},
        ),
      ),
    );
    expect(find.text('กำลังทดสอบการโอนสาย'), findsOneWidget);

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: ForwardingScreen(
          key: const ValueKey('failed'),
          initialStep: 3,
          testStatus: ForwardingTestStatus.failed,
          onCopyCode: (_) {},
          onOpenForwarding: (_) {},
          onRunTest: () => testsRun++,
          onFinish: () {},
          onDoLater: () {},
        ),
      ),
    );
    expect(find.text('ทดสอบยังไม่สำเร็จ'), findsOneWidget);
    await tester.tap(find.text('โทรทดสอบ'));
    await tester.pump();
    expect(testsRun, 1);
  });

  for (final brightness in Brightness.values) {
    for (final step in [0, 1, 2, 3]) {
      testWidgets('A5 step $step ($brightness) fits width 320 at 200% text scale and meets guidelines', (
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
            child: ForwardingScreen(
              initialStep: step,
              initialCarrier: MobileCarrier.ais,
              forwardingCodes: const {MobileCarrier.ais: 'รหัสจากค่าย'},
              onCopyCode: (_) {},
              onOpenForwarding: (_) {},
              onRunTest: () {},
              onFinish: () {},
              onDoLater: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final primaryRect = tester.getRect(find.byType(FilledButton));
        expect(primaryRect.bottom, lessThanOrEqualTo(640));
        expect(primaryRect.top, greaterThanOrEqualTo(0));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      });
    }
  }
}
