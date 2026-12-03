import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../cart.dart';
import '../theme.dart';
import '../widgets/map_placeholder.dart';

/// Order tracking: arrival time, the four steps, the map with the rider,
/// the rider's contact buttons and what was ordered.
///
/// UI only: the step and the rider position are fixed sample values.
class TrackingScreen extends StatelessWidget {
  const TrackingScreen({super.key, this.showBack = true});

  /// The screen is also the "Orders" tab. There it has no back button.
  final bool showBack;

  static const List<String> _steps = ['Placed', 'Confirmed', 'On the Way', 'Delivered'];
  static const int _currentStep = 2;

  @override
  Widget build(BuildContext context) {
    final cart = AppScope.of(context);
    final order = cart.orderLines;
    final content = ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        HeroHeader(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 76,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: showBack
                          ? CircleButton(icon: 'chev_left', label: 'Back', onTap: () => Navigator.of(context).pop())
                          : const SizedBox(height: 44),
                    ),
                  ),
                  Expanded(child: Text('Order Tracking', textAlign: TextAlign.center, style: display(20, color: AppColors.white))),
                  SizedBox(
                    width: 76,
                    child: Text('#BQ-2048', textAlign: TextAlign.right, style: body(13, color: AppColors.lime, weight: FontWeight.w600)),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Arriving today', style: body(15, color: AppColors.mint)),
                        Text('6:10 pm', style: display(40, color: AppColors.white)),
                      ],
                    ),
                  ),
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(color: AppColors.lime, borderRadius: BorderRadius.circular(16)),
                    child: Text('Paid · ${aed(cart.orderTotal)}', style: body(13, weight: FontWeight.w700)),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Semantics(
                label: 'Step ${_currentStep + 1} of ${_steps.length}: ${_steps[_currentStep]}',
                child: ExcludeSemantics(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < _steps.length; i++) Expanded(child: _Step(index: i, label: _steps[i], current: _currentStep, last: i == _steps.length - 1)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: SizedBox(
                  height: 200,
                  child: Stack(
                    children: [
                      const Positioned.fill(child: MapPlaceholder(showRoute: true)),
                      Positioned(
                        left: 10,
                        bottom: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                          decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(14)),
                          child: Text('1.8 km away', style: body(13, weight: FontWeight.w600)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SectionCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(color: Color(0xFFFDEFB8), shape: BoxShape.circle),
                      child: Text('RK', style: display(17)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Your rider', style: body(13, color: AppColors.secondary)),
                          Text('Rashid K.', style: body(17, weight: FontWeight.w600)),
                        ],
                      ),
                    ),
                    CircleButton(icon: 'phone', iconSize: 20, label: 'Call the rider', background: AppColors.brandSoft, color: AppColors.brand, onTap: () {}),
                    const SizedBox(width: 8),
                    CircleButton(icon: 'chat', iconSize: 20, label: 'Message the rider', background: AppColors.brandSoft, color: AppColors.brand, onTap: () {}),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Text('Order Summary', style: display(20)),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final line in order)
                      Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: Container(
                          width: 76,
                          padding: const EdgeInsets.fromLTRB(0, 6, 0, 8),
                          decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(16)),
                          child: Column(
                            children: [
                              Image.asset(line.product.image, width: 56, height: 56, fit: BoxFit.contain, semanticLabel: line.product.name),
                              Text('${line.quantity} × ${line.product.unit}', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12, color: AppColors.secondary)),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              SectionCard(
                color: AppColors.brandSoft,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    const AppIcon('headset', size: 26, color: AppColors.brand),
                    const SizedBox(width: 12),
                    Expanded(child: Text('Need help?', style: body(16, weight: FontWeight.w600))),
                    Pressable(
                      onTap: () {},
                      label: 'Contact Support',
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(color: AppColors.brand, borderRadius: BorderRadius.circular(22)),
                        child: Center(
                          widthFactor: 1,
                          child: Text('Contact Support', style: body(15, color: AppColors.white, weight: FontWeight.w600)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
    // As a tab the screen sits inside the tab scaffold. Opened on its own it brings its own.
    return showBack ? Scaffold(backgroundColor: AppColors.background, body: content) : content;
  }
}

/// One of the four steps: a dot, the line to the next dot, and the label.
class _Step extends StatelessWidget {
  const _Step({required this.index, required this.label, required this.current, required this.last});

  final int index;
  final String label;
  final int current;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final done = index < current;
    final now = index == current;
    final Widget dot;
    if (done) {
      dot = Container(
        width: 22,
        height: 22,
        alignment: Alignment.center,
        decoration: const BoxDecoration(color: AppColors.lime, shape: BoxShape.circle),
        child: const AppIcon('check', size: 13),
      );
    } else if (now) {
      dot = Container(
        width: 22,
        height: 22,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: AppColors.heroEnd, shape: BoxShape.circle, border: Border.all(color: AppColors.lime, width: 3)),
        child: Container(width: 8, height: 8, decoration: const BoxDecoration(color: AppColors.white, shape: BoxShape.circle)),
      );
    } else {
      dot = Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(color: AppColors.heroEnd, shape: BoxShape.circle, border: Border.all(color: const Color(0xFF7FB596), width: 3)),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 22,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              // Line from this dot to the next one: starts at the middle and runs to the right edge.
              if (!last)
                Positioned(
                  left: 0,
                  right: 0,
                  child: FractionalTranslation(
                    translation: const Offset(0.5, 0),
                    child: Container(height: 3, color: done ? AppColors.lime : const Color(0x4DFFFFFF)),
                  ),
                ),
              dot,
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          textAlign: TextAlign.center,
          style: body(12, color: now || done ? AppColors.white : AppColors.mint, weight: now ? FontWeight.w700 : FontWeight.w500),
        ),
      ],
    );
  }
}
