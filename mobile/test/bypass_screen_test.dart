import 'package:breakscamwakeup/src/bypass_screen.dart';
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
  testWidgets('search filters entries, clear restores list, and spoof warning is shown', (tester) async {
    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: BypassScreen(
          entries: const [
            BypassEntry(id: '1', name: 'นิด', maskedPhone: '09X-XXX-5218'),
            BypassEntry(id: '2', name: 'ต้น', maskedPhone: '08X-XXX-1122'),
          ],
          onRetryLoad: () {},
          onAdd: (_) {},
          onRemove: (_) {},
        ),
      ),
    );

    expect(find.text('เบอร์ที่แสดงอาจถูกปลอมได้ แม้จะเป็นเบอร์ที่คุณรู้จัก'), findsOneWidget);
    expect(find.text('นิด'), findsOneWidget);
    expect(find.text('ต้น'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'ไม่ตรง');
    await tester.pump();
    expect(find.text('ไม่พบเบอร์ที่ค้นหา'), findsOneWidget);

    await tester.tap(find.text('ล้างการค้นหา'));
    await tester.pump();
    expect(find.text('นิด'), findsOneWidget);
  });

  testWidgets('loadFailed does not show empty message and calls retry', (tester) async {
    var retries = 0;

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: BypassScreen(
          entries: const [],
          loadState: BypassLoadState.loadFailed,
          onRetryLoad: () => retries++,
          onAdd: (_) {},
          onRemove: (_) {},
        ),
      ),
    );

    expect(find.text('ยังไม่มีเบอร์ที่ยกเว้น'), findsNothing);
    await tester.tap(find.text('ลองใหม่'));
    await tester.pump();
    expect(retries, 1);
  });

  testWidgets('form validates name > 80 chars and phone via toThaiE164', (tester) async {
    BypassDraft? added;

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: BypassScreen(
          entries: const [],
          initialShowForm: true,
          onRetryLoad: () {},
          onAdd: (draft) => added = draft,
          onRemove: (_) {},
        ),
      ),
    );

    await tester.enterText(find.widgetWithText(TextFormField, 'ชื่อ'), 'ก' * 81);
    await tester.enterText(find.widgetWithText(TextFormField, 'เบอร์โทรศัพท์'), '123');
    await tester.tap(find.text('บันทึกเบอร์'));
    await tester.pump();

    expect(added, isNull);
    expect(find.text('ชื่อต้องไม่เกิน 80 ตัวอักษร'), findsOneWidget);
    expect(find.text('กรุณากรอกเบอร์โทรศัพท์ไทยให้ถูกต้อง'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'ชื่อ'), 'นิด');
    await tester.enterText(find.widgetWithText(TextFormField, 'เบอร์โทรศัพท์'), '081-234-5678');
    await tester.tap(find.text('บันทึกเบอร์'));
    await tester.pump();

    expect(added?.name, 'นิด');
    expect(added?.phoneE164, '+66812345678');
  });

  testWidgets('remove button confirms via dialog before calling onRemove', (tester) async {
    BypassEntry? removed;
    const entry = BypassEntry(id: '1', name: 'นิด', maskedPhone: '09X-XXX-5218');

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: BypassScreen(
          entries: const [entry],
          onRetryLoad: () {},
          onAdd: (_) {},
          onRemove: (e) => removed = e,
        ),
      ),
    );

    await tester.tap(find.bySemanticsLabel('นำ นิด ออก'));
    await tester.pumpAndSettle();

    expect(find.text('นำ นิด ออกไหม'), findsOneWidget);
    await tester.tap(find.text('นำออก'));
    await tester.pumpAndSettle();
    expect(removed, entry);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      'E3 ($brightness) fits width 320 at 200% text scale, keeps primary on screen, and meets guidelines',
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
            child: BypassScreen(
              entries: const [BypassEntry(id: '1', name: 'นิด', maskedPhone: '09X-XXX-5218')],
              onRetryLoad: () {},
              onAdd: (_) {},
              onRemove: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final rect = tester.getRect(find.text('เพิ่มเบอร์'));
        expect(rect.bottom, lessThanOrEqualTo(640));
        expect(rect.top, greaterThanOrEqualTo(0));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      },
    );
  }
}
