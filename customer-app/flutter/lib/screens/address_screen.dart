import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import '../widgets/map_placeholder.dart';
import 'payment_screen.dart';

/// Delivery address: map with a pin, search, and the details the rider needs.
/// The map is a drawn placeholder (see widgets/map_placeholder.dart).
class AddressScreen extends StatefulWidget {
  const AddressScreen({super.key, this.checkout = false});

  /// True when the screen is a step of the checkout. Then "Confirm Address"
  /// continues to the payment instead of going back.
  final bool checkout;

  @override
  State<AddressScreen> createState() => _AddressScreenState();
}

class _AddressScreenState extends State<AddressScreen> {
  static const List<String> _labels = ['Home', 'Work', 'Other'];
  String _label = 'Home';

  InputDecoration _field(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: body(16, color: AppColors.secondary),
      filled: true,
      fillColor: AppColors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFF8E8E93))),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFF8E8E93))),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.brand, width: 2)),
    );
  }

  Widget _labelled(String label, Widget field) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: body(14, weight: FontWeight.w600)),
        const SizedBox(height: 6),
        field,
      ],
    );
  }

  void _confirm() {
    if (widget.checkout) {
      open<void>(context, const PaymentScreen());
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return DarkStatusIcons(
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 250 + top,
              child: Stack(
                children: [
                  const Positioned.fill(child: MapPlaceholder()),
                  Positioned(
                    left: 20,
                    right: 20,
                    top: top + 12,
                    child: Row(
                      children: [
                        CircleButton(icon: 'chev_left', label: 'Back', onTap: () => Navigator.of(context).pop()),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Container(
                            height: 44,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(22)),
                            child: Row(
                              children: [
                                const AppIcon('search', size: 18, color: AppColors.secondary),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Search area, street or building',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: body(16, color: AppColors.secondary),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                children: [
                  Text('Delivery Address', style: display(22)),
                  const SizedBox(height: 10),
                  SectionCard(
                    radius: 16,
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          alignment: Alignment.center,
                          decoration: const BoxDecoration(color: AppColors.brandSoft, shape: BoxShape.circle),
                          child: const AppIcon('pin', size: 22, color: AppColors.brand),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Marina Walk', style: body(16, weight: FontWeight.w600)),
                              Text('Dubai Marina, Dubai', style: body(14, color: AppColors.secondary)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: _labelled('Building / Villa', TextField(style: body(16), decoration: _field('e.g. Tower 4')))),
                      const SizedBox(width: 12),
                      Expanded(child: _labelled('Apartment / Floor', TextField(style: body(16), decoration: _field('e.g. 1204')))),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _labelled(
                    'Note for the rider (optional)',
                    TextField(style: body(16), decoration: _field('Gate code, landmark, call on arrival')),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final label in _labels)
                        Pressable(
                          onTap: () => setState(() => _label = label),
                          label: label,
                          selected: label == _label,
                          child: Container(
                            height: 44,
                            padding: const EdgeInsets.symmetric(horizontal: 18),
                            decoration: BoxDecoration(
                              color: label == _label ? AppColors.brand : AppColors.fill,
                              borderRadius: BorderRadius.circular(22),
                            ),
                            child: Center(
                              widthFactor: 1,
                              child: Text(
                                label,
                                style: body(15, color: label == _label ? AppColors.white : AppColors.ink, weight: FontWeight.w600),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            BottomBar(child: PrimaryButton(label: 'Confirm Address', onTap: _confirm)),
          ],
        ),
      ),
    );
  }
}
