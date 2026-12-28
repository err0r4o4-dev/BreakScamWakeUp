import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'auth_api.dart';
import 'auth_session.dart';
import 'contacts_screen.dart';
import 'theme.dart';

/// A3 in docs/UI_DESIGN_BRIEF.md. Development OTP login flow (phone -> 6-digit code).
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.authApi,
    required this.session,
    required this.onSignedIn,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final AuthApi authApi;
  final AuthSession session;
  final VoidCallback onSignedIn;
  final DateTime Function() _clock;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _phoneFormKey = GlobalKey<FormState>();
  final _codeFormKey = GlobalKey<FormState>();
  final _phoneController = TextEditingController();
  final _codeController = TextEditingController();

  OtpChallenge? _challenge;
  String? _phoneE164;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _phoneController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _requestOtp({bool isResend = false}) async {
    if (_busy) return;
    final String phoneE164;
    if (isResend && _phoneE164 != null) {
      phoneE164 = _phoneE164!;
    } else {
      if (!(_phoneFormKey.currentState?.validate() ?? false)) return;
      phoneE164 = toThaiE164(_phoneController.text.trim())!;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final challenge = await widget.authApi.requestOtp(phoneE164);
      if (!mounted) return;
      setState(() {
        _phoneE164 = phoneE164;
        _challenge = challenge;
        _codeController.clear();
      });
    } on AuthInvalid {
      if (mounted) {
        setState(() => _error = 'รูปแบบเบอร์โทรไม่ถูกต้อง กรอกเช่น 0812345678');
      }
    } on AuthRateLimited {
      if (mounted) {
        setState(() => _error = 'ขอรหัสบ่อยเกินไป กรุณารอสักครู่แล้วลองใหม่');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'เชื่อมต่อไม่ได้ กรุณาตรวจสอบการเชื่อมต่อแล้วลองใหม่');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyOtp() async {
    final challenge = _challenge;
    if (_busy || challenge == null) return;
    if (widget._clock().isAfter(challenge.expiresAt)) {
      setState(() => _error = 'รหัสหมดอายุแล้ว กรุณาขอรหัสใหม่');
      return;
    }
    if (!(_codeFormKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final tokens = await widget.authApi.verifyOtp(challenge.challengeId, _codeController.text.trim());
      if (!mounted) return;
      widget.session.signIn(tokens);
      widget.onSignedIn();
    } on AuthInvalid {
      if (!mounted) return;
      final expired = widget._clock().isAfter(challenge.expiresAt);
      setState(
        () =>
            _error = expired ? 'รหัสหมดอายุแล้ว กรุณาขอรหัสใหม่' : 'รหัสไม่ถูกต้อง ลองอีกครั้งหรือขอรหัสใหม่',
      );
    } on AuthRateLimited {
      if (mounted) {
        setState(() => _error = 'ลองยืนยันบ่อยเกินไป กรุณารอสักครู่แล้วลองใหม่');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'เชื่อมต่อไม่ได้ กรุณาตรวจสอบการเชื่อมต่อแล้วลองใหม่');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _backToPhone() {
    if (_busy) return;
    setState(() {
      _challenge = null;
      _error = null;
      _codeController.clear();
    });
  }

  InputDecoration _fieldDecoration({
    required AppColors colors,
    required TextTheme text,
    required IconData icon,
    required String hint,
  }) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: colors.outline),
    );
    return InputDecoration(
      hintText: hint,
      errorStyle: text.bodyLarge!.copyWith(color: colors.critical),
      errorMaxLines: 3,
      filled: true,
      fillColor: colors.surface,
      prefixIcon: Icon(icon, size: 22, color: colors.action),
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(borderSide: BorderSide(color: colors.primary, width: 2)),
      errorBorder: border.copyWith(borderSide: BorderSide(color: colors.critical, width: 1.5)),
      focusedErrorBorder: border.copyWith(borderSide: BorderSide(color: colors.critical, width: 2)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final inOtpStep = _challenge != null;

    return Scaffold(
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                    child: Column(
                      spacing: 16,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          spacing: 10,
                          children: [
                            Image.asset(
                              isDark ? 'assets/images/logo_dark.png' : 'assets/images/logo.png',
                              width: 28,
                              height: 32,
                              semanticLabel: 'โลโก้ BreakScamWakeUp',
                            ),
                            Expanded(
                              child: Text.rich(
                                TextSpan(
                                  style: text.titleLarge!.copyWith(fontSize: 21, fontWeight: FontWeight.w600),
                                  children: [
                                    TextSpan(
                                      text: 'BreakScam',
                                      style: TextStyle(color: colors.text),
                                    ),
                                    TextSpan(
                                      text: 'WakeUp',
                                      style: TextStyle(color: colors.action),
                                    ),
                                  ],
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Semantics(
                          header: true,
                          child: Text(
                            inOtpStep ? 'กรอกรหัส 6 หลัก' : 'เข้าสู่ระบบ',
                            style: text.headlineLarge,
                          ),
                        ),
                        Text(
                          inOtpStep
                              ? 'กรอกรหัสยืนยันที่ได้รับสำหรับเบอร์ที่ระบุ'
                              : 'กรอกเบอร์โทรศัพท์เพื่อขอรหัสยืนยันสำหรับเข้าใช้งาน',
                          style: text.bodyMedium,
                        ),
                        if (_error case final message?)
                          Semantics(
                            liveRegion: true,
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: colors.criticalFill,
                                border: Border.all(color: colors.border),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Row(
                                spacing: 8,
                                children: [
                                  Icon(LucideIcons.circleAlert, size: 20, color: colors.critical),
                                  Expanded(
                                    child: Text(
                                      message,
                                      style: text.bodyLarge!.copyWith(color: colors.critical),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (!inOtpStep)
                          Form(
                            key: _phoneFormKey,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 6,
                              children: [
                                Text('เบอร์โทรศัพท์', style: text.titleMedium!.copyWith(color: colors.text)),
                                TextFormField(
                                  controller: _phoneController,
                                  enabled: !_busy,
                                  style: text.bodyLarge,
                                  keyboardType: TextInputType.phone,
                                  textInputAction: TextInputAction.done,
                                  onFieldSubmitted: (_) => _requestOtp(),
                                  decoration: _fieldDecoration(
                                    colors: colors,
                                    text: text,
                                    icon: LucideIcons.phone,
                                    hint: 'เช่น 0812345678',
                                  ),
                                  validator: (v) {
                                    if (v == null || v.trim().isEmpty) return 'กรุณากรอกเบอร์โทรศัพท์';
                                    if (toThaiE164(v.trim()) == null) {
                                      return 'รูปแบบเบอร์โทรไม่ถูกต้อง กรอกเช่น 0812345678';
                                    }
                                    return null;
                                  },
                                ),
                              ],
                            ),
                          )
                        else ...[
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: colors.info,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Row(
                              spacing: 10,
                              children: [
                                Icon(LucideIcons.shieldAlert, size: 22, color: colors.action),
                                Expanded(
                                  child: Text(
                                    'รหัสนี้ใช้กรอกในแอปเท่านั้น เราจะไม่โทรไปขอรหัสจากคุณ',
                                    style: text.bodyLarge!.copyWith(color: colors.text),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Form(
                            key: _codeFormKey,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 6,
                              children: [
                                Text(
                                  'รหัสยืนยัน 6 หลัก',
                                  style: text.titleMedium!.copyWith(color: colors.text),
                                ),
                                TextFormField(
                                  controller: _codeController,
                                  enabled: !_busy,
                                  style: text.bodyLarge,
                                  keyboardType: TextInputType.number,
                                  textInputAction: TextInputAction.done,
                                  maxLength: 6,
                                  onFieldSubmitted: (_) => _verifyOtp(),
                                  decoration: _fieldDecoration(
                                    colors: colors,
                                    text: text,
                                    icon: LucideIcons.keyRound,
                                    hint: 'กรอกรหัส 6 หลัก',
                                  ),
                                  validator: (v) {
                                    final value = v?.trim() ?? '';
                                    if (!RegExp(r'^[0-9]{6}$').hasMatch(value)) {
                                      return 'กรุณากรอกรหัสตัวเลข 6 หลัก';
                                    }
                                    return null;
                                  },
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                  child: Column(
                    spacing: 8,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FilledButton(
                        onPressed: _busy ? null : (inOtpStep ? _verifyOtp : _requestOtp),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(60),
                          backgroundColor: colors.primary,
                          foregroundColor: colors.onPrimary,
                          textStyle: text.labelLarge,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 8,
                          children: [
                            if (_busy)
                              SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(strokeWidth: 2.5, color: colors.onPrimary),
                              ),
                            Flexible(
                              child: Text(
                                _busy ? 'กำลังตรวจสอบ...' : (inOtpStep ? 'ยืนยัน' : 'ขอรหัส'),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (inOtpStep) ...[
                        TextButton(
                          onPressed: _busy ? null : () => _requestOtp(isResend: true),
                          style: TextButton.styleFrom(
                            minimumSize: const Size.fromHeight(56),
                            foregroundColor: colors.action,
                            textStyle: text.labelLarge,
                          ),
                          child: const Text('ส่งรหัสใหม่'),
                        ),
                        TextButton(
                          onPressed: _busy ? null : _backToPhone,
                          style: TextButton.styleFrom(
                            minimumSize: const Size.fromHeight(56),
                            foregroundColor: colors.textMuted,
                            textStyle: text.labelLarge,
                          ),
                          child: const Text('กลับไปแก้เบอร์'),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
