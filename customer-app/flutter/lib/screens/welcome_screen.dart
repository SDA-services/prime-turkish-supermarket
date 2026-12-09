import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart' show SignInWithAppleButton, SignInWithAppleButtonStyle;

import '../account.dart';
import '../api.dart';
import '../models.dart';
import '../server.dart';
import '../shop.dart';
import '../theme.dart';
import '../widgets/server_dialog.dart';
import 'home_shell.dart';

/// First screen: a slowly moving wall of products, two buttons, and a sheet
/// with the sign-in options. Always dark.
///
/// UI only: every sign-in button simply opens the shop. Before release, wire
/// the buttons to real sign-in (Apple's own button is required on iPhone).
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  void _enterShop(BuildContext context) {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const HomeShell()),
      (route) => false,
    );
  }

  void _openSheet(BuildContext context, {required bool signUp}) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.nightSheet,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (sheetContext) => SignInSheet(signUp: signUp, onDone: () => _enterShop(context)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.night,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Expanded(child: _TileWall()),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // A long press on the shop name opens the server settings (for demonstrations).
                    GestureDetector(
                      onLongPress: () async {
                        if (await showServerDialog(context)) {
                          await loadCatalog();
                        }
                      },
                      child: Text(Shop.shortName, textAlign: TextAlign.center, style: display(20, color: AppColors.lime)),
                    ),
                    const SizedBox(height: 6),
                    Text(Shop.welcomeTitle.isEmpty ? 'Market fresh.\nAt your door.' : Shop.welcomeTitle, textAlign: TextAlign.center, style: display(34, color: AppColors.white)),
                    const SizedBox(height: 8),
                    Text(
                      Shop.welcomeText.isEmpty ? 'Groceries from ${Shop.name}, now or in a time slot you choose.' : Shop.welcomeText,
                      textAlign: TextAlign.center,
                      style: body(16, color: AppColors.nightSoft),
                    ),
                    const SizedBox(height: 22),
                    PrimaryButton(label: 'Create Account', color: AppColors.nightGreen, onTap: () => _openSheet(context, signUp: true)),
                    const SizedBox(height: 10),
                    _OutlineButton(label: 'I Already Have an Account', onTap: () => _openSheet(context, signUp: false)),
                    Pressable(
                      onTap: () => _enterShop(context),
                      child: SizedBox(
                        height: 48,
                        child: Center(child: Text('Not Now', style: body(16, color: AppColors.nightLink, weight: FontWeight.w600))),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OutlineButton extends StatelessWidget {
  const _OutlineButton({required this.label, required this.onTap, this.icon});

  final String label;
  final String? icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      label: label,
      child: Container(
        height: 52,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: AppColors.nightLine, width: 1.5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[AppIcon(icon!, size: 20, color: AppColors.white), const SizedBox(width: 8)],
            Flexible(
              child: Text(
                label,
                style: body(17, color: AppColors.white, weight: FontWeight.w600),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Three columns of tiles drifting up and down. Stands still when the phone
/// is set to reduce motion.
class _TileWall extends StatefulWidget {
  const _TileWall();

  @override
  State<_TileWall> createState() => _TileWallState();
}

class _TileWallState extends State<_TileWall> with SingleTickerProviderStateMixin {
  static const double _tileHeight = 128;
  static const double _gap = 12;
  static const int _tilesPerLoop = 6;

  late final AnimationController _controller = AnimationController(vsync: this, duration: const Duration(seconds: 50));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    if (reduceMotion) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _tile(String image, Color color, double width) {
    return Container(
      width: width,
      height: _tileHeight,
      margin: const EdgeInsets.only(bottom: _gap),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(28)),
      child: Image.asset(image, fit: BoxFit.contain, excludeFromSemantics: true),
    );
  }

  Widget _column(int index, double width) {
    // Decoration only: the bundled sample pictures.
    final categories = Catalog.categories.where((c) => c.hasBundledImage).toList();
    final photos = ['banana', 'apple', 'strawberry', 'orange', 'avocado', 'pear', 'tomato', 'dates', 'almonds'];
    final tiles = <Widget>[];
    // The same six tiles twice, so the loop restarts without a visible jump.
    for (var round = 0; round < 2; round++) {
      for (var i = 0; i < _tilesPerLoop; i++) {
        final slot = i + index * 2;
        if (i.isEven && categories.isNotEmpty) {
          final category = categories[slot % categories.length];
          tiles.add(_tile(category.image, category.tint, width));
        } else {
          final photo = photos[slot % photos.length];
          tiles.add(_tile('assets/images/prod-$photo.jpg', AppColors.white, width));
        }
      }
    }
    return Column(mainAxisSize: MainAxisSize.min, children: tiles);
  }

  @override
  Widget build(BuildContext context) {
    const loop = _tilesPerLoop * (_tileHeight + _gap);
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, box) {
          final width = (box.maxWidth - 30 - 2 * _gap) / 3;
          final columns = [for (var i = 0; i < 3; i++) _column(i, width)];
          return AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final shift = _controller.value * loop;
              return Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  for (var i = 0; i < 3; i++)
                    Positioned(
                      left: 15 + i * (width + _gap),
                      top: i == 1 ? -110 - loop + shift : -40 - shift,
                      width: width,
                      child: columns[i],
                    ),
                  const Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 130,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x000B1410), AppColors.night],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

/// Bottom sheet with the sign-in options: Apple and Google only. A demo
/// sign-in appears when the app talks to a demo server without either.
class SignInSheet extends StatefulWidget {
  const SignInSheet({super.key, required this.signUp, required this.onDone});

  final bool signUp;
  final VoidCallback onDone;

  @override
  State<SignInSheet> createState() => _SignInSheetState();
}

class _SignInSheetState extends State<SignInSheet> {
  late bool _signUp = widget.signUp;
  bool _busy = false;
  String? _error;

  Future<void> _run(Future<bool> Function() signIn) async {
    if (_busy) {
      return;
    }
    if (!Server.enabled) {
      // Without a server the app is a demo with sample data: just go in.
      _finish();
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final done = await signIn();
      if (!mounted) {
        return;
      }
      if (done) {
        _finish();
      } else {
        setState(() => _busy = false);
      }
    } on ServerException catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error.message;
        });
      }
    }
  }

  void _finish() {
    Navigator.of(context).pop();
    widget.onDone();
  }

  Widget _providerButton({required String label, required String icon, required bool dark, required VoidCallback onTap}) {
    return Pressable(
      onTap: _busy ? null : onTap,
      label: label,
      child: Container(
        height: 52,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF000000) : AppColors.white,
          borderRadius: BorderRadius.circular(26),
          border: dark ? Border.all(color: AppColors.nightLine, width: 1.5) : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(icon, style: body(20, color: dark ? AppColors.white : const Color(0xFF000000), weight: FontWeight.w700)),
            const SizedBox(width: 10),
            Text(label, style: body(17, color: dark ? AppColors.white : const Color(0xFF000000), weight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  /// Apple's own button, as Apple's design rules ask for.
  Widget _appleButton(String verb, VoidCallback onTap) {
    return SizedBox(
      height: 52,
      child: SignInWithAppleButton(
        text: '$verb with Apple',
        height: 52,
        style: SignInWithAppleButtonStyle.white,
        borderRadius: const BorderRadius.all(Radius.circular(26)),
        onPressed: _busy ? () {} : onTap,
      ),
    );
  }

  List<Widget> _options() {
    final verb = _signUp ? 'Sign up' : 'Sign in';
    final account = Account.instance;
    final apple = Account.appleAvailable;
    final google = Account.googleAvailable;
    final buttons = <Widget>[
      // Apple's button comes first on iPhone, as Apple asks.
      if (apple && Platform.isIOS) _appleButton(verb, () => _run(account.signInWithApple)),
      if (google) _providerButton(label: '$verb with Google', icon: 'G', dark: false, onTap: () => _run(account.signInWithGoogle)),
      if (apple && !Platform.isIOS) _appleButton(verb, () => _run(account.signInWithApple)),
      if (!apple && !google)
        _providerButton(
          label: Server.enabled ? 'Demo sign-in' : 'Continue',
          icon: '→',
          dark: false,
          onTap: () => _run(() async {
            await account.signInDemo('Demo Customer');
            return true;
          }),
        ),
    ];
    return [
      for (var i = 0; i < buttons.length; i++) ...[if (i > 0) const SizedBox(height: 10), buttons[i]],
      if (_busy) const Padding(padding: EdgeInsets.only(top: 14), child: Center(child: CircularProgressIndicator(strokeWidth: 2.5))),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: body(14, color: const Color(0xFFFFB4A8)))),
      const SizedBox(height: 14),
      Text(
        'We only receive your name and e-mail from Apple or Google. Your orders, addresses and invoices are deleted from your account '
        'after ${Shop.privacyWeeks} weeks, and you can delete your account at any time in the app.',
        style: body(13, color: AppColors.nightSoft),
      ),
      const SizedBox(height: 8),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 10, 24, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 5,
                  decoration: BoxDecoration(color: AppColors.nightLine, borderRadius: BorderRadius.circular(3)),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: Text(_signUp ? 'Create your account' : 'Welcome back', style: display(24, color: AppColors.white))),
                  CircleButton(
                    icon: 'x',
                    iconSize: 16,
                    label: 'Close',
                    background: const Color(0xFF2A3630),
                    color: AppColors.white,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              Text(
                _signUp ? 'Save your address and follow every order live.' : 'Sign in to pick up where you left off.',
                style: body(15, color: AppColors.nightSoft),
              ),
              const SizedBox(height: 18),
              ..._options(),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(_signUp ? 'Already have an account?' : 'New to ${Shop.shortName}?', style: body(15, color: AppColors.nightSoft)),
                  Pressable(
                    onTap: () => setState(() => _signUp = !_signUp),
                    child: SizedBox(
                      height: 44,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Center(
                          widthFactor: 1,
                          child: Text(_signUp ? 'Log In' : 'Sign Up', style: body(15, color: AppColors.nightLink, weight: FontWeight.w600)),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
