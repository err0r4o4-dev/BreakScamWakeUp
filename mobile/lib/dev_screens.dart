// Development-only preview menu for standalone screens in task P-F.
// Run without a backend or token:
//   cd mobile
//   flutter run -d <device> -t lib/dev_screens.dart

import 'package:flutter/foundation.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'src/after_call_screen.dart';
import 'src/consent_screen.dart';
import 'src/first_contact_screen.dart';
import 'src/forwarding_screen.dart';
import 'src/intro_screen.dart';
import 'src/outage_screen.dart';
import 'src/screen_parts.dart';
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
      ),
    ),
    _ScreenEntry(
      code: 'A5',
      title: 'ตั้งค่าโอนสาย (PF5)',
      subtitle: '4 ขั้นตอนเลือกค่ายและทดสอบโอนสาย',
      builder: (context) => ForwardingScreen(
        onCopyCode: (code) => _showCallback(context, 'คัดลอก $code'),
        onOpenForwarding: (code) => _showCallback(context, 'เปิดการโอนสาย $code'),
        onRunTest: () => _showCallback(context, 'เริ่มโทรทดสอบ'),
        onFinish: () => Navigator.of(context).pop(),
        onDoLater: () => Navigator.of(context).pop(),
      ),
    ),
    _ScreenEntry(
      code: 'F1-01',
      title: 'ไม่มีอินเทอร์เน็ต (PF6)',
      subtitle: 'หน้าเต็มจอพร้อมวิธีปิดการโอนสาย',
      builder: (context) => OutageScreen(
        kind: OutageKind.offline,
        onRetry: () => _showCallback(context, 'ลองเชื่อมต่ออีกครั้ง'),
        onCopyCancelCode: (code) => _showCallback(context, 'คัดลอก $code'),
        onOpenCancelForwarding: (code) => _showCallback(context, 'ปิดการโอนสาย $code'),
      ),
    ),
    _ScreenEntry(
      code: 'F1-02',
      title: 'ระบบขัดข้อง (PF6)',
      subtitle: 'หน้าเต็มจอพร้อมวิธีปิดการโอนสาย',
      builder: (context) => OutageScreen(
        kind: OutageKind.systemOutage,
        retrying: true,
        onRetry: () => _showCallback(context, 'ลองเชื่อมต่ออีกครั้ง'),
        onCopyCancelCode: (code) => _showCallback(context, 'คัดลอก $code'),
        onOpenCancelForwarding: (code) => _showCallback(context, 'ปิดการโอนสาย $code'),
      ),
    ),
    _ScreenEntry(
      code: 'A1',
      title: 'Splash (PF7)',
      subtitle: 'แสดงชื่อแอปและ tagline (รอไฟล์โลโก้จาก F15)',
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
