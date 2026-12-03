import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../cart.dart';
import '../theme.dart';

/// Bottom sheet to choose the delivery time: now, or a day and a time slot.
Future<void> showDeliveryTimeSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.background,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (sheetContext) => const _DeliveryTimeSheet(),
  );
}

class _DeliveryTimeSheet extends StatelessWidget {
  const _DeliveryTimeSheet();

  @override
  Widget build(BuildContext context) {
    final cart = AppScope.of(context);
    final now = cart.deliverNow;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 5,
                decoration: BoxDecoration(color: const Color(0xFFC7C7CC), borderRadius: BorderRadius.circular(3)),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(child: Text('Delivery Time', style: display(22))),
                CircleButton(
                  icon: 'x',
                  iconSize: 16,
                  label: 'Close',
                  background: AppColors.fill,
                  color: AppColors.secondary,
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Two choices side by side, like the segmented control on iPhone.
            Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(color: AppColors.fill, borderRadius: BorderRadius.circular(12)),
              child: Row(
                children: [
                  Expanded(child: _Segment(label: 'Now', selected: now, onTap: () => cart.setDelivery(now: true))),
                  const SizedBox(width: 2),
                  Expanded(child: _Segment(label: 'Schedule', selected: !now, onTap: () => cart.setDelivery(now: false))),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (now)
              SectionCard(
                radius: 16,
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(color: AppColors.lime, shape: BoxShape.circle),
                      child: const AppIcon('bolt', size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('As soon as possible', style: body(17, weight: FontWeight.w600)),
                          Text('Arrives in about 30–45 min', style: body(15, color: AppColors.secondary)),
                        ],
                      ),
                    ),
                  ],
                ),
              )
            else ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < CartModel.days.length; i++)
                    Pressable(
                      onTap: () => cart.setDelivery(now: false, day: i),
                      label: CartModel.days[i],
                      selected: i == cart.dayIndex,
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(
                          color: i == cart.dayIndex ? AppColors.brand : AppColors.white,
                          borderRadius: BorderRadius.circular(22),
                        ),
                        child: Center(
                          widthFactor: 1,
                          child: Text(
                            CartModel.days[i],
                            style: body(15, color: i == cart.dayIndex ? AppColors.white : AppColors.ink, weight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              SectionCard(
                radius: 16,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Column(
                  children: [
                    for (var i = 0; i < CartModel.slots.length; i++)
                      Pressable(
                        onTap: () => cart.setDelivery(now: false, slot: i),
                        label: CartModel.slots[i],
                        selected: i == cart.slotIndex,
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 48),
                          decoration: BoxDecoration(
                            border: i < CartModel.slots.length - 1 ? const Border(bottom: BorderSide(color: AppColors.separator)) : null,
                          ),
                          child: Row(
                            children: [
                              Expanded(child: Text(CartModel.slots[i], style: body(17))),
                              if (i == cart.slotIndex) const AppIcon('check', size: 22, color: AppColors.brand),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            PrimaryButton(label: 'Done', onTap: () => Navigator.of(context).pop()),
          ],
        ),
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      label: label,
      selected: selected,
      child: Container(
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? AppColors.white : const Color(0x00FFFFFF),
          borderRadius: BorderRadius.circular(10),
          boxShadow: selected ? const [BoxShadow(color: Color(0x24000000), blurRadius: 3, offset: Offset(0, 1))] : null,
        ),
        child: Text(label, style: body(15, weight: FontWeight.w600)),
      ),
    );
  }
}
