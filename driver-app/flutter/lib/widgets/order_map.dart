import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data.dart';
import '../shop.dart';
import 'map_placeholder.dart';

/// Small map of a delivery: the store and the customer's pin.
/// Google Maps when the app was built with a key and the customer set a
/// position; the drawn map otherwise.
class OrderMap extends StatelessWidget {
  const OrderMap({super.key, required this.order, this.showRoute = false});

  final Order order;
  final bool showRoute;

  @override
  Widget build(BuildContext context) {
    final lat = order.lat;
    final lng = order.lng;
    if (!Shop.hasMaps || lat == null || lng == null) {
      return MapPlaceholder(showRoute: showRoute);
    }
    final store = LatLng(Shop.storeLat, Shop.storeLng);
    final home = LatLng(lat, lng);
    final bounds = LatLngBounds(
      southwest: LatLng(store.latitude < home.latitude ? store.latitude : home.latitude, store.longitude < home.longitude ? store.longitude : home.longitude),
      northeast: LatLng(store.latitude > home.latitude ? store.latitude : home.latitude, store.longitude > home.longitude ? store.longitude : home.longitude),
    );
    return GoogleMap(
      initialCameraPosition: CameraPosition(target: LatLng((lat + Shop.storeLat) / 2, (lng + Shop.storeLng) / 2), zoom: 12.5),
      liteModeEnabled: true,
      zoomControlsEnabled: false,
      mapToolbarEnabled: false,
      myLocationButtonEnabled: false,
      scrollGesturesEnabled: false,
      zoomGesturesEnabled: false,
      rotateGesturesEnabled: false,
      tiltGesturesEnabled: false,
      onMapCreated: (controller) {
        Future<void>.delayed(const Duration(milliseconds: 350), () async {
          try {
            await controller.moveCamera(CameraUpdate.newLatLngBounds(bounds, 48));
          } on Object {
            // The map keeps its first view.
          }
        });
      },
      onTap: (_) => openNavigation(order),
      markers: {
        Marker(markerId: const MarkerId('store'), position: store, icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen), infoWindow: InfoWindow(title: Shop.name)),
        Marker(markerId: const MarkerId('customer'), position: home, infoWindow: InfoWindow(title: order.customer, snippet: order.address)),
      },
      polylines: showRoute
          ? {Polyline(polylineId: const PolylineId('route'), points: [store, home], width: 4, color: ShopColors.primary, patterns: [PatternItem.dash(18), PatternItem.gap(10)])}
          : <Polyline>{},
    );
  }
}

/// Opens the route to the customer in Google Maps (or the phone's maps app).
Future<bool> openNavigation(Order order) {
  final lat = order.lat;
  final lng = order.lng;
  final destination = lat != null && lng != null ? '$lat,$lng' : Uri.encodeComponent('${order.address}, ${order.area}');
  final uri = Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$destination&travelmode=driving');
  return launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// Starts a normal phone call.
Future<bool> callNumber(String number) {
  final clean = number.replaceAll(RegExp(r'[^0-9+]'), '');
  return launchUrl(Uri(scheme: 'tel', path: clean));
}
