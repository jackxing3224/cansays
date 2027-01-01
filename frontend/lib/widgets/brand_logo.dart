import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Cansays brand mark: gradient squircle with a white open "C" ring + play glyph.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 40, this.radius});

  final double size;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: kBrandGradient,
        borderRadius: BorderRadius.circular(radius ?? size * 0.29),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF4F46E5).withValues(alpha: 0.28),
            blurRadius: size * 0.42,
            offset: Offset(0, size * 0.16),
          ),
        ],
      ),
      child: CustomPaint(painter: _BrandMarkPainter()),
    );
  }
}

class _BrandMarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final stroke = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.088
      ..strokeCap = StrokeCap.round;
    final rect = Rect.fromCircle(center: Offset(s * 0.5, s * 0.5), radius: s * 0.255);
    canvas.drawArc(rect, 0.72, 4.85, false, stroke);

    final play = Path()
      ..moveTo(s * 0.455, s * 0.385)
      ..lineTo(s * 0.635, s * 0.5)
      ..lineTo(s * 0.455, s * 0.615)
      ..close();
    canvas.drawPath(
      play,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.fill
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = s * 0.05,
    );
    canvas.drawCircle(Offset(s * 0.775, s * 0.225), s * 0.045, Paint()..color = const Color(0xFFFFD166));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key, this.size = 36, this.showWordmark = true, this.light = false, this.onTap});

  final double size;
  final bool showWordmark;
  final bool light;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        BrandMark(size: size),
        if (showWordmark) ...[
          SizedBox(width: size * 0.28),
          Text(
            'Cansays',
            style: TextStyle(
              fontSize: size * 0.62,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.8,
              color: light ? Colors.white : p.ink,
              height: 1.0,
            ),
          ),
        ],
      ],
    );
    if (onTap == null) return content;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(onTap: onTap, behavior: HitTestBehavior.opaque, child: content),
    );
  }
}
