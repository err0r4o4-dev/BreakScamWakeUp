import 'package:breakscamwakeup/src/consent_screen.dart';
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
  testWidgets('A4-01 starts all 3 consents unchecked and emits selected values', (tester) async {
    ConsentChoices? emitted;

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: ConsentScreen(
          onContinue: (choices) => emitted = choices,
          onRequestMicrophone: () {},
          onRequestNotifications: () {},
          onRequestContacts: () {},
          onOpenSettings: () {},
          onDoLater: () {},
        ),
      ),
    );

    final boxes = tester.widgetList<Checkbox>(find.byType(Checkbox)).toList();
    expect(boxes.length, 3);
    expect(boxes.every((b) => b.value == false), isTrue);

    await tester.tap(find.text('ยินยอมให้ AI วิเคราะห์เสียงสายโทรศัพท์'));
    await tester.pump();
    await tester.tap(find.text('ดำเนินการต่อ'));
    await tester.pumpAndSettle();

    expect(emitted?.analyzeCalls, isTrue);
    expect(emitted?.noAudioOrHistory, isFalse);
    expect(emitted?.callerNotice, isFalse);
    expect(find.text('อนุญาตสิทธิ์ที่จำเป็น'), findsOneWidget);
  });

  testWidgets('A4-02 denied microphone shows open settings and do later callbacks', (tester) async {
    var settingsCalls = 0;
    var laterCalls = 0;

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: ConsentScreen(
          initialStep: ConsentStep.permissions,
          microphoneStatus: PermissionStatusView.denied,
          notificationsStatus: PermissionStatusView.granted,
          contactsStatus: PermissionStatusView.notGranted,
          onContinue: (_) {},
          onRequestMicrophone: () {},
          onRequestNotifications: () {},
          onRequestContacts: () {},
          onOpenSettings: () => settingsCalls++,
          onDoLater: () => laterCalls++,
        ),
      ),
    );

    expect(find.text('ถูกปฏิเสธ'), findsOneWidget);
    expect(find.text('อนุญาตแล้ว'), findsOneWidget);
    expect(find.text('ยังไม่อนุญาต'), findsOneWidget);

    await tester.tap(find.text('ไปตั้งค่าเครื่อง'));
    await tester.tap(find.text('ทำทีหลัง'));
    await tester.pump();

    expect(settingsCalls, 1);
    expect(laterCalls, 1);
  });

  testWidgets('all 3 permission buttons call their own callbacks', (tester) async {
    var micCalls = 0;
    var notifCalls = 0;
    var contactCalls = 0;

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: ConsentScreen(
          initialStep: ConsentStep.permissions,
          onContinue: (_) {},
          onRequestMicrophone: () => micCalls++,
          onRequestNotifications: () => notifCalls++,
          onRequestContacts: () => contactCalls++,
          onOpenSettings: () {},
          onDoLater: () {},
        ),
      ),
    );

    await tester.ensureVisible(find.text('อนุญาตไมโครโฟน'));
    await tester.tap(find.text('อนุญาตไมโครโฟน'));
    await tester.ensureVisible(find.text('อนุญาตการแจ้งเตือน'));
    await tester.tap(find.text('อนุญาตการแจ้งเตือน'));
    await tester.ensureVisible(find.text('อนุญาตรายชื่อ (ไม่บังคับ)'));
    await tester.tap(find.text('อนุญาตรายชื่อ (ไม่บังคับ)'));
    await tester.pump();

    expect(micCalls, 1);
    expect(notifCalls, 1);
    expect(contactCalls, 1);
  });

  testWidgets('granted microphone shows next button separate from do later', (tester) async {
    var nextCalls = 0;
    var laterCalls = 0;

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: ConsentScreen(
          initialStep: ConsentStep.permissions,
          microphoneStatus: PermissionStatusView.granted,
          notificationsStatus: PermissionStatusView.granted,
          contactsStatus: PermissionStatusView.granted,
          onContinue: (_) {},
          onRequestMicrophone: () {},
          onRequestNotifications: () {},
          onRequestContacts: () {},
          onOpenSettings: () {},
          onDoLater: () => laterCalls++,
          onNext: () => nextCalls++,
        ),
      ),
    );

    await tester.tap(find.text('ถัดไป'));
    await tester.tap(find.text('ทำทีหลัง'));
    await tester.pump();

    expect(nextCalls, 1);
    expect(laterCalls, 1);
  });

  for (final brightness in Brightness.values) {
    for (final step in ConsentStep.values) {
      testWidgets('A4 ($step, $brightness) fits width 320 at 200% text scale and meets guidelines', (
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
            child: ConsentScreen(
              initialStep: step,
              microphoneStatus: PermissionStatusView.denied,
              notificationsStatus: PermissionStatusView.granted,
              contactsStatus: PermissionStatusView.notGranted,
              onContinue: (_) {},
              onRequestMicrophone: () {},
              onRequestNotifications: () {},
              onRequestContacts: () {},
              onOpenSettings: () {},
              onDoLater: () {},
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
