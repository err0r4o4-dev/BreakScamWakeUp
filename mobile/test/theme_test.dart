import 'package:breakscamwakeup/src/call_api.dart';
import 'package:breakscamwakeup/src/call_controller.dart';
import 'package:breakscamwakeup/src/contacts_screen.dart';
import 'package:breakscamwakeup/src/screens.dart';
import 'package:breakscamwakeup/src/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

void main() {
  late FakeApi api;
  late CallController controller;

  setUp(() {
    api = FakeApi();
  });

  Future<void> showHighRisk(WidgetTester tester, Widget app) async {
    await tester.pumpWidget(app);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    api.calls = [ringing];
    await controller.refresh();
    await tester.pump();
    await controller.answer();
    await tester.pump();
    api.reasons = ['fear', 'money_request'];
    api.calls = [analyzed(Risk.high)];
    await controller.refresh();
    await tester.pump();
  }

  void expectHighRiskMessages(WidgetTester tester) {
    expect(find.text('อาจเป็นการหลอกลวง'), findsOneWidget);
    expect(find.text('อย่าเพิ่งโอนเงิน ให้รหัส หรือติดตั้งแอป'), findsOneWidget);
    expect(find.text('• ขอให้โอนหรือจ่ายเงิน'), findsOneWidget);
    expect(find.text('• ทำให้คุณตกใจกลัว'), findsOneWidget);
    expect(find.text('คุยต่อ'), findsOneWidget);
    expect(find.text('วางสาย'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }

  void expectThemeColors(WidgetTester tester, Brightness brightness) {
    final context = tester.element(find.byType(TalkingScreen));
    final expected = brightness == Brightness.light ? AppColors.light : AppColors.dark;
    expect(Theme.of(context).brightness, brightness);
    expect(Theme.of(context).scaffoldBackgroundColor, expected.background);
    expect(AppColors.of(context).high, expected.high);
    expect(AppColors.of(context).highFill, expected.highFill);
  }

  for (final (mode, brightness) in [(ThemeMode.light, Brightness.light), (ThemeMode.dark, Brightness.dark)]) {
    testWidgets('high-risk warning renders in explicit ${mode.name} theme', (tester) async {
      controller = CallController(api, FakeRoom.new, FakeBackground());
      await showHighRisk(
        tester,
        MaterialApp(
          theme: appTheme(Brightness.light),
          darkTheme: appTheme(Brightness.dark),
          themeMode: mode,
          home: ListenableBuilder(listenable: controller, builder: (context, _) => TalkingScreen(controller)),
        ),
      );
      expectThemeColors(tester, brightness);
      expectHighRiskMessages(tester);
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets('CallApp follows System platformBrightness (${brightness.name}) on high-risk warning', (
      tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      controller = CallController(api, FakeRoom.new, FakeBackground());
      await showHighRisk(tester, CallApp(controller));
      expectThemeColors(tester, brightness);
      expectHighRiskMessages(tester);
    });
  }

  testWidgets('bottom nav labels, dialog title, and field error use Inter and Noto Sans Thai', (
    tester,
  ) async {
    TextStyle resolvedStyleOf(Finder finder) {
      final widget = tester.widget<Text>(finder);
      final context = tester.element(finder);
      return DefaultTextStyle.of(context).style.merge(widget.style);
    }

    void expectAppFont(String label, Finder finder) {
      final style = resolvedStyleOf(finder);
      expect(style.fontFamily, 'Inter', reason: '$label fontFamily');
      expect(style.fontFamilyFallback, contains('Noto Sans Thai'), reason: '$label fontFamilyFallback');
    }

    controller = CallController(api, FakeRoom.new, FakeBackground());
    await tester.pumpWidget(CallApp(controller));
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await tester.pump();

    expectAppFont('bottom nav home', find.text('หน้าหลัก'));
    expectAppFont('bottom nav contacts', find.text('คนที่ไว้ใจ'));
    expectAppFont('bottom nav settings', find.text('ตั้งค่า'));

    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(Brightness.light),
        home: ContactFormScreen(
          controller: controller,
          contact: const Contact(
            id: 'c1',
            name: 'แม่',
            relationship: 'แม่',
            phone: '+66812345678',
            priority: 1,
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.enterText(find.byType(TextFormField).first, '');
    await tester.tap(find.text('บันทึก'));
    await tester.pump();
    expectAppFont('field error', find.text('กรุณากรอกชื่อ'));

    await tester.tap(find.text('ลบรายชื่อ'));
    await tester.pumpAndSettle();
    expectAppFont('dialog title', find.text('ลบแม่ออกจากรายชื่อไหม'));
  });
}
