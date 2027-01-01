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

class ForgotPasswordPage extends StatefulWidget {
  const ForgotPasswordPage({super.key, this.initialEmail});
  final String? initialEmail;

  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage> {
  late final TextEditingController _emailController;
  final _codeController = TextEditingController();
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

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(text: widget.initialEmail ?? '');
  }

  @override
  void dispose() {
    _timer?.cancel();
    _emailController.dispose();
    _codeController.dispose();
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

  void _showSnack(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  String? _validateEmail() {
    final email = _emailController.text.trim();
    final ok = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email);
    setState(() => _emailError = ok ? null : context.tr('field_email'));
    return ok ? email : null;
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
      final result = await state.api.sendCode(email: email, purpose: 'reset', locale: state.localeCode);
      if (!mounted) return;
      setState(() {
        _sendingCode = false;
        _codeSent = true;
        _devCode = result.isConsoleDelivery ? result.devCode : null;
      });
      _startCountdown(result.resendAfter);
      _showSnack(context.tr('auth_code_sent', {'email': email}));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _sendingCode = false);
      if (e.code == 'ACCOUNT_NOT_FOUND') {
        setState(() => _emailError = localizedError(context, e));
      } else if (e.retryAfter != null) {
        _startCountdown(e.retryAfter!);
        _showSnack(localizedError(context, e));
      } else {
        _showSnack(localizedError(context, e));
      }
    }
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
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      _emailError = context.tr('field_email');
      ok = false;
    }
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      _codeError = context.tr('field_code_hint');
      ok = false;
    }
    if (password.length < 8 || !RegExp(r'[A-Za-z]').hasMatch(password) || !RegExp(r'\d').hasMatch(password)) {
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
    try {
      await context.read<AppState>().api.resetPassword(email: email, code: code, newPassword: password);
      if (!mounted) return;
      final message = context.tr('auth_reset_success');
      _showSnack(message);
      context.go('/login?email=${Uri.encodeComponent(email)}');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      final message = localizedError(context, e);
      if (e.code.startsWith('CODE_')) {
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
    final p = context.palette;
    final resendLabel = _resendIn > 0
        ? context.tr('auth_resend_in', {'seconds': _resendIn})
        : (_codeSent ? context.tr('auth_resend') : context.tr('auth_send_code'));
    return AuthLayout(
      title: context.tr('auth_forgot_title'),
      subtitle: context.tr('auth_forgot_sub'),
      footer: AuthFooterLink(
        prefix: '',
        action: context.tr('auth_back_to_login'),
        onTap: () => context.go('/login'),
      ),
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
                  ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: p.primary))
                  : Text(resendLabel, style: const TextStyle(fontSize: 13.5)),
            ),
          ),
          const SizedBox(height: 16),
          AuthField(
            controller: _passwordController,
            label: context.tr('field_new_password'),
            hint: context.tr('field_password_hint'),
            icon: Icons.lock_outline_rounded,
            obscureText: _obscure,
            errorText: _passwordError,
            enabled: !_busy,
            onChanged: (_) {
              if (_passwordError != null) setState(() => _passwordError = null);
            },
            suffixIcon: IconButton(
              onPressed: () => setState(() => _obscure = !_obscure),
              tooltip: context.tr(_obscure ? 'auth_show_password' : 'auth_hide_password'),
              icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 20),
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
              if (_confirmError != null) setState(() => _confirmError = null);
            },
          ),
          const SizedBox(height: 22),
          GradientButton(
            label: context.tr('auth_reset_submit'),
            icon: Icons.lock_reset_rounded,
            loading: _busy,
            onPressed: _submit,
          ),
        ],
      ),
    );
  }
}
