import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../cart.dart';
import '../shop.dart';
import '../theme.dart';
import '../widgets/map_placeholder.dart';
import '../widgets/shop_images.dart';
import '../widgets/tracking_map.dart';

/// Order tracking: arrival time, the four steps, the map with the rider,
/// the rider's contact buttons and what was ordered.
///
/// For an order placed on the server the screen asks the server every few
/// seconds where the order stands and where the rider is. The sample order
/// of the demo shows fixed values.
class TrackingScreen extends StatefulWidget {
  const TrackingScreen({super.key, this.showBack = true});

  /// The screen is also the "Orders" tab. There it has no back button.
  final bool showBack;

  @override
  State<TrackingScreen> createState() => _TrackingScreenState();
}

class _TrackingScreenState extends State<TrackingScreen> {
  static const List<String> _steps = ['Placed', 'Confirmed', 'On the Way', 'Delivered'];

  Timer? _poll;
  CartModel? _cart;
  Map<String, dynamic>? _order;
  Map<String, dynamic>? _rider;
  int? _loadedFor;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final cart = AppScope.of(context);
    _cart = cart;
    if (cart.orderId != _loadedFor) {
      _loadedFor = cart.orderId;
      _order = null;
      _rider = null;
      _poll?.cancel();
      if (Api.enabled && cart.orderId != null && cart.trackingToken != null) {
        _load();
        _poll = Timer.periodic(const Duration(seconds: 6), (_) => _load());
      }
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final cart = _cart;
    if (cart == null) {
      return;
    }
    final id = cart.orderId;
    final token = cart.trackingToken;
    if (id == null || token == null) {
      return;
    }
    try {
      final result = await Api.get('/v1/orders/$id', trackingToken: token);
      if (!mounted || cart.orderId != id) {
        return;
      }
      setState(() {
        _order = result['order'] as Map<String, dynamic>?;
        _rider = result['rider'] as Map<String, dynamic>?;
      });
      final status = _order?['status'];
      if (status == 'delivered' || status == 'cancelled' || status == 'returned') {
        _poll?.cancel();
      }
    } on ApiException {
      // Shown again with the next answer.
    }
  }

  String get _status => _order?['status'] as String? ?? 'onway';

  int get _currentStep => switch (_status) {
        'new' => 0,
        'packing' || 'ready' => 1,
        'onway' || 'arrived' => 2,
        _ => 3,
      };

  String _clock(DateTime time) {
    final hour = (time.hour + 11) % 12 + 1;
    return '$hour:${time.minute.toString().padLeft(2, '0')} ${time.hour < 12 ? 'am' : 'pm'}';
  }

  (String, String) get _arrival {
    final order = _order;
    if (order == null) {
      return ('Arriving today', '6:10 pm');
    }
    final times = order['times'] as Map<String, dynamic>? ?? const <String, dynamic>{};
    final slot = order['slot'] as Map<String, dynamic>?;
    switch (_status) {
      case 'delivered':
        final at = DateTime.tryParse(times['finished'] as String? ?? '')?.toLocal();
        return ('Delivered', at == null ? 'Done' : _clock(at));
      case 'cancelled':
        return ('Order', 'Cancelled');
      case 'returned':
        return ('Not delivered', 'Returned');
      case 'arrived':
        return ('Your rider is', 'At the door');
    }
    if (slot != null) {
      return ('Delivery slot', '${slot['start']}');
    }
    final created = DateTime.tryParse(times['created'] as String? ?? '')?.toLocal() ?? DateTime.now();
    return ('Arriving by', _clock(created.add(const Duration(minutes: Shop.deliveryMinutes + 10))));
  }

  String _paidLabel(int total) {
    final status = _order?['paymentStatus'] as String?;
    return switch (status) {
      null || 'paid' => 'Paid · ${aed(total)}',
      'authorized' => 'Reserved · ${aed(total)}',
      'test' => 'Test order · ${aed(total)}',
      'refunded' || 'released' => 'Not charged',
      'partially_refunded' => 'Part refunded',
      _ => aed(total),
    };
  }

  Future<void> _call(String number, String what) async {
    if (number.isEmpty || !await launchUrl(Uri(scheme: 'tel', path: number.replaceAll(RegExp(r'[^0-9+]'), '')))) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Calling $what is not possible on this device.')));
      }
    }
  }

  void _chat() {
    final cart = AppScope.of(context);
    if (!Api.enabled || cart.orderId == null || cart.trackingToken == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('The chat works with orders placed in the shop.')));
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.background,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _ChatSheet(orderId: cart.orderId!, token: cart.trackingToken!, riderName: _riderName),
    );
  }

  String get _riderName => _order == null ? 'Rashid K.' : (_rider?['name'] as String? ?? 'Not assigned yet');

  @override
  Widget build(BuildContext context) {
    final cart = AppScope.of(context);
    final showBack = widget.showBack;
    final order = cart.orderLines;
    final live = _order;
    final total = live?['total'] as int? ?? cart.orderTotal;
    final arrival = _arrival;
    final riderLocation = _rider?['location'] as Map<String, dynamic>?;
    final home = live?['location'] as Map<String, dynamic>?;
    final homeLat = (home?['lat'] as num?)?.toDouble() ?? cart.lat;
    final homeLng = (home?['lng'] as num?)?.toDouble() ?? cart.lng;
    final riderLat = (riderLocation?['lat'] as num?)?.toDouble();
    final riderLng = (riderLocation?['lng'] as num?)?.toDouble();
    String distance = '1.8 km away';
    if (live != null) {
      if (homeLat != null && homeLng != null) {
        distance = riderLat != null && riderLng != null
            ? '${Shop.distanceKm(riderLat, riderLng, homeLat, homeLng).toStringAsFixed(1)} km away'
            : '${Shop.distanceKm(Shop.storeLat, Shop.storeLng, homeLat, homeLng).toStringAsFixed(1)} km from the store';
      } else {
        distance = live['area'] as String? ?? '';
      }
    }
    final stopped = _status == 'cancelled' || _status == 'returned';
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
                    child: Text('#${cart.orderCode}', textAlign: TextAlign.right, style: body(13, color: AppColors.lime, weight: FontWeight.w600)),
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
                        Text(arrival.$1, style: body(15, color: AppColors.mint)),
                        Text(arrival.$2, style: display(40, color: AppColors.white)),
                      ],
                    ),
                  ),
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(color: AppColors.lime, borderRadius: BorderRadius.circular(16)),
                    child: Text(_paidLabel(total), style: body(13, weight: FontWeight.w700)),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (!stopped)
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
              if (stopped)
                Text(
                  _status == 'cancelled'
                      ? 'The store cancelled this order. Nothing was charged, or the amount was refunded.'
                      : 'The rider could not reach you. The order went back to the store.',
                  style: body(15, color: AppColors.white),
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
                      Positioned.fill(
                        child: Shop.hasMaps && homeLat != null && homeLng != null
                            ? TrackingMap(homeLat: homeLat, homeLng: homeLng, riderLat: riderLat, riderLng: riderLng)
                            : const MapPlaceholder(showRoute: true),
                      ),
                      if (distance.isNotEmpty)
                        Positioned(
                          left: 10,
                          bottom: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                            decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(14)),
                            child: Text(distance, style: body(13, weight: FontWeight.w600)),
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
                      child: Text(_riderName.split(' ').where((w) => w.isNotEmpty).map((w) => w[0]).take(2).join(), style: display(17)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Your rider', style: body(13, color: AppColors.secondary)),
                          Text(_riderName, style: body(17, weight: FontWeight.w600)),
                        ],
                      ),
                    ),
                    CircleButton(icon: 'phone', iconSize: 20, label: 'Call the store', background: AppColors.brandSoft, color: AppColors.brand, onTap: () => _call(Shop.storePhone, 'the store')),
                    const SizedBox(width: 8),
                    CircleButton(icon: 'chat', iconSize: 20, label: 'Message the rider', background: AppColors.brandSoft, color: AppColors.brand, onTap: _chat),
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
                              ProductImage(line.product, width: 56, height: 56, semanticLabel: line.product.name),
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
                      onTap: () => _call(Shop.storePhone, 'the store'),
                      label: 'Call ${Shop.name}',
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(color: AppColors.brand, borderRadius: BorderRadius.circular(22)),
                        child: Center(
                          widthFactor: 1,
                          child: Text('Call the Store', style: body(15, color: AppColors.white, weight: FontWeight.w600)),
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

/// Chat with the rider about this order. Asks the server for new messages every few seconds.
class _ChatSheet extends StatefulWidget {
  const _ChatSheet({required this.orderId, required this.token, required this.riderName});

  final int orderId;
  final String token;
  final String riderName;

  @override
  State<_ChatSheet> createState() => _ChatSheetState();
}

class _ChatSheetState extends State<_ChatSheet> {
  final TextEditingController _draft = TextEditingController();
  List<Map<String, dynamic>> _messages = const <Map<String, dynamic>>[];
  Timer? _poll;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
    _poll = Timer.periodic(const Duration(seconds: 4), (_) => _load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _draft.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final result = await Api.get('/v1/orders/${widget.orderId}/messages', trackingToken: widget.token);
      if (mounted) {
        setState(() => _messages = (result['messages'] as List<dynamic>).cast<Map<String, dynamic>>());
      }
    } on ApiException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    }
  }

  Future<void> _send() async {
    final text = _draft.text.trim();
    if (text.isEmpty) {
      return;
    }
    _draft.clear();
    try {
      final result = await Api.post('/v1/orders/${widget.orderId}/messages', {'text': text}, trackingToken: widget.token);
      if (mounted) {
        setState(() {
          _messages = (result['messages'] as List<dynamic>).cast<Map<String, dynamic>>();
          _error = null;
        });
      }
    } on ApiException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 12 + inset),
      child: SizedBox(
        height: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Chat with ${widget.riderName.split(' ').first}', style: display(20)),
            const SizedBox(height: 10),
            Expanded(
              child: _messages.isEmpty
                  ? Center(child: Text('No messages yet.', style: body(15, color: AppColors.secondary)))
                  : ListView(
                      reverse: true,
                      children: [
                        for (final m in _messages.reversed)
                          Align(
                            alignment: m['from'] == 'customer' ? Alignment.centerRight : Alignment.centerLeft,
                            child: Container(
                              margin: const EdgeInsets.symmetric(vertical: 4),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              constraints: const BoxConstraints(maxWidth: 280),
                              decoration: BoxDecoration(
                                color: m['from'] == 'customer' ? AppColors.brandSoft : (m['from'] == 'system' ? AppColors.fill : AppColors.white),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Text(m['text'] as String? ?? '', style: body(15)),
                            ),
                          ),
                      ],
                    ),
            ),
            if (_error != null) Text(_error!, style: body(13, color: const Color(0xFF9B1C13))),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _draft,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    style: body(16),
                    decoration: InputDecoration(
                      hintText: 'Message',
                      filled: true,
                      fillColor: AppColors.white,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(22)),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                CircleButton(icon: 'arrow_right', label: 'Send', background: AppColors.brand, color: AppColors.white, onTap: _send),
              ],
            ),
          ],
        ),
      ),
    );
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
