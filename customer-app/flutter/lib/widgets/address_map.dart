import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../shop.dart';
import '../theme.dart';

/// Google map for choosing the delivery address: the customer moves the map,
/// the pin stays in the middle. Shows the store and the delivery area.
/// Only used when the app was built with a Google Maps key ([Shop.hasMaps]).
class AddressMap extends StatefulWidget {
  const AddressMap({super.key, required this.lat, required this.lng, required this.onMoved});

  final double lat;
  final double lng;

  /// Called when the map comes to rest, with the position under the pin.
  final void Function(double lat, double lng) onMoved;

  @override
  State<AddressMap> createState() => AddressMapState();
}

class AddressMapState extends State<AddressMap> {
  GoogleMapController? _controller;
  late LatLng _center = LatLng(widget.lat, widget.lng);
  bool _moving = false;
  bool _located = false;

  /// Moves the map, e.g. to a search result.
  Future<void> moveTo(double lat, double lng) async {
    _center = LatLng(lat, lng);
    await _controller?.animateCamera(CameraUpdate.newLatLngZoom(_center, 17));
  }

  /// Moves the map to the phone's position. Returns an error text or null.
  Future<String?> moveToMe() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return 'Switch on location on your phone.';
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        return 'Allow location access to find your address.';
      }
      final position = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high));
      if (mounted) {
        setState(() => _located = true);
      }
      await moveTo(position.latitude, position.longitude);
      return null;
    } on Object {
      return 'Your position could not be found.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = LatLng(Shop.storeLat, Shop.storeLng);
    return Stack(
      children: [
        Positioned.fill(
          child: GoogleMap(
            initialCameraPosition: CameraPosition(target: _center, zoom: 16),
            onMapCreated: (controller) => _controller = controller,
            onCameraMoveStarted: () => setState(() => _moving = true),
            onCameraMove: (position) => _center = position.target,
            onCameraIdle: () {
              setState(() => _moving = false);
              widget.onMoved(_center.latitude, _center.longitude);
            },
            myLocationEnabled: _located,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
            mapToolbarEnabled: false,
            markers: {
              Marker(
                markerId: const MarkerId('store'),
                position: store,
                icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
                infoWindow: InfoWindow(title: Shop.name),
              ),
            },
            circles: {
              if (Shop.deliveryRadiusKm > 0)
                Circle(
                  circleId: const CircleId('area'),
                  center: store,
                  radius: Shop.deliveryRadiusKm * 1000.0,
                  strokeWidth: 2,
                  strokeColor: AppColors.brand.withValues(alpha: 0.5),
                  fillColor: AppColors.brand.withValues(alpha: 0.05),
                ),
            },
          ),
        ),
        // The pin in the middle; it lifts a little while the map moves.
        IgnorePointer(
          child: Center(
            child: AnimatedPadding(
              duration: const Duration(milliseconds: 150),
              padding: EdgeInsets.only(bottom: _moving ? 58 : 44),
              child: const _Pin(),
            ),
          ),
        ),
      ],
    );
  }
}

class _Pin extends StatelessWidget {
  const _Pin();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.brand,
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.white, width: 3),
            boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 8, offset: Offset(0, 3))],
          ),
          child: const AppIcon('pin', size: 20, color: AppColors.white),
        ),
        Container(width: 3, height: 10, color: AppColors.brand),
      ],
    );
  }
}
