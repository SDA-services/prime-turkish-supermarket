import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../shop.dart';

/// Map on the tracking screen: the customer's address, the store and, while
/// the order is on the way, the rider's live position.
class TrackingMap extends StatefulWidget {
  const TrackingMap({super.key, required this.homeLat, required this.homeLng, this.riderLat, this.riderLng});

  final double homeLat;
  final double homeLng;
  final double? riderLat;
  final double? riderLng;

  @override
  State<TrackingMap> createState() => _TrackingMapState();
}

class _TrackingMapState extends State<TrackingMap> {
  GoogleMapController? _controller;

  LatLngBounds get _bounds {
    final points = <LatLng>[
      LatLng(widget.homeLat, widget.homeLng),
      if (widget.riderLat != null && widget.riderLng != null) LatLng(widget.riderLat!, widget.riderLng!) else LatLng(Shop.storeLat, Shop.storeLng),
    ];
    var minLat = points.first.latitude;
    var maxLat = minLat;
    var minLng = points.first.longitude;
    var maxLng = minLng;
    for (final p in points) {
      minLat = p.latitude < minLat ? p.latitude : minLat;
      maxLat = p.latitude > maxLat ? p.latitude : maxLat;
      minLng = p.longitude < minLng ? p.longitude : minLng;
      maxLng = p.longitude > maxLng ? p.longitude : maxLng;
    }
    return LatLngBounds(southwest: LatLng(minLat, minLng), northeast: LatLng(maxLat, maxLng));
  }

  Future<void> _fit() async {
    try {
      await _controller?.animateCamera(CameraUpdate.newLatLngBounds(_bounds, 48));
    } on Object {
      // The map keeps its view.
    }
  }

  @override
  void didUpdateWidget(TrackingMap old) {
    super.didUpdateWidget(old);
    if (old.riderLat != widget.riderLat || old.riderLng != widget.riderLng) {
      _fit();
    }
  }

  @override
  Widget build(BuildContext context) {
    final rider = widget.riderLat != null && widget.riderLng != null ? LatLng(widget.riderLat!, widget.riderLng!) : null;
    return GoogleMap(
      initialCameraPosition: CameraPosition(target: LatLng(widget.homeLat, widget.homeLng), zoom: 13),
      onMapCreated: (controller) {
        _controller = controller;
        Future<void>.delayed(const Duration(milliseconds: 350), _fit);
      },
      zoomControlsEnabled: false,
      mapToolbarEnabled: false,
      myLocationButtonEnabled: false,
      markers: {
        Marker(markerId: const MarkerId('home'), position: LatLng(widget.homeLat, widget.homeLng), infoWindow: const InfoWindow(title: 'Your address')),
        Marker(
          markerId: const MarkerId('store'),
          position: LatLng(Shop.storeLat, Shop.storeLng),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
          infoWindow: InfoWindow(title: Shop.name),
        ),
        if (rider != null)
          Marker(
            markerId: const MarkerId('rider'),
            position: rider,
            icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
            infoWindow: const InfoWindow(title: 'Your rider'),
          ),
      },
    );
  }
}
