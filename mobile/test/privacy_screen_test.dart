import 'package:breakscamwakeup/src/consent_screen.dart' show PermissionStatusView;
import 'package:breakscamwakeup/src/privacy_screen.dart';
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
  testWidgets('blocks withdraw and delete when forwarding is not confirmed off', (tester) async {
    var withdrawn = 0;
    var deleted = 0;
    var viewedGuide = 0;

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: PrivacyScreen(
          microphoneStatus: PermissionStatusView.denied,
          forwardingOffStatus: ForwardingOffStatus.stillOn,
          onOpenSettings: () {},
          onViewDisableForwarding: () => viewedGuide++,
          onWithdrawConsent: () => withdrawn++,
          onDeleteAccount: () => deleted++,
        ),
      ),
    );

    expect(find.text('ลบประวัติทั้งหมด'), findsNothing);
    expect(find.textContaining('ประวัติสาย'), findsOneWidget); // states it is NOT stored

    final withdrawButton = tester.widget<OutlinedButton>(
      find.ancestor(of: find.text('ถอนความยินยอม'), matching: find.byType(OutlinedButton)),
    );
    final deleteButton = tester.widget<FilledButton>(
      find.ancestor(of: find.text('ลบบัญชี'), matching: find.byType(FilledButton)),
    );
    expect(withdrawButton.onPressed, isNull);
    expect(deleteButton.onPressed, isNull);

    await tester.ensureVisible(find.text('ดูวิธีปิดการโอนสาย'));
    await tester.tap(find.text('ดูวิธีปิดการโอนสาย'));
    await tester.pump();
    expect(viewedGuide, 1);
    expect(withdrawn, 0);
    expect(deleted, 0);
  });

  testWidgets('confirms withdraw and delete when forwarding is confirmed off', (tester) async {
    var withdrawn = 0;
    var deleted = 0;

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: PrivacyScreen(
          microphoneStatus: PermissionStatusView.granted,
          forwardingOffStatus: ForwardingOffStatus.confirmedOff,
          consentGranted: true,
          onOpenSettings: () {},
          onViewDisableForwarding: () {},
          onWithdrawConsent: () => withdrawn++,
          onDeleteAccount: () => deleted++,
        ),
      ),
    );

    await tester.ensureVisible(find.text('ถอนความยินยอม'));
    await tester.tap(find.text('ถอนความยินยอม'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'ถอนความยินยอม'),
      ),
    );
    await tester.pumpAndSettle();
    expect(withdrawn, 1);

    await tester.ensureVisible(find.text('ลบบัญชี'));
    await tester.tap(find.text('ลบบัญชี'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(AlertDialog), matching: find.widgetWithText(FilledButton, 'ลบบัญชี')),
    );
    await tester.pumpAndSettle();
    expect(deleted, 1);
  });

  for (final brightness in Brightness.values) {
    testWidgets('E5 ($brightness) fits width 320 at 200% text scale and meets guidelines', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _harness(
          brightness: brightness,
          textScale: 2.0,
          child: PrivacyScreen(
            microphoneStatus: PermissionStatusView.denied,
            forwardingOffStatus: ForwardingOffStatus.stillOn,
            onOpenSettings: () {},
            onViewDisableForwarding: () {},
            onWithdrawConsent: () {},
            onDeleteAccount: () {},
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
