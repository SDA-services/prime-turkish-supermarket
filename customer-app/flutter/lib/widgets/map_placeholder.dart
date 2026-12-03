import 'package:flutter/widgets.dart';

import '../theme.dart';

/// A drawn stand-in for the map. It needs no API key, so the app runs right
/// away. For the real app, replace this widget with Google Maps (package
/// `google_maps_flutter`) and keep the pin and route on top.
class MapPlaceholder extends StatelessWidget {
  const MapPlaceholder({super.key, this.showRoute = false});

  /// Draws the route from the store to the address with the rider halfway.
  final bool showRoute;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: showRoute
          ? 'Map placeholder: the rider is about halfway between the store and your address'
          : 'Map placeholder with a pin on your address',
      child: CustomPaint(painter: _MapPainter(showRoute: showRoute), size: Size.infinite),
    );
  }
}

class _MapPainter extends CustomPainter {
  const _MapPainter({required this.showRoute});

  final bool showRoute;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, Paint()..color = AppColors.mapGround);

    // Parks and water.
    final park = Paint()..color = const Color(0xFFCFE8D2);
    final water = Paint()..color = const Color(0xFFCFE3F2);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.06, h * 0.10, w * 0.26, h * 0.22), const Radius.circular(10)), park);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.62, h * 0.58, w * 0.30, h * 0.26), const Radius.circular(10)), park);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.70, -h * 0.05, w * 0.40, h * 0.30), const Radius.circular(24)), water);

    // Streets: a loose grid, slightly tilted so it does not look like graph paper.
    final road = Paint()
      ..color = AppColors.white
      ..strokeCap = StrokeCap.round;
    canvas.save();
    canvas.translate(w / 2, h / 2);
    canvas.rotate(-0.21);
    canvas.translate(-w / 2, -h / 2);
    for (var i = -2; i <= 8; i++) {
      road.strokeWidth = i.isEven ? 14 : 8;
      final y = h * (0.02 + i * 0.17);
      canvas.drawLine(Offset(-w, y), Offset(w * 2, y), road);
    }
    for (var i = -2; i <= 8; i++) {
      road.strokeWidth = i.isEven ? 8 : 14;
      final x = w * (0.05 + i * 0.19);
      canvas.drawLine(Offset(x, -h), Offset(x, h * 2), road);
    }
    canvas.restore();

    final pin = Offset(w * 0.78, h * 0.72);
    if (showRoute) {
      final start = Offset(w * 0.20, h * 0.26);
      final rider = Offset(w * 0.47, h * 0.47);
      final done = Path()
        ..moveTo(start.dx, start.dy)
        ..lineTo(w * 0.40, h * 0.20)
        ..lineTo(rider.dx, rider.dy);
      final ahead = Path()
        ..moveTo(rider.dx, rider.dy)
        ..lineTo(w * 0.52, h * 0.64)
        ..lineTo(w * 0.72, h * 0.57)
        ..lineTo(pin.dx, pin.dy);
      final line = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(done, line..color = const Color(0x590B6B3A));
      canvas.drawPath(ahead, line..color = AppColors.brand);
      canvas.drawCircle(start, 8, Paint()..color = AppColors.white);
      canvas.drawCircle(
        start,
        8,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..color = AppColors.brand,
      );
      canvas.drawCircle(rider, 22, Paint()..color = const Color(0x330B6B3A));
      canvas.drawCircle(rider, 14, Paint()..color = AppColors.white);
      canvas.drawCircle(rider, 11, Paint()..color = AppColors.brand);
      canvas.drawCircle(rider, 4.5, Paint()..color = AppColors.white);
    }

    // Address pin: a drop shape with a white dot.
    final drop = Path()
      ..moveTo(pin.dx, pin.dy)
      ..cubicTo(pin.dx - 17, pin.dy - 16, pin.dx - 17, pin.dy - 30, pin.dx - 17, pin.dy - 30)
      ..arcToPoint(Offset(pin.dx + 17, pin.dy - 30), radius: const Radius.circular(17))
      ..cubicTo(pin.dx + 17, pin.dy - 30, pin.dx + 17, pin.dy - 16, pin.dx, pin.dy)
      ..close();
    canvas.drawPath(drop, Paint()..color = AppColors.ink);
    canvas.drawCircle(Offset(pin.dx, pin.dy - 30), 7, Paint()..color = AppColors.white);
  }

  @override
  bool shouldRepaint(covariant _MapPainter oldDelegate) => oldDelegate.showRoute != showRoute;
}
