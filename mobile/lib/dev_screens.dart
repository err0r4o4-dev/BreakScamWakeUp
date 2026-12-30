// Development-only preview menu for standalone screens in task P-F.
// Run without a backend or token:
//   cd mobile
//   flutter run -d <device> -t lib/dev_screens.dart

import 'package:flutter/foundation.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'src/about_screen.dart';
import 'src/after_call_screen.dart';
import 'src/bypass_screen.dart';
import 'src/consent_screen.dart';
import 'src/first_contact_screen.dart';
import 'src/forwarding_screen.dart';
import 'src/forwarding_status_screen.dart';
import 'src/intro_screen.dart';
import 'src/outage_screen.dart';
import 'src/privacy_screen.dart';
import 'src/screen_parts.dart';
import 'src/support_screen.dart';
import 'src/theme.dart';

void main() {
  if (kReleaseMode) throw StateError('development only');
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const DevScreensApp());
}

/// Mock data from section 8 of docs/UI_DESIGN_BRIEF.md.
abstract final class DevMockData {
  static const userName = 'คุณสมศรี';
  static const userAge = 67;
  static const primaryContactName = 'นิด';
  static const primaryContactRelation = 'ลูกสาว';
  static const secondaryContactName = 'ต้น';
  static const secondaryContactRelation = 'หลานชาย';
  static const suspectNumber = '02-XXX-XXXX';
  static const suspectDuration = '03:42';
  static const suspectReasons = [
    'อ้างเป็นเจ้าหน้าที่',
    'ทำให้ตกใจกลัว',
    'ห้ามบอกคนในครอบครัว',
    'เร่งให้โอนเงิน',
  ];
  static const normalCallerLabel = 'ร้านส่งของ';
  static const normalDuration = '01:10';
  static const normalStatus = 'ยังไม่พบความเสี่ยง';
}

class DevScreensApp extends StatefulWidget {
  const DevScreensApp({super.key});

  @override
  State<DevScreensApp> createState() => _DevScreensAppState();
}

class _DevScreensAppState extends State<DevScreensApp> {
  ThemeMode _themeMode = ThemeMode.light;

  void _toggleTheme() {
    setState(() {
      _themeMode = _themeMode == ThemeMode.light ? ThemeMode.dark : ThemeMode.light;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'BreakScamWakeUp Dev Screens',
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      themeMode: _themeMode,
      home: _DevMenuScreen(isDark: _themeMode == ThemeMode.dark, onToggleTheme: _toggleTheme),
    );
  }
}

class _ScreenEntry {
  const _ScreenEntry({required this.code, required this.title, required this.subtitle, this.builder});

  final String code;
  final String title;
  final String subtitle;
  final WidgetBuilder? builder;
}

class _DevMenuScreen extends StatelessWidget {
  const _DevMenuScreen({required this.isDark, required this.onToggleTheme});

  final bool isDark;
  final VoidCallback onToggleTheme;

  void _showCallback(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  List<_ScreenEntry> get _entries => [
    _ScreenEntry(
      code: 'PF1',
      title: 'ตัวอย่างโครงร่วมและปุ่ม',
      subtitle: 'ScreenPage, PrimaryButton, SecondaryButton, QuietTextButton',
      builder: (_) => const _PartsPreviewScreen(),
    ),
    _ScreenEntry(
      code: 'D5-01',
      title: 'หลังเหตุการณ์ · คำถาม (PF2)',
      subtitle: 'คุณออกจากสายแล้ว — เลือกคำตอบ',
      builder: (context) => AfterCallScreen(
        callerNumber: DevMockData.suspectNumber,
        duration: DevMockData.suspectDuration,
        reasons: DevMockData.suspectReasons,
        trustedContactName: DevMockData.primaryContactName,
        onCallHotline1441: () => _showCallback(context, 'เปิดแป้นโทร 1441'),
        onBackHome: () => Navigator.of(context).pop(),
      ),
    ),
    _ScreenEntry(
      code: 'D5-02',
      title: 'หลังเหตุการณ์ · ให้ไปแล้ว (PF2)',
      subtitle: 'รีบแจ้ง 1441 และติดต่อธนาคาร',
      builder: (context) => AfterCallScreen(
        initialAnswer: AfterCallAnswer.sharedInfo,
        onCallHotline1441: () => _showCallback(context, 'เปิดแป้นโทร 1441'),
        onBackHome: () => Navigator.of(context).pop(),
      ),
    ),
    _ScreenEntry(
      code: 'D5-03',
      title: 'หลังเหตุการณ์ · ไม่ได้ให้ (PF2)',
      subtitle: 'สรุปสายและคำแนะนำพร้อมข้อมูลครบ',
      builder: (context) => AfterCallScreen(
        initialAnswer: AfterCallAnswer.didNotShare,
        callerNumber: DevMockData.suspectNumber,
        duration: DevMockData.suspectDuration,
        reasons: DevMockData.suspectReasons,
        trustedContactName: DevMockData.primaryContactName,
        onCallHotline1441: () => _showCallback(context, 'เปิดแป้นโทร 1441'),
        onBackHome: () => Navigator.of(context).pop(),
      ),
    ),
    _ScreenEntry(
      code: 'D5-03',
      title: 'หลังเหตุการณ์ · ไม่มีข้อมูลสาย (PF2)',
      subtitle: 'ซ่อนเบอร์ เวลา เหตุผล และชื่อคนที่ไว้ใจ',
      builder: (context) => AfterCallScreen(
        initialAnswer: AfterCallAnswer.didNotShare,
        onCallHotline1441: () => _showCallback(context, 'เปิดแป้นโทร 1441'),
        onBackHome: () => Navigator.of(context).pop(),
      ),
    ),
    _ScreenEntry(
      code: 'A2',
      title: 'แนะนำแอป (PF3)',
      subtitle: '3 สไลด์แนะนำการใช้งาน',
      builder: (context) =>
          IntroScreen(onFinish: () => Navigator.of(context).pop(), onSkip: () => Navigator.of(context).pop()),
    ),
    _ScreenEntry(
      code: 'A4-01',
      title: 'ความยินยอม (PF4)',
      subtitle: 'ติ๊กยินยอม 3 ข้อแยกกัน',
      builder: (context) => ConsentScreen(
        onContinue: (choices) => _showCallback(
          context,
          'ยินยอม: ${choices.analyzeCalls}, ${choices.noAudioOrHistory}, ${choices.callerNotice}',
        ),
        onRequestMicrophone: () => _showCallback(context, 'ขอสิทธิ์ไมโครโฟน'),
        onRequestNotifications: () => _showCallback(context, 'ขอสิทธิ์การแจ้งเตือน'),
        onRequestContacts: () => _showCallback(context, 'ขอสิทธิ์รายชื่อ'),
        onOpenSettings: () => _showCallback(context, 'เปิดตั้งค่าเครื่อง'),
        onDoLater: () => Navigator.of(context).pop(),
      ),
    ),
    _ScreenEntry(
      code: 'A4-02',
      title: 'สิทธิ์ไมโครโฟนถูกปฏิเสธ (PF4)',
      subtitle: 'แสดงสถานะทั้ง 3 แบบ พร้อมปุ่มตั้งค่าเครื่อง',
      builder: (context) => ConsentScreen(
        initialStep: ConsentStep.permissions,
        microphoneStatus: PermissionStatusView.denied,
        notificationsStatus: PermissionStatusView.granted,
        contactsStatus: PermissionStatusView.notGranted,
        onContinue: (_) {},
        onRequestMicrophone: () => _showCallback(context, 'ขอสิทธิ์ไมโครโฟน'),
        onRequestNotifications: () => _showCallback(context, 'ขอสิทธิ์การแจ้งเตือน'),
        onRequestContacts: () => _showCallback(context, 'ขอสิทธิ์รายชื่อ'),
        onOpenSettings: () => _showCallback(context, 'เปิดตั้งค่าเครื่อง'),
        onDoLater: () => Navigator.of(context).pop(),
        onNext: () => _showCallback(context, 'ถัดไป'),
      ),
    ),
    _ScreenEntry(
      code: 'A4-03',
      title: 'สิทธิ์อนุญาตครบ (PF4)',
      subtitle: 'แสดงปุ่มหลัก ถัดไป',
      builder: (context) => ConsentScreen(
        initialStep: ConsentStep.permissions,
        microphoneStatus: PermissionStatusView.granted,
        notificationsStatus: PermissionStatusView.granted,
        contactsStatus: PermissionStatusView.granted,
        onContinue: (_) {},
        onRequestMicrophone: () => _showCallback(context, 'ขอสิทธิ์ไมโครโฟน'),
        onRequestNotifications: () => _showCallback(context, 'ขอสิทธิ์การแจ้งเตือน'),
        onRequestContacts: () => _showCallback(context, 'ขอสิทธิ์รายชื่อ'),
        onOpenSettings: () => _showCallback(context, 'เปิดตั้งค่าเครื่อง'),
        onDoLater: () => Navigator.of(context).pop(),
        onNext: () => _showCallback(context, 'ถัดไป'),
      ),
    ),
    _ScreenEntry(
      code: 'A4-04',
      title: 'สิทธิ์ยังไม่อนุญาตทั้งหมด (PF4)',
      subtitle: 'ทุกสิทธิ์ยังไม่อนุญาต',
      builder: (context) => ConsentScreen(
        initialStep: ConsentStep.permissions,
        onContinue: (_) {},
        onRequestMicrophone: () => _showCallback(context, 'ขอสิทธิ์ไมโครโฟน'),
        onRequestNotifications: () => _showCallback(context, 'ขอสิทธิ์การแจ้งเตือน'),
        onRequestContacts: () => _showCallback(context, 'ขอสิทธิ์รายชื่อ'),
        onOpenSettings: () => _showCallback(context, 'เปิดตั้งค่าเครื่อง'),
        onDoLater: () => Navigator.of(context).pop(),
      ),
    ),
    _ScreenEntry(
      code: 'A4-04',
      title: 'สิทธิ์ถูกปฏิเสธทั้งหมด (PF4)',
      subtitle: 'ทุกสิทธิ์ถูกปฏิเสธ',
      builder: (context) => ConsentScreen(
        initialStep: ConsentStep.permissions,
        microphoneStatus: PermissionStatusView.denied,
        notificationsStatus: PermissionStatusView.denied,
        contactsStatus: PermissionStatusView.denied,
        onContinue: (_) {},
        onRequestMicrophone: () => _showCallback(context, 'ขอสิทธิ์ไมโครโฟน'),
        onRequestNotifications: () => _showCallback(context, 'ขอสิทธิ์การแจ้งเตือน'),
        onRequestContacts: () => _showCallback(context, 'ขอสิทธิ์รายชื่อ'),
        onOpenSettings: () => _showCallback(context, 'เปิดตั้งค่าเครื่อง'),
        onDoLater: () => Navigator.of(context).pop(),
      ),
    ),
    _ScreenEntry(
      code: 'A5',
      title: 'ตั้งค่าโอนสาย (PF5)',
      subtitle: '4 ขั้นตอนเลือกค่ายและทดสอบโอนสาย',
      builder: (context) => ForwardingScreen(
        forwardingCodes: const {MobileCarrier.ais: 'รหัสจากค่าย'},
        onCopyCode: (code) => _showCallback(context, 'คัดลอก $code'),
        onOpenForwarding: (code) => _showCallback(context, 'เปิดการโอนสาย $code'),
        onRunTest: () => _showCallback(context, 'เริ่มโทรทดสอบ'),
        onFinish: () => Navigator.of(context).pop(),
        onDoLater: () => Navigator.of(context).pop(),
      ),
    ),
    _ScreenEntry(
      code: 'A5-03',
      title: 'ตั้งค่าโอนสาย · ขั้นที่ 3 มีรหัส (PF5)',
      subtitle: 'ใช้รหัสสมมติ',
      builder: (context) => ForwardingScreen(
        initialStep: 2,
        initialCarrier: MobileCarrier.ais,
        forwardingCodes: const {MobileCarrier.ais: 'รหัสจากค่าย'},
        onCopyCode: (code) => _showCallback(context, 'คัดลอก $code'),
        onOpenForwarding: (code) => _showCallback(context, 'เปิดการโอนสาย $code'),
        onRunTest: () => _showCallback(context, 'เริ่มโทรทดสอบ'),
        onFinish: () => Navigator.of(context).pop(),
        onDoLater: () => Navigator.of(context).pop(),
      ),
    ),
    _ScreenEntry(
      code: 'A5-03',
      title: 'ตั้งค่าโอนสาย · ขั้นที่ 3 ไม่มีรหัส (PF5)',
      subtitle: 'ปิดปุ่มคัดลอกและเปิดการโอนสาย',
      builder: (context) => ForwardingScreen(
        initialStep: 2,
        initialCarrier: MobileCarrier.trueMove,
        onCopyCode: (code) => _showCallback(context, 'คัดลอก $code'),
        onOpenForwarding: (code) => _showCallback(context, 'เปิดการโอนสาย $code'),
        onRunTest: () => _showCallback(context, 'เริ่มโทรทดสอบ'),
        onFinish: () => Navigator.of(context).pop(),
        onDoLater: () => Navigator.of(context).pop(),
      ),
    ),
    for (final (label, status) in const [
      ('ยังไม่ทดสอบ', ForwardingTestStatus.idle),
      ('กำลังทดสอบ', ForwardingTestStatus.testing),
      ('สำเร็จ', ForwardingTestStatus.succeeded),
      ('ไม่สำเร็จ', ForwardingTestStatus.failed),
    ])
      _ScreenEntry(
        code: 'A5-04',
        title: 'ตั้งค่าโอนสาย · $label (PF5)',
        subtitle: 'ขั้นที่ 4 สถานะผลทดสอบ',
        builder: (context) => ForwardingScreen(
          initialStep: 3,
          initialCarrier: MobileCarrier.ais,
          testStatus: status,
          onCopyCode: (code) => _showCallback(context, 'คัดลอก $code'),
          onOpenForwarding: (code) => _showCallback(context, 'เปิดการโอนสาย $code'),
          onRunTest: () => _showCallback(context, 'เริ่มโทรทดสอบ'),
          onFinish: () => Navigator.of(context).pop(),
          onDoLater: () => Navigator.of(context).pop(),
        ),
      ),
    _ScreenEntry(
      code: 'F1-01',
      title: 'ไม่มีอินเทอร์เน็ต · ไม่มีรหัส (PF6)',
      subtitle: 'ปกติ',
      builder: (context) => OutageScreen(
        kind: OutageKind.offline,
        onRetry: () => _showCallback(context, 'ลองเชื่อมต่ออีกครั้ง'),
        onCopyCancelCode: (code) => _showCallback(context, 'คัดลอก $code'),
        onOpenCancelForwarding: (code) => _showCallback(context, 'ปิดการโอนสาย $code'),
      ),
    ),
    _ScreenEntry(
      code: 'F1-01',
      title: 'ไม่มีอินเทอร์เน็ต · มีรหัส กำลังลอง (PF6)',
      subtitle: 'กำลังลองเชื่อมต่อใหม่',
      builder: (context) => OutageScreen(
        kind: OutageKind.offline,
        retrying: true,
        cancelForwardingCode: 'รหัสจากค่าย',
        onRetry: () => _showCallback(context, 'ลองเชื่อมต่ออีกครั้ง'),
        onCopyCancelCode: (code) => _showCallback(context, 'คัดลอก $code'),
        onOpenCancelForwarding: (code) => _showCallback(context, 'ปิดการโอนสาย $code'),
      ),
    ),
    _ScreenEntry(
      code: 'F1-02',
      title: 'ระบบขัดข้อง · มีรหัส (PF6)',
      subtitle: 'ปกติ',
      builder: (context) => OutageScreen(
        kind: OutageKind.systemOutage,
        cancelForwardingCode: 'รหัสจากค่าย',
        onRetry: () => _showCallback(context, 'ลองเชื่อมต่ออีกครั้ง'),
        onCopyCancelCode: (code) => _showCallback(context, 'คัดลอก $code'),
        onOpenCancelForwarding: (code) => _showCallback(context, 'ปิดการโอนสาย $code'),
      ),
    ),
    _ScreenEntry(
      code: 'F1-02',
      title: 'ระบบขัดข้อง · ไม่มีรหัส กำลังลอง (PF6)',
      subtitle: 'กำลังลองเชื่อมต่อใหม่',
      builder: (context) => OutageScreen(
        kind: OutageKind.systemOutage,
        retrying: true,
        onRetry: () => _showCallback(context, 'ลองเชื่อมต่ออีกครั้ง'),
        onCopyCancelCode: (code) => _showCallback(context, 'คัดลอก $code'),
        onOpenCancelForwarding: (code) => _showCallback(context, 'ปิดการโอนสาย $code'),
      ),
    ),
    _ScreenEntry(
      code: 'E3-01',
      title: 'เบอร์ที่ไม่ต้องวิเคราะห์ · มีรายการ (PF10)',
      subtitle: 'ค้นหาและนำออกได้',
      builder: (context) => BypassScreen(
        entries: const [
          BypassEntry(id: '1', name: 'นิด (ลูกสาว)', maskedPhone: '09X-XXX-5218'),
          BypassEntry(id: '2', name: 'ต้น (หลานชาย)', maskedPhone: '08X-XXX-1122'),
        ],
        onBack: () => Navigator.of(context).pop(),
        onRetryLoad: () => _showCallback(context, 'โหลดใหม่'),
        onAdd: (draft) => _showCallback(context, 'เพิ่ม ${draft.name}'),
        onRemove: (entry) => _showCallback(context, 'นำ ${entry.name} ออก'),
      ),
    ),
    _ScreenEntry(
      code: 'E3-02',
      title: 'เบอร์ที่ไม่ต้องวิเคราะห์ · ว่าง (PF10)',
      subtitle: 'ยังไม่มีเบอร์ที่ยกเว้น',
      builder: (context) => BypassScreen(
        entries: const [],
        onBack: () => Navigator.of(context).pop(),
        onRetryLoad: () => _showCallback(context, 'โหลดใหม่'),
        onAdd: (draft) => _showCallback(context, 'เพิ่ม ${draft.name}'),
        onRemove: (entry) => _showCallback(context, 'นำ ${entry.name} ออก'),
      ),
    ),
    _ScreenEntry(
      code: 'E3',
      title: 'เบอร์ที่ไม่ต้องวิเคราะห์ · กำลังโหลด (PF10)',
      subtitle: 'สถานะกำลังโหลดรายชื่อ',
      builder: (context) => BypassScreen(
        entries: const [],
        loadState: BypassLoadState.loading,
        onBack: () => Navigator.of(context).pop(),
        onRetryLoad: () => _showCallback(context, 'โหลดใหม่'),
        onAdd: (draft) => _showCallback(context, 'เพิ่ม ${draft.name}'),
        onRemove: (entry) => _showCallback(context, 'นำ ${entry.name} ออก'),
      ),
    ),
    _ScreenEntry(
      code: 'E3-03',
      title: 'เบอร์ที่ไม่ต้องวิเคราะห์ · โหลดไม่สำเร็จ (PF10)',
      subtitle: 'แสดงปุ่มลองใหม่',
      builder: (context) => BypassScreen(
        entries: const [],
        loadState: BypassLoadState.loadFailed,
        onBack: () => Navigator.of(context).pop(),
        onRetryLoad: () => _showCallback(context, 'โหลดใหม่'),
        onAdd: (draft) => _showCallback(context, 'เพิ่ม ${draft.name}'),
        onRemove: (entry) => _showCallback(context, 'นำ ${entry.name} ออก'),
      ),
    ),
    _ScreenEntry(
      code: 'E3-04',
      title: 'เบอร์ที่ไม่ต้องวิเคราะห์ · ค้นหาไม่พบ (PF10)',
      subtitle: 'มีปุ่มล้างการค้นหา',
      builder: (context) => BypassScreen(
        entries: const [BypassEntry(id: '1', name: 'นิด (ลูกสาว)', maskedPhone: '09X-XXX-5218')],
        initialQuery: 'ไม่มีรายการนี้',
        onBack: () => Navigator.of(context).pop(),
        onRetryLoad: () => _showCallback(context, 'โหลดใหม่'),
        onAdd: (draft) => _showCallback(context, 'เพิ่ม ${draft.name}'),
        onRemove: (entry) => _showCallback(context, 'นำ ${entry.name} ออก'),
      ),
    ),
    _ScreenEntry(
      code: 'E3',
      title: 'เบอร์ที่ไม่ต้องวิเคราะห์ · รายการกำลังบันทึก (PF10)',
      subtitle: 'ปิดปุ่มนำออกและเพิ่มเบอร์ระหว่างบันทึก',
      builder: (context) => BypassScreen(
        entries: const [BypassEntry(id: '1', name: 'นิด (ลูกสาว)', maskedPhone: '09X-XXX-5218')],
        saving: true,
        onBack: () => Navigator.of(context).pop(),
        onRetryLoad: () => _showCallback(context, 'โหลดใหม่'),
        onAdd: (draft) => _showCallback(context, 'เพิ่ม ${draft.name}'),
        onRemove: (entry) => _showCallback(context, 'นำ ${entry.name} ออก'),
      ),
    ),
    _ScreenEntry(
      code: 'E3',
      title: 'เบอร์ที่ไม่ต้องวิเคราะห์ · รายการบันทึกไม่สำเร็จ (PF10)',
      subtitle: 'แสดงข้อความเตือนในหน้ารายการ',
      builder: (context) => BypassScreen(
        entries: const [BypassEntry(id: '1', name: 'นิด (ลูกสาว)', maskedPhone: '09X-XXX-5218')],
        saveFailed: true,
        onBack: () => Navigator.of(context).pop(),
        onRetryLoad: () => _showCallback(context, 'โหลดใหม่'),
        onAdd: (draft) => _showCallback(context, 'เพิ่ม ${draft.name}'),
        onRemove: (entry) => _showCallback(context, 'นำ ${entry.name} ออก'),
      ),
    ),
    _ScreenEntry(
      code: 'E3-05',
      title: 'เบอร์ที่ไม่ต้องวิเคราะห์ · ฟอร์มเพิ่ม (PF10)',
      subtitle: 'ตรวจชื่อ 1-80 ตัวและเบอร์ไทย',
      builder: (context) => BypassScreen(
        entries: const [],
        initialShowForm: true,
        onBack: () => Navigator.of(context).pop(),
        onRetryLoad: () => _showCallback(context, 'โหลดใหม่'),
        onAdd: (draft) => _showCallback(context, 'เพิ่ม ${draft.name}'),
        onRemove: (entry) => _showCallback(context, 'นำ ${entry.name} ออก'),
      ),
    ),
    _ScreenEntry(
      code: 'E3-05',
      title: 'เบอร์ที่ไม่ต้องวิเคราะห์ · ฟอร์มกำลังบันทึก (PF10)',
      subtitle: 'แสดงวงหมุนและปิดการย้อนกลับ',
      builder: (context) => BypassScreen(
        entries: const [],
        initialShowForm: true,
        saving: true,
        onBack: () => Navigator.of(context).pop(),
        onRetryLoad: () => _showCallback(context, 'โหลดใหม่'),
        onAdd: (draft) => _showCallback(context, 'เพิ่ม ${draft.name}'),
        onRemove: (entry) => _showCallback(context, 'นำ ${entry.name} ออก'),
      ),
    ),
    _ScreenEntry(
      code: 'E3-05',
      title: 'เบอร์ที่ไม่ต้องวิเคราะห์ · ฟอร์มบันทึกไม่สำเร็จ (PF10)',
      subtitle: 'คงข้อความที่กรอกไว้',
      builder: (context) => BypassScreen(
        entries: const [],
        initialShowForm: true,
        saveFailed: true,
        onBack: () => Navigator.of(context).pop(),
        onRetryLoad: () => _showCallback(context, 'โหลดใหม่'),
        onAdd: (draft) => _showCallback(context, 'เพิ่ม ${draft.name}'),
        onRemove: (entry) => _showCallback(context, 'นำ ${entry.name} ออก'),
      ),
    ),
    _ScreenEntry(
      code: 'E4-06',
      title: 'การโอนสาย · เปิดอยู่ (PF11)',
      subtitle: 'สถานะและทดสอบการโอนสาย',
      builder: (context) => ForwardingStatusScreen(
        state: ForwardingState.active,
        carrierLabel: 'AIS',
        maskedPhone: '09X-XXX-5218',
        cancelForwardingCode: 'รหัสจากค่าย',
        onBack: () => Navigator.of(context).pop(),
        onRunTest: () => _showCallback(context, 'เริ่มทดสอบ'),
        onCopyCancelCode: (c) => _showCallback(context, 'คัดลอก $c'),
        onOpenCancelForwarding: (c) => _showCallback(context, 'ปิดการโอนสาย $c'),
      ),
    ),
    _ScreenEntry(
      code: 'E4-06',
      title: 'การโอนสาย · ยังไม่ได้ตั้ง (PF11)',
      subtitle: 'ไม่แสดงว่าเปิดอยู่',
      builder: (context) => ForwardingStatusScreen(
        state: ForwardingState.notSet,
        onBack: () => Navigator.of(context).pop(),
        onRunTest: () => _showCallback(context, 'เริ่มทดสอบ'),
        onCopyCancelCode: (c) => _showCallback(context, 'คัดลอก $c'),
        onOpenCancelForwarding: (c) => _showCallback(context, 'ปิดการโอนสาย $c'),
      ),
    ),
    _ScreenEntry(
      code: 'E4-06',
      title: 'การโอนสาย · ตรวจสอบไม่ได้ (PF11)',
      subtitle: 'ยังไม่ทดสอบ',
      builder: (context) => ForwardingStatusScreen(
        state: ForwardingState.unavailable,
        onBack: () => Navigator.of(context).pop(),
        onRunTest: () => _showCallback(context, 'เริ่มทดสอบ'),
        onCopyCancelCode: (c) => _showCallback(context, 'คัดลอก $c'),
        onOpenCancelForwarding: (c) => _showCallback(context, 'ปิดการโอนสาย $c'),
      ),
    ),
    _ScreenEntry(
      code: 'E4-07',
      title: 'การโอนสาย · กำลังทดสอบ (PF11)',
      subtitle: 'ปุ่มโหลดและเปิดวิธีปิดการโอนสายได้',
      builder: (context) => ForwardingStatusScreen(
        state: ForwardingState.active,
        testStatus: ForwardingTestStatus.testing,
        onBack: () => Navigator.of(context).pop(),
        onRunTest: () => _showCallback(context, 'เริ่มทดสอบ'),
        onCopyCancelCode: (c) => _showCallback(context, 'คัดลอก $c'),
        onOpenCancelForwarding: (c) => _showCallback(context, 'ปิดการโอนสาย $c'),
      ),
    ),
    _ScreenEntry(
      code: 'E4-08',
      title: 'การโอนสาย · ทดสอบสำเร็จ (PF11)',
      subtitle: 'แสดงผลการทดสอบสำเร็จ',
      builder: (context) => ForwardingStatusScreen(
        state: ForwardingState.active,
        testStatus: ForwardingTestStatus.succeeded,
        onBack: () => Navigator.of(context).pop(),
        onRunTest: () => _showCallback(context, 'เริ่มทดสอบ'),
        onCopyCancelCode: (c) => _showCallback(context, 'คัดลอก $c'),
        onOpenCancelForwarding: (c) => _showCallback(context, 'ปิดการโอนสาย $c'),
      ),
    ),
    _ScreenEntry(
      code: 'E4-09',
      title: 'การโอนสาย · ทดสอบไม่สำเร็จ (PF11)',
      subtitle: 'สี high และปุ่มทดสอบอีกครั้ง',
      builder: (context) => ForwardingStatusScreen(
        state: ForwardingState.unavailable,
        testStatus: ForwardingTestStatus.failed,
        onBack: () => Navigator.of(context).pop(),
        onRunTest: () => _showCallback(context, 'ทดสอบอีกครั้ง'),
        onCopyCancelCode: (c) => _showCallback(context, 'คัดลอก $c'),
        onOpenCancelForwarding: (c) => _showCallback(context, 'ปิดการโอนสาย $c'),
      ),
    ),
    _ScreenEntry(
      code: 'E4-10',
      title: 'วิธีปิดการโอนสาย · มีรหัส (PF11)',
      subtitle: 'อ่านได้แบบออฟไลน์',
      builder: (context) => ForwardingStatusScreen(
        state: ForwardingState.active,
        initialShowDisableGuide: true,
        cancelForwardingCode: 'รหัสจากค่าย',
        onBack: () => Navigator.of(context).pop(),
        onRunTest: () => _showCallback(context, 'เริ่มทดสอบ'),
        onCopyCancelCode: (c) => _showCallback(context, 'คัดลอก $c'),
        onOpenCancelForwarding: (c) => _showCallback(context, 'ปิดการโอนสาย $c'),
      ),
    ),
    _ScreenEntry(
      code: 'E4-10',
      title: 'วิธีปิดการโอนสาย · ไม่มีรหัส (PF11)',
      subtitle: 'ปิดปุ่มคัดลอกและปิดการโอนสาย',
      builder: (context) => ForwardingStatusScreen(
        state: ForwardingState.active,
        initialShowDisableGuide: true,
        onBack: () => Navigator.of(context).pop(),
        onRunTest: () => _showCallback(context, 'เริ่มทดสอบ'),
        onCopyCancelCode: (c) => _showCallback(context, 'คัดลอก $c'),
        onOpenCancelForwarding: (c) => _showCallback(context, 'ปิดการโอนสาย $c'),
      ),
    ),
    _ScreenEntry(
      code: 'E5-01',
      title: 'ความเป็นส่วนตัว · ปิดโอนสายแล้ว (PF12)',
      subtitle: 'ถอนความยินยอมและลบบัญชีได้',
      builder: (context) => PrivacyScreen(
        microphoneStatus: PermissionStatusView.granted,
        notificationsStatus: PermissionStatusView.granted,
        contactsStatus: PermissionStatusView.notGranted,
        consentGranted: true,
        forwardingOffStatus: ForwardingOffStatus.confirmedOff,
        onBack: () => Navigator.of(context).pop(),
        onOpenSettings: () => _showCallback(context, 'เปิดตั้งค่าเครื่อง'),
        onViewDisableForwarding: () => _showCallback(context, 'ดูวิธีปิดการโอนสาย'),
        onWithdrawConsent: () => _showCallback(context, 'ถอนความยินยอม'),
        onDeleteAccount: () => _showCallback(context, 'ลบบัญชี'),
      ),
    ),
    _ScreenEntry(
      code: 'E5-02',
      title: 'ความเป็นส่วนตัว · ยังไม่ได้ยินยอม (PF12)',
      subtitle: 'ปิดปุ่มถอนความยินยอม แต่ลบบัญชีได้',
      builder: (context) => PrivacyScreen(
        microphoneStatus: PermissionStatusView.granted,
        notificationsStatus: PermissionStatusView.granted,
        contactsStatus: PermissionStatusView.granted,
        consentGranted: false,
        forwardingOffStatus: ForwardingOffStatus.confirmedOff,
        onBack: () => Navigator.of(context).pop(),
        onOpenSettings: () => _showCallback(context, 'เปิดตั้งค่าเครื่อง'),
        onViewDisableForwarding: () => _showCallback(context, 'ดูวิธีปิดการโอนสาย'),
        onWithdrawConsent: () => _showCallback(context, 'ถอนความยินยอม'),
        onDeleteAccount: () => _showCallback(context, 'ลบบัญชี'),
      ),
    ),
    _ScreenEntry(
      code: 'E5-03',
      title: 'ความเป็นส่วนตัว · ยังไม่ปิดโอนสาย (PF12)',
      subtitle: 'เตือนให้ปิดการโอนสายก่อน',
      builder: (context) => PrivacyScreen(
        microphoneStatus: PermissionStatusView.denied,
        notificationsStatus: PermissionStatusView.notGranted,
        contactsStatus: PermissionStatusView.notGranted,
        consentGranted: true,
        forwardingOffStatus: ForwardingOffStatus.stillOn,
        onBack: () => Navigator.of(context).pop(),
        onOpenSettings: () => _showCallback(context, 'เปิดตั้งค่าเครื่อง'),
        onViewDisableForwarding: () => _showCallback(context, 'ดูวิธีปิดการโอนสาย'),
        onWithdrawConsent: () => _showCallback(context, 'ถอนความยินยอม'),
        onDeleteAccount: () => _showCallback(context, 'ลบบัญชี'),
      ),
    ),
    _ScreenEntry(
      code: 'E5',
      title: 'ความเป็นส่วนตัว · ไม่รู้สถานะโอนสาย (PF12)',
      subtitle: 'เตือนและปิดการถอน/ลบ',
      builder: (context) => PrivacyScreen(
        microphoneStatus: PermissionStatusView.granted,
        notificationsStatus: PermissionStatusView.granted,
        contactsStatus: PermissionStatusView.granted,
        consentGranted: true,
        forwardingOffStatus: ForwardingOffStatus.unknown,
        onBack: () => Navigator.of(context).pop(),
        onOpenSettings: () => _showCallback(context, 'เปิดตั้งค่าเครื่อง'),
        onViewDisableForwarding: () => _showCallback(context, 'ดูวิธีปิดการโอนสาย'),
        onWithdrawConsent: () => _showCallback(context, 'ถอนความยินยอม'),
        onDeleteAccount: () => _showCallback(context, 'ลบบัญชี'),
      ),
    ),
    _ScreenEntry(
      code: 'E5',
      title: 'ความเป็นส่วนตัว · กำลังดำเนินการ (PF12)',
      subtitle: 'กำลังถอนความยินยอมหรือลบบัญชี',
      builder: (context) => PrivacyScreen(
        microphoneStatus: PermissionStatusView.granted,
        consentGranted: true,
        forwardingOffStatus: ForwardingOffStatus.confirmedOff,
        actionState: PrivacyActionState.working,
        onBack: () => Navigator.of(context).pop(),
        onOpenSettings: () => _showCallback(context, 'เปิดตั้งค่าเครื่อง'),
        onViewDisableForwarding: () => _showCallback(context, 'ดูวิธีปิดการโอนสาย'),
        onWithdrawConsent: () => _showCallback(context, 'ถอนความยินยอม'),
        onDeleteAccount: () => _showCallback(context, 'ลบบัญชี'),
      ),
    ),
    _ScreenEntry(
      code: 'E5',
      title: 'ความเป็นส่วนตัว · ดำเนินการไม่สำเร็จ (PF12)',
      subtitle: 'แสดงข้อความเตือนให้ลองใหม่',
      builder: (context) => PrivacyScreen(
        microphoneStatus: PermissionStatusView.granted,
        consentGranted: true,
        forwardingOffStatus: ForwardingOffStatus.confirmedOff,
        actionState: PrivacyActionState.failed,
        onBack: () => Navigator.of(context).pop(),
        onOpenSettings: () => _showCallback(context, 'เปิดตั้งค่าเครื่อง'),
        onViewDisableForwarding: () => _showCallback(context, 'ดูวิธีปิดการโอนสาย'),
        onWithdrawConsent: () => _showCallback(context, 'ถอนความยินยอม'),
        onDeleteAccount: () => _showCallback(context, 'ลบบัญชี'),
      ),
    ),
    _ScreenEntry(
      code: 'E4-12',
      title: 'ช่วยเหลือ (PF13)',
      subtitle: 'ลิงก์ตั้งค่าและวิธีใช้',
      builder: (context) => SupportScreen(
        onBack: () => Navigator.of(context).pop(),
        onCheckForwarding: () => _showCallback(context, 'ตรวจสอบการโอนสาย'),
        onHowToEnableAnalysis: () => _showCallback(context, 'วิธีเปิดการวิเคราะห์'),
        onManageContacts: () => _showCallback(context, 'จัดการคนที่ไว้ใจ'),
        onHowToDisableForwarding: () => _showCallback(context, 'วิธีปิดการโอนสาย'),
      ),
    ),
    _ScreenEntry(
      code: 'E4-13',
      title: 'เกี่ยวกับแอป (PF13)',
      subtitle: 'ขอบเขตการป้องกันและคำเตือน AI',
      builder: (context) => AboutScreen(version: '0.1.0', onBack: () => Navigator.of(context).pop()),
    ),
    _ScreenEntry(
      code: 'A1',
      title: 'Splash (PF7)',
      subtitle: 'แสดงโลโก้จริง ชื่อแอป และ tagline',
      builder: (_) => const SplashScreen(),
    ),
    _ScreenEntry(
      code: 'A6-01',
      title: 'เพิ่มคนที่ไว้ใจคนแรก (PF8)',
      subtitle: 'ฟอร์มชื่อ เบอร์ และความสัมพันธ์',
      builder: (context) => FirstContactScreen(
        onSave: (draft) => _showCallback(context, 'บันทึก ${draft.name} (${draft.relation})'),
        onSkip: () => Navigator.of(context).pop(),
      ),
    ),
    _ScreenEntry(
      code: 'A6-02',
      title: 'เตือนก่อนข้าม (PF8)',
      subtitle: 'ยังไม่มีคนที่ไว้ใจ',
      builder: (context) => FirstContactScreen(
        initialShowSkipWarning: true,
        onSave: (draft) => _showCallback(context, 'บันทึก ${draft.name}'),
        onSkip: () => Navigator.of(context).pop(),
      ),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final entries = _entries;

    return Scaffold(
      appBar: AppBar(
        title: const Text('เมนูดูหน้าจอ (Dev)'),
        actions: [
          IconButton(
            tooltip: isDark ? 'สลับเป็นโหมดสว่าง' : 'สลับเป็นโหมดมืด',
            onPressed: onToggleTheme,
            icon: Icon(isDark ? LucideIcons.sun : LucideIcons.moon),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView.separated(
              padding: const EdgeInsets.all(20),
              itemCount: entries.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final entry = entries[index];
                final enabled = entry.builder != null;
                return Semantics(
                  button: enabled,
                  enabled: enabled,
                  child: Material(
                    color: colors.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22),
                      side: BorderSide(color: colors.border),
                    ),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                      enabled: enabled,
                      title: Text('${entry.code} · ${entry.title}', style: text.titleLarge),
                      subtitle: Text(entry.subtitle, style: text.bodyMedium),
                      trailing: enabled
                          ? Icon(LucideIcons.chevronRight, color: colors.action)
                          : Icon(LucideIcons.clock, color: colors.textMuted),
                      onTap: enabled
                          ? () => Navigator.of(context).push(MaterialPageRoute<void>(builder: entry.builder!))
                          : null,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _PartsPreviewScreen extends StatefulWidget {
  const _PartsPreviewScreen();

  @override
  State<_PartsPreviewScreen> createState() => _PartsPreviewScreenState();
}

class _PartsPreviewScreenState extends State<_PartsPreviewScreen> {
  String _lastAction = 'ยังไม่ได้กดปุ่ม';

  void _record(String action) => setState(() => _lastAction = action);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return ScreenPage(
      appBar: AppBar(title: const Text('PF1 โครงร่วมและปุ่ม')),
      actions: [
        PrimaryButton(label: 'ปุ่มหลัก', icon: LucideIcons.check, onPressed: () => _record('กดปุ่มหลัก')),
        SecondaryButton(label: 'ปุ่มรอง', icon: LucideIcons.phone, onPressed: () => _record('กดปุ่มรอง')),
        QuietTextButton(label: 'ปุ่มข้อความ', onPressed: () => _record('กดปุ่มข้อความ')),
      ],
      children: [
        Text('ข้อมูลสมมติสำหรับดูหน้าจอ', style: text.titleLarge),
        Text(
          'ผู้ใช้: ${DevMockData.userName} (${DevMockData.userAge} ปี)\n'
          'คนที่ไว้ใจ 1: ${DevMockData.primaryContactName} (${DevMockData.primaryContactRelation})\n'
          'คนที่ไว้ใจ 2: ${DevMockData.secondaryContactName} (${DevMockData.secondaryContactRelation})\n'
          'สายต้องสงสัย: ${DevMockData.suspectNumber} (${DevMockData.suspectDuration})',
          style: text.bodyLarge,
        ),
        Text('สถานะล่าสุด: $_lastAction', style: text.bodyMedium),
      ],
    );
  }
}
