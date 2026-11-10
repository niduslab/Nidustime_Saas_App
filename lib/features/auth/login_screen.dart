import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth/auth_state.dart';
import '../../core/theme/glass.dart';
import '../../core/ui/fx.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  late final _server = TextEditingController(text: ref.read(authProvider).baseUrl);
  late final _tenant = TextEditingController(text: ref.read(authProvider).tenant);
  late final _id = TextEditingController(text: ref.read(authProvider).identifier);
  final _pw = TextEditingController();
  bool _busy = false;
  bool _showPw = false;
  // Server field stays hidden; tap the logo 5 times to reveal it (support/dev only).
  bool _showServer = false;
  int _logoTaps = 0;

  /// Company + account from the last successful sign-in: only the password is asked.
  late bool _remembered = ref.read(authProvider).tenant.isNotEmpty && ref.read(authProvider).identifier.isNotEmpty;
  String? _error;

  @override
  void dispose() {
    _server.dispose();
    _tenant.dispose();
    _id.dispose();
    _pw.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return; // block duplicate submissions
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authProvider.notifier).signIn(
            baseUrl: _server.text.trim(),
            tenant: _tenant.text.trim(),
            identifier: _id.text.trim(),
            password: _pw.text,
          );
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [_loginTop, Color(0xFFC9C2FF), Color(0xFFF4F5FC)], stops: [0, 0.38, 0.75]),
      ),
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  FadeSlideIn(child: _brand()),
                  const SizedBox(height: 22),
                  FadeSlideIn(
                    index: 2,
                    child: GlassPanel(
                      radius: 26,
                      padding: const EdgeInsets.all(22),
                      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        if (_remembered) ...[
                          _accountCard(),
                        ] else ...[
                          TextField(
                            controller: _tenant,
                            autocorrect: false,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(labelText: 'Organization username', prefixIcon: Icon(Icons.business_rounded)),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: _id,
                            autocorrect: false,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(labelText: 'Email or employee code', prefixIcon: Icon(Icons.person_rounded)),
                          ),
                        ],
                        const SizedBox(height: 14),
                        TextField(
                          controller: _pw,
                          autofocus: _remembered,
                          obscureText: !_showPw,
                          enableSuggestions: false,
                          autocorrect: false,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _submit(),
                          decoration: InputDecoration(
                            labelText: 'Password',
                            prefixIcon: const Icon(Icons.lock_rounded),
                            // Live toggle: tap to reveal what you typed, tap again to hide it.
                            suffixIcon: IconButton(
                              tooltip: _showPw ? 'Hide password' : 'Show password',
                              onPressed: () => setState(() => _showPw = !_showPw),
                              icon: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 200),
                                transitionBuilder: (c, a) => RotationTransition(turns: Tween(begin: 0.85, end: 1.0).animate(a), child: FadeTransition(opacity: a, child: c)),
                                child: Icon(_showPw ? Icons.visibility_rounded : Icons.visibility_off_rounded, key: ValueKey(_showPw), color: _showPw ? brand : const Color(0xFF7A829E)),
                              ),
                            ),
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: _busy ? null : () => context.go('/forgot-password'),
                            child: const Text('Forgot password?', style: TextStyle(fontWeight: FontWeight.w700)),
                          ),
                        ),
                        if (_showServer) ...[
                          TextField(controller: _server, decoration: const InputDecoration(labelText: 'API base URL', prefixIcon: Icon(Icons.dns_rounded)), autocorrect: false),
                          const SizedBox(height: 12),
                        ],
                        AnimatedSize(
                          duration: const Duration(milliseconds: 250),
                          curve: Curves.easeOut,
                          child: _error == null
                              ? const SizedBox(width: double.infinity)
                              : Container(
                                  margin: const EdgeInsets.only(bottom: 12),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(color: const Color(0xFFFFF1F1), border: Border.all(color: const Color(0xFFF7C9C9)), borderRadius: BorderRadius.circular(12)),
                                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    const Icon(Icons.error_rounded, size: 18, color: kRed),
                                    const SizedBox(width: 8),
                                    Expanded(child: Text(_error!, style: const TextStyle(color: Color(0xFFB42318), fontSize: 13, height: 1.3))),
                                  ]),
                                ),
                        ),
                        const SizedBox(height: 6),
                        FilledButton(
                          onPressed: _busy ? null : _submit,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(56),
                            backgroundColor: _loginTop, // same colour as the top of the page background
                            foregroundColor: Colors.white,
                            disabledBackgroundColor: _loginTop.withValues(alpha: 0.6),
                            disabledForegroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
                            textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, letterSpacing: 0.3),
                          ),
                          child: _busy ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white)) : const Text('Sign in'),
                        ),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const FadeSlideIn(index: 3, child: Center(child: _SecureBadge())),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The remembered company and account, with a way out for someone else.
  Widget _accountCard() {
    final id = _id.text.trim();
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
      decoration: BoxDecoration(color: const Color(0xFFF8F9FD), border: Border.all(color: const Color(0xFFD9DDEA)), borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        CircleAvatar(
          radius: 22,
          backgroundColor: brand.withValues(alpha: 0.14),
          child: Text(id.isEmpty ? '?' : id[0].toUpperCase(), style: const TextStyle(color: brand, fontWeight: FontWeight.w800, fontSize: 18)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Welcome back', style: TextStyle(fontSize: 11.5, color: kMuted, fontWeight: FontWeight.w600)),
            Text(id, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: kInk)),
            Text(_tenant.text.trim(), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: kMuted, fontWeight: FontWeight.w500)),
          ]),
        ),
        TextButton(
          onPressed: _busy
              ? null
              : () async {
                  await ref.read(authProvider.notifier).forgetAccount();
                  if (!mounted) return;
                  setState(() {
                    _remembered = false;
                    _tenant.clear();
                    _id.clear();
                    _pw.clear();
                  });
                },
          child: const Text('Not you?', style: TextStyle(fontWeight: FontWeight.w700)),
        ),
      ]),
    );
  }

  /// Original wordmark (untouched) on an iOS-style liquid-glass panel:
  /// colorful blobs behind -> saturated backdrop blur -> edge glow -> bright rim with tinted corners.
  Widget _glassLogo() => const _GlassPillLogo();

  /// Large wordmark with the heading.
  Widget _brand() {
    return Column(children: [
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (++_logoTaps >= 5) setState(() => _showServer = !_showServer);
          if (_logoTaps >= 5) _logoTaps = 0;
        },
        child: _glassLogo(),
      ),
      const SizedBox(height: 26),
      const Text('Sign in to your workspace', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800, height: 1.15)),
      const SizedBox(height: 4),
      Text(_remembered ? 'Enter your password to continue' : 'Use your organization username, email and password', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
    ]);
  }
}

/// Top colour of the login background; the Sign in button uses the same colour.
const _loginTop = Color(0xFF9A8BFF);

/// NidusTime wordmark in a fully-rounded liquid-glass pill: backdrop blur, translucent body,
/// bright rim and a soft shadow. No gradient on the logo side, and the wordmark is painted last
/// (on top of every glass layer) so "Nidus" stays crisp.
class _GlassPillLogo extends StatelessWidget {
  const _GlassPillLogo();
  static const double _r = 100; // full pill

  Widget _wordmark() => SvgPicture.asset('assets/images/nt-wordmark.svg', height: 40, fit: BoxFit.contain);

  @override
  Widget build(BuildContext context) {
    // Real refraction shader (same one as the bottom bar). Reduced-motion users get the blur version below.
    if (!MediaQuery.of(context).disableAnimations) {
      return Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(_r),
            boxShadow: [
              BoxShadow(color: const Color(0xFF3B2F9E).withValues(alpha: 0.26), blurRadius: 30, offset: const Offset(0, 12)),
              BoxShadow(color: Colors.white.withValues(alpha: 0.35), blurRadius: 14, spreadRadius: -2),
            ],
          ),
          child: LiquidGlass.withOwnLayer(
            settings: LiquidGlassSettings(thickness: 26, blur: 9, glassColor: Colors.white.withValues(alpha: 0.2)),
            shape: const LiquidRoundedSuperellipse(borderRadius: 100),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(_r),
                border: Border.all(color: Colors.white.withValues(alpha: 0.75), width: 1.2),
              ),
              child: _wordmark(),
            ),
          ),
        ),
      );
    }
    return Center(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(_r),
          boxShadow: [BoxShadow(color: const Color(0xFF3B2F9E).withValues(alpha: 0.22), blurRadius: 24, offset: const Offset(0, 10))],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(_r),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 14),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(_r),
                border: Border.all(color: Colors.white.withValues(alpha: 0.9), width: 1.6),
              ),
              child: _wordmark(),
            ),
          ),
        ),
      ),
    );
  }
}

/// Small trust badge under the form.
class _SecureBadge extends StatelessWidget {
  const _SecureBadge();
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.85), border: Border.all(color: kTileBorder), borderRadius: BorderRadius.circular(30)),
      child: const Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.verified_user_rounded, size: 16, color: kGreen),
        SizedBox(width: 6),
        Flexible(child: Text('Secure sign-in · encrypted connection', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: kMuted))),
      ]),
    );
  }
}
