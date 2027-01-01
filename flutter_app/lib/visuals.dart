import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

const crimson = Color(0xffc92c4a);
const midnight = Color(0xff080f1e);
const panel = Color(0xff142139);
const border = Color(0xff405777);
const ice = Color(0xffa7c7ff);

class WebMotifPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawColor(midnight, BlendMode.src);
    final centers = [
      Offset(size.width * .94, size.height * .04),
      Offset(size.width * .04, size.height * .96),
    ];
    for (final center in centers) {
      final paint = Paint()
        ..color = (center.dx > size.width / 2 ? ice : crimson).withValues(
          alpha: .075,
        )
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1;
      final radius = size.longestSide * .42;
      for (var ray = 0; ray < 11; ray++) {
        final angle = ray * 3.141592653589793 / 10;
        canvas.drawLine(
          center,
          center + Offset(radius * -math.sin(angle), radius * math.cos(angle)),
          paint,
        );
      }
      for (var ring = 1; ring <= 7; ring++) {
        final r = radius * ring / 8;
        final rect = Rect.fromCircle(center: center, radius: r);
        canvas.drawArc(rect, 0, 3.141592653589793 / 2, false, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant WebMotifPainter oldDelegate) => false;
}
