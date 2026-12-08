import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'cart.dart';
import 'models.dart';
import 'shop.dart';

/// Colours of the design. One brand green, lime as the accent on green,
/// yellow only for deals, pastel tints per category (see models.dart).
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

/// Prices are kept in the smallest unit (fils, cents) so sums never pick up
/// rounding errors. Shown in the shop's currency.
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

/// Cart button with the item count. The badge bumps when the count goes up.
class CartButton extends StatelessWidget {
  const CartButton({super.key, required this.onTap, this.background = AppColors.white, this.badgeColor = AppColors.brand, this.badgeText = AppColors.white});

  final VoidCallback onTap;
  final Color background;
  final Color badgeColor;
  final Color badgeText;

  @override
  Widget build(BuildContext context) {
    final count = AppScope.of(context).itemCount;
    return SizedBox(
      width: 48,
      height: 48,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            bottom: 0,
            child: CircleButton(icon: 'basket', label: 'Cart, $count items', onTap: onTap, background: background),
          ),
          if (count > 0)
            Positioned(
              right: 0,
              top: 0,
              child: IgnorePointer(
                child: TweenAnimationBuilder<double>(
                  key: ValueKey<int>(count),
                  tween: Tween<double>(begin: 1.35, end: 1.0),
                  duration: const Duration(milliseconds: 360),
                  curve: Curves.easeOut,
                  builder: (context, value, child) => Transform.scale(scale: value, child: child),
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 20),
                    height: 20,
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: badgeColor, borderRadius: BorderRadius.circular(10)),
                    child: Text('$count', style: body(12, color: badgeText, weight: FontWeight.w700)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The main action of a screen: green pill, optional lime chip with the amount.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({super.key, required this.label, required this.onTap, this.trailing, this.color = AppColors.brand});

  final String label;
  final String? trailing;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final text = Text(label, style: body(17, color: AppColors.white, weight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis);
    return Pressable(
      onTap: onTap,
      label: trailing == null ? label : '$label, $trailing',
      child: Container(
        height: 54,
        padding: EdgeInsets.only(left: 22, right: trailing == null ? 22 : 10),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(27)),
        child: trailing == null
            ? Center(child: text)
            : Row(
                children: [
                  Expanded(child: text),
                  Container(
                    height: 34,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: AppColors.lime, borderRadius: BorderRadius.circular(17)),
                    child: Text(trailing!, style: body(15, weight: FontWeight.w700)),
                  ),
                ],
              ),
      ),
    );
  }
}

/// Minus, count, plus. `onDark` is the green version used on product cards.
class QuantityStepper extends StatelessWidget {
  const QuantityStepper({
    super.key,
    required this.value,
    required this.name,
    required this.onMinus,
    required this.onPlus,
    this.onDark = false,
    this.canDecrease = true,
  });

  final int value;
  final String name;
  final VoidCallback onMinus;
  final VoidCallback onPlus;
  final bool onDark;
  final bool canDecrease;

  @override
  Widget build(BuildContext context) {
    final fg = onDark ? AppColors.white : AppColors.ink;
    Widget side(String icon, String label, VoidCallback? action) {
      return Pressable(
        onTap: action,
        label: label,
        child: SizedBox(width: 44, height: 44, child: Center(child: AppIcon(icon, size: 18, color: fg))),
      );
    }

    return Container(
      height: 44,
      decoration: BoxDecoration(color: onDark ? AppColors.brand : AppColors.fill, borderRadius: BorderRadius.circular(22)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          side('minus', 'Remove one: $name', canDecrease ? onMinus : null),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 20),
            child: Text('$value', textAlign: TextAlign.center, style: body(16, color: fg, weight: FontWeight.w700)),
          ),
          side('plus', 'Add one more: $name', onPlus),
        ],
      ),
    );
  }
}

/// Plus button that turns into a stepper once the product is in the cart.
class AddControl extends StatelessWidget {
  const AddControl({super.key, required this.product});

  final Product product;

  @override
  Widget build(BuildContext context) {
    final cart = AppScope.of(context);
    final quantity = cart.quantityOf(product.id);
    if (quantity == 0) {
      return CircleButton(
        icon: 'plus',
        iconSize: 20,
        label: 'Add ${product.name} to cart',
        background: AppColors.brand,
        color: AppColors.white,
        onTap: () {
          HapticFeedback.selectionClick();
          cart.add(product.id);
        },
      );
    }
    return QuantityStepper(
      value: quantity,
      name: product.name,
      onDark: true,
      onMinus: () => cart.removeOne(product.id),
      onPlus: () {
        HapticFeedback.selectionClick();
        cart.add(product.id);
      },
    );
  }
}

/// Heart toggle for the saved list.
class SaveButton extends StatelessWidget {
  const SaveButton({super.key, required this.product, this.background});

  final Product product;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final cart = AppScope.of(context);
    final saved = cart.isSaved(product.id);
    return Pressable(
      onTap: () => cart.toggleSaved(product.id),
      label: saved ? 'Remove from saved: ${product.name}' : 'Save ${product.name}',
      selected: saved,
      child: Container(
        width: 44,
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: background, shape: BoxShape.circle),
        child: AppIcon(saved ? 'heart_fill' : 'heart', size: 20, color: saved ? AppColors.saved : AppColors.ink),
      ),
    );
  }
}

/// Yellow "-19%" badge.
class DealBadge extends StatelessWidget {
  const DealBadge({super.key, required this.percent, this.large = false});

  final int percent;
  final bool large;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: large ? 26 : 22,
      padding: EdgeInsets.symmetric(horizontal: large ? 10 : 8),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: AppColors.deal, borderRadius: BorderRadius.circular(13)),
      child: Text('-$percent%', style: body(large ? 13 : 12, weight: FontWeight.w700)),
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

/// A row with a caption, a value and a chevron, used for cart options.
class OptionRow extends StatelessWidget {
  const OptionRow({super.key, required this.icon, required this.caption, required this.value, required this.onTap, this.trailing});

  final String icon;
  final String caption;
  final String value;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      label: '$caption: $value',
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Row(
          children: [
            AppIcon(icon, size: 24, color: AppColors.brand),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(caption, style: body(13, color: AppColors.secondary)),
                  Text(value, style: body(16, weight: FontWeight.w600)),
                ],
              ),
            ),
            trailing ?? const AppIcon('chev_right', size: 18, color: Color(0xFF8E8E93)),
          ],
        ),
      ),
    );
  }
}

/// Opens a screen on top of the current one.
Future<T?> open<T>(BuildContext context, Widget screen) {
  return Navigator.of(context).push<T>(MaterialPageRoute<T>(builder: (_) => screen));
}
