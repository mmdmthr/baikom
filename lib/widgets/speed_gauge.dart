import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A 0–60 km/h dial with [child] in the middle.
class SpeedGauge extends StatelessWidget {
  const SpeedGauge({super.key, required this.speedKmh, required this.child});

  final double speedKmh;
  final Widget child;

  @override
  Widget build(BuildContext context) => AspectRatio(
    // The dial is a circle with its bottom cut off.
    aspectRatio: 1.25,
    child: CustomPaint(
      painter: _GaugePainter(speedKmh, DefaultTextStyle.of(context).style),
      child: child,
    ),
  );
}

class _GaugePainter extends CustomPainter {
  _GaugePainter(this.speed, this.textStyle);

  static const _max = 60;
  static const _startAngle = 150 * math.pi / 180;
  static const _sweep = 240 * math.pi / 180;

  final double speed;
  final TextStyle textStyle;

  double _angle(double kmh) => _startAngle + _sweep * kmh / _max;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.035;
    final radius = size.width / 2 - stroke;
    final center = Offset(size.width / 2, radius + stroke);
    final rect = Rect.fromCircle(center: center, radius: radius);
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke;
    final shown = speed.clamp(0, _max).toDouble();

    canvas.drawArc(
      rect,
      _startAngle,
      _sweep,
      false,
      arc..color = const Color(0xFFCCCCCC),
    );
    if (shown > 0) {
      canvas.drawArc(
        rect,
        _startAngle,
        _sweep * shown / _max,
        false,
        arc..color = Colors.deepOrange,
      );
    }

    for (var kmh = 0; kmh <= _max; kmh += 10) {
      final direction = Offset.fromDirection(_angle(kmh.toDouble()));
      canvas.drawCircle(
        center + direction * radius,
        stroke * 0.35,
        Paint()..color = Colors.white,
      );
      final label = TextPainter(
        text: TextSpan(
          text: '$kmh',
          style: textStyle.copyWith(fontSize: size.width * 0.058),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(
        canvas,
        center +
            direction * (radius - size.width * 0.075) -
            Offset(label.width / 2, label.height / 2),
      );
      label.dispose();
    }

    final marker = center + Offset.fromDirection(_angle(shown)) * radius;
    canvas.drawCircle(
      marker,
      stroke * 0.55,
      Paint()..color = const Color(0xFFFFCCAA),
    );
    canvas.drawCircle(
      marker,
      stroke * 0.55,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke * 0.2
        ..color = Colors.deepOrange,
    );
  }

  @override
  bool shouldRepaint(_GaugePainter old) =>
      old.speed != speed || old.textStyle != textStyle;
}
