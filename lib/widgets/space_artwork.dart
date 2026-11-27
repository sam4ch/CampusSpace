import 'package:flutter/material.dart';

/// A schematic room illustration, deliberately not a photograph or a floor plan.
class SpaceArtwork extends StatelessWidget {
  const SpaceArtwork({super.key, this.type = '', this.compact = false});
  final String type;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final lab = type.toLowerCase().contains('лаборатор');
    final meeting = type.toLowerCase().contains('переговор');
    final accent = lab
        ? c.secondary
        : meeting
        ? c.tertiary
        : c.primary;
    return ClipRRect(
      borderRadius: BorderRadius.circular(compact ? 14 : 22),
      child: ColoredBox(
        color: accent.withValues(alpha: 0.09),
        child: CustomPaint(
          painter: _SpacePainter(accent),
          child: Center(
            child: Container(
              padding: EdgeInsets.all(compact ? 10 : 22),
              decoration: BoxDecoration(
                color: c.surface.withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(compact ? 14 : 24),
                border: Border.all(color: accent.withValues(alpha: 0.16)),
              ),
              child: Icon(
                lab
                    ? Icons.science_outlined
                    : meeting
                    ? Icons.forum_outlined
                    : Icons.school_outlined,
                color: accent,
                size: compact ? 27 : 58,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SpacePainter extends CustomPainter {
  const _SpacePainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color.withValues(alpha: 0.08);
    canvas.drawCircle(Offset(size.width, 0), size.width * 0.45, paint);
    canvas.drawCircle(Offset(0, size.height), size.width * 0.35, paint);
    final line = Paint()
      ..color = color.withValues(alpha: 0.13)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (double x = 20; x < size.width; x += 32) {
      for (double y = 20; y < size.height; y += 32) {
        canvas.drawCircle(Offset(x, y), 1, line);
      }
    }
  }

  @override
  bool shouldRepaint(_SpacePainter oldDelegate) => oldDelegate.color != color;
}
