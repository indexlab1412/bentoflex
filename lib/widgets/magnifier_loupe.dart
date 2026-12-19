import 'package:flutter/material.dart';
import '../services/haptics_manager.dart';

class MagnifierLoupe extends StatefulWidget {
  final Offset initialPosition;
  final VoidCallback onClose;

  const MagnifierLoupe({
    super.key,
    required this.initialPosition,
    required this.onClose,
  });

  @override
  State<MagnifierLoupe> createState() => _MagnifierLoupeState();
}

class _MagnifierLoupeState extends State<MagnifierLoupe> {
  late Offset _position;
  double _zoomScale = 3.0;

  @override
  void initState() {
    super.initState();
    _position = widget.initialPosition;
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: _position.dx - 70,
      top: _position.dy - 70,
      child: GestureDetector(
        onPanUpdate: (details) {
          setState(() {
            _position += details.delta;
          });
        },
        child: Container(
          width: 140,
          height: 140,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.transparent,
            border: Border.all(
              color: const Color(0xFF00ADB5),
              width: 3.5,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.6),
                blurRadius: 16,
                spreadRadius: 2,
              ),
              BoxShadow(
                color: const Color(0xFF00FFF5).withValues(alpha: 0.2),
                blurRadius: 8,
              ),
            ],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Optical Raw Magnifier using Flutter's RawMagnifier
              ClipOval(
                child: RawMagnifier(
                  decoration: const MagnifierDecoration(
                    shape: CircleBorder(),
                  ),
                  size: const Size(130, 130),
                  magnificationScale: _zoomScale,
                  focalPointOffset: Offset.zero,
                ),
              ),

              // Crosshair Reticle & Vernier Scale markings
              IgnorePointer(
                child: CustomPaint(
                  size: const Size(130, 130),
                  painter: _ReticlePainter(),
                ),
              ),

              // Controls overlay on top edge: Zoom toggle + Close
              Positioned(
                top: 4,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InkWell(
                      onTap: () {
                        HapticsManager().tickNudge();
                        setState(() {
                          _zoomScale = _zoomScale == 3.0 ? 5.0 : 3.0;
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: const Color(0xFF14191E).withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: const Color(0xFF00ADB5), width: 0.8),
                        ),
                        child: Text(
                          "${_zoomScale.toInt()}X",
                          style: const TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF00FFF5),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: () {
                        HapticsManager().tickNudge();
                        widget.onClose();
                      },
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE74C3C).withValues(alpha: 0.85),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.close, size: 10, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReticlePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final reticlePaint = Paint()
      ..color = const Color(0xFF00FFF5).withValues(alpha: 0.45)
      ..strokeWidth = 0.8;

    // Center Crosshair
    canvas.drawLine(Offset(center.dx - 18, center.dy), Offset(center.dx + 18, center.dy), reticlePaint);
    canvas.drawLine(Offset(center.dx, center.dy - 18), Offset(center.dx, center.dy + 18), reticlePaint);

    // Center micro ring
    final ringPaint = Paint()
      ..color = const Color(0xFF2ECC71).withValues(alpha: 0.6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    canvas.drawCircle(center, 6, ringPaint);

    // Sub-millimeter ticks on axes
    for (double i = -16; i <= 16; i += 4) {
      if (i == 0) continue;
      canvas.drawLine(
        Offset(center.dx + i, center.dy - 2),
        Offset(center.dx + i, center.dy + 2),
        reticlePaint,
      );
      canvas.drawLine(
        Offset(center.dx - 2, center.dy + i),
        Offset(center.dx + 2, center.dy + i),
        reticlePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
