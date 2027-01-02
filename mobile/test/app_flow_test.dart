import 'dart:async';

import 'package:breakscamwakeup/src/about_screen.dart';
import 'package:breakscamwakeup/src/after_call_screen.dart';
import 'package:breakscamwakeup/src/auth_api.dart';
import 'package:breakscamwakeup/src/auth_session.dart';
import 'package:breakscamwakeup/src/bypass_screen.dart';
import 'package:breakscamwakeup/src/call_api.dart';
import 'package:breakscamwakeup/src/call_controller.dart';
import 'package:breakscamwakeup/src/consent_screen.dart';
import 'package:breakscamwakeup/src/contacts_screen.dart';
import 'package:breakscamwakeup/src/first_contact_screen.dart';
import 'package:breakscamwakeup/src/forwarding_screen.dart';
import 'package:breakscamwakeup/src/forwarding_status_screen.dart';
import 'package:breakscamwakeup/src/home_screen.dart';
import 'package:breakscamwakeup/src/intro_screen.dart';
import 'package:breakscamwakeup/src/login_screen.dart';
import 'package:breakscamwakeup/src/outage_screen.dart';
import 'package:breakscamwakeup/src/privacy_screen.dart';
import 'package:breakscamwakeup/src/screens.dart';
import 'package:breakscamwakeup/src/support_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

class _AuthApi implements AuthApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw const AuthUnavailable();
}

const _nid = Contact(id: 'c-1', name: 'นิด', relationship: 'ลูกสาว', phone: '+66812345678');

/// Lets a contact be saved only when the test says so.
class _SlowApi extends FakeApi {
  final gate = Completer<void>();

  @override
  Future<Contact> createContact({
    required String name,
    required String relationship,
    required String phone,
  }) async {
    await gate.future;
    return super.createContact(name: name, relationship: relationship, phone: phone);
  }
}

void main() {
  late FakeApi api;
  late FakeDialer dialer;
  late CallController controller;
  late AuthSession session;

  setUp(() {
    api = FakeApi();
    dialer = FakeDialer();
  });

  void useSize(WidgetTester tester) {
    tester.view
      ..physicalSize = const Size(390, 1400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> show(WidgetTester tester, {bool signIn = false, Future<void> Function()? startup}) async {
    useSize(tester);
    controller = CallController(api, FakeRoom.new, FakeBackground(), dialer: dialer);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    if (!signIn) {
      await tester.pumpWidget(CallApp(controller, startup: startup == null ? null : (_) => startup()));
      return;
    }
    final authApi = _AuthApi();
    session = AuthSession(authApi, onSignedOut: () => controller.stop());
    await tester.pumpWidget(CallApp(controller, authApi: authApi, session: session, onboarding: true));
  }

  Future<void> signIn(WidgetTester tester) async {
    session.signIn(
      AuthTokens(
        accessToken: 'a',
        refreshToken: 'r',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      ),
    );
    await controller.refresh();
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label).last);
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  Future<void> ring(WidgetTester tester) async {
    api.calls = [ringing];
    await controller.refresh();
    await tester.pumpAndSettle();
  }

  Future<void> openSettings(WidgetTester tester) async {
    await show(tester);
    await controller.refresh();
    await tester.pumpAndSettle();
    await tap(tester, 'ตั้งค่า');
  }

  Future<void> endCall(WidgetTester tester) async {
    api.calls = [];
    await controller.hangUp();
    await controller.refresh();
    await tester.pumpAndSettle();
  }

  group('settings pages', () {
    for (final (row, page) in [
      ('การโอนสาย', ForwardingStatusScreen),
      ('เบอร์ที่ไม่ต้องวิเคราะห์', BypassScreen),
      ('ความเป็นส่วนตัวและสิทธิ์', PrivacyScreen),
      ('ช่วยเหลือ', SupportScreen),
      ('เกี่ยวกับแอป', AboutScreen),
    ]) {
      testWidgets('$row opens and goes back', (tester) async {
        await openSettings(tester);
        await tap(tester, row);
        expect(find.byType(page), findsOneWidget);
        await tester.tap(find.byTooltip('ย้อนกลับ'));
        await tester.pumpAndSettle();
        expect(find.byType(page), findsNothing);
        expect(find.byType(NavigationBar), findsOneWidget);
      });
    }

    testWidgets('the forwarding setup never claims a test that did not run', (tester) async {
      await openSettings(tester);
      await tap(tester, 'ตั้งค่าการโอนสาย');
      expect(find.byType(ForwardingScreen), findsOneWidget);
      await tap(tester, 'AIS');
      await tap(tester, 'ถัดไป');
      await tap(tester, 'ถัดไป');
      await tap(tester, 'ไปขั้นทดสอบ');
      await tap(tester, 'โทรทดสอบ');
      expect(find.text('เวอร์ชันนี้ยังทดสอบการโอนสายไม่ได้'), findsOneWidget);
      await tap(tester, 'เข้าใจแล้ว');
      expect(find.text('ทดสอบสำเร็จ'), findsNothing);
      await tap(tester, 'ทำทีหลัง');
      expect(find.byType(ForwardingScreen), findsNothing);
    });

    testWidgets('bypass numbers say they cannot be saved before the user types one', (tester) async {
      await openSettings(tester);
      await tap(tester, 'เบอร์ที่ไม่ต้องวิเคราะห์');
      expect(find.text('เวอร์ชันนี้ยังเพิ่มเบอร์ไม่ได้ ทุกสายจึงวิเคราะห์ได้ตามปกติ'), findsOneWidget);
      await tap(tester, 'เพิ่มเบอร์');
      expect(find.byKey(const ValueKey('bypass_name')), findsNothing);
    });

    testWidgets('permissions the app did not check are not shown as refused or granted', (tester) async {
      await openSettings(tester);
      await tap(tester, 'ความเป็นส่วนตัวและสิทธิ์');
      expect(find.text('ดูในตั้งค่าเครื่อง'), findsNWidgets(3));
      expect(find.text('ยังไม่อนุญาต'), findsNothing);
      expect(find.text('อนุญาตแล้ว'), findsNothing);
    });

    testWidgets('help leads to contacts, analysis steps and turning forwarding off', (tester) async {
      await openSettings(tester);
      await tap(tester, 'ช่วยเหลือ');
      await tap(tester, 'วิธีเปิดการวิเคราะห์');
      expect(find.byType(AlertDialog), findsOneWidget);
      await tap(tester, 'เข้าใจแล้ว');
      await tap(tester, 'วิธีปิดการโอนสาย');
      expect(find.text('เปิดแอปโทรศัพท์ปกติของเครื่อง'), findsOneWidget);
      await tester.tap(find.byTooltip('ย้อนกลับ'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('ย้อนกลับ'));
      await tester.pumpAndSettle();
      await tap(tester, 'จัดการคนที่ไว้ใจ');
      expect(find.byType(SupportScreen), findsNothing);
      expect(find.byType(ContactsScreen), findsOneWidget);
    });
  });

  group('calls come first', () {
    testWidgets('an incoming call closes an open page', (tester) async {
      await openSettings(tester);
      await tap(tester, 'เกี่ยวกับแอป');
      await ring(tester);
      expect(find.byType(AboutScreen), findsNothing);
      expect(find.text('รับสาย').hitTestable(), findsOneWidget);
    });

    testWidgets('an incoming call closes an open dialog', (tester) async {
      await openSettings(tester);
      await tap(tester, 'ช่วยเหลือ');
      await tap(tester, 'วิธีเปิดการวิเคราะห์');
      await ring(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('รับสาย').hitTestable(), findsOneWidget);
    });

    testWidgets('a contact saved while the call arrives does not close the call screen', (tester) async {
      final slow = _SlowApi();
      api = slow;
      await show(tester);
      await controller.refresh();
      await tester.pumpAndSettle();
      await tap(tester, 'คนที่ไว้ใจ');
      await tap(tester, 'เพิ่มคนที่ไว้ใจ');
      for (final (i, value) in ['นิด', '0812345678', 'ลูกสาว'].indexed) {
        await tester.enterText(find.byType(TextFormField).at(i), value);
      }
      final save = find.descendant(of: find.byType(ContactFormScreen), matching: find.byType(FilledButton));
      await tester.ensureVisible(save.first);
      await tester.tap(save.first);
      await tester.pump();
      api.calls = [ringing];
      await controller.refresh();
      await tester.pump(); // the form is still fading out when its save finishes
      slow.gate.complete();
      await tester.pumpAndSettle();
      expect(api.log, contains('createContact นิด'));
      expect(find.text('รับสาย').hitTestable(), findsOneWidget);
    });

    testWidgets('the splash gives way to a call', (tester) async {
      final ready = Completer<void>();
      await show(tester, startup: () => ready.future);
      expect(find.byType(SplashScreen), findsOneWidget);
      await ring(tester);
      expect(find.text('รับสาย').hitTestable(), findsOneWidget);
    });
  });

  group('first run', () {
    testWidgets('the splash ends when startup does, even if it fails', (tester) async {
      final ready = Completer<void>();
      await show(tester, startup: () => ready.future);
      expect(find.byType(SplashScreen), findsOneWidget);
      ready.completeError(Exception('no logo'));
      await tester.pumpAndSettle();
      expect(find.byType(SplashScreen), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('goes from introduction to home in order', (tester) async {
      await show(tester, signIn: true);
      expect(find.byType(IntroScreen), findsOneWidget);
      await tap(tester, 'ข้าม');
      expect(find.byType(LoginScreen), findsOneWidget);
      await signIn(tester);
      expect(find.byType(ConsentScreen), findsOneWidget);
      await tap(tester, 'ดำเนินการต่อ');
      expect(find.text('แอปจะขอสิทธิ์นี้เมื่อคุณรับสายครั้งแรก'), findsOneWidget);
      expect(find.text('แอปขอสิทธิ์นี้ตอนเปิดแอป ดูได้ในตั้งค่าเครื่อง'), findsOneWidget);
      await tap(tester, 'ถัดไป');
      expect(find.byType(ForwardingScreen), findsOneWidget);
      await tap(tester, 'ทำทีหลัง');
      expect(find.byType(FirstContactScreen), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('first_contact_name')), 'นิด');
      await tester.enterText(find.byKey(const ValueKey('first_contact_phone')), '0812345678');
      await tester.enterText(find.byKey(const ValueKey('first_contact_relation')), 'ลูกสาว');
      await tap(tester, 'เพิ่มคนที่ไว้ใจ');
      expect(api.contactList.single.phone, '+66812345678');
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    Future<void> toForwarding(WidgetTester tester) async {
      await show(tester, signIn: true);
      await tap(tester, 'ข้าม');
      await signIn(tester);
      await tap(tester, 'ดำเนินการต่อ');
      await tap(tester, 'ถัดไป');
    }

    testWidgets('a contact that cannot be saved keeps the form and says why', (tester) async {
      await toForwarding(tester);
      await tap(tester, 'ทำทีหลัง');
      await tester.enterText(find.byKey(const ValueKey('first_contact_name')), 'นิด');
      await tester.enterText(find.byKey(const ValueKey('first_contact_phone')), '0812345678');
      await tester.enterText(find.byKey(const ValueKey('first_contact_relation')), 'ลูกสาว');
      api.contactError = Exception('offline');
      await tap(tester, 'เพิ่มคนที่ไว้ใจ');
      expect(find.text('บันทึกไม่สำเร็จ กรุณาลองอีกครั้ง'), findsOneWidget);
      expect(find.text('นิด'), findsOneWidget);
    });

    testWidgets('someone who already has a trusted contact is not asked for the first one', (tester) async {
      api.contactList = const [_nid];
      await toForwarding(tester);
      await tap(tester, 'ทำทีหลัง');
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('a call interrupts the setup, which then goes on where it was', (tester) async {
      await toForwarding(tester);
      await ring(tester);
      expect(find.text('รับสาย').hitTestable(), findsOneWidget);
      await endCall(tester);
      expect(find.byType(ForwardingScreen), findsOneWidget);
    });

    testWidgets('signing out closes pages, and the next account sets up again without the introduction', (
      tester,
    ) async {
      await toForwarding(tester);
      await tap(tester, 'ทำทีหลัง');
      await tap(tester, 'ข้ามไปก่อน');
      await tap(tester, 'ข้ามไปก่อน');
      await tap(tester, 'ตั้งค่า');
      await tap(tester, 'เกี่ยวกับแอป');
      unawaited(session.logout());
      await tester.pumpAndSettle();
      expect(find.byType(AboutScreen), findsNothing);
      expect(find.byType(LoginScreen), findsOneWidget);
      await signIn(tester);
      expect(find.byType(ConsentScreen), findsOneWidget);
    });
  });

  group('after a call', () {
    Future<void> talk(WidgetTester tester) async {
      api.contactList = const [_nid];
      await show(tester);
      await ring(tester);
      await controller.answer();
      api
        ..reasons = ['fear', 'money_request']
        ..calls = [analyzed(Risk.critical)];
      await controller.refresh();
      await tester.pump();
    }

    Future<void> endHelp(WidgetTester tester) async {
      await controller.requestHelp();
      await endCall(tester);
    }

    for (final status in [HelpStatus.calling, HelpStatus.failed]) {
      testWidgets('help that ends while ${status.name} leads to the questions, then nothing is kept', (
        tester,
      ) async {
        await talk(tester);
        api.helpState = Help(id: 'help-1', status: status, contactId: 'c-1');
        await endHelp(tester);
        expect(find.byType(AfterCallScreen), findsOneWidget);
        expect(controller.ended!.callerPhone, '02-XXX-XXXX');
        expect(controller.ended!.tactics, ['fear', 'money_request']);
        expect(controller.ended!.contactName, 'นิด');
        controller.dismissEnded();
        await tester.pumpAndSettle();
        expect(controller.ended, isNull);
        expect(find.byType(HomeScreen), findsOneWidget);
      });
    }

    testWidgets('a call without help ends on the home screen', (tester) async {
      await talk(tester);
      await endCall(tester);
      expect(controller.ended, isNull);
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('a new call shows at once, and answering it forgets the last one', (tester) async {
      await talk(tester);
      await endHelp(tester);
      await ring(tester);
      expect(find.text('รับสาย').hitTestable(), findsOneWidget);
      await controller.answer();
      expect(controller.ended, isNull);
    });

    testWidgets('signing out forgets the last call', (tester) async {
      await talk(tester);
      await endHelp(tester);
      controller.stop();
      expect(controller.ended, isNull);
      await tester.pumpAndSettle();
    });

    testWidgets('a phone that cannot open its dialer tells the user which number to dial', (tester) async {
      await talk(tester);
      await endHelp(tester);
      await tap(tester, 'ใช่ ให้ไปแล้ว');
      expect(dialer.numbers, isEmpty);
      dialer.error = Exception('no dialer');
      await tester.tap(find.textContaining('1441').hitTestable().last);
      await tester.pumpAndSettle();
      expect(dialer.numbers, ['1441']);
      expect(find.text('เปิดแอปโทรศัพท์ แล้วกด 1441 เพื่อโทรออก'), findsOneWidget);
    });
  });

  testWidgets('the offline card opens the outage page, which closes once the app is online', (tester) async {
    api.listError = Exception('offline');
    await show(tester);
    await controller.refresh();
    await tester.pumpAndSettle();
    await tap(tester, 'ดูวิธีแก้ไข');
    await tester.tap(find.byTooltip('ย้อนกลับ'));
    await tester.pumpAndSettle();
    expect(find.byType(OutageScreen), findsNothing);
    await tap(tester, 'ดูวิธีแก้ไข');
    expect(find.byType(OutageScreen), findsOneWidget);
    await tap(tester, 'ลองเชื่อมต่ออีกครั้ง');
    expect(find.byType(OutageScreen), findsOneWidget);
    api.listError = null;
    await tap(tester, 'ลองเชื่อมต่ออีกครั้ง');
    expect(find.byType(OutageScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('settings and outage pages fit at 320 px and 200% text, ${brightness.name}', (tester) async {
      tester.platformDispatcher
        ..textScaleFactorTestValue = 2
        ..platformBrightnessTestValue = brightness
        ..accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      api.listError = Exception('offline');
      await show(tester);
      tester.view.physicalSize = const Size(320, 568);
      await controller.refresh();
      await tester.pumpAndSettle();
      await tap(tester, 'ดูวิธีแก้ไข');
      expect(find.text('ลองเชื่อมต่ออีกครั้ง').hitTestable(), findsOneWidget);
      api.listError = null;
      await tap(tester, 'ลองเชื่อมต่ออีกครั้ง');
      await tap(tester, 'ตั้งค่า');
      for (final row in [
        'การโอนสาย',
        'เบอร์ที่ไม่ต้องวิเคราะห์',
        'ความเป็นส่วนตัวและสิทธิ์',
        'ช่วยเหลือ',
        'เกี่ยวกับแอป',
      ]) {
        await tap(tester, row);
        expect(tester.takeException(), isNull, reason: row);
        await tester.tap(find.byTooltip('ย้อนกลับ'));
        await tester.pumpAndSettle();
      }
      expect(find.byType(NavigationBar), findsOneWidget);
    });

    testWidgets('setup fits at 320 px and 200% text, ${brightness.name}', (tester) async {
      tester.platformDispatcher
        ..textScaleFactorTestValue = 2
        ..platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await show(tester, signIn: true);
      tester.view.physicalSize = const Size(320, 568);
      await tester.pumpAndSettle();
      await tap(tester, 'ข้าม');
      await signIn(tester);
      await tap(tester, 'ดำเนินการต่อ');
      await tap(tester, 'ถัดไป');
      await tap(tester, 'ทำทีหลัง');
      await tester.enterText(find.byKey(const ValueKey('first_contact_name')), 'นิด');
      await tester.enterText(find.byKey(const ValueKey('first_contact_phone')), '0812345678');
      await tester.enterText(find.byKey(const ValueKey('first_contact_relation')), 'ลูกสาว');
      api.contactError = const ContactConflict();
      await tap(tester, 'เพิ่มคนที่ไว้ใจ');
      expect(find.text('เบอร์นี้มีอยู่ในรายชื่อแล้ว กรุณาใช้เบอร์อื่น'), findsOneWidget);
      expect(find.text('เพิ่มคนที่ไว้ใจ').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
