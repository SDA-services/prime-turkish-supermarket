import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../api.dart';
import '../cart.dart';
import '../shop.dart';
import '../theme.dart';
import '../widgets/address_map.dart';
import '../widgets/map_placeholder.dart';
import 'payment_screen.dart';

/// Delivery address: map with a pin, search, and the details the rider needs.
///
/// With a Google Maps key the customer moves the map under the pin and the
/// server turns the position into a street name; the address search also goes
/// through the server. Without a key the map is a drawn placeholder and the
/// street is typed in.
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
  final TextEditingController _street = TextEditingController();
  final TextEditingController _area = TextEditingController();
  final GlobalKey<AddressMapState> _map = GlobalKey<AddressMapState>();
  bool _filled = false;
  double? _lat;
  double? _lng;
  bool _resolving = false;
  int _lookup = 0;

  double? get _km => _lat == null || _lng == null ? null : Shop.distanceKm(Shop.storeLat, Shop.storeLng, _lat!, _lng!);
  bool get _outside => Shop.deliveryRadiusKm > 0 && (_km ?? 0) > Shop.deliveryRadiusKm;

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
    _street.text = cart.street;
    _area.text = cart.area;
    _lat = cart.lat;
    _lng = cart.lng;
    // Signed in: fill the gaps from the account (name, phone, last address).
    final account = Account.instance;
    if (account.signedIn) {
      if (_name.text.isEmpty) {
        _name.text = account.name;
      }
      if (_phone.text.isEmpty) {
        _phone.text = account.phone;
      }
      final saved = account.address;
      if (saved != null && (cart.lat == null || _street.text.isEmpty)) {
        final line = saved['line'] as String? ?? '';
        _street.text = line.split(',').first.trim();
        _area.text = saved['area'] as String? ?? _area.text;
        _note.text = _note.text.isEmpty ? saved['note'] as String? ?? '' : _note.text;
        _lat = (saved['lat'] as num?)?.toDouble() ?? _lat;
        _lng = (saved['lng'] as num?)?.toDouble() ?? _lng;
      }
    }
  }

  /// The map came to rest: ask the server which street is under the pin.
  Future<void> _moved(double lat, double lng) async {
    setState(() {
      _lat = lat;
      _lng = lng;
    });
    if (!Api.enabled) {
      return;
    }
    final ticket = ++_lookup;
    setState(() => _resolving = true);
    try {
      final result = await Api.get('/v1/geo/reverse?lat=$lat&lng=$lng');
      final found = result['result'] as Map<String, dynamic>?;
      if (!mounted || ticket != _lookup || found == null) {
        return;
      }
      final label = found['label'] as String? ?? '';
      setState(() {
        _street.text = label.split(',').first.trim();
        _area.text = found['area'] as String? ?? '';
      });
    } on ApiException {
      // The customer types the street instead.
    } finally {
      if (mounted && ticket == _lookup) {
        setState(() => _resolving = false);
      }
    }
  }

  Future<void> _useMyLocation() async {
    final problem = await _map.currentState?.moveToMe();
    if (problem != null && mounted) {
      setState(() => _error = problem);
    }
  }

  Future<void> _search() async {
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.background,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => const _SearchSheet(),
    );
    if (picked == null || !mounted) {
      return;
    }
    final location = picked['location'] as Map<String, dynamic>;
    final lat = (location['lat'] as num).toDouble();
    final lng = (location['lng'] as num).toDouble();
    _lookup++;
    setState(() {
      _street.text = (picked['label'] as String? ?? '').split(',').first.trim();
      _area.text = picked['area'] as String? ?? '';
      _lat = lat;
      _lng = lng;
    });
    await _map.currentState?.moveTo(lat, lng);
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _building.dispose();
    _apartment.dispose();
    _note.dispose();
    _street.dispose();
    _area.dispose();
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
    if (Api.enabled && _street.text.trim().isEmpty && _area.text.trim().isEmpty) {
      setState(() => _error = 'Enter the street or area, or move the map to your building.');
      return;
    }
    if (_outside) {
      setState(() => _error = 'We deliver up to ${Shop.deliveryRadiusKm} km from the store. This address is ${_km!.toStringAsFixed(1)} km away.');
      return;
    }
    setState(() => _error = null);
    AppScope.of(context).setLocation(street: _street.text.trim(), area: _area.text.trim(), lat: _lat, lng: _lng);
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
                  Positioned.fill(
                    child: Shop.hasMaps
                        ? AddressMap(key: _map, lat: _lat ?? Shop.storeLat, lng: _lng ?? Shop.storeLng, onMoved: _moved)
                        : const MapPlaceholder(),
                  ),
                  if (Shop.hasMaps)
                    Positioned(
                      right: 16,
                      bottom: 14,
                      child: CircleButton(icon: 'pin', label: 'Use my location', background: AppColors.white, color: AppColors.brand, onTap: _useMyLocation),
                    ),
                  Positioned(
                    left: 20,
                    right: 20,
                    top: top + 12,
                    child: Row(
                      children: [
                        CircleButton(icon: 'chev_left', label: 'Back', onTap: () => Navigator.of(context).pop()),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Pressable(
                            onTap: Api.enabled ? _search : null,
                            label: 'Search area, street or building',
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
                              Text(
                                _resolving
                                    ? 'Finding the street …'
                                    : (_street.text.isEmpty && _area.text.isEmpty
                                        ? (Shop.hasMaps ? 'Move the map to your building' : 'Enter your street below')
                                        : [_street.text, _area.text].where((t) => t.isNotEmpty).join(', ')),
                                style: body(16, weight: FontWeight.w600),
                              ),
                              Text(
                                _km == null
                                    ? Shop.name
                                    : _outside
                                        ? 'Outside the delivery area · ${_km!.toStringAsFixed(1)} km from the store'
                                        : '${_km!.toStringAsFixed(1)} km from ${Shop.shortName}',
                                style: body(14, color: _outside ? const Color(0xFF9B1C13) : AppColors.secondary),
                              ),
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
                          'Street',
                          TextField(controller: _street, style: body(16), decoration: _field('e.g. Marina Walk'), onChanged: (_) => setState(() {})),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _labelled(
                          'Area',
                          TextField(controller: _area, style: body(16), decoration: _field('e.g. Dubai Marina'), onChanged: (_) => setState(() {})),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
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

/// Address search through the shop's server (Google Geocoding behind it).
class _SearchSheet extends StatefulWidget {
  const _SearchSheet();

  @override
  State<_SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends State<_SearchSheet> {
  final TextEditingController _query = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _results = const <Map<String, dynamic>>[];
  String? _message;
  bool _busy = false;
  int _ticket = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _changed(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () => _run(text));
  }

  Future<void> _run(String text) async {
    final q = text.trim();
    if (q.length < 3) {
      setState(() {
        _results = const <Map<String, dynamic>>[];
        _message = null;
      });
      return;
    }
    final ticket = ++_ticket;
    setState(() => _busy = true);
    try {
      final result = await Api.get('/v1/geo/search?q=${Uri.encodeQueryComponent(q)}');
      if (!mounted || ticket != _ticket) {
        return;
      }
      final list = (result['results'] as List<dynamic>).cast<Map<String, dynamic>>();
      setState(() {
        _results = list;
        _message = list.isEmpty ? 'Nothing found. Try the building or street name.' : null;
      });
    } on ApiException catch (error) {
      if (mounted && ticket == _ticket) {
        setState(() {
          _results = const <Map<String, dynamic>>[];
          _message = error.code == 'maps_off' ? 'Address search is not set up yet. Move the map or type the street.' : error.message;
        });
      }
    } finally {
      if (mounted && ticket == _ticket) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + inset),
      child: SizedBox(
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Find your address', style: display(20)),
            const SizedBox(height: 12),
            TextField(
              controller: _query,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onChanged: _changed,
              onSubmitted: _run,
              style: body(16),
              decoration: InputDecoration(
                hintText: 'Building, street or area',
                filled: true,
                fillColor: AppColors.white,
                suffixIcon: _busy ? const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))) : null,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
            const SizedBox(height: 8),
            if (_message != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(_message!, style: body(15, color: AppColors.secondary))),
            Expanded(
              child: ListView.separated(
                itemCount: _results.length,
                separatorBuilder: (_, __) => const ColoredBox(color: AppColors.separator, child: SizedBox(height: 1, width: double.infinity)),
                itemBuilder: (context, i) {
                  final r = _results[i];
                  return Pressable(
                    onTap: () => Navigator.of(context).pop(r),
                    label: r['label'] as String? ?? '',
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Row(
                        children: [
                          const AppIcon('pin', size: 20, color: AppColors.brand),
                          const SizedBox(width: 10),
                          Expanded(child: Text(r['label'] as String? ?? '', style: body(15))),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
