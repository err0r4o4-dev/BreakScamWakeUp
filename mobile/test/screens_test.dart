import 'package:breakscamwakeup/src/call_api.dart';
import 'package:breakscamwakeup/src/call_controller.dart';
import 'package:breakscamwakeup/src/screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

void main() {
  late FakeApi api;
  late FakeDialer dialer;
  late CallController controller;

  setUp(() {
    api = FakeApi();
    dialer = FakeDialer();
  });

  Future<void> show(WidgetTester tester) async {
    // Built here, not in setUp: its futures must belong to the zone the test runs in.
    controller = CallController(api, FakeRoom.new, FakeBackground(), dialer: dialer);
    await tester.pumpWidget(CallApp(controller));
    addTearDown(() => tester.pumpWidget(const SizedBox()));
  }

  testWidgets('answers, mutes and hangs up', (tester) async {
    tester
        .view // the size the screens are designed for: every control is in view without scrolling
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await show(tester);
    expect(find.text('ตอนนี้รับสายไม่ได้'), findsOneWidget);
    api.calls = [ringing];
    await controller.refresh();
    await tester.pump();
    expect(find.text('02-XXX-XXXX'), findsOneWidget);
    await tester.tap(find.text('รับสาย'));
    await tester.pump();
    expect(find.text('AI ไม่ได้ฟัง'), findsOneWidget);
    await tester.tap(find.text('ปิดไมค์'));
    await tester.pump();
    expect(controller.muted, isTrue);
    expect(find.text('เปิดไมค์'), findsOneWidget);
    await tester.tap(find.text('วางสาย'));
    await tester.pump();
    expect(api.log, ['answer call-1', 'end call-1']);
    expect(find.byType(NavigationBar), findsOneWidget);
    api.calls = [];
    await controller.refresh();
    await tester.pump();
    expect(find.text('ยังไม่ได้เปิดการป้องกัน'), findsOneWidget);
  });

  Future<void> see(WidgetTester tester, Call call) async {
    api.calls = [call];
    await controller.refresh();
    await tester.pump();
  }

  Future<void> talk(WidgetTester tester) async {
    await show(tester);
    await see(tester, ringing);
    await controller.answer();
    await tester.pump();
  }

  testWidgets('only an analysis that runs is shown as listening', (tester) async {
    await talk(tester);
    for (final (analysis, shown) in [
      (Analysis.off, 'เริ่มวิเคราะห์'),
      (Analysis.starting, 'กำลังเริ่มวิเคราะห์'),
      (Analysis.stopped, 'เริ่มวิเคราะห์'),
      (Analysis.unavailable, 'AI ขัดข้อง'),
    ]) {
      await see(tester, analyzed(Risk.unknown, analysis));
      expect(find.text(shown), findsOneWidget, reason: '$analysis');
      expect(find.text('AI กำลังฟัง'), findsNothing, reason: '$analysis');
      expect(find.text('ยังไม่พบความเสี่ยง'), findsNothing);
    }
    await see(tester, analyzed(Risk.low));
    expect(find.text('AI กำลังฟัง'), findsOneWidget);
    expect(find.text('ยังไม่พบความเสี่ยง'), findsOneWidget);
    api.listError = Exception('offline');
    await controller.refresh();
    await tester.pump();
    expect(find.text('AI กำลังฟัง'), findsNothing);
    expect(find.text('ยังไม่พบความเสี่ยง'), findsNothing);
    expect(find.text('ตรวจสอบ AI ไม่ได้'), findsOneWidget);
  });

  testWidgets('shows a warning with at most two reasons, and lets the user go on', (tester) async {
    await talk(tester);
    api.reasons = ['fear', 'urgency', 'money_request'];
    await see(tester, analyzed(Risk.high));
    expect(find.text('อย่าเพิ่งโอนเงิน ให้รหัส หรือติดตั้งแอป'), findsOneWidget);
    expect(find.text('• ขอให้โอนหรือจ่ายเงิน'), findsOneWidget);
    expect(find.text('• ทำให้คุณตกใจกลัว'), findsOneWidget);
    expect(find.text('• เร่งให้ตัดสินใจ'), findsNothing);
    await tester.tap(find.text('คุยต่อ'));
    await tester.pump();
    expect(find.text('คุยต่อ'), findsNothing);
    expect(find.text('อาจเป็นการหลอกลวง'), findsOneWidget);
  });

  testWidgets('every risk level shows both its icon and plain Thai label', (tester) async {
    await talk(tester);
    for (final (risk, icon, label) in [
      (Risk.unknown, LucideIcons.minus, 'ยังวิเคราะห์ไม่ได้'),
      (Risk.low, LucideIcons.circleCheck, 'ยังไม่พบความเสี่ยง'),
      (Risk.medium, LucideIcons.eye, 'ควรระวัง'),
    ]) {
      await see(tester, analyzed(risk));
      expect(find.byIcon(icon), findsOneWidget, reason: '$risk icon');
      expect(find.text(label), findsOneWidget, reason: '$risk text');
    }

    await see(tester, analyzed(Risk.high));
    expect(find.byIcon(LucideIcons.triangleAlert), findsOneWidget, reason: 'high warning icon');
    expect(find.text('อาจเป็นการหลอกลวง'), findsOneWidget, reason: 'high warning text');
    await tester.tap(find.text('คุยต่อ'));
    await tester.pump();
    expect(find.byIcon(LucideIcons.triangleAlert), findsOneWidget, reason: 'high card icon');
    expect(find.text('อาจเป็นการหลอกลวง'), findsOneWidget, reason: 'high card text');

    await see(tester, analyzed(Risk.critical));
    expect(find.byIcon(LucideIcons.octagonAlert), findsOneWidget, reason: 'critical screen icon');
    expect(find.text('หยุดก่อน สายนี้อาจอันตราย'), findsOneWidget, reason: 'critical screen text');
    await tester.tap(find.text('ฉันปลอดภัย คุยต่อ'));
    await tester.pump();
    expect(find.byIcon(LucideIcons.octagonAlert), findsOneWidget, reason: 'critical card icon');
    expect(find.text('อาจอันตราย หยุดก่อน'), findsOneWidget, reason: 'critical card text');
  });

  testWidgets('a caller who claims to be family is called back on the saved number', (tester) async {
    await talk(tester);
    api.reasons = ['impersonate_relative'];
    await see(tester, analyzed(Risk.critical));
    expect(find.text('วางสาย แล้วโทรกลับเบอร์ที่คุณบันทึกไว้'), findsOneWidget);
    expect(find.text('อาจมีคนกำลังหลอกคุณ'), findsOneWidget);
  });

  group('help', () {
    const child = Contact(id: 'c-1', name: 'ลูก');

    Future<void> emergency(
      WidgetTester tester, {
      bool contacts = true,
      Size size = const Size(390, 844),
    }) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      api.contactList = contacts ? [child] : [];
      await talk(tester);
      await tester.pump();
      await see(tester, analyzed(Risk.critical));
    }

    Future<void> status(WidgetTester tester, HelpStatus value) async {
      api.helpState = Help(id: 'help-1', status: value, contactId: 'c-1');
      await controller.refresh();
      await tester.pump();
    }

    testWidgets('a critical call takes the whole screen, and the contact comes first', (tester) async {
      await emergency(tester);
      expect(find.text('หยุดก่อน สายนี้อาจอันตราย'), findsOneWidget);
      expect(find.text('อาจมีคนกำลังหลอกคุณ'), findsOneWidget);
      expect(find.text('ออกจากสายและโทรหาลูก'), findsOneWidget);
      expect(find.text('วางสาย'), findsOneWidget);
      expect(find.text('ฉันปลอดภัย คุยต่อ'), findsOneWidget);
      expect(find.textContaining('1441'), findsOneWidget);
      expect(find.textContaining('191'), findsNothing);
      expect(find.text('ปิดไมค์'), findsNothing, reason: 'the call controls are behind the warning');
      expect(dialer.numbers, isEmpty, reason: 'only the user starts a call to a hotline');
      await tester.tap(find.text('โทรสายด่วน 1441'));
      await tester.pump();
      expect(dialer.numbers, ['1441']);
    });

    testWidgets('without a trusted contact the only way out is to hang up', (tester) async {
      await emergency(tester, contacts: false);
      expect(find.textContaining('ออกจากสายและโทรหา'), findsNothing);
      expect(find.text('ยังไม่ได้เพิ่มคนที่ไว้ใจ'), findsOneWidget);
      expect(find.text('วางสาย'), findsOneWidget);
      expect(find.textContaining('1441'), findsOneWidget);
    });

    testWidgets('safe and keep talking goes back to the call and never calls anyone', (tester) async {
      await emergency(tester);
      await tester.tap(find.text('ฉันปลอดภัย คุยต่อ'));
      await tester.pump();
      expect(find.text('ปิดไมค์'), findsOneWidget);
      expect(find.text('ขอความช่วยเหลือ'), findsOneWidget, reason: 'help stays one tap away');
      expect(api.log.any((l) => l.startsWith('help')), isFalse);
    });

    testWidgets('help is asked for, and what happens is told as it happens', (tester) async {
      await emergency(tester);
      api.helpState = const Help(id: 'help-1', status: HelpStatus.isolating, contactId: 'c-1');
      await tester.tap(find.text('ออกจากสายและโทรหาลูก'));
      await tester.pump();
      expect(
        find.text('คนในสายเดิมไม่ได้ยินคุณแล้ว'),
        findsNothing,
        reason: 'not before the backend confirms it',
      );
      await status(tester, HelpStatus.calling);
      expect(find.text('กำลังโทรหาลูก'), findsOneWidget);
      expect(find.text('คนในสายเดิมไม่ได้ยินคุณแล้ว'), findsOneWidget);
      await status(tester, HelpStatus.briefing);
      expect(find.text('ลูกรับสายแล้ว กำลังรอกด 1'), findsOneWidget);
      expect(find.textContaining('AI'), findsNothing, reason: 'there is no spoken briefing yet');
      await status(tester, HelpStatus.connected);
      expect(find.text('คุณกำลังคุยกับลูก'), findsOneWidget);
      expect(find.text('ปิดไมค์'), findsOneWidget);
      await tester.tap(find.text('วางสาย'));
      await tester.pump();
      expect(find.byType(NavigationBar), findsOneWidget);
      api.calls = [];
      await controller.refresh();
      await tester.pump();
      expect(find.text('ยังไม่ได้เปิดการป้องกัน'), findsOneWidget);
    });

    testWidgets('when nobody can be reached the user is told, and may try again', (tester) async {
      await emergency(tester);
      await tester.tap(find.text('ออกจากสายและโทรหาลูก'));
      await tester.pump();
      await status(tester, HelpStatus.failed);
      expect(find.text('ยังติดต่อคนที่ไว้ใจไม่ได้'), findsOneWidget);
      expect(find.textContaining('1441'), findsOneWidget);
      expect(find.text('ลองอีกครั้ง'), findsOneWidget);
      expect(find.text('วางสาย'), findsOneWidget);
      expect(dialer.numbers, isEmpty);
      await tester.tap(find.text('โทร 191 (ตำรวจ)'));
      await tester.pump();
      expect(dialer.numbers, ['191']);
    });

    testWidgets('a phone that cannot dial does not break the screen', (tester) async {
      await emergency(tester);
      dialer.error = Exception('no dialer');
      await tester.tap(find.text('โทรสายด่วน 1441'));
      await tester.pump();
      expect(find.text('หยุดก่อน สายนี้อาจอันตราย'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    for (final brightness in Brightness.values) {
      testWidgets('help screens keep their main buttons at 320 px and 200% text, ${brightness.name}', (
        tester,
      ) async {
        await emergency(tester, size: const Size(320, 568));
        tester.platformDispatcher
          ..textScaleFactorTestValue = 2
          ..platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        await tester.pump();
        expect(find.text('ออกจากสายและโทรหาลูก').hitTestable(), findsOneWidget);
        expect(find.text('วางสาย').hitTestable(), findsOneWidget);
        await tester.tap(find.text('ออกจากสายและโทรหาลูก'));
        await tester.pump();
        for (final value in HelpStatus.values.where(
          (v) => v != HelpStatus.completed && v != HelpStatus.cancelled,
        )) {
          await status(tester, value);

          expect(find.text('วางสาย').hitTestable(), findsOneWidget, reason: '$value');
          expect(tester.takeException(), isNull, reason: '$value');
        }
      });
    }
  });

  testWidgets('never claims protection is on', (tester) async {
    await show(tester);
    await controller.refresh();
    await tester.pump();
    expect(find.text('ยังไม่ได้เปิดการป้องกัน'), findsOneWidget);
    expect(find.textContaining('ได้รับการปกป้อง'), findsNothing);
  });

  group('home screen (B1)', () {
    testWidgets('shows active protection only when online and confirmed', (tester) async {
      api.protectionState = const Protection(status: ProtectionStatus.active);
      await show(tester);
      // Before first refresh, controller.online is false.
      expect(find.text('คุณได้รับการปกป้อง'), findsNothing);
      expect(find.text('ตอนนี้รับสายไม่ได้'), findsOneWidget);
      expect(find.text('กำลังลองเชื่อมต่อใหม่'), findsOneWidget);

      await controller.refresh();
      await tester.pump();
      expect(find.text('คุณได้รับการปกป้อง'), findsOneWidget);
      expect(find.byIcon(LucideIcons.shieldCheck), findsOneWidget);
      expect(find.text('ตอนนี้รับสายไม่ได้'), findsNothing);

      api.listError = Exception('offline');
      await controller.refresh();
      await tester.pump();
      expect(find.text('คุณได้รับการปกป้อง'), findsNothing);
      expect(find.text('ตอนนี้รับสายไม่ได้'), findsOneWidget);
    });

    testWidgets('shows setup_incomplete issues in plain Thai and opens contacts tab', (tester) async {
      api.protectionState = const Protection(
        status: ProtectionStatus.setupIncomplete,
        issues: ['forwarding_unverified', 'no_trusted_contact'],
      );
      await show(tester);
      await controller.refresh();
      await tester.pump();

      expect(find.text('ยังไม่ได้เปิดการป้องกัน'), findsOneWidget);
      expect(find.text('• ยังไม่ได้ตั้งการโอนสาย'), findsOneWidget);
      expect(find.text('• ยังไม่มีคนที่ไว้ใจ'), findsOneWidget);
      expect(find.text('คุณได้รับการปกป้อง'), findsNothing);

      await tester.tap(find.text('เพิ่มคนที่ไว้ใจ'));
      await tester.pump();
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text('ยังไม่มีคนที่ไว้ใจ'), findsOneWidget);
    });

    testWidgets('shows degraded or unreadable protection as unable to protect', (tester) async {
      api.protectionState = const Protection(status: ProtectionStatus.degraded);
      await show(tester);
      await controller.refresh();
      await tester.pump();
      expect(find.text('ตอนนี้เราปกป้องคุณไม่ได้'), findsOneWidget);
      expect(find.text('คุณได้รับการปกป้อง'), findsNothing);

      api.protectionState = const Protection(status: ProtectionStatus.active);
      api.protectionError = Exception('boom');
      await controller.refresh();
      await tester.pump();
      expect(find.text('ตอนนี้เราปกป้องคุณไม่ได้'), findsOneWidget);
      expect(find.text('คุณได้รับการปกป้อง'), findsNothing);
    });

    testWidgets('shows priority 1 contact or empty message', (tester) async {
      api.contactList = [];
      await show(tester);
      await controller.refresh();
      await tester.pump();
      expect(find.text('ยังไม่มีคนที่ไว้ใจ'), findsOneWidget);

      api.contactList = const [
        Contact(id: 'c-2', name: 'พ่อ', relationship: 'บิดา', phone: '+66822222222', priority: 2),
        Contact(id: 'c-1', name: 'แม่', relationship: 'มารดา', phone: '+66811111111', priority: 1),
      ];
      await controller.refresh();
      await tester.pump();
      expect(find.text('แม่ (มารดา)'), findsOneWidget);
    });

    for (final brightness in Brightness.values) {
      testWidgets('home screen fits at 320 px and 200% text, ${brightness.name}', (tester) async {
        tester.view
          ..physicalSize = const Size(320, 568)
          ..devicePixelRatio = 1;
        tester.platformDispatcher
          ..textScaleFactorTestValue = 2
          ..platformBrightnessTestValue = brightness;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        await show(tester);
        await controller.refresh();
        await tester.pump();
        expect(find.text('เพิ่มคนที่ไว้ใจ'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('bottom bar switches tabs and hides during a call', (tester) async {
    await show(tester);
    await controller.refresh();
    await tester.pump();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('หน้าหลัก'), findsOneWidget);
    expect(find.text('คนที่ไว้ใจ'), findsOneWidget);
    expect(find.text('ตั้งค่า'), findsOneWidget);

    await tester.tap(find.text('คนที่ไว้ใจ'));
    await tester.pump();
    expect(find.text('ยังไม่มีคนที่ไว้ใจ'), findsOneWidget);

    await tester.tap(find.text('ตั้งค่า'));
    await tester.pump();
    expect(find.text('การโอนสาย: ยังไม่ได้ตั้ง'), findsOneWidget);

    await tester.tap(find.text('หน้าหลัก'));
    await tester.pump();
    expect(find.text('ยังไม่ได้เปิดการป้องกัน'), findsOneWidget);

    api.calls = [ringing];
    await controller.refresh();
    await tester.pump();
    expect(find.byType(NavigationBar), findsNothing);

    await controller.answer();
    await tester.pump();
    expect(find.byType(NavigationBar), findsNothing);

    api.calls = [];
    await controller.hangUp();
    await tester.pump();
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('settings switches theme mode between light, dark, and system', (tester) async {
    await show(tester);
    await controller.refresh();
    await tester.pump();

    expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode, ThemeMode.system);

    await tester.tap(find.text('ตั้งค่า'));
    await tester.pump();
    expect(find.text('การโอนสาย: ยังไม่ได้ตั้ง'), findsOneWidget);

    await tester.tap(find.text('มืด'));
    await tester.pump();
    expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode, ThemeMode.dark);

    await tester.tap(find.text('สว่าง'));
    await tester.pump();
    expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode, ThemeMode.light);

    await tester.tap(find.text('ตามเครื่อง'));
    await tester.pump();
    expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode, ThemeMode.system);
  });

  for (final brightness in Brightness.values) {
    testWidgets('main buttons stay visible at 320 px and 200% text, ${brightness.name}', (tester) async {
      tester.view
        ..physicalSize = const Size(320, 568)
        ..devicePixelRatio = 1;
      tester.platformDispatcher
        ..textScaleFactorTestValue = 2
        ..platformBrightnessTestValue = brightness;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await show(tester);
      api.calls = [ringing];
      await controller.refresh();
      await tester.pump();
      expect(find.text('รับสาย').hitTestable(), findsOneWidget);
      expect(find.text('ปฏิเสธ').hitTestable(), findsOneWidget);
      await tester.tap(find.text('รับสาย'));
      await tester.pump();
      api.reasons = ['money_request', 'fear'];
      for (final risk in Risk.values) {
        await see(tester, analyzed(risk));
        expect(find.text('วางสาย').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  }

  group('after call screen (D5)', () {
    const child = Contact(id: 'c-1', name: 'ลูก');

    Future<void> startHelp(
      WidgetTester tester, {
      String? callerPhone = '02-XXX-XXXX',
      List<String> reasons = const ['money_request'],
    }) async {
      tester.view
        ..physicalSize = const Size(390, 844)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      api.contactList = [child];
      await show(tester);
      await see(tester, Call(id: 'call-1', callerPhone: callerPhone, active: false));
      await controller.answer();
      await tester.pump();
      api.reasons = reasons;
      await see(
        tester,
        Call(
          id: 'call-1',
          callerPhone: callerPhone,
          active: true,
          analysis: Analysis.active,
          risk: Risk.critical,
        ),
      );
      await tester.tap(find.text('ออกจากสายและโทรหาลูก'));
      await tester.pump();
    }

    testWidgets('shows D5 after hanging up a help call and clears data on back home', (tester) async {
      await startHelp(tester);
      api.helpState = const Help(id: 'help-1', status: HelpStatus.connected, contactId: 'c-1');
      await controller.refresh();
      await tester.pump();

      await tester.tap(find.text('วางสาย'));
      await tester.pumpAndSettle();

      expect(find.text('คุณออกจากสายแล้ว'), findsOneWidget);
      await tester.tap(find.text('ไม่ได้ให้'));
      await tester.pumpAndSettle();

      expect(find.text('สรุปสายล่าสุด'), findsOneWidget);
      expect(find.textContaining('02-XXX-XXXX'), findsOneWidget);
      expect(find.text('ขอให้โอนหรือจ่ายเงิน'), findsOneWidget);
      expect(find.textContaining('ลูก'), findsOneWidget);

      await tester.tap(find.text('กลับหน้าหลัก'));
      await tester.pumpAndSettle();

      expect(controller.afterCall, isNull);
      expect(find.byType(NavigationBar), findsOneWidget);
    });

    testWidgets('shows D5 when call ends on its own during help and hides missing fields', (tester) async {
      api.helpStartError = const CallGone();
      await startHelp(tester, callerPhone: null, reasons: const []);
      await tester.pumpAndSettle();

      expect(find.text('คุณออกจากสายแล้ว'), findsOneWidget);
      await tester.tap(find.text('ไม่ได้ให้'));
      await tester.pumpAndSettle();

      expect(find.text('สรุปสายล่าสุด'), findsNothing);
      expect(find.textContaining('02-XXX-XXXX'), findsNothing);
    });

    testWidgets('shows D5 after hanging up when trusted contact could not be reached', (tester) async {
      await startHelp(tester);
      api.helpState = const Help(id: 'help-1', status: HelpStatus.failed, contactId: 'c-1');
      await controller.refresh();
      await tester.pump();

      await tester.tap(find.text('วางสาย'));
      await tester.pumpAndSettle();

      expect(find.text('คุณออกจากสายแล้ว'), findsOneWidget);
    });

    testWidgets('normal call hang up does not show D5', (tester) async {
      await talk(tester);
      await tester.tap(find.text('วางสาย'));
      await tester.pumpAndSettle();

      expect(find.text('คุณออกจากสายแล้ว'), findsNothing);
      expect(find.byType(NavigationBar), findsOneWidget);
    });

    testWidgets('D5 1441 button uses dialer and shows the number if dialer cannot open', (tester) async {
      await startHelp(tester);
      await tester.tap(find.text('วางสาย'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('ใช่ ให้ไปแล้ว'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('โทรสายด่วน 1441'));
      await tester.pump();
      expect(dialer.numbers, ['1441']);

      dialer.error = Exception('no dialer');
      await tester.tap(find.text('โทรสายด่วน 1441'));
      await tester.pump();
      expect(find.textContaining('เปิดแป้นโทรไม่สำเร็จ'), findsOneWidget);
      expect(find.textContaining('1441'), findsWidgets);
    });

    testWidgets('new incoming call while D5 is open appears immediately and can be answered', (tester) async {
      await startHelp(tester);
      await tester.tap(find.text('วางสาย'));
      await tester.pumpAndSettle();
      expect(find.text('คุณออกจากสายแล้ว'), findsOneWidget);

      api.calls = [const Call(id: 'call-2', callerPhone: '08-XXX-XXXX', active: false)];
      await controller.refresh();
      await tester.pumpAndSettle();

      expect(find.text('คุณออกจากสายแล้ว'), findsNothing);
      expect(find.text('08-XXX-XXXX'), findsOneWidget);
      expect(find.text('รับสาย').hitTestable(), findsOneWidget);
      await tester.tap(find.text('รับสาย'));
      await tester.pump();
      expect(controller.phase, CallPhase.talking);
    });
  });
}
