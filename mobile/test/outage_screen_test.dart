import 'package:breakscamwakeup/src/outage_screen.dart';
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
  testWidgets('F1-01 offline disables retry while retrying and handles missing code', (tester) async {
    var retries = 0;

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: OutageScreen(
          kind: OutageKind.offline,
          retrying: true,
          onRetry: () => retries++,
          onCopyCancelCode: (_) {},
          onOpenCancelForwarding: (_) {},
        ),
      ),
    );

    expect(find.text('ไม่มีอินเทอร์เน็ต'), findsOneWidget);
    expect(find.textContaining('ยังไม่มีรหัสของค่ายนี้'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    expect(retries, 0);
  });

  testWidgets('F1-02 system outage calls retry and cancel forwarding callbacks', (tester) async {
    var retries = 0;
    String? copied;
    String? dialed;

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: OutageScreen(
          kind: OutageKind.systemOutage,
          cancelForwardingCode: '##002#',
          onRetry: () => retries++,
          onCopyCancelCode: (c) => copied = c,
          onOpenCancelForwarding: (c) => dialed = c,
        ),
      ),
    );

    expect(find.text('ตอนนี้ระบบขัดข้อง'), findsOneWidget);
    await tester.tap(find.text('ลองเชื่อมต่ออีกครั้ง'));
    await tester.ensureVisible(find.text('คัดลอก'));
    await tester.tap(find.text('คัดลอก'));
    await tester.ensureVisible(find.text('ปิดการโอนสาย'));
    await tester.tap(find.text('ปิดการโอนสาย'));
    await tester.pump();

    expect(retries, 1);
    expect(copied, '##002#');
    expect(dialed, '##002#');
  });

  for (final brightness in Brightness.values) {
    for (final kind in OutageKind.values) {
      testWidgets('F1 ($kind, $brightness) fits width 320 at 200% text scale and meets guidelines', (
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
            child: OutageScreen(
              kind: kind,
              onRetry: () {},
              onCopyCancelCode: (_) {},
              onOpenCancelForwarding: (_) {},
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
