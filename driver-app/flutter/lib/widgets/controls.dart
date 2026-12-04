import 'package:material_ui/material_ui.dart';

import '../data.dart';
import '../theme.dart';

/// Status of an order as a word in a coloured pill.
class StatusChip extends StatelessWidget {
  const StatusChip(this.stage, {super.key});

  final Stage stage;

  @override
  Widget build(BuildContext context) {
    final (Color background, Color text) = switch (stage) {
      Stage.fresh => (const Color(0xFFFFE98A), const Color(0xFF4A3800)),
      Stage.packing => (const Color(0xFFD5ECFA), const Color(0xFF0B3A5C)),
      Stage.ready => (AppColors.lime, const Color(0xFF263D00)),
      Stage.onWay || Stage.arrived => (AppColors.brandSoft, AppColors.brand),
      Stage.done || Stage.declined => (AppColors.fill, AppColors.secondary),
    };
    return _Pill(
      background: background,
      child: Text(stage.label, style: body(13, color: text, weight: FontWeight.w700), maxLines: 1),
    );
  }
}

/// A reported problem: red pill with a warning sign and the reason.
class ProblemChip extends StatelessWidget {
  const ProblemChip(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return _Pill(
      background: AppColors.warnSoft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const AppIcon('alert', size: 14, color: AppColors.warn),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              text,
              style: body(13, color: AppColors.warn, weight: FontWeight.w700),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.background, required this.child});

  final Color background;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(13)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [Flexible(child: child)]),
    );
  }
}

/// Small red badge with a number, for unread messages.
class CountBadge extends StatelessWidget {
  const CountBadge(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 20),
      height: 20,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: AppColors.warn, borderRadius: BorderRadius.circular(10)),
      child: Text('$count', style: body(12, color: AppColors.white, weight: FontWeight.w700)),
    );
  }
}

/// On/off switch in the look of the design, 52 x 32 with a 44 pt touch area.
class AppSwitch extends StatelessWidget {
  const AppSwitch({super.key, required this.value, required this.onChanged, required this.label});

  final bool value;
  final ValueChanged<bool> onChanged;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      toggled: value,
      onTap: () => onChanged(!value),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(!value),
        child: SizedBox(
          width: 52,
          height: 44,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              width: 52,
              height: 32,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: value ? AppColors.brand : AppColors.hairline,
                borderRadius: BorderRadius.circular(16),
              ),
              child: AnimatedAlign(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: const BoxDecoration(
                    color: AppColors.white,
                    shape: BoxShape.circle,
                    boxShadow: [BoxShadow(color: Color(0x40000000), blurRadius: 3, offset: Offset(0, 1))],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Green dot that pulses while something is live (online, sharing location).
/// Grey and still when it is off, and still when the phone asks for less motion.
class LiveDot extends StatefulWidget {
  const LiveDot({super.key, required this.active});

  final bool active;

  @override
  State<LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<LiveDot> with SingleTickerProviderStateMixin {
  static const Color _green = Color(0xFF19A857);

  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant LiveDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (widget.active && !still) {
      if (!_pulse.isAnimating) {
        _pulse.repeat();
      }
    } else {
      if (_pulse.isAnimating) {
        _pulse.stop();
      }
      if (_pulse.value != 0) {
        _pulse.value = 0;
      }
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.active ? _green : AppColors.muted;
    return ExcludeSemantics(
      child: SizedBox(
        width: 24,
        height: 24,
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (context, child) {
            final t = Curves.easeOut.transform(_pulse.value);
            return Stack(
              alignment: Alignment.center,
              children: [
                if (_pulse.isAnimating)
                  Opacity(
                    opacity: 0.5 * (1 - t),
                    child: Container(
                      width: 24 * (0.6 + 0.4 * t),
                      height: 24 * (0.6 + 0.4 * t),
                      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                    ),
                  ),
                child!,
              ],
            );
          },
          child: Container(width: 12, height: 12, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        ),
      ),
    );
  }
}

enum ActionKind { primary, ghost, warn }

/// The main button of a screen or sheet. Dimmed while [onTap] is null.
class ActionButton extends StatelessWidget {
  const ActionButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.kind = ActionKind.primary,
    this.height = 54,
  });

  final String label;
  final VoidCallback? onTap;
  final String? icon;
  final ActionKind kind;
  final double height;

  @override
  Widget build(BuildContext context) {
    final ghost = kind == ActionKind.ghost;
    final foreground = ghost ? AppColors.ink : AppColors.white;
    final background = switch (kind) {
      ActionKind.primary => AppColors.brand,
      ActionKind.ghost => AppColors.white,
      ActionKind.warn => AppColors.warn,
    };
    final iconName = icon;
    return Pressable(
      onTap: onTap,
      label: label,
      child: Container(
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 22),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(height / 2),
          border: ghost ? Border.all(color: AppColors.hairline, width: 1.5) : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (iconName != null) ...[
              AppIcon(iconName, size: 20, color: foreground),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                label,
                style: body(17, color: foreground, weight: FontWeight.w600),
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

/// Round badge with initials.
class Avatar extends StatelessWidget {
  const Avatar(this.text, {super.key, this.size = 44, this.fontSize = 15});

  final String text;
  final double size;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: const BoxDecoration(color: AppColors.avatar, shape: BoxShape.circle),
        child: Text(text, style: display(fontSize)),
      ),
    );
  }
}

/// One line with a small icon in front, used on order cards.
class InfoLine extends StatelessWidget {
  const InfoLine({super.key, required this.icon, required this.text, this.color = AppColors.secondary, this.strong = false});

  final String icon;
  final String text;
  final Color color;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 1), child: AppIcon(icon, size: 18, color: color)),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: body(15, color: color, weight: strong ? FontWeight.w600 : FontWeight.w400))),
        ],
      ),
    );
  }
}

/// Section headline inside a screen.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.detail});

  final String text;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final extra = detail;
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 10),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        children: [
          Semantics(header: true, child: Text(text, style: display(20))),
          if (extra != null) Text(extra, style: body(14, color: AppColors.secondary, weight: FontWeight.w600)),
        ],
      ),
    );
  }
}

/// One choice out of several, with a radio mark on the right.
class PickRow extends StatelessWidget {
  const PickRow({super.key, required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: selected,
        label: label,
        onTap: onTap,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 54),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: selected ? AppColors.brand : AppColors.hairline, width: selected ? 2 : 1),
            ),
            child: Row(
              children: [
                Expanded(child: Text(label, style: body(16, weight: FontWeight.w600))),
                Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: selected ? AppColors.brand : AppColors.muted, width: 2),
                  ),
                  child: selected
                      ? Container(
                          width: 12,
                          height: 12,
                          decoration: const BoxDecoration(color: AppColors.brand, shape: BoxShape.circle),
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Pill that can be switched on and off (feedback points) or tapped (quick replies).
class TagChip extends StatelessWidget {
  const TagChip({super.key, required this.label, required this.onTap, this.selected});

  final String label;
  final VoidCallback onTap;

  /// Null for a plain button, true or false for a choice that toggles.
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final on = selected ?? false;
    return Pressable(
      onTap: onTap,
      label: label,
      selected: selected,
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(color: on ? AppColors.brand : AppColors.fill, borderRadius: BorderRadius.circular(20)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                style: body(15, color: on ? AppColors.white : AppColors.ink, weight: FontWeight.w600),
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

/// Caption above a text field.
class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 6),
      child: Text(text, style: body(14, weight: FontWeight.w600)),
    );
  }
}

/// Look of every text field in the app.
InputDecoration fieldDecoration(String hint, {Widget? suffix, double radius = 14}) {
  OutlineInputBorder border(Color color, double width) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide(color: color, width: width),
    );
  }

  return InputDecoration(
    hintText: hint,
    hintStyle: body(16, color: AppColors.secondary),
    filled: true,
    fillColor: AppColors.white,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    suffixIcon: suffix,
    enabledBorder: border(AppColors.muted, 1),
    focusedBorder: border(AppColors.brand, 2),
  );
}

/// Frame of a bottom sheet: grab handle, title, close button, then the content.
class SheetFrame extends StatelessWidget {
  const SheetFrame({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 10, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 5,
                  decoration: BoxDecoration(color: AppColors.hairline, borderRadius: BorderRadius.circular(3)),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: Semantics(header: true, child: Text(title, style: display(22)))),
                  const SizedBox(width: 12),
                  CircleButton(
                    icon: 'x',
                    label: 'Close',
                    onTap: () => Navigator.of(context).pop(),
                    background: AppColors.fill,
                    color: AppColors.secondary,
                    iconSize: 16,
                  ),
                ],
              ),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens a bottom sheet in the look of the design.
Future<T?> showAppSheet<T>(BuildContext context, WidgetBuilder builder) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.background,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: builder,
  );
}
