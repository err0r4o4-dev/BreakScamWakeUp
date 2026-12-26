import 'dart:async';

import 'package:breakscamwakeup/src/call_api.dart';
import 'package:breakscamwakeup/src/call_controller.dart';
import 'package:breakscamwakeup/src/contacts_screen.dart';
import 'package:breakscamwakeup/src/screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

void main() {
  group('toThaiE164', () {
    test('converts valid Thai numbers', () {
      expect(toThaiE164('0812345678'), '+66812345678');
      expect(toThaiE164('081-234-5678'), '+66812345678');
      expect(toThaiE164('081 234 5678'), '+66812345678');
      expect(toThaiE164('021234567'), '+6621234567');
      expect(toThaiE164('+6621234567'), '+6621234567');
      expect(toThaiE164('0612345678'), '+66612345678');
      expect(toThaiE164('0912345678'), '+66912345678');
      expect(toThaiE164('+66612345678'), '+66612345678');
      expect(toThaiE164('+66812345678'), '+66812345678');
      expect(toThaiE164('+66912345678'), '+66912345678');
    });

    test('rejects invalid phone numbers', () {
      expect(toThaiE164(''), isNull);
      expect(toThaiE164('12345'), isNull);
      expect(toThaiE164('08123'), isNull);
      expect(toThaiE164('081234567890'), isNull);
      expect(toThaiE164('abcdefghij'), isNull);
      expect(toThaiE164('+1234567890'), isNull);
      expect(toThaiE164('061234567'), isNull);
      expect(toThaiE164('081234567'), isNull);
      expect(toThaiE164('091234567'), isNull);
      expect(toThaiE164('+6661234567'), isNull);
      expect(toThaiE164('+6681234567'), isNull);
      expect(toThaiE164('+6691234567'), isNull);
    });
  });

  group('contacts screens (E1, E2)', () {
    late FakeApi api;
    late CallController controller;

    setUp(() {
      api = FakeApi();
    });

    Future<void> openContacts(WidgetTester tester, {List<Contact> initial = const []}) async {
      api.contactList = initial;
      controller = CallController(api, FakeRoom.new, FakeBackground());
      await tester.pumpWidget(CallApp(controller));
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      await controller.refresh();
      await tester.pump();
      await tester.tap(find.text('คนที่ไว้ใจ'));
      await tester.pump();
    }

    testWidgets('shows loading and read error states instead of empty state', (tester) async {
      controller = CallController(api, FakeRoom.new, FakeBackground());
      await tester.pumpWidget(CallApp(controller));
      addTearDown(() => tester.pumpWidget(const SizedBox()));

      await tester.tap(find.text('คนที่ไว้ใจ'));
      await tester.pump();
      expect(find.text('กำลังโหลดรายชื่อ...'), findsOneWidget);
      expect(find.text('ยังไม่มีคนที่ไว้ใจ'), findsNothing);

      api.contactsReadError = Exception('offline');
      await controller.refresh();
      await tester.pump();
      expect(find.text('อ่านรายชื่อไม่ได้'), findsOneWidget);
      expect(find.text('ยังไม่มีคนที่ไว้ใจ'), findsNothing);
    });

    testWidgets('saving contact succeeds even when reloading contacts fails', (tester) async {
      await openContacts(tester);
      await tester.tap(find.text('เพิ่มคนที่ไว้ใจ'));
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextFormField, 'ชื่อ'), 'ลูกสาว');
      await tester.enterText(find.widgetWithText(TextFormField, 'เบอร์โทรศัพท์'), '0812345678');
      await tester.enterText(find.widgetWithText(TextFormField, 'ความสัมพันธ์'), 'ลูก');

      api.contactsReadError = Exception('offline');
      await tester.tap(find.text('บันทึก'));
      await tester.pumpAndSettle();

      expect(find.text('บันทึกไม่สำเร็จ กรุณาลองอีกครั้ง'), findsNothing);
      expect(api.contactList.single.name, 'ลูกสาว');
    });

    testWidgets('shows empty state with add button', (tester) async {
      await openContacts(tester);
      expect(find.text('ยังไม่มีคนที่ไว้ใจ'), findsOneWidget);
      expect(find.text('เพิ่มคนที่ไว้ใจ'), findsOneWidget);
    });

    testWidgets('validates phone before sending and creates contact with E.164', (tester) async {
      await openContacts(tester);
      await tester.tap(find.text('เพิ่มคนที่ไว้ใจ'));
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextFormField, 'ชื่อ'), 'ลูกสาว');
      await tester.enterText(find.widgetWithText(TextFormField, 'เบอร์โทรศัพท์'), '12345');
      await tester.enterText(find.widgetWithText(TextFormField, 'ความสัมพันธ์'), 'ลูก');
      await tester.tap(find.text('บันทึก'));
      await tester.pump();

      expect(find.text('รูปแบบเบอร์โทรไม่ถูกต้อง กรอกเช่น 0812345678'), findsOneWidget);
      expect(api.log, isEmpty);

      await tester.enterText(find.widgetWithText(TextFormField, 'เบอร์โทรศัพท์'), '081-234-5678');
      await tester.tap(find.text('บันทึก'));
      await tester.pumpAndSettle();

      expect(api.contactList.single.phone, '+66812345678');
      expect(find.text('ลูกสาว'), findsOneWidget);
      expect(find.text('ลูก'), findsOneWidget);
    });

    testWidgets('shows Thai guidance for 409 conflict and 422 invalid errors', (tester) async {
      await openContacts(tester);
      await tester.tap(find.text('เพิ่มคนที่ไว้ใจ'));
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextFormField, 'ชื่อ'), 'แม่');
      await tester.enterText(find.widgetWithText(TextFormField, 'เบอร์โทรศัพท์'), '0812345678');
      await tester.enterText(find.widgetWithText(TextFormField, 'ความสัมพันธ์'), 'มารดา');

      api.contactError = const ContactConflict();
      await tester.tap(find.text('บันทึก'));
      await tester.pump();
      expect(find.text('เบอร์นี้มีอยู่ในรายชื่อแล้ว กรุณาใช้เบอร์อื่น'), findsOneWidget);

      api.contactError = const ContactInvalid();
      await tester.tap(find.text('บันทึก'));
      await tester.pump();
      expect(find.text('ข้อมูลไม่ถูกต้อง กรุณาตรวจสอบชื่อ เบอร์ และความสัมพันธ์'), findsOneWidget);
    });

    testWidgets('edits and deletes contact only after confirmation popup', (tester) async {
      const mom = Contact(id: 'c-1', name: 'แม่', relationship: 'มารดา', phone: '+66812345678', priority: 1);
      await openContacts(tester, initial: [mom]);

      await tester.tap(find.text('แม่'));
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextFormField, 'ชื่อ'), 'คุณแม่');
      await tester.tap(find.text('บันทึก'));
      await tester.pumpAndSettle();
      expect(api.contactList.single.name, 'คุณแม่');

      await tester.tap(find.text('คุณแม่'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('ลบรายชื่อ'));
      await tester.pumpAndSettle();
      expect(find.text('ลบรายชื่อนี้ไหม'), findsOneWidget);

      await tester.tap(find.text('ยกเลิก'));
      await tester.pumpAndSettle();
      expect(api.contactList, hasLength(1));

      await tester.tap(find.text('ลบรายชื่อ'));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('ลบรายชื่อ')));
      await tester.pumpAndSettle();

      expect(api.contactList, isEmpty);
      expect(api.log, contains('deleteContact c-1'));
    });

    testWidgets('reorders contacts with up and down buttons', (tester) async {
      const first = Contact(
        id: 'c-1',
        name: 'แม่',
        relationship: 'มารดา',
        phone: '+66811111111',
        priority: 1,
      );
      const second = Contact(
        id: 'c-2',
        name: 'พ่อ',
        relationship: 'บิดา',
        phone: '+66822222222',
        priority: 2,
      );
      await openContacts(tester, initial: [first, second]);

      final downButtons = find.byIcon(LucideIcons.arrowDown);
      await tester.tap(downButtons.first);
      await tester.pump();

      expect(api.log, contains('reorderContacts c-2,c-1'));
      expect(controller.homeContacts?.map((c) => c.id), ['c-2', 'c-1']);

      final upButtons = find.byIcon(LucideIcons.arrowUp);
      await tester.tap(upButtons.last);
      await tester.pump();

      expect(api.log, contains('reorderContacts c-1,c-2'));
      expect(controller.homeContacts?.map((c) => c.id), ['c-1', 'c-2']);
    });

    for (final brightness in Brightness.values) {
      testWidgets('contacts list and form fit at 320 px and 200% text, ${brightness.name}', (tester) async {
        tester.view
          ..physicalSize = const Size(320, 568)
          ..devicePixelRatio = 1;
        tester.platformDispatcher
          ..textScaleFactorTestValue = 2
          ..platformBrightnessTestValue = brightness;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);

        const mom = Contact(
          id: 'c-1',
          name: 'แม่',
          relationship: 'มารดา',
          phone: '+66811111111',
          priority: 1,
        );
        await openContacts(tester, initial: [mom]);
        expect(find.text('เพิ่มคนที่ไว้ใจ').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('เพิ่มคนที่ไว้ใจ'));
        await tester.pumpAndSettle();
        expect(find.text('บันทึก').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('incoming call closes contact form and makes answer button hitTestable', (tester) async {
      await openContacts(tester);
      await tester.tap(find.text('เพิ่มคนที่ไว้ใจ'));
      await tester.pumpAndSettle();
      expect(find.text('บันทึก'), findsOneWidget);

      api.calls = [ringing];
      await controller.refresh();
      await tester.pumpAndSettle();

      expect(find.text('บันทึก'), findsNothing);
      expect(find.text('รับสาย').hitTestable(), findsOneWidget);
      await tester.tap(find.text('รับสาย'));
      await tester.pump();
      expect(controller.phase, CallPhase.talking);
    });

    testWidgets('incoming call closes delete confirmation popup and makes answer button hitTestable', (
      tester,
    ) async {
      const mom = Contact(id: 'c-1', name: 'แม่', relationship: 'มารดา', phone: '+66812345678', priority: 1);
      await openContacts(tester, initial: [mom]);
      await tester.tap(find.text('แม่'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ลบรายชื่อ'));
      await tester.pumpAndSettle();
      expect(find.text('ลบรายชื่อนี้ไหม'), findsOneWidget);

      api.calls = [ringing];
      await controller.refresh();
      await tester.pumpAndSettle();

      expect(find.text('ลบรายชื่อนี้ไหม'), findsNothing);
      expect(find.text('รับสาย').hitTestable(), findsOneWidget);
      await tester.tap(find.text('รับสาย'));
      await tester.pump();
      expect(controller.phase, CallPhase.talking);
    });

    testWidgets('incoming call while saving contact does not pop incoming screen when save completes', (
      tester,
    ) async {
      await openContacts(tester);
      await tester.tap(find.text('เพิ่มคนที่ไว้ใจ'));
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextFormField, 'ชื่อ'), 'ลูกสาว');
      await tester.enterText(find.widgetWithText(TextFormField, 'เบอร์โทรศัพท์'), '0812345678');
      await tester.enterText(find.widgetWithText(TextFormField, 'ความสัมพันธ์'), 'ลูก');

      api.contactGate = Completer();
      await tester.tap(find.text('บันทึก'));
      await tester.pump();

      api.calls = [ringing];
      await controller.refresh();
      await tester.pumpAndSettle();
      expect(find.text('รับสาย').hitTestable(), findsOneWidget);

      api.contactGate!.complete();
      await tester.pumpAndSettle();

      expect(find.text('รับสาย').hitTestable(), findsOneWidget);
      await tester.tap(find.text('รับสาย'));
      await tester.pump();
      expect(controller.phase, CallPhase.talking);
    });
  });
}
