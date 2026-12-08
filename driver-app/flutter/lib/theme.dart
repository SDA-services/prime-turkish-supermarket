import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'shop.dart';


/// Colours of the design, shared with the customer app: one brand green,
/// lime as the accent on green, red only for problems.
class AppColors {
  static const Color ink = Color(0xFF0B0F0C);
  static const Color secondary = Color(0xFF5F6360);
  static const Color background = ShopColors.background;
  static const Color separator = Color(0xFFE2E6DA);
  static const Color fill = Color(0xFFE8EBE0);
  static const Color white = Color(0xFFFFFFFF);
  // The brand colours come from the shop's settings (shop.dart).
  static const Color brand = ShopColors.primary;
  static const Color brandSoft = ShopColors.primarySoft;
  static const Color heroStart = ShopColors.heroStart;
  static const Color heroEnd = ShopColors.heroEnd;
  static const Color lime = ShopColors.accent;
  static const Color mint = ShopColors.mint;
  static const Color deal = Color(0xFFFFD60A);
  static const Color saved = Color(0xFFFF3B30);
  static const Color mapGround = Color(0xFFECEFE8);
  static const Color warn = Color(0xFF9B1C13);
  static const Color warnSoft = Color(0xFFFDE2E0);
  static const Color avatar = Color(0xFFFDEFB8);
  static const Color hairline = Color(0xFFC7C7CC);
  static const Color muted = Color(0xFF8E8E93);

  // Welcome and sign-in are always dark.
  static const Color night = Color(0xFF0B1410);
  static const Color nightSheet = Color(0xFF17211C);
  static const Color nightField = Color(0xFF222D27);
  static const Color nightLine = Color(0xFF3A4740);
  static const Color nightSoft = Color(0xFFB7C2BB);
  static const Color nightGreen = Color(0xFF0C8244);
  static const Color nightLink = Color(0xFF5ED99A);
}

/// Rounded, heavy headline style (Nunito ExtraBold, bundled in assets/fonts).
TextStyle display(double size, {Color color = AppColors.ink}) {
  return TextStyle(
    fontFamily: 'Nunito',
    fontWeight: FontWeight.w800,
    fontSize: size,
    height: 1.18,
    letterSpacing: -0.2,
    color: color,
  );
}

/// Body text in the platform font (San Francisco on iPhone, Roboto on Android).
TextStyle body(double size, {Color color = AppColors.ink, FontWeight weight = FontWeight.w400}) {
  return TextStyle(fontSize: size, height: 1.3, fontWeight: weight, color: color);
}

/// Prices are kept in fils (1/100 AED) so sums never pick up rounding errors.
/// Money in the shop's currency, from the smallest unit (fils, cents).
String aed(int fils) => Shop.money(fils);

/// Icons are small PNGs in assets/icons, tinted at runtime.
class AppIcon extends StatelessWidget {
  const AppIcon(this.name, {super.key, this.size = 22, this.color = AppColors.ink});

  final String name;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/icons/$name.png',
      width: size,
      height: size,
      color: color,
      excludeFromSemantics: true,
    );
  }
}

/// Anything tappable: shrinks a little while pressed and is announced as a button.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.onTap, required this.child, this.label, this.selected});

  final VoidCallback? onTap;
  final Widget child;
  final String? label;
  final bool? selected;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool value) {
    if (_down != value) {
      setState(() => _down = value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      selected: widget.selected,
      label: widget.label,
      excludeSemantics: widget.label != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: enabled ? (_) => _set(true) : null,
        onTapUp: enabled ? (_) => _set(false) : null,
        onTapCancel: enabled ? () => _set(false) : null,
        child: AnimatedScale(
          scale: _down ? 0.96 : 1.0,
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          child: Opacity(opacity: enabled ? 1.0 : 0.35, child: widget.child),
        ),
      ),
    );
  }
}

/// Round 44 pt button with one icon.
class CircleButton extends StatelessWidget {
  const CircleButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.background = AppColors.white,
    this.color = AppColors.ink,
    this.iconSize = 22,
  });

  final String icon;
  final String label;
  final VoidCallback? onTap;
  final Color background;
  final Color color;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      label: label,
      child: Container(
        width: 44,
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: background, shape: BoxShape.circle),
        child: AppIcon(icon, size: iconSize, color: color),
      ),
    );
  }
}

/// Green header area with a soft lime circle, used on Shop, Cart and Tracking.
class HeroHeader extends StatelessWidget {
  const HeroHeader({super.key, required this.child, this.radius = 28});

  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: ClipRRect(
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(radius)),
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppColors.heroStart, AppColors.heroEnd],
            ),
          ),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              Positioned(
                right: -70,
                top: -90,
                child: Container(
                  width: 240,
                  height: 240,
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0x24C8F169)),
                ),
              ),
              Padding(padding: EdgeInsets.fromLTRB(20, top + 12, 20, 20), child: child),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dark status-bar icons for the light screens.
class DarkStatusIcons extends StatelessWidget {
  const DarkStatusIcons({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(value: SystemUiOverlayStyle.dark, child: child);
  }
}

/// White rounded card.
class SectionCard extends StatelessWidget {
  const SectionCard({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.color = AppColors.white, this.radius = 20});

  final Widget child;
  final EdgeInsets padding;
  final Color color;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(radius)),
      child: child,
    );
  }
}

/// Bar that holds the main button at the bottom of a screen.
class BottomBar extends StatelessWidget {
  const BottomBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.white,
        border: Border(top: BorderSide(color: AppColors.separator)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 12), child: child),
      ),
    );
  }
}

/// Opens a screen on top of the current one.
Future<T?> open<T>(BuildContext context, Widget screen) {
  return Navigator.of(context).push<T>(MaterialPageRoute<T>(builder: (_) => screen));
}
