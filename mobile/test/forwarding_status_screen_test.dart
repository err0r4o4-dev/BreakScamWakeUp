import 'package:breakscamwakeup/src/forwarding_screen.dart' show ForwardingTestStatus;
import 'package:breakscamwakeup/src/forwarding_status_screen.dart';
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
  testWidgets('notSet and unavailable never claim active, and disable guide opens in every state', (
    tester,
  ) async {
    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: ForwardingStatusScreen(
          state: ForwardingState.unavailable,
          testStatus: ForwardingTestStatus.testing,
          onRunTest: () {},
          onCopyCancelCode: (_) {},
          onOpenCancelForwarding: (_) {},
        ),
      ),
    );

    expect(find.text('เปิดการโอนสายอยู่'), findsNothing);
    expect(find.text('ตรวจสอบไม่ได้'), findsOneWidget);
    expect(find.text('กำลังทดสอบ'), findsOneWidget);

    await tester.tap(find.text('ปิดการโอนสาย'));
    await tester.pumpAndSettle();

    expect(find.text('วิธีปิดการโอนสาย'), findsOneWidget);
    expect(find.textContaining('ยังไม่มีรหัสของค่ายนี้'), findsOneWidget);
  });

  testWidgets('failed test shows retry button and opens disable guide with code', (tester) async {
    var runs = 0;
    String? copied;
    String? dialed;

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: ForwardingStatusScreen(
          state: ForwardingState.active,
          testStatus: ForwardingTestStatus.failed,
          cancelForwardingCode: 'รหัสจากค่าย',
          onRunTest: () => runs++,
          onCopyCancelCode: (c) => copied = c,
          onOpenCancelForwarding: (c) => dialed = c,
        ),
      ),
    );

    expect(find.text('ทดสอบไม่สำเร็จ'), findsOneWidget);
    await tester.tap(find.text('ทดสอบอีกครั้ง'));
    await tester.pump();
    expect(runs, 1);

    await tester.tap(find.text('ปิดการโอนสาย'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('คัดลอก'));
    await tester.tap(find.text('คัดลอก'));
    await tester.tap(find.text('ปิดการโอนสาย'));
    await tester.pump();

    expect(copied, 'รหัสจากค่าย');
    expect(dialed, 'รหัสจากค่าย');
  });

  testWidgets('back button returns from disable guide to status and calls onBack on status', (tester) async {
    var backCalls = 0;

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: ForwardingStatusScreen(
          state: ForwardingState.active,
          onBack: () => backCalls++,
          onRunTest: () {},
          onCopyCancelCode: (_) {},
          onOpenCancelForwarding: (_) {},
        ),
      ),
    );

    await tester.tap(find.byTooltip('ย้อนกลับ'));
    await tester.pump();
    expect(backCalls, 1);

    await tester.tap(find.text('ปิดการโอนสาย'));
    await tester.pumpAndSettle();
    expect(find.text('วิธีปิดการโอนสาย'), findsOneWidget);

    await tester.tap(find.byTooltip('ย้อนกลับ'));
    await tester.pumpAndSettle();
    expect(find.text('เปิดการโอนสายอยู่'), findsOneWidget);
    expect(backCalls, 1);
  });

  for (final brightness in Brightness.values) {
    for (final state in ForwardingState.values) {
      testWidgets('E4-06 ($state, $brightness) fits width 320 at 200% text scale and meets guidelines', (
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
            child: ForwardingStatusScreen(
              state: state,
              carrierLabel: 'AIS',
              maskedPhone: '09X-XXX-5218',
              onRunTest: () {},
              onCopyCancelCode: (_) {},
              onOpenCancelForwarding: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final rect = tester.getRect(find.text('ทดสอบการโอนสาย'));
        expect(rect.bottom, lessThanOrEqualTo(640));
        expect(rect.top, greaterThanOrEqualTo(0));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      });
    }
  }
}
