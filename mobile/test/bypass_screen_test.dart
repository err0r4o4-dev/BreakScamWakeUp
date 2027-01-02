import 'dart:ui' show SemanticsAction;

import 'package:breakscamwakeup/src/bypass_screen.dart';
import 'package:breakscamwakeup/src/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _harness({required Brightness brightness, required Widget child, double textScale = 1.0}) {
  return MaterialApp(
    theme: appTheme(brightness),
    builder: (context, appChild) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
      child: appChild!,
    ),
    home: child,
  );
}

void main() {
  testWidgets('auto-closes form on saving true->false success, keeps open on failure, and clears fields', (
    tester,
  ) async {
    Widget buildScreen({required bool saving, required bool saveFailed}) => _harness(
      brightness: Brightness.light,
      child: BypassScreen(
        entries: const [],
        initialShowForm: true,
        saving: saving,
        saveFailed: saveFailed,
        onRetryLoad: () {},
        onAdd: (_) {},
        onRemove: (_) {},
      ),
    );

    await tester.pumpWidget(buildScreen(saving: false, saveFailed: false));
    await tester.enterText(find.byKey(const ValueKey('bypass_name')), 'นิด');
    await tester.enterText(find.byKey(const ValueKey('bypass_phone')), '081-234-5678');

    // Start saving -> fail: stays open with entered text.
    await tester.pumpWidget(buildScreen(saving: true, saveFailed: false));
    await tester.pumpWidget(buildScreen(saving: false, saveFailed: true));
    expect(find.text('บันทึกไม่สำเร็จ กรุณาลองอีกครั้ง'), findsOneWidget);
    expect(find.text('นิด'), findsOneWidget);

    // Retry saving -> succeed: closes form and clears fields.
    await tester.pumpWidget(buildScreen(saving: true, saveFailed: false));
    await tester.pumpWidget(buildScreen(saving: false, saveFailed: false));
    await tester.pumpAndSettle();
    expect(find.text('ยังไม่มีเบอร์ที่ยกเว้น'), findsOneWidget);

    // Reopen form: fields are blank.
    await tester.tap(find.text('เพิ่มเบอร์'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(find.byKey(const ValueKey('bypass_name'))).controller!.text, isEmpty);
    expect(
      tester.widget<TextFormField>(find.byKey(const ValueKey('bypass_phone'))).controller!.text,
      isEmpty,
    );
  });

  testWidgets('cancel clears fields and system back returns to list unless saving', (tester) async {
    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: BypassScreen(
          entries: const [],
          initialShowForm: true,
          saving: true,
          onRetryLoad: () {},
          onAdd: (_) {},
          onRemove: (_) {},
        ),
      ),
    );
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('เพิ่มเบอร์ที่ไม่ต้องวิเคราะห์'), findsOneWidget);

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: BypassScreen(
          key: const ValueKey('not_saving'),
          entries: const [],
          initialShowForm: true,
          saving: false,
          onRetryLoad: () {},
          onAdd: (_) {},
          onRemove: (_) {},
        ),
      ),
    );
    await tester.enterText(find.byKey(const ValueKey('bypass_name')), 'ต้น');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('ยังไม่มีเบอร์ที่ยกเว้น'), findsOneWidget);

    await tester.tap(find.text('เพิ่มเบอร์'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(find.byKey(const ValueKey('bypass_name'))).controller!.text, isEmpty);
  });

  testWidgets('list shows saving/saveFailed banners, disables remove while saving, and calls onBack', (
    tester,
  ) async {
    var backCalls = 0;

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: BypassScreen(
          entries: const [BypassEntry(id: '1', name: 'นิด', maskedPhone: '09X-XXX-5218')],
          saving: true,
          onBack: () => backCalls++,
          onRetryLoad: () {},
          onAdd: (_) {},
          onRemove: (_) {},
        ),
      ),
    );

    expect(find.text('กำลังบันทึก...'), findsOneWidget);
    final removeButton = tester.widget<IconButton>(
      find.ancestor(of: find.byTooltip('นำ นิด ออก'), matching: find.byType(IconButton)),
    );
    expect(removeButton.onPressed, isNull);
    await tester.tap(find.byTooltip('ย้อนกลับ'));
    await tester.pump();
    expect(backCalls, 1);

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: BypassScreen(
          entries: const [BypassEntry(id: '1', name: 'นิด', maskedPhone: '09X-XXX-5218')],
          saveFailed: true,
          onRetryLoad: () {},
          onAdd: (_) {},
          onRemove: (_) {},
        ),
      ),
    );
    expect(find.text('บันทึกไม่สำเร็จ กรุณาลองอีกครั้ง'), findsOneWidget);
  });

  testWidgets('remove button semantics has both label and tap action, and cancel does not remove', (
    tester,
  ) async {
    BypassEntry? removed;
    const entry = BypassEntry(id: '1', name: 'นิด', maskedPhone: '09X-XXX-5218');
    final handle = tester.ensureSemantics();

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

    final node = tester.getSemantics(find.bySemanticsLabel('นำ นิด ออก'));
    expect(node.label, contains('นำ นิด ออก'));
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);

    await tester.tap(find.byTooltip('นำ นิด ออก'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ยกเลิก'));
    await tester.pumpAndSettle();
    expect(removed, isNull);

    await tester.tap(find.byTooltip('นำ นิด ออก'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('นำออก'));
    await tester.pumpAndSettle();
    expect(removed, entry);
    handle.dispose();
  });

  testWidgets('search matches name and visible masked digits, clear restores list, and spoof warning shows', (
    tester,
  ) async {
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

    await tester.enterText(find.byType(TextField), '5218');
    await tester.pump();
    expect(find.text('นิด'), findsOneWidget);
    expect(find.text('ต้น'), findsNothing);

    await tester.enterText(find.byType(TextField), 'ไม่ตรง');
    await tester.pump();
    expect(find.text('ไม่พบเบอร์ที่ค้นหา'), findsOneWidget);

    await tester.tap(find.text('ล้างการค้นหา'));
    await tester.pump();
    expect(find.text('นิด'), findsOneWidget);
    expect(find.text('ต้น'), findsOneWidget);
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

    await tester.enterText(find.byKey(const ValueKey('bypass_name')), 'ก' * 81);
    await tester.enterText(find.byKey(const ValueKey('bypass_phone')), '123');
    await tester.tap(find.text('บันทึกเบอร์'));
    await tester.pump();

    expect(added, isNull);
    expect(find.text('ชื่อต้องไม่เกิน 80 ตัวอักษร'), findsOneWidget);
    expect(find.text('กรุณากรอกเบอร์โทรศัพท์ไทยให้ถูกต้อง'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('bypass_name')), 'นิด');
    await tester.enterText(find.byKey(const ValueKey('bypass_phone')), '081-234-5678');
    await tester.tap(find.text('บันทึกเบอร์'));
    await tester.pump();

    expect(added?.name, 'นิด');
    expect(added?.phoneE164, '+66812345678');
  });

  for (final brightness in Brightness.values) {
    for (final (label, widget) in [
      ('empty', BypassScreen(entries: const [], onRetryLoad: () {}, onAdd: (_) {}, onRemove: (_) {})),
      (
        'loading',
        BypassScreen(
          entries: const [],
          loadState: BypassLoadState.loading,
          onRetryLoad: () {},
          onAdd: (_) {},
          onRemove: (_) {},
        ),
      ),
      (
        'loadFailed',
        BypassScreen(
          entries: const [],
          loadState: BypassLoadState.loadFailed,
          onRetryLoad: () {},
          onAdd: (_) {},
          onRemove: (_) {},
        ),
      ),
      (
        'noMatch',
        BypassScreen(
          entries: const [BypassEntry(id: '1', name: 'นิด', maskedPhone: '09X-XXX-5218')],
          initialQuery: 'none',
          onRetryLoad: () {},
          onAdd: (_) {},
          onRemove: (_) {},
        ),
      ),
      (
        'form',
        BypassScreen(
          entries: const [],
          initialShowForm: true,
          onRetryLoad: () {},
          onAdd: (_) {},
          onRemove: (_) {},
        ),
      ),
      (
        'saving',
        BypassScreen(
          entries: const [],
          initialShowForm: true,
          saving: true,
          onRetryLoad: () {},
          onAdd: (_) {},
          onRemove: (_) {},
        ),
      ),
      (
        'saveFailed',
        BypassScreen(
          entries: const [],
          initialShowForm: true,
          saveFailed: true,
          onRetryLoad: () {},
          onAdd: (_) {},
          onRemove: (_) {},
        ),
      ),
    ]) {
      testWidgets('E3 $label ($brightness) fits width 320 at 200% text scale and meets guidelines', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final handle = tester.ensureSemantics();
        await tester.pumpWidget(_harness(brightness: brightness, textScale: 2.0, child: widget));
        await tester.pump();

        expect(tester.takeException(), isNull);
        final rect = tester.getRect(find.byType(FilledButton));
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
