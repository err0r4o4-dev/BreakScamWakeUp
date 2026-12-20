import 'package:breakscamwakeup/src/call_api.dart';
import 'package:breakscamwakeup/src/call_controller.dart';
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
}
