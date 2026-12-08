import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../models.dart';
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
                    Text('Market fresh.\nAt your door.', textAlign: TextAlign.center, style: display(34, color: AppColors.white)),
                    const SizedBox(height: 8),
                    Text(
                      'Groceries from ${Shop.name}, now or in a time slot you choose.',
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

/// Bottom sheet with the sign-in options and, one tap further, the email form.
class SignInSheet extends StatefulWidget {
  const SignInSheet({super.key, required this.signUp, required this.onDone});

  final bool signUp;
  final VoidCallback onDone;

  @override
  State<SignInSheet> createState() => _SignInSheetState();
}

class _SignInSheetState extends State<SignInSheet> {
  late bool _signUp = widget.signUp;
  bool _emailForm = false;
  bool _showPassword = false;

  void _finish() {
    Navigator.of(context).pop();
    widget.onDone();
  }

  InputDecoration _field(String hint, {Widget? suffix}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: body(16, color: const Color(0xFF9AA59E)),
      filled: true,
      fillColor: AppColors.nightField,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      suffixIcon: suffix,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.nightLink, width: 2),
      ),
    );
  }

  List<Widget> _options() {
    // iPhone offers Apple, Android offers Google. Samsung account on both.
    final isIPhone = defaultTargetPlatform == TargetPlatform.iOS;
    final provider = isIPhone ? 'Apple' : 'Google';
    final verb = _signUp ? 'Sign up' : 'Sign in';
    return [
      Pressable(
        onTap: _finish,
        label: '$verb with $provider',
        child: Container(
          height: 52,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(26)),
          child: Text('$verb with $provider', style: body(17, color: const Color(0xFF000000), weight: FontWeight.w600)),
        ),
      ),
      const SizedBox(height: 10),
      _OutlineButton(label: '$verb with Samsung account', onTap: _finish),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            const Expanded(child: ColoredBox(color: AppColors.nightLine, child: SizedBox(height: 1))),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text('or', style: body(13, color: AppColors.nightSoft)),
            ),
            const Expanded(child: ColoredBox(color: AppColors.nightLine, child: SizedBox(height: 1))),
          ],
        ),
      ),
      _OutlineButton(
        label: _signUp ? 'Sign Up with Email' : 'Log In with Email',
        icon: 'mail',
        onTap: () => setState(() => _emailForm = true),
      ),
    ];
  }

  List<Widget> _email() {
    final label = body(14, color: AppColors.nightSoft, weight: FontWeight.w600);
    final input = body(16, color: AppColors.white);
    return [
      Text('Email address', style: label),
      const SizedBox(height: 6),
      TextField(
        keyboardType: TextInputType.emailAddress,
        textInputAction: TextInputAction.next,
        autocorrect: false,
        style: input,
        cursorColor: AppColors.nightLink,
        decoration: _field('name@example.com'),
      ),
      const SizedBox(height: 12),
      Text('Password', style: label),
      const SizedBox(height: 6),
      TextField(
        obscureText: !_showPassword,
        style: input,
        cursorColor: AppColors.nightLink,
        decoration: _field(
          'Your password',
          suffix: Pressable(
            onTap: () => setState(() => _showPassword = !_showPassword),
            label: _showPassword ? 'Hide password' : 'Show password',
            child: const SizedBox(width: 48, height: 48, child: Center(child: AppIcon('eye', size: 20, color: AppColors.nightSoft))),
          ),
        ),
      ),
      if (!_signUp)
        Align(
          alignment: Alignment.centerRight,
          child: Pressable(
            onTap: () {},
            child: SizedBox(
              height: 44,
              child: Center(child: Text('Forgot Password?', style: body(15, color: AppColors.nightLink, weight: FontWeight.w600))),
            ),
          ),
        )
      else
        const SizedBox(height: 16),
      PrimaryButton(label: _signUp ? 'Create Account' : 'Log In', color: AppColors.nightGreen, onTap: _finish),
      Pressable(
        onTap: () => setState(() => _emailForm = false),
        child: SizedBox(
          height: 48,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const AppIcon('arrow_left', size: 16, color: AppColors.nightSoft),
              const SizedBox(width: 6),
              Text('All Sign-In Options', style: body(15, color: AppColors.nightSoft, weight: FontWeight.w600)),
            ],
          ),
        ),
      ),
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
              if (_emailForm) ..._email() else ..._options(),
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
