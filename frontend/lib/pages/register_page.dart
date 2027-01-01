import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/error_text.dart';
import '../core/theme.dart';
import '../l10n/app_localizations.dart';
import '../widgets/auth_layout.dart';
import '../widgets/ui.dart';

class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key, this.next});
  final String? next;

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _emailController = TextEditingController();
  final _codeController = TextEditingController();
  final _nicknameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _obscure = true;
  bool _busy = false;
  bool _sendingCode = false;
  bool _codeSent = false;
  String? _devCode;
  int _resendIn = 0;
  Timer? _timer;

  String? _emailError;
  String? _codeError;
  String? _passwordError;
  String? _confirmError;

  String get _target {
    final next = widget.next;
    if (next != null && next.startsWith('/') && !next.startsWith('/login') && !next.startsWith('/register')) {
      return next;
    }
    return '/';
  }

  @override
  void dispose() {
    _timer?.cancel();
    _emailController.dispose();
    _codeController.dispose();
    _nicknameController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  void _startCountdown(int seconds) {
    _timer?.cancel();
    setState(() => _resendIn = seconds < 1 ? 1 : seconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resendIn <= 1) {
        timer.cancel();
        setState(() => _resendIn = 0);
      } else {
        setState(() => _resendIn -= 1);
      }
    });
  }

  bool get _emailValid => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_emailController.text.trim());
  bool get _passwordLongEnough => _passwordController.text.length >= 8;
  bool get _passwordMixed =>
      RegExp(r'[A-Za-z]').hasMatch(_passwordController.text) && RegExp(r'\d').hasMatch(_passwordController.text);
  bool get _passwordsMatch =>
      _confirmController.text.isNotEmpty && _confirmController.text == _passwordController.text;

  String? _validateEmail() {
    final ok = _emailValid;
    setState(() => _emailError = ok ? null : context.tr('field_email'));
    return ok ? _emailController.text.trim() : null;
  }

  Future<void> _sendCode() async {
    if (_sendingCode || _resendIn > 0) return;
    final email = _validateEmail();
    if (email == null) return;
    setState(() {
      _sendingCode = true;
      _codeError = null;
    });
    final state = context.read<AppState>();
    try {
      final result = await state.api.sendCode(email: email, purpose: 'register', locale: state.localeCode);
      if (!mounted) return;
      setState(() {
        _sendingCode = false;
        _codeSent = true;
        _devCode = result.isConsoleDelivery ? result.devCode : null;
      });
      _startCountdown(result.resendAfter);
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(content: Text(context.tr('auth_code_sent', {'email': email}))));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _sendingCode = false);
      if (e.code == 'EMAIL_ALREADY_REGISTERED') {
        setState(() => _emailError = localizedError(context, e));
      } else if (e.retryAfter != null) {
        _startCountdown(e.retryAfter!);
        _showSnack(localizedError(context, e));
      } else {
        _showSnack(localizedError(context, e));
      }
    }
  }

  void _showSnack(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _submit() async {
    if (_busy) return;
    final email = _emailController.text.trim();
    final code = _codeController.text.trim();
    final password = _passwordController.text;
    final confirm = _confirmController.text;

    bool ok = true;
    setState(() {
      _emailError = null;
      _codeError = null;
      _passwordError = null;
      _confirmError = null;
    });
    if (!_emailValid) {
      _emailError = context.tr('field_email');
      ok = false;
    }
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      _codeError = context.tr('field_code_hint');
      ok = false;
    }
    if (password.length < 8 || !_passwordMixed) {
      _passwordError = context.tr('err_weak_password');
      ok = false;
    }
    if (confirm != password) {
      _confirmError = context.tr('pwd_rule_match');
      ok = false;
    }
    if (!ok) {
      setState(() {});
      return;
    }

    setState(() => _busy = true);
    final state = context.read<AppState>();
    try {
      final result = await state.api.register(
        email: email,
        code: code,
        password: password,
        nickname: _nicknameController.text.trim(),
        locale: state.localeCode,
      );
      if (!mounted) return;
      await state.completeAuth(result);
      if (!mounted) return;
      context.go(_target);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      final message = localizedError(context, e);
      if (e.code == 'EMAIL_ALREADY_REGISTERED') {
        setState(() => _emailError = message);
      } else if (e.code.startsWith('CODE_')) {
        setState(() => _codeError = message);
      } else if (e.code == 'WEAK_PASSWORD') {
        setState(() => _passwordError = message);
      } else {
        _showSnack(message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    if (state.isLoggedIn) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.go(_target);
      });
      return const Scaffold(body: SizedBox.shrink());
    }
    final p = context.palette;
    final resendLabel = _resendIn > 0
        ? context.tr('auth_resend_in', {'seconds': _resendIn})
        : (_codeSent ? context.tr('auth_resend') : context.tr('auth_send_code'));

    return AuthLayout(
      title: context.tr('auth_register_title'),
      subtitle: context.tr('auth_register_sub'),
      footer: AuthFooterLink(
        prefix: context.tr('auth_have_account'),
        action: context.tr('sign_in'),
        onTap: () {
          final next = widget.next;
          context.go(next != null ? '/login?next=${Uri.encodeComponent(next)}' : '/login');
        },
      ),
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_devCode != null) ...[
              DevCodeBanner(code: _devCode!),
              const SizedBox(height: 16),
            ],
            AuthField(
              controller: _emailController,
              label: context.tr('field_email'),
              hint: context.tr('field_email_hint'),
              icon: Icons.alternate_email_rounded,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              errorText: _emailError,
              enabled: !_busy,
              onChanged: (_) {
                if (_emailError != null) setState(() => _emailError = null);
              },
            ),
            const SizedBox(height: 16),
            AuthField(
              controller: _codeController,
              label: context.tr('field_code'),
              hint: context.tr('field_code_hint'),
              icon: Icons.pin_outlined,
              keyboardType: TextInputType.number,
              maxLength: 6,
              errorText: _codeError,
              enabled: !_busy,
              autofillHints: const [AutofillHints.oneTimeCode],
              onChanged: (_) {
                if (_codeError != null) setState(() => _codeError = null);
              },
              trailing: OutlinedButton(
                onPressed: (_sendingCode || _resendIn > 0 || _busy) ? null : _sendCode,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  minimumSize: const Size(0, 54),
                  backgroundColor: p.surface,
                ),
                child: _sendingCode
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: p.primary),
                      )
                    : Text(resendLabel, style: const TextStyle(fontSize: 13.5)),
              ),
            ),
            const SizedBox(height: 16),
            AuthField(
              controller: _nicknameController,
              label: context.tr('field_nickname'),
              hint: context.tr('field_nickname_hint'),
              icon: Icons.face_rounded,
              enabled: !_busy,
              maxLength: 40,
            ),
            const SizedBox(height: 16),
            AuthField(
              controller: _passwordController,
              label: context.tr('field_password'),
              hint: context.tr('field_password_hint'),
              icon: Icons.lock_outline_rounded,
              obscureText: _obscure,
              errorText: _passwordError,
              enabled: !_busy,
              autofillHints: const [AutofillHints.newPassword],
              onChanged: (_) {
                setState(() {
                  if (_passwordError != null) _passwordError = null;
                });
              },
              suffixIcon: IconButton(
                onPressed: () => setState(() => _obscure = !_obscure),
                tooltip: context.tr(_obscure ? 'auth_show_password' : 'auth_hide_password'),
                icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 20),
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: p.surfaceAlt.withValues(alpha: p.isDark ? 1 : 0.55),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  _RuleRow(label: context.tr('pwd_rule_length'), ok: _passwordLongEnough),
                  const SizedBox(height: 6),
                  _RuleRow(label: context.tr('pwd_rule_mixed'), ok: _passwordMixed),
                  const SizedBox(height: 6),
                  _RuleRow(label: context.tr('pwd_rule_match'), ok: _passwordsMatch),
                ],
              ),
            ),
            const SizedBox(height: 16),
            AuthField(
              controller: _confirmController,
              label: context.tr('field_confirm_password'),
              hint: context.tr('field_password_hint'),
              icon: Icons.lock_reset_rounded,
              obscureText: _obscure,
              errorText: _confirmError,
              enabled: !_busy,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              onChanged: (_) {
                setState(() {
                  if (_confirmError != null) _confirmError = null;
                });
              },
            ),
            const SizedBox(height: 16),
            Text(
              context.tr('auth_terms'),
              style: TextStyle(fontSize: 12.5, height: 1.55, color: p.inkFaint),
            ),
            const SizedBox(height: 18),
            GradientButton(
              label: context.tr('auth_register'),
              icon: Icons.person_add_alt_1_rounded,
              loading: _busy,
              onPressed: _submit,
            ),
          ],
        ),
      ),
    );
  }
}

class _RuleRow extends StatelessWidget {
  const _RuleRow({required this.label, required this.ok});
  final String label;
  final bool ok;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = ok ? p.success : p.inkFaint;
    return Row(
      children: [
        Icon(ok ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 16, color: color),
        const SizedBox(width: 8),
        Text(
          label,
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: ok ? p.ink : p.inkSoft),
        ),
      ],
    );
  }
}
