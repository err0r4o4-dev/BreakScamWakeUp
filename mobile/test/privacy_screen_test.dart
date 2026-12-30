import 'package:breakscamwakeup/src/consent_screen.dart' show PermissionStatusView;
import 'package:breakscamwakeup/src/privacy_screen.dart';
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
  testWidgets('blocks withdraw when consentGranted is false while delete stays enabled if confirmedOff', (
    tester,
  ) async {
    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: PrivacyScreen(
          microphoneStatus: PermissionStatusView.granted,
          consentGranted: false,
          forwardingOffStatus: ForwardingOffStatus.confirmedOff,
          onOpenSettings: () {},
          onViewDisableForwarding: () {},
          onWithdrawConsent: () {},
          onDeleteAccount: () {},
        ),
      ),
    );

    final withdrawButton = tester.widget<OutlinedButton>(
      find.ancestor(of: find.text('ถอนความยินยอม'), matching: find.byType(OutlinedButton)),
    );
    final deleteButton = tester.widget<FilledButton>(
      find.ancestor(of: find.text('ลบบัญชี'), matching: find.byType(FilledButton)),
    );
    expect(withdrawButton.onPressed, isNull);
    expect(deleteButton.onPressed, isNotNull);
  });

  testWidgets('re-checks forwardingOffStatus after dialog confirmation before calling callbacks', (
    tester,
  ) async {
    var deleted = 0;

    Widget buildScreen(ForwardingOffStatus status) => _harness(
      brightness: Brightness.light,
      child: PrivacyScreen(
        microphoneStatus: PermissionStatusView.granted,
        consentGranted: true,
        forwardingOffStatus: status,
        onOpenSettings: () {},
        onViewDisableForwarding: () {},
        onWithdrawConsent: () {},
        onDeleteAccount: () => deleted++,
      ),
    );

    await tester.pumpWidget(buildScreen(ForwardingOffStatus.confirmedOff));
    await tester.ensureVisible(find.text('ลบบัญชี'));
    await tester.tap(find.text('ลบบัญชี'));
    await tester.pumpAndSettle();

    // Parent updates status to stillOn while dialog is open.
    await tester.pumpWidget(buildScreen(ForwardingOffStatus.stillOn));
    await tester.tap(
      find.descendant(of: find.byType(AlertDialog), matching: find.widgetWithText(FilledButton, 'ลบบัญชี')),
    );
    await tester.pumpAndSettle();
    expect(deleted, 0);
  });

  testWidgets('blocks withdraw and delete when forwarding is stillOn or unknown, and handles open settings', (
    tester,
  ) async {
    var withdrawn = 0;
    var deleted = 0;
    var viewedGuide = 0;
    var settingsCalls = 0;
    var backCalls = 0;

    await tester.pumpWidget(
      _harness(
        brightness: Brightness.light,
        child: PrivacyScreen(
          microphoneStatus: PermissionStatusView.denied,
          consentGranted: true,
          forwardingOffStatus: ForwardingOffStatus.unknown,
          onBack: () => backCalls++,
          onOpenSettings: () => settingsCalls++,
          onViewDisableForwarding: () => viewedGuide++,
          onWithdrawConsent: () => withdrawn++,
          onDeleteAccount: () => deleted++,
        ),
      ),
    );

    expect(find.text('ลบประวัติทั้งหมด'), findsNothing);
    expect(find.textContaining('ประวัติสาย'), findsOneWidget);

    await tester.tap(find.byTooltip('ย้อนกลับ'));
    await tester.ensureVisible(find.text('ไปตั้งค่าเครื่อง'));
    await tester.tap(find.text('ไปตั้งค่าเครื่อง'));
    await tester.ensureVisible(find.text('ดูวิธีปิดการโอนสาย'));
    await tester.tap(find.text('ดูวิธีปิดการโอนสาย'));
    await tester.pump();

    expect(backCalls, 1);
    expect(settingsCalls, 1);
    expect(viewedGuide, 1);
    expect(withdrawn, 0);
    expect(deleted, 0);
  });

  testWidgets('confirms withdraw and delete, and tapping dialog barrier cancels', (tester) async {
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

    // Tap barrier to cancel delete dialog.
    await tester.ensureVisible(find.text('ลบบัญชี'));
    await tester.tap(find.text('ลบบัญชี'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(deleted, 0);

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
    for (final (label, actionState, offStatus) in [
      ('working', PrivacyActionState.working, ForwardingOffStatus.confirmedOff),
      ('failed', PrivacyActionState.failed, ForwardingOffStatus.confirmedOff),
      ('unknown', PrivacyActionState.idle, ForwardingOffStatus.unknown),
      ('confirmedOff', PrivacyActionState.idle, ForwardingOffStatus.confirmedOff),
    ]) {
      testWidgets('E5 $label ($brightness) fits width 320 at 200% text scale and meets guidelines', (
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
            child: PrivacyScreen(
              microphoneStatus: PermissionStatusView.denied,
              consentGranted: true,
              forwardingOffStatus: offStatus,
              actionState: actionState,
              onOpenSettings: () {},
              onViewDisableForwarding: () {},
              onWithdrawConsent: () {},
              onDeleteAccount: () {},
            ),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      });
    }
  }
}
