import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_client.dart';
import '../../core/api/json.dart';
import '../../core/auth/auth_state.dart';
import '../../core/theme/glass.dart';
import '../../core/ui/fx.dart';

/// Unauthenticated client for the password-reset calls (overridable in tests).
final anonApiProvider = Provider.family<ApiClient, ({String baseUrl, String tenant})>((ref, a) => ApiClient(baseUrl: a.baseUrl, tenant: a.tenant));

/// Same three steps as the web "Forgot password": request a 6-digit code by
/// email, verify it (10 minutes), then set a new password.
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});
  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  late final _tenant = TextEditingController(text: ref.read(authProvider).tenant);
  late final _id = TextEditingController(text: ref.read(authProvider).identifier);
  final _otp = TextEditingController();
  final _pw = TextEditingController();
  final _pw2 = TextEditingController();
  final _otpFocus = FocusNode();

  int _step = 0; // 0 request, 1 verify code, 2 new password, 3 done
  bool _busy = false;
  bool _show = false;
  String? _error;
  String? _resetToken;
  int _cooldown = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _tenant.dispose();
    _id.dispose();
    _otp.dispose();
    _pw.dispose();
    _pw2.dispose();
    _otpFocus.dispose();
    super.dispose();
  }

  ApiClient get _api => ref.read(anonApiProvider((baseUrl: ref.read(authProvider).baseUrl, tenant: _tenant.text.trim())));

  Map<String, dynamic> get _who {
    final v = _id.text.trim();
    return v.contains('@') ? {'email': v} : {'employee_code': v};
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on ApiException catch (e) {
      // Laravel validation answers 422 with a field map; show the first message.
      final first = e.errors?.values.map((v) => v is List && v.isNotEmpty ? '${v.first}' : '$v').firstOrNull;
      if (mounted) setState(() => _error = first ?? e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _cooldown = 45);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _cooldown--);
      if (_cooldown <= 0) t.cancel();
    });
  }

  Future<void> _sendCode({bool resend = false}) => _run(() async {
        if (_tenant.text.trim().isEmpty) throw ApiException('Enter your company name');
        if (_id.text.trim().isEmpty) throw ApiException('Enter your email or employee code');
        await _api.post('password/forgot', body: _who);
        if (!mounted) return;
        _startCooldown();
        _otp.clear();
        if (resend) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('A new code was sent')));
        } else {
          setState(() => _step = 1);
          WidgetsBinding.instance.addPostFrameCallback((_) => _otpFocus.requestFocus());
        }
      });

  Future<void> _verify() => _run(() async {
        if (_otp.text.length != 6) throw ApiException('Enter the 6-digit code');
        final res = await _api.post('password/verify-otp', body: {..._who, 'otp': _otp.text});
        final token = res is Map ? asStr(res['reset_token']) : '';
        if (token.isEmpty) throw ApiException('Could not verify the code. Try again.');
        if (!mounted) return;
        setState(() {
          _resetToken = token;
          _step = 2;
        });
      });

  Future<void> _reset() => _run(() async {
        if (_pw.text.length < 8) throw ApiException('Password must be at least 8 characters');
        if (_pw.text != _pw2.text) throw ApiException('Passwords do not match');
        await _api.post('password/reset', body: {..._who, 'reset_token': _resetToken, 'password': _pw.text, 'password_confirmation': _pw2.text});
        if (mounted) setState(() => _step = 3);
      });

  /// 0 weak .. 4 strong, from length and character variety.
  int get _strength {
    final p = _pw.text;
    var n = 0;
    if (p.length >= 8) n++;
    if (p.length >= 12) n++;
    if (RegExp(r'[A-Z]').hasMatch(p) && RegExp(r'[a-z]').hasMatch(p)) n++;
    if (RegExp(r'\d').hasMatch(p) && RegExp(r'[^A-Za-z0-9]').hasMatch(p)) n++;
    return n;
  }

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF9A8BFF), Color(0xFFC9C2FF), Color(0xFFF4F5FC)], stops: [0, 0.38, 0.75]),
      ),
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: IconButton.filledTonal(
                      onPressed: () => _step == 1 || _step == 2
                          ? setState(() {
                              _step -= 1;
                              _error = null;
                            })
                          : context.go('/login'),
                      style: IconButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: 0.85)),
                      icon: const Icon(Icons.arrow_back_rounded),
                      tooltip: 'Back',
                    ),
                  ),
                  const SizedBox(height: 8),
                  FadeSlideIn(child: _hero()),
                  const SizedBox(height: 18),
                  GlassPanel(
                    radius: 26,
                    padding: const EdgeInsets.all(22),
                    child: AnimatedSize(
                      duration: const Duration(milliseconds: 280),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 280),
                        transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0.08, 0), end: Offset.zero).animate(a), child: c)),
                        child: KeyedSubtree(key: ValueKey(_step), child: _body()),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _hero() {
    const titles = ['Forgot password?', 'Check your email', 'Create new password', 'Password updated'];
    const subs = [
      'Enter your company and email or employee code. We will send a 6-digit code.',
      'We sent a 6-digit code to your email. It is valid for 10 minutes.',
      'Choose a strong password you have not used before.',
      'You can now sign in with your new password.',
    ];
    const icons = [Icons.lock_reset_rounded, Icons.mark_email_read_rounded, Icons.password_rounded, Icons.verified_rounded];
    return Column(children: [
      Container(
        width: 78,
        height: 78,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white,
          boxShadow: [BoxShadow(color: const Color(0xFF3B3F8F).withValues(alpha: 0.25), blurRadius: 24, offset: const Offset(0, 10))],
        ),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: Icon(icons[_step], key: ValueKey(_step), size: 38, color: _step == 3 ? kGreen : brand),
        ),
      ),
      const SizedBox(height: 14),
      Text(titles[_step], textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text(subs[_step], textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600, height: 1.3))),
    ]);
  }

  Widget _errorBox() => _error == null
      ? const SizedBox.shrink()
      : Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const Color(0xFFFFF1F1), border: Border.all(color: const Color(0xFFF7C9C9)), borderRadius: BorderRadius.circular(12)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.error_rounded, size: 18, color: kRed),
            const SizedBox(width: 8),
            Expanded(child: Text(_error!, style: const TextStyle(color: Color(0xFFB42318), fontSize: 13, height: 1.3))),
          ]),
        );

  Widget _button(String label, VoidCallback onTap) => FilledButton(
        onPressed: _busy ? null : onTap,
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)), textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        child: _busy ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white)) : Text(label),
      );

  Widget _body() {
    switch (_step) {
      case 0:
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(controller: _tenant, autocorrect: false, textInputAction: TextInputAction.next, decoration: const InputDecoration(labelText: 'Company (tenant)', prefixIcon: Icon(Icons.business_rounded))),
          const SizedBox(height: 14),
          TextField(
            controller: _id,
            autocorrect: false,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _sendCode(),
            decoration: const InputDecoration(labelText: 'Email or employee code', prefixIcon: Icon(Icons.person_rounded)),
          ),
          const SizedBox(height: 16),
          _errorBox(),
          _button('Send code', _sendCode),
          const SizedBox(height: 6),
          TextButton(onPressed: () => context.go('/login'), child: const Text('Back to sign in')),
        ]);
      case 1:
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Code sent to the email linked to ${_id.text.trim()}', textAlign: TextAlign.center, style: const TextStyle(color: kMuted, fontSize: 12.5)),
          const SizedBox(height: 14),
          _OtpBoxes(controller: _otp, focus: _otpFocus, onChanged: () => setState(() {}), onComplete: _verify),
          const SizedBox(height: 16),
          _errorBox(),
          _button('Verify code', _verify),
          const SizedBox(height: 6),
          TextButton(
            onPressed: _busy || _cooldown > 0 ? null : () => _sendCode(resend: true),
            child: Text(_cooldown > 0 ? 'Resend code in ${_cooldown}s' : 'Resend code'),
          ),
        ]);
      case 2:
        final st = _strength;
        const labels = ['Too short', 'Weak', 'Okay', 'Good', 'Strong'];
        final colors = [kRed, kRed, kAmber, kGreen, kGreen];
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            controller: _pw,
            obscureText: !_show,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'New password',
              prefixIcon: const Icon(Icons.lock_rounded),
              suffixIcon: IconButton(tooltip: _show ? 'Hide password' : 'Show password', onPressed: () => setState(() => _show = !_show), icon: Icon(_show ? Icons.visibility_rounded : Icons.visibility_off_rounded, color: _show ? brand : const Color(0xFF7A829E))),
            ),
          ),
          const SizedBox(height: 8),
          Row(children: [
            for (var i = 0; i < 4; i++)
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  height: 5,
                  margin: EdgeInsets.only(right: i == 3 ? 0 : 5),
                  decoration: BoxDecoration(color: _pw.text.isNotEmpty && i < st ? colors[st] : const Color(0xFFE3E5F2), borderRadius: BorderRadius.circular(4)),
                ),
              ),
            const SizedBox(width: 10),
            Text(_pw.text.isEmpty ? 'Min 8 characters' : labels[st], style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _pw.text.isEmpty ? kMuted : colors[st])),
          ]),
          const SizedBox(height: 14),
          TextField(
            controller: _pw2,
            obscureText: !_show,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _reset(),
            decoration: const InputDecoration(labelText: 'Confirm new password', prefixIcon: Icon(Icons.lock_outline_rounded)),
          ),
          const SizedBox(height: 16),
          _errorBox(),
          _button('Update password', _reset),
        ]);
      default:
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Icon(Icons.check_circle_rounded, size: 56, color: kGreen),
          const SizedBox(height: 12),
          const Text('Your password has been reset. For security, you were signed out of every device.', textAlign: TextAlign.center, style: TextStyle(color: kMuted, height: 1.35)),
          const SizedBox(height: 18),
          _button('Back to sign in', () => context.go('/login')),
        ]);
    }
  }
}

/// Six digit boxes backed by one invisible text field, so paste and the system
/// one-time-code autofill work.
class _OtpBoxes extends StatelessWidget {
  const _OtpBoxes({required this.controller, required this.focus, required this.onChanged, required this.onComplete});
  final TextEditingController controller;
  final FocusNode focus;
  final VoidCallback onChanged;
  final VoidCallback onComplete;

  @override
  Widget build(BuildContext context) {
    final code = controller.text;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: focus.requestFocus,
      child: Stack(alignment: Alignment.center, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          for (var i = 0; i < 6; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 44,
              height: 54,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFF8F9FD),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: i == code.length && focus.hasFocus ? brand : (i < code.length ? brand.withValues(alpha: 0.5) : const Color(0xFFD9DDEA)), width: i == code.length ? 1.8 : 1.2),
              ),
              child: Text(i < code.length ? code[i] : '', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            ),
        ]),
        // Invisible but real: receives typing, paste and autofill.
        Positioned.fill(
          child: Opacity(
            opacity: 0.0,
            child: TextField(
              controller: controller,
              focusNode: focus,
              keyboardType: TextInputType.number,
              autofillHints: const [AutofillHints.oneTimeCode],
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
              showCursor: false,
              enableInteractiveSelection: false,
              onChanged: (v) {
                onChanged();
                if (v.length == 6) onComplete();
              },
            ),
          ),
        ),
      ]),
    );
  }
}
