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

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, this.next, this.initialEmail});
  final String? next;
  final String? initialEmail;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  late final TextEditingController _emailController;
  final _passwordController = TextEditingController();
  final _codeController = TextEditingController();

  bool _codeMode = false;
  bool _obscure = true;
  bool _busy = false;
  bool _sendingCode = false;
  bool _codeSent = false;
  String? _devCode;
  int _resendIn = 0;
  Timer? _timer;

  String? _emailError;
  String? _passwordError;
  String? _codeError;

  String get _target {
    final next = widget.next;
    if (next != null && next.startsWith('/') && !next.startsWith('/login') && !next.startsWith('/register')) {
      return next;
    }
    return '/';
  }

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(text: widget.initialEmail ?? '');
  }

  @override
  void dispose() {
    _timer?.cancel();
    _emailController.dispose();
    _passwordController.dispose();
    _codeController.dispose();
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
      final result = await state.api.sendCode(email: email, purpose: 'login', locale: state.localeCode);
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
      if (e.retryAfter != null) _startCountdown(e.retryAfter!);
      _showSnack(localizedError(context, e));
    }
  }

  void _showSnack(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _submit() async {
    if (_busy) return;
    final email = _validateEmail();
    if (email == null) return;
    if (_codeMode) {
      final code = _codeController.text.trim();
      if (!RegExp(r'^\d{6}$').hasMatch(code)) {
        setState(() => _codeError = context.tr('field_code_hint'));
        return;
      }
      setState(() {
        _busy = true;
        _codeError = null;
      });
      try {
        final result = await context.read<AppState>().api.loginWithCode(email: email, code: code);
        if (!mounted) return;
        await context.read<AppState>().completeAuth(result);
        if (!mounted) return;
        context.go(_target);
      } on ApiException catch (e) {
        if (!mounted) return;
        setState(() => _busy = false);
        if (e.code.startsWith('CODE_')) {
          setState(() => _codeError = localizedError(context, e));
        } else if (e.code == 'NETWORK_ERROR' || e.code == 'NETWORK_TIMEOUT') {
          _showSnack(localizedError(context, e));
        } else {
          setState(() => _codeError = localizedError(context, e));
        }
      }
      return;
    }

    final password = _passwordController.text;
    if (password.isEmpty) {
      setState(() => _passwordError = context.tr('field_password_hint'));
      return;
    }
    setState(() {
      _busy = true;
      _passwordError = null;
    });
    try {
      final result = await context.read<AppState>().api.login(email: email, password: password);
      if (!mounted) return;
      await context.read<AppState>().completeAuth(result);
      if (!mounted) return;
      context.go(_target);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (e.code == 'INVALID_CREDENTIALS') {
        setState(() => _passwordError = localizedError(context, e));
      } else {
        _showSnack(localizedError(context, e));
      }
    }
  }

  void _switchMode() {
    setState(() {
      _codeMode = !_codeMode;
      _passwordError = null;
      _codeError = null;
    });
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
      title: context.tr('auth_login_title'),
      subtitle: context.tr('auth_login_sub'),
      footer: Column(
        children: [
          AuthFooterLink(
            prefix: context.tr('auth_no_account'),
            action: context.tr('create_account'),
            onTap: () {
              final next = widget.next;
              context.go(next != null ? '/register?next=${Uri.encodeComponent(next)}' : '/register');
            },
          ),
          const SizedBox(height: 4),
          TextButton.icon(
            onPressed: _switchMode,
            icon: Icon(_codeMode ? Icons.password_rounded : Icons.mark_email_read_outlined, size: 18),
            label: Text(context.tr(_codeMode ? 'auth_password_mode' : 'auth_code_mode')),
          ),
        ],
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
            if (_codeMode)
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
                onSubmitted: (_) => _submit(),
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
              )
            else
              AuthField(
                controller: _passwordController,
                label: context.tr('field_password'),
                hint: context.tr('field_password_hint'),
                icon: Icons.lock_outline_rounded,
                obscureText: _obscure,
                errorText: _passwordError,
                enabled: !_busy,
                autofillHints: const [AutofillHints.password],
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
                onChanged: (_) {
                  if (_passwordError != null) setState(() => _passwordError = null);
                },
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _obscure = !_obscure),
                  tooltip: context.tr(_obscure ? 'auth_show_password' : 'auth_hide_password'),
                  icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 20),
                ),
              ),
            if (!_codeMode)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _busy
                      ? null
                      : () {
                          final email = _emailController.text.trim();
                          context.push(email.isNotEmpty ? '/forgot-password?email=${Uri.encodeComponent(email)}' : '/forgot-password');
                        },
                  child: Text(context.tr('auth_forgot_link')),
                ),
              )
            else if (_codeSent)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  context.tr('auth_code_sent', {'email': _emailController.text.trim()}),
                  style: TextStyle(fontSize: 12.5, color: p.inkSoft, fontWeight: FontWeight.w500),
                ),
              ),
            const SizedBox(height: 18),
            GradientButton(
              label: context.tr('auth_login'),
              icon: Icons.login_rounded,
              loading: _busy,
              onPressed: _submit,
            ),
          ],
        ),
      ),
    );
  }
}
