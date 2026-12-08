import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../cart.dart';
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
  String? _error;

  final TextEditingController _name = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _building = TextEditingController();
  final TextEditingController _apartment = TextEditingController();
  final TextEditingController _note = TextEditingController();
  bool _filled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_filled) {
      return;
    }
    // Start with what the customer entered last time.
    _filled = true;
    final cart = AppScope.of(context);
    _name.text = cart.customerName;
    _phone.text = cart.customerPhone;
    _building.text = cart.building;
    _apartment.text = cart.apartment;
    _note.text = cart.riderNote;
    _label = cart.addressLabel;
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _building.dispose();
    _apartment.dispose();
    _note.dispose();
    super.dispose();
  }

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
    final name = _name.text.trim();
    final phone = _phone.text.trim();
    // The demo needs no details; a real order does, so the rider can call.
    if (Api.enabled && (name.isEmpty || phone.replaceAll(RegExp(r'[^0-9]'), '').length < 7)) {
      setState(() => _error = 'Enter your name and a mobile number, so the rider can reach you.');
      return;
    }
    setState(() => _error = null);
    AppScope.of(context).setContact(
      name: name,
      phone: phone,
      building: _building.text.trim(),
      apartment: _apartment.text.trim(),
      note: _note.text.trim(),
      label: _label,
    );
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
                      Expanded(
                        child: _labelled(
                          'Your Name',
                          TextField(
                            controller: _name,
                            textCapitalization: TextCapitalization.words,
                            autofillHints: const [AutofillHints.name],
                            style: body(16),
                            decoration: _field('e.g. Omar H.'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _labelled(
                          'Mobile Number',
                          TextField(
                            controller: _phone,
                            keyboardType: TextInputType.phone,
                            autofillHints: const [AutofillHints.telephoneNumber],
                            style: body(16),
                            decoration: _field('05X XXX XXXX'),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _labelled('Building / Villa', TextField(controller: _building, style: body(16), decoration: _field('e.g. Tower 4'))),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _labelled('Apartment / Floor', TextField(controller: _apartment, style: body(16), decoration: _field('e.g. 1204'))),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _labelled(
                    'Note for the rider (optional)',
                    TextField(controller: _note, style: body(16), decoration: _field('Gate code, landmark, call on arrival')),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(_error!, style: body(15, color: const Color(0xFF9B1C13), weight: FontWeight.w600)),
                      ),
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
