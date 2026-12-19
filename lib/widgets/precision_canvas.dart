import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/game_item.dart';
import '../models/level_config.dart';
import '../services/haptics_manager.dart';
import '../services/audio_manager.dart';

class PrecisionCanvas extends StatefulWidget {
  final LevelConfig level;
  final int selectedIndex;
  final ValueChanged<int> onItemSelected;
  final void Function(int index, Offset newPos, double newRot) onItemChanged;
  final bool showGhostGuides;
  final bool showLaserLevel;
  final bool showAssistCues; // Hardcore mode toggle
  final bool pawsAssistActive; // Frustration relief cues
  final VoidCallback? onInteractionStart; // Locks canvas motion during drag/touch
  final VoidCallback? onInteractionEnd; // Restores canvas motion

  const PrecisionCanvas({
    super.key,
    required this.level,
    required this.selectedIndex,
    required this.onItemSelected,
    required this.onItemChanged,
    required this.showGhostGuides,
    required this.showLaserLevel,
    required this.showAssistCues,
    this.pawsAssistActive = false,
    this.onInteractionStart,
    this.onInteractionEnd,
  });

  @override
  State<PrecisionCanvas> createState() => _PrecisionCanvasState();
}

class _PrecisionCanvasState extends State<PrecisionCanvas> {
  int? _draggingIndex;
  bool _isDraggingRotationHandle = false;
  Offset _lastPanPos = Offset.zero;
  Offset _accumulatedPos = Offset.zero;
  double _lastRawHandleAngle = 0.0;
  double _accumulatedRot = 0.0;
  bool _wasInPerfectionZone = false;

  final HapticsManager _haptics = HapticsManager();
  final AudioManager _audio = AudioManager();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth;
        final availableHeight = constraints.maxHeight;

        return ClipRect(
          child: Container(
            width: availableWidth,
            height: availableHeight,
            color: const Color(0xFFFFFDF9), // Soft sweet marshmallow background
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (details) => _handleTap(details.localPosition),
              onPanStart: (details) => _handlePanStart(details.localPosition),
              onPanUpdate: (details) => _handlePanUpdate(details.localPosition),
              onPanEnd: (_) => _handlePanEnd(),
              onPanCancel: () => _handlePanCancel(),
              child: CustomPaint(
                size: Size(availableWidth, availableHeight),
                painter: _PrecisionPainter(
                  level: widget.level,
                  selectedIndex: widget.selectedIndex,
                  showGhostGuides: widget.showGhostGuides,
                  showLaserLevel: widget.showLaserLevel,
                  showAssistCues: widget.showAssistCues,
                  pawsAssistActive: widget.pawsAssistActive,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Offset _getRotationHandlePosition(PlacableItem item) {
    final handleDistance = (item.size.height / 2) + 38.0;
    final rad = (item.rotationDegrees - 90.0) * (math.pi / 180.0);
    return item.position + Offset(handleDistance * math.cos(rad), handleDistance * math.sin(rad));
  }

  bool _isPointInsideItem(PlacableItem item, Offset worldPos, {double padding = 6.0}) {
    final delta = worldPos - item.position;
    final rad = -item.rotationDegrees * (math.pi / 180.0);
    final cosR = math.cos(rad);
    final sinR = math.sin(rad);
    final localX = delta.dx * cosR - delta.dy * sinR;
    final localY = delta.dx * sinR + delta.dy * cosR;

    final halfW = (item.size.width / 2) + padding;
    final halfH = (item.size.height / 2) + padding;

    if (item.shapeSides == 1 || item.category == ItemCategory.bentoBlock || item.category == ItemCategory.candyStar) {
      final r = math.max(halfW, halfH);
      return (localX * localX + localY * localY) <= (r * r);
    } else if (item.shapeSides == 3 || item.category == ItemCategory.triangleRuler) {
      // Inside bounding isosceles/equilateral triangle
      if (localY < -halfH || localY > halfH) return false;
      final t = (localY + halfH) / (2 * halfH); // 0 at top apex, 1 at bottom base
      final maxAllowedX = halfW * t;
      return localX.abs() <= maxAllowedX + padding;
    } else if (item.shapeSides >= 5) {
      final r = math.max(halfW, halfH);
      return (localX * localX + localY * localY) <= (r * r);
    } else {
      // Quadrilateral / Rectangle / Square
      return localX.abs() <= halfW && localY.abs() <= halfH;
    }
  }

  void _handleTap(Offset localPos) {
    widget.onInteractionStart?.call();

    // 1. If user tapped the currently selected item, keep focus on it!
    if (widget.selectedIndex < widget.level.items.length) {
      final selectedItem = widget.level.items[widget.selectedIndex];
      if (_isPointInsideItem(selectedItem, localPos)) {
        if (selectedItem.isBouncing) {
          selectedItem.isCaptured = true;
          selectedItem.velocity = Offset.zero;
        }
        _haptics.tickNudge();
        _audio.playClick();
        widget.onInteractionEnd?.call();
        return;
      }
    }

    // 2. Otherwise hit test top-to-bottom in z-order
    for (int i = widget.level.items.length - 1; i >= 0; i--) {
      final item = widget.level.items[i];
      if (_isPointInsideItem(item, localPos)) {
        if (item.isBouncing) {
          item.isCaptured = true;
          item.velocity = Offset.zero;
        }
        widget.onItemSelected(i);
        _haptics.tickNudge();
        _audio.playClick();
        widget.onInteractionEnd?.call();
        return;
      }
    }

    widget.onInteractionEnd?.call();
  }

  void _handlePanStart(Offset localPos) {
    widget.onInteractionStart?.call();

    if (widget.selectedIndex < widget.level.items.length) {
      final selectedItem = widget.level.items[widget.selectedIndex];
      final handlePos = _getRotationHandlePosition(selectedItem);
      // Generous 48px touch radius so fingers catch it effortlessly!
      if ((localPos - handlePos).distance <= 48.0) {
        _isDraggingRotationHandle = true;
        _draggingIndex = widget.selectedIndex;
        final delta = localPos - selectedItem.position;
        double angleDeg = (math.atan2(delta.dy, delta.dx) * (180.0 / math.pi)) + 90.0;
        angleDeg = (angleDeg % 360.0);
        if (angleDeg < 0) angleDeg += 360.0;
        _lastRawHandleAngle = angleDeg;
        _accumulatedRot = selectedItem.rotationDegrees;
        _haptics.tickNudge();
        return;
      }

      // Priority: if touching the currently selected item, drag it immediately!
      if (_isPointInsideItem(selectedItem, localPos)) {
        if (selectedItem.isBouncing) {
          selectedItem.isCaptured = true;
          selectedItem.velocity = Offset.zero;
        }
        _isDraggingRotationHandle = false;
        _draggingIndex = widget.selectedIndex;
        _lastPanPos = localPos;
        _accumulatedPos = selectedItem.position;
        _wasInPerfectionZone = selectedItem.calculateDeviation().isWithinTenthPercent;
        _haptics.tickNudge();
        return;
      }
    }

    // Top-to-bottom hit test in exact z-order
    for (int i = widget.level.items.length - 1; i >= 0; i--) {
      final item = widget.level.items[i];
      if (_isPointInsideItem(item, localPos)) {
        if (item.isBouncing) {
          item.isCaptured = true;
          item.velocity = Offset.zero;
        }
        _isDraggingRotationHandle = false;
        _draggingIndex = i;
        widget.onItemSelected(i);
        _lastPanPos = localPos;
        _accumulatedPos = item.position;
        _wasInPerfectionZone = item.calculateDeviation().isWithinTenthPercent;
        _haptics.tickNudge();
        return;
      }
    }
  }

  void _handlePanUpdate(Offset localPos) {
    if (_draggingIndex == null) return;
    final item = widget.level.items[_draggingIndex!];
    final isCueMode = widget.showAssistCues || widget.pawsAssistActive;

    if (_isDraggingRotationHandle) {
      _haptics.dragTick();
      final delta = localPos - item.position;
      double rawAngle = (math.atan2(delta.dy, delta.dx) * (180.0 / math.pi)) + 90.0;
      rawAngle = (rawAngle % 360.0);
      if (rawAngle < 0) rawAngle += 360.0;

      double dTheta = rawAngle - _lastRawHandleAngle;
      while (dTheta > 180.0) {
        dTheta -= 360.0;
      }
      while (dTheta < -180.0) {
        dTheta += 360.0;
      }
      _lastRawHandleAngle = rawAngle;

      if (!isCueMode) {
        // PRO MODE: Geared angular precision (0.35x fine gearing for micro-rotations)
        // Eliminates touch jumpiness while keeping 100% manual control!
        if (dTheta.abs() < 25.0) {
          dTheta *= 0.35;
        }
      }

      _accumulatedRot = (_accumulatedRot + dTheta) % 360.0;
      if (_accumulatedRot < 0) _accumulatedRot += 360.0;
      double angleDeg = _accumulatedRot;

      // Magnetic Snapping Assist for Smooth Finger Rotation:
      // STRICTLY ACTIVE ONLY IN CUE / ASSIST MODE!
      if (isCueMode) {
        // 1. Target Angle Snap (within 3.0 degrees)
        final targetDiff = (angleDeg - item.targetRotationDegrees).abs();
        if (targetDiff <= 3.0 || targetDiff >= 357.0) {
          angleDeg = item.targetRotationDegrees;
          _accumulatedRot = angleDeg;
          _haptics.gridSnapTick();
        } else {
          // 2. Cardinal Snap (0°, 90°, 180°, 270°)
          for (final cardinal in [0.0, 90.0, 180.0, 270.0, 360.0]) {
            if ((angleDeg - cardinal).abs() <= 2.2) {
              angleDeg = cardinal % 360.0;
              _accumulatedRot = angleDeg;
              _haptics.gridSnapTick();
              break;
            }
          }
        }
      }

      widget.onItemChanged(_draggingIndex!, item.position, angleDeg);
    } else {
      _haptics.dragTick();
      final panStep = localPos - _lastPanPos;
      _lastPanPos = localPos;

      // Find nearest slot among all slots
      double minSlotDist = double.infinity;
      Offset? snapSlot;
      for (final slot in widget.level.items) {
        final dist = (_accumulatedPos - slot.targetPosition).distance;
        if (dist < minSlotDist) {
          minSlotDist = dist;
          snapSlot = slot.targetPosition;
        }
      }

      if (!isCueMode) {
        // PRO MODE: GEARED DRAG FRICTION!
        // When approaching a slot (<= 32px), touch movement dynamically gears down (up to 4:1)
        // giving the player buttery sub-pixel manual control without auto-snapping!
        double gearRatio = 1.0;
        if (minSlotDist <= 10.0) {
          gearRatio = 0.25; // 4:1 geared micro-precision
        } else if (minSlotDist <= 32.0) {
          final t = (minSlotDist - 10.0) / 22.0; // 0.0 to 1.0
          gearRatio = 0.25 + 0.75 * t;
        }

        _accumulatedPos += panStep * gearRatio;
      } else {
        // CUE / ASSIST MODE: Direct 1:1 drag + Smooth magnetic snap detent!
        _accumulatedPos += panStep;

        if (snapSlot != null && minSlotDist <= 8.0) {
          _accumulatedPos = snapSlot;
          if (!_wasInPerfectionZone) {
            _wasInPerfectionZone = true;
            _haptics.gridSnapTick();
          }
        } else if (minSlotDist > 10.0 && _wasInPerfectionZone) {
          _wasInPerfectionZone = false;
        }
      }

      var newPos = _accumulatedPos;

      final tempItem = item.copyWith(position: newPos);
      final metrics = tempItem.calculateDeviation();

      // Audio/haptic perfection chime in Assist Cues mode:
      if (isCueMode) {
        if (metrics.isWithinTenthPercent && !_wasInPerfectionZone) {
          _wasInPerfectionZone = true;
          _haptics.itemPerfectionSnap();
          _audio.playLock();
        } else if (!metrics.isWithinTenthPercent && _wasInPerfectionZone) {
          _wasInPerfectionZone = false;
        }
      }

      widget.onItemChanged(_draggingIndex!, newPos, item.rotationDegrees);
    }
  }

  void _handlePanEnd() {
    if (_draggingIndex != null) {
      _haptics.tickNudge();
      final item = widget.level.items[_draggingIndex!];
      final isCueMode = widget.showAssistCues || widget.pawsAssistActive;

      if (isCueMode) {
        if (_isDraggingRotationHandle) {
          // Snap rotation if within 3.5 degrees of target or 0°/cardinal in Cue Mode
          for (final targetAngle in [item.targetRotationDegrees, 0.0, 90.0, 180.0, 270.0, 360.0]) {
            final diff = (_accumulatedRot - targetAngle).abs();
            if (diff <= 3.5 || diff >= 356.5) {
              _haptics.itemPerfectionSnap();
              _audio.playLock();
              widget.onItemChanged(_draggingIndex!, _accumulatedPos, targetAngle % 360.0);
              break;
            }
          }
        } else {
          // Magnetic snap for position on finger release in Cue Mode:
          Offset? snapTarget;
          double minSlotDist = double.infinity;
          for (final slotItem in widget.level.items) {
            final dist = (_accumulatedPos - slotItem.targetPosition).distance;
            if (dist < minSlotDist) {
              minSlotDist = dist;
              snapTarget = slotItem.targetPosition;
            }
          }

          if (snapTarget != null && minSlotDist <= 16.0) {
            _haptics.itemPerfectionSnap();
            _audio.playLock();

            double rot = _accumulatedRot;
            final rotDiff = (rot - item.targetRotationDegrees).abs();
            if (rotDiff <= 4.0 || rotDiff >= 356.0) {
              rot = item.targetRotationDegrees;
            }

            widget.onItemChanged(_draggingIndex!, snapTarget, rot);
          }
        }
      }
      // IN PRO MODE: No snapping on release! The piece stays exactly where dropped!
    }

    _draggingIndex = null;
    _isDraggingRotationHandle = false;
    widget.onInteractionEnd?.call();
  }

  void _handlePanCancel() {
    _draggingIndex = null;
    _isDraggingRotationHandle = false;
    widget.onInteractionEnd?.call();
  }
}

class _PrecisionPainter extends CustomPainter {
  final LevelConfig level;
  final int selectedIndex;
  final bool showGhostGuides;
  final bool showLaserLevel;
  final bool showAssistCues;
  final bool pawsAssistActive;

  _PrecisionPainter({
    required this.level,
    required this.selectedIndex,
    required this.showGhostGuides,
    required this.showLaserLevel,
    required this.showAssistCues,
    required this.pawsAssistActive,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Cute Pastel Grid
    _drawCandyGrid(canvas, size);

    // 2. Staging tray at bottom for multiple item levels
    if (level.items.length > 1) {
      _drawStagingTray(canvas, size);
    }

    // 3. ALWAYS DRAW HIGH-VISIBILITY RECESSED MOLDS / SLOTS!
    _drawRecessedMolds(canvas, size);

    // 4. Optional Baseline Shelf line for wall gallery
    if (level.shapeSides == 4 && level.items.length >= 3) {
      _drawHangingBaseline(canvas, size);
    }

    // 5. Equal spacing connector ribbons
    if (showAssistCues) {
      _drawEqualSpacingHarmonics(canvas);
    }

    // 6. Laser waterline & crosshairs (STRICTLY in Cue / Assist Mode or Paws Assist!)
    if ((showLaserLevel && (showAssistCues || pawsAssistActive)) && selectedIndex < level.items.length) {
      _drawLaserGuides(canvas, size);
    }

    // 7. Graceful target guidance trail / Paws Assist Directional Cues
    if (showAssistCues || pawsAssistActive) {
      _drawTargetGuidanceTrails(canvas);
    }

    // 8. Draw placed items
    for (int i = 0; i < level.items.length; i++) {
      final isSelected = i == selectedIndex;
      _drawCandyItem(canvas, level.items[i], isSelected);
    }

    // 9. Precision Ghost Blueprint Outline Overlay (STRICTLY in Cue / Assist Mode or Paws Assist!)
    if (showGhostGuides && (showAssistCues || pawsAssistActive)) {
      _drawGhostGuides(canvas);
    }

    // 10. Draw rotation knob
    if (selectedIndex < level.items.length) {
      _drawDirectRotationControls(canvas, level.items[selectedIndex]);
    }

    // 10. Floating qualitative status ribbons (When Assist Cues or Paws Assist is active)
    if (showAssistCues || pawsAssistActive) {
      _drawItemStatusBadges(canvas);
    }
  }

  void _drawStagingTray(Canvas canvas, Size size) {
    final trayRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(12, size.height - 96, size.width - 24, 88),
      const Radius.circular(16),
    );

    final trayPaint = Paint()
      ..color = const Color(0xFFF7ECF1).withValues(alpha: 0.6)
      ..style = PaintingStyle.fill;
    canvas.drawRRect(trayRect, trayPaint);

    final trayBorderPaint = Paint()
      ..color = const Color(0xFFFFCCD5).withValues(alpha: 0.8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawRRect(trayRect, trayBorderPaint);

    final labelPainter = TextPainter(
      text: const TextSpan(
        text: "🧁 SWEETS TRAY • TRY & MATCH INTO SLOTS 🧁",
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.8,
          color: Color(0xFFBA8C9B),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    labelPainter.paint(
      canvas,
      Offset((size.width - labelPainter.width) / 2, size.height - 92),
    );
  }

  void _drawCandyGrid(Canvas canvas, Size size) {
    final dotPaint = Paint()
      ..color = const Color(0xFFFF85A1).withValues(alpha: 0.12)
      ..strokeWidth = 1.0;

    const step = 20.0;
    for (double x = 0; x <= size.width; x += step) {
      for (double y = 0; y <= size.height; y += step) {
        canvas.drawCircle(Offset(x, y), 1.0, dotPaint);
      }
    }

    final borderPaint = Paint()
      ..color = const Color(0xFFFFB4C8).withValues(alpha: 0.5)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(4, 4, size.width - 8, size.height - 8), const Radius.circular(18)),
      borderPaint,
    );
  }

  void _drawHangingBaseline(Canvas canvas, Size size) {
    if (level.items.isEmpty) return;
    final targetY = level.items.first.targetPosition.dy;

    final railPaint = Paint()
      ..color = const Color(0xFFFFD166).withValues(alpha: 0.5)
      ..strokeWidth = 2.5;

    canvas.drawLine(Offset(20, targetY), Offset(size.width - 20, targetY), railPaint);
  }

  // ==========================================
  // HIGH-VISIBILITY RECESSED MOLD / SLOT ASSETS
  // ==========================================

  void _drawRecessedMolds(Canvas canvas, Size size) {
    for (final item in level.items) {
      canvas.save();
      canvas.translate(item.targetPosition.dx, item.targetPosition.dy);
      canvas.rotate(item.targetRotationDegrees * (math.pi / 180.0));

      final targetSize = item.targetSize ?? item.size;
      final targetRect = Rect.fromCenter(
        center: Offset.zero,
        width: targetSize.width,
        height: targetSize.height,
      );

      // Check which item is currently occupying or closest to this slot
      PlacableItem? occupyingItem;
      double closestDist = double.infinity;
      for (final candidate in level.items) {
        final d = (candidate.position - item.targetPosition).distance;
        if (d < closestDist) {
          closestDist = d;
          occupyingItem = candidate;
        }
      }

      final isOccupied = closestDist <= 20.0 && occupyingItem != null;
      final isSizeMatch = isOccupied &&
          (occupyingItem.size.width - targetSize.width).abs() <= 1.0 &&
          (occupyingItem.size.height - targetSize.height).abs() <= 1.0;
      final isShapeMatch = isOccupied && occupyingItem.shapeSides == item.shapeSides;
      final isRotMatch = isOccupied &&
          ((occupyingItem.rotationDegrees - item.targetRotationDegrees) % 360.0).abs() <= 0.36;
      final isPassing = isOccupied && isSizeMatch && isShapeMatch && isRotMatch && closestDist <= 0.4;
      final isNear = isOccupied || closestDist < 25.0;

      // 1. Outer Mold Rim (Deep 3D contrast bevel)
      Color moldRimColor = const Color(0xFFBA8C9B); // High-contrast warm rosewood
      if (pawsAssistActive || showAssistCues) {
        if (isPassing) {
          moldRimColor = const Color(0xFF06D6A0); // Glowing mint
        } else if (isOccupied && !isSizeMatch) {
          moldRimColor = const Color(0xFFFF5D8F); // Soft coral / warning for size mismatch!
        } else if (isNear) {
          moldRimColor = const Color(0xFFFFD166); // Amber warm
        }
      }

      final moldCavityPaint = Paint()
        ..color = const Color(0xFFF0E4EA) // Recessed molded silicone/velvet basin
        ..style = PaintingStyle.fill;

      final moldInnerShadow = Paint()
        ..color = Colors.black.withValues(alpha: 0.08)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);

      final moldBorderPaint = Paint()
        ..color = moldRimColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = (isNear || pawsAssistActive) ? 3.0 : 2.2;

      // Outer Bezel Rim: 5px margin wider than the piece so the mold border is
      // ALWAYS VISIBLE around the piece, even when an opaque piece is placed directly over it!
      const bevelMargin = 5.0;
      final outerRect = targetRect.inflate(bevelMargin);

      // Draw mold by shape sides
      if (item.shapeSides == 1 || item.category == ItemCategory.bentoBlock) {
        final r = targetRect.width / 2;
        final outerR = r + bevelMargin;
        canvas.drawCircle(const Offset(0, 2), outerR, moldInnerShadow);
        canvas.drawCircle(Offset.zero, outerR, moldBorderPaint);
        canvas.drawCircle(Offset.zero, r, moldCavityPaint);

        // Concentric depth ring
        canvas.drawCircle(
          Offset.zero,
          r * 0.82,
          Paint()
            ..color = moldRimColor.withValues(alpha: 0.15)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0,
        );
      } else if (item.shapeSides == 3 || item.category == ItemCategory.triangleRuler) {
        final outerTriPath = _getRegularPolygonPath(3, (targetRect.width + bevelMargin * 2) * 0.55);
        final triPath = _getRegularPolygonPath(3, targetRect.width * 0.55);
        canvas.drawPath(outerTriPath.shift(const Offset(0, 2)), moldInnerShadow);
        canvas.drawPath(outerTriPath, moldBorderPaint);
        canvas.drawPath(triPath, moldCavityPaint);
      } else if (item.shapeSides == 5 || item.category == ItemCategory.candyStar) {
        final outerPentaPath = _getRegularPolygonPath(5, (targetRect.width + bevelMargin * 2) * 0.52);
        final pentaPath = _getRegularPolygonPath(5, targetRect.width * 0.52);
        canvas.drawPath(outerPentaPath.shift(const Offset(0, 2)), moldInnerShadow);
        canvas.drawPath(outerPentaPath, moldBorderPaint);
        canvas.drawPath(pentaPath, moldCavityPaint);
      } else if (item.shapeSides == 6 || item.category == ItemCategory.hexagonalTile) {
        final outerHexPath = _getRegularPolygonPath(6, (targetRect.width + bevelMargin * 2) * 0.52);
        final hexPath = _getRegularPolygonPath(6, targetRect.width * 0.52);
        canvas.drawPath(outerHexPath.shift(const Offset(0, 2)), moldInnerShadow);
        canvas.drawPath(outerHexPath, moldBorderPaint);
        canvas.drawPath(hexPath, moldCavityPaint);
      } else {
        // Quadrilateral / Square / Portrait frame
        final outerRRect = RRect.fromRectAndRadius(outerRect, const Radius.circular(16));
        final innerRRect = RRect.fromRectAndRadius(targetRect, const Radius.circular(14));
        canvas.drawRRect(outerRRect.shift(const Offset(0, 2)), moldInnerShadow);
        canvas.drawRRect(outerRRect, moldBorderPaint);
        canvas.drawRRect(innerRRect, moldCavityPaint);
      }

      // 2. High-Contrast Mold Cavity & Watermark
      // In multi-slot levels (or Deceptive Bento), slots are IDENTICAL with neutral mold imprint
      // so user must deduce which shape fits where without mascot hints!
      final isMultiSlot = level.items.length > 1 || level.isDeceptiveBento;
      final watermarkText = isMultiSlot ? "✨" : (item.centerGraphic ?? item.label);
      final watermarkColor = (isNear || pawsAssistActive)
          ? const Color(0xFFFF5D8F).withValues(alpha: 0.35)
          : const Color(0xFFBA8C9B).withValues(alpha: 0.18);

      final watermarkTp = TextPainter(
        text: TextSpan(
          text: watermarkText,
          style: TextStyle(
            fontSize: targetRect.width * (isMultiSlot ? 0.22 : 0.36),
            color: watermarkColor,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      watermarkTp.paint(canvas, Offset(-watermarkTp.width / 2, -watermarkTp.height / 2));

      // 3. Upright Alignment Notch (12 o'clock indicator on outer bezel)
      final notchPaint = Paint()
        ..color = moldRimColor.withValues(alpha: 0.85)
        ..style = PaintingStyle.fill;
      final notchTopY = -(targetRect.height / 2 + bevelMargin);
      final notchPath = Path()
        ..moveTo(0, notchTopY - 5)
        ..lineTo(-4.5, notchTopY + 2)
        ..lineTo(4.5, notchTopY + 2)
        ..close();
      canvas.drawPath(notchPath, notchPaint);

      canvas.restore();
    }
  }

  void _drawEqualSpacingHarmonics(Canvas canvas) {
    if (level.items.length < 3) return;

    for (int i = 0; i < level.items.length - 1; i++) {
      final leftItem = level.items[i];
      final rightItem = level.items[i + 1];

      final leftEdge = leftItem.position.dx + (leftItem.size.width / 2);
      final rightEdge = rightItem.position.dx - (rightItem.size.width / 2);
      final currentGap = rightEdge - leftEdge;

      final targetLeftEdge = leftItem.targetPosition.dx + (leftItem.size.width / 2);
      final targetRightEdge = rightItem.targetPosition.dx - (rightItem.size.width / 2);
      final targetGap = targetRightEdge - targetLeftEdge;

      final isGapBalanced = (currentGap - targetGap).abs() <= 1.5;

      if (isGapBalanced && currentGap > 10) {
        final midY = (leftItem.position.dy + rightItem.position.dy) / 2;

        final ribbonPaint = Paint()
          ..color = const Color(0xFF06D6A0).withValues(alpha: 0.45)
          ..strokeWidth = 3.0;

        canvas.drawLine(Offset(leftEdge + 2, midY), Offset(rightEdge - 2, midY), ribbonPaint);
      }
    }
  }

  void _drawTargetGuidanceTrails(Canvas canvas) {
    if (selectedIndex >= level.items.length) return;
    final item = level.items[selectedIndex];
    final metrics = item.calculateDeviation();

    if (metrics.isWithinTenthPercent) return;

    // In multi-item levels (e.g. Deceptive Bento), do NOT draw trails pointing
    // to secret slots unless Paws Assist is explicitly activated!
    // Players must deduce and validate slot fit themselves without answers spoiled.
    if (level.items.length > 1 && !pawsAssistActive) {
      return;
    }

    // Graceful directional curved dashed line from item to socket
    final trailPaint = Paint()
      ..color = const Color(0xFFFF5D8F).withValues(alpha: pawsAssistActive ? 0.75 : 0.4)
      ..strokeWidth = pawsAssistActive ? 2.5 : 1.8
      ..style = PaintingStyle.stroke;

    final path = Path();
    path.moveTo(item.position.dx, item.position.dy);
    final mid = Offset(
      (item.position.dx + item.targetPosition.dx) / 2,
      (item.position.dy + item.targetPosition.dy) / 2 - 15,
    );
    path.quadraticBezierTo(mid.dx, mid.dy, item.targetPosition.dx, item.targetPosition.dy);
    canvas.drawPath(path, trailPaint);

    // Target socket beacon
    final beaconPaint = Paint()
      ..color = const Color(0xFFFF5D8F).withValues(alpha: 0.25)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(item.targetPosition, 16, beaconPaint);
  }

  void _drawLaserGuides(Canvas canvas, Size size) {
    final selectedItem = level.items[selectedIndex];

    // Find the slot closest to the selected item to align against
    Offset targetPos = selectedItem.targetPosition;
    double closestDist = (selectedItem.position - targetPos).distance;
    for (final slot in level.items) {
      final d = (selectedItem.position - slot.targetPosition).distance;
      if (d < closestDist && d < 80.0) {
        closestDist = d;
        targetPos = slot.targetPosition;
      }
    }

    final dx = selectedItem.position.dx - targetPos.dx;
    final dy = selectedItem.position.dy - targetPos.dy;
    final isLevelX = dx.abs() <= 0.4;
    final isLevelY = dy.abs() <= 0.4;
    final isBothCentered = isLevelX && isLevelY;

    // 1. Target Reference Crosshairs (Soft Gold / Amber dashed guidelines through target center)
    final targetGuidePaint = Paint()
      ..color = const Color(0xFFFFD166).withValues(alpha: 0.40)
      ..strokeWidth = 1.0;

    // Horizontal target line (Y)
    canvas.drawLine(Offset(0, targetPos.dy), Offset(size.width, targetPos.dy), targetGuidePaint);
    // Vertical target line (X)
    canvas.drawLine(Offset(targetPos.dx, 0), Offset(targetPos.dx, size.height), targetGuidePaint);

    // 2. Current Item Laser Crosshairs (through item center)
    // IMPORTANT: A line only turns Mint Green (0xFF06D6A0) when BOTH axes are centered!
    // When only Y is aligned, show soft Azure/Cyan (0xFF00B4D8) so it is NEVER confused
    // with full alignment! When only X is aligned, show soft Azure/Cyan (0xFF00B4D8).
    final currentYColor = isBothCentered
        ? const Color(0xFF06D6A0)
        : (isLevelY ? const Color(0xFF00B4D8) : const Color(0xFFFF5D8F).withValues(alpha: 0.55));

    final currentXColor = isBothCentered
        ? const Color(0xFF06D6A0)
        : (isLevelX ? const Color(0xFF00B4D8) : const Color(0xFFFF5D8F).withValues(alpha: 0.55));

    final currentHorizontalPaint = Paint()
      ..color = currentYColor
      ..strokeWidth = (isBothCentered || isLevelY) ? 2.2 : 1.2;

    final currentVerticalPaint = Paint()
      ..color = currentXColor
      ..strokeWidth = (isBothCentered || isLevelX) ? 2.2 : 1.2;

    // Current Horizontal Guide (Y Altitude)
    canvas.drawLine(
      Offset(0, selectedItem.position.dy),
      Offset(size.width, selectedItem.position.dy),
      currentHorizontalPaint,
    );

    // Current Vertical Guide (X Alignment)
    canvas.drawLine(
      Offset(selectedItem.position.dx, 0),
      Offset(selectedItem.position.dx, size.height),
      currentVerticalPaint,
    );

    // 3. Center Target Indicator & Offset Visualizer
    if (isBothCentered) {
      // Glow target reticle when both X and Y lock into 0.000%!
      final lockGlowPaint = Paint()
        ..color = const Color(0xFF06D6A0).withValues(alpha: 0.25)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(targetPos, 14.0, lockGlowPaint);

      final lockRingPaint = Paint()
        ..color = const Color(0xFF06D6A0)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5;
      canvas.drawCircle(targetPos, 9.0, lockRingPaint);
      canvas.drawCircle(targetPos, 2.5, Paint()..color = const Color(0xFF06D6A0));
    } else if (closestDist <= 40.0) {
      // Connect item center to target center to clearly visualize remaining offset
      final deltaConnectorPaint = Paint()
        ..color = const Color(0xFFFF5D8F).withValues(alpha: 0.5)
        ..strokeWidth = 1.2
        ..style = PaintingStyle.stroke;
      canvas.drawLine(selectedItem.position, targetPos, deltaConnectorPaint);

      // Target socket bullseye
      final targetCenterPaint = Paint()
        ..color = const Color(0xFFFFD166).withValues(alpha: 0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;
      canvas.drawCircle(targetPos, 5.0, targetCenterPaint);
    }
  }

  // ==========================================
  // HIGH-VISIBILITY MOVABLE SHAPE RENDERING
  // ==========================================

  void _drawCandyItem(Canvas canvas, PlacableItem item, bool isSelected) {
    canvas.save();
    canvas.translate(item.position.dx, item.position.dy);
    canvas.rotate(item.rotationDegrees * (math.pi / 180.0));

    final rect = Rect.fromCenter(
      center: Offset.zero,
      width: item.size.width,
      height: item.size.height,
    );

    final metrics = item.calculateDeviation();
    final isPerfect = metrics.isWithinTenthPercent;
    final showPerfectionCues = (showAssistCues || pawsAssistActive) && isPerfect;

    // Physical elevation depth:
    // When piece is perfectly aligned (≤0.1%), drop flush into the mold with shallow inset shadow!
    // When hovering or not seated, cast a deep floating shadow to visually convey that it is hovering above!
    final shadowOffset = isPerfect ? const Offset(0, 1.2) : const Offset(0, 5.5);
    final shadowBlur = isPerfect ? 2.5 : (isSelected ? 11.0 : 8.5);
    final shadowPaint = Paint()
      ..color = const Color(0xFFFF70A6).withValues(alpha: isPerfect ? 0.15 : 0.32)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, shadowBlur);

    // Bold, crisp outer border
    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = isSelected ? 3.5 : (showPerfectionCues ? 3.0 : 2.5)
      ..color = showPerfectionCues
          ? const Color(0xFF06D6A0)
          : (isSelected ? const Color(0xFFFF0055) : Colors.white);

    final bodyPaint = Paint()
      ..color = item.primaryColor
      ..style = PaintingStyle.fill;

    // Specular gloss paint
    final glossPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.42)
      ..style = PaintingStyle.fill;

    // Draw customized geometry based on shapeSides
    if (item.shapeSides == 1 || item.category == ItemCategory.bentoBlock) {
      // ------------------------------------------
      // CIRCLE (1 SIDE / CURVED BOUNDARY)
      // ------------------------------------------
      final r = rect.width / 2;
      canvas.drawCircle(shadowOffset, r, shadowPaint);
      canvas.drawCircle(Offset.zero, r, bodyPaint);

      // Specular light arc reflection at top
      canvas.drawOval(
        Rect.fromCenter(center: Offset(-r * 0.25, -r * 0.35), width: r * 0.65, height: r * 0.32),
        glossPaint,
      );

      // Ruffled pastry foot ring
      canvas.drawCircle(
        Offset.zero,
        r * 0.88,
        Paint()
          ..color = item.secondaryColor.withValues(alpha: 0.65)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );

      canvas.drawCircle(Offset.zero, r, borderPaint);

      // Upright Top Indicator Dot (12 o'clock on perimeter)
      canvas.drawCircle(
        Offset(0, -r + 5),
        3.5,
        Paint()..color = Colors.white.withValues(alpha: 0.9),
      );
    } else if (item.shapeSides == 3 || item.category == ItemCategory.triangleRuler) {
      // ------------------------------------------
      // TRIANGLE (3 SIDES / VERTEX PRECISION)
      // ------------------------------------------
      final radius = rect.width * 0.55;
      final triPath = _getRegularPolygonPath(3, radius);
      canvas.drawPath(triPath.shift(shadowOffset), shadowPaint);
      canvas.drawPath(triPath, bodyPaint);

      // Gloss wedge
      final glossPath = _getRegularPolygonPath(3, radius * 0.6);
      canvas.drawPath(glossPath, glossPaint);

      canvas.drawPath(triPath, borderPaint);

      // Apex vertex alignment indicator
      canvas.drawCircle(
        Offset(0, -radius + 6),
        3.5,
        Paint()..color = Colors.white.withValues(alpha: 0.9),
      );
    } else if (item.shapeSides == 5 || item.category == ItemCategory.candyStar) {
      // ------------------------------------------
      // PENTAGON (5 SIDES / APEX PRECISION)
      // ------------------------------------------
      final radius = rect.width * 0.52;
      final pentaPath = _getRegularPolygonPath(5, radius);
      canvas.drawPath(pentaPath.shift(shadowOffset), shadowPaint);
      canvas.drawPath(pentaPath, bodyPaint);
      canvas.drawCircle(Offset.zero, radius * 0.35, glossPaint);
      canvas.drawPath(pentaPath, borderPaint);
    } else if (item.shapeSides == 6 || item.category == ItemCategory.hexagonalTile) {
      // ------------------------------------------
      // HEXAGON (6 SIDES / HONEYCOMB)
      // ------------------------------------------
      final radius = rect.width * 0.52;
      final hexPath = _getRegularPolygonPath(6, radius);
      canvas.drawPath(hexPath.shift(shadowOffset), shadowPaint);
      canvas.drawPath(hexPath, bodyPaint);
      _drawHexagonFacets(canvas, radius, item.secondaryColor);
      canvas.drawPath(hexPath, borderPaint);
    } else {
      // ------------------------------------------
      // QUADRILATERAL / RECTANGLE / PORTRAIT
      // ------------------------------------------
      final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(14));
      canvas.drawRRect(rrect.shift(shadowOffset), shadowPaint);
      canvas.drawRRect(rrect, bodyPaint);

      final highlightRect = Rect.fromLTWH(
        -rect.width / 2 + 5,
        -rect.height / 2 + 4,
        rect.width - 10,
        rect.height * 0.28,
      );
      canvas.drawRRect(RRect.fromRectAndRadius(highlightRect, const Radius.circular(8)), glossPaint);

      _drawCategoryDetails(canvas, item, rect);
      canvas.drawRRect(rrect, borderPaint);
    }

    // ==========================================
    // PROMINENT CENTER MOTIF (ROTATES WITH SHAPE)
    // ==========================================
    final centerArt = item.centerGraphic ?? item.label;
    final motifBadgeRadius = math.min(rect.width, rect.height) * 0.26;

    // White badge plate behind the graphic so it's vivid on any pastel background
    canvas.drawCircle(
      Offset.zero,
      motifBadgeRadius,
      Paint()..color = Colors.white.withValues(alpha: 0.92),
    );
    canvas.drawCircle(
      Offset.zero,
      motifBadgeRadius,
      Paint()
        ..color = item.secondaryColor.withValues(alpha: 0.8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    // Render the high-resolution center graphic (Kitty, Strawberry, Bunny, Onigiri, etc.)
    final centerArtTp = TextPainter(
      text: TextSpan(
        text: centerArt,
        style: TextStyle(fontSize: motifBadgeRadius * 1.35),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    centerArtTp.paint(canvas, Offset(-centerArtTp.width / 2, -centerArtTp.height / 2));

    // Celebratory sparkles when ≤ 0.100%
    if (showPerfectionCues) {
      _drawCornerSparkles(canvas, rect);
    }

    // ==========================================
    // PAWS ASSIST ROTATION GUIDE ARROW
    // ==========================================
    if (pawsAssistActive && !metrics.isRotationPerfect) {
      _drawPawsRotationArrow(canvas, item, metrics);
    }

    canvas.restore();
  }

  // ==========================================
  // GHOST TARGET BLUEPRINT OVERLAY
  // ==========================================
  void _drawGhostGuides(Canvas canvas) {
    if (selectedIndex >= level.items.length) return;
    final item = level.items[selectedIndex];
    final metrics = item.calculateDeviation();
    if (metrics.isWithinTenthPercent) return;

    // Find closest slot
    PlacableItem? closestSlot;
    double closestDist = double.infinity;
    for (final slot in level.items) {
      final d = (item.position - slot.targetPosition).distance;
      if (d < closestDist) {
        closestDist = d;
        closestSlot = slot;
      }
    }

    if (closestSlot == null || closestDist > 75.0) return;

    // Draw blueprint target overlay directly ON TOP of the hovering item
    // so the player can see with 100% optical clarity the exact target boundary,
    // rotation orientation, and where their item deviates from the target slot!
    canvas.save();
    canvas.translate(closestSlot.targetPosition.dx, closestSlot.targetPosition.dy);
    canvas.rotate(closestSlot.targetRotationDegrees * (math.pi / 180.0));

    final targetSize = closestSlot.targetSize ?? closestSlot.size;
    final targetRect = Rect.fromCenter(
      center: Offset.zero,
      width: targetSize.width,
      height: targetSize.height,
    );

    // Blueprint hairline
    final ghostPaint = Paint()
      ..color = const Color(0xFF00B4D8).withValues(alpha: 0.85)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;

    final ghostCenterCrossPaint = Paint()
      ..color = const Color(0xFF00B4D8).withValues(alpha: 0.6)
      ..strokeWidth = 1.2;

    if (item.shapeSides == 1 || item.category == ItemCategory.bentoBlock) {
      final r = targetRect.width / 2;
      canvas.drawCircle(Offset.zero, r, ghostPaint);
      canvas.drawLine(const Offset(-6, 0), const Offset(6, 0), ghostCenterCrossPaint);
      canvas.drawLine(const Offset(0, -6), const Offset(0, 6), ghostCenterCrossPaint);
      canvas.drawCircle(Offset(0, -r), 3.0, Paint()..color = const Color(0xFF00B4D8));
    } else if (item.shapeSides == 3 || item.category == ItemCategory.triangleRuler) {
      final radius = targetRect.width * 0.55;
      final triPath = _getRegularPolygonPath(3, radius);
      canvas.drawPath(triPath, ghostPaint);
      canvas.drawCircle(Offset(0, -radius), 3.0, Paint()..color = const Color(0xFF00B4D8));
    } else if (item.shapeSides == 5 || item.category == ItemCategory.candyStar) {
      final radius = targetRect.width * 0.52;
      final pentaPath = _getRegularPolygonPath(5, radius);
      canvas.drawPath(pentaPath, ghostPaint);
    } else if (item.shapeSides == 6 || item.category == ItemCategory.hexagonalTile) {
      final radius = targetRect.width * 0.52;
      final hexPath = _getRegularPolygonPath(6, radius);
      canvas.drawPath(hexPath, ghostPaint);
    } else {
      final rrect = RRect.fromRectAndRadius(targetRect, const Radius.circular(14));
      canvas.drawRRect(rrect, ghostPaint);
      canvas.drawLine(const Offset(-6, 0), const Offset(6, 0), ghostCenterCrossPaint);
      canvas.drawLine(const Offset(0, -6), const Offset(0, 6), ghostCenterCrossPaint);
      canvas.drawCircle(Offset(0, -targetRect.height / 2), 3.0, Paint()..color = const Color(0xFF00B4D8));
    }

    canvas.restore();
  }

  Path _getRegularPolygonPath(int sides, double radius, {Offset center = Offset.zero}) {
    final path = Path();
    final anglePerSide = (2 * math.pi) / sides;
    final startAngle = -math.pi / 2; // Pointed upwards at 12 o'clock

    for (int i = 0; i < sides; i++) {
      final theta = startAngle + i * anglePerSide;
      final x = center.dx + radius * math.cos(theta);
      final y = center.dy + radius * math.sin(theta);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    return path;
  }

  void _drawPawsRotationArrow(Canvas canvas, PlacableItem item, ItemDeviationMetrics metrics) {
    final arcRadius = (math.max(item.size.width, item.size.height) / 2) + 16.0;
    final arcPaint = Paint()
      ..color = const Color(0xFFFF0055)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5;

    final isCCW = metrics.rotationalDeltaDegrees > 0;
    final sweep = (metrics.rotationalDeltaDegrees * (math.pi / 180.0)).clamp(-math.pi / 2, math.pi / 2);

    canvas.drawArc(
      Rect.fromCircle(center: Offset.zero, radius: arcRadius),
      -math.pi / 2,
      sweep,
      false,
      arcPaint,
    );

    // Direction text badge
    final hintText = "${isCCW ? "⟲" : "⟳"} ${metrics.rotationalDeltaDegrees.abs().toStringAsFixed(1)}°";
    final tp = TextPainter(
      text: TextSpan(
        text: hintText,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w900,
          color: Color(0xFFFF0055),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final badgePos = Offset(0, -arcRadius - 16);
    final badgeRect = Rect.fromCenter(center: badgePos, width: tp.width + 12, height: tp.height + 6);
    canvas.drawRRect(
      RRect.fromRectAndRadius(badgeRect, const Radius.circular(8)),
      Paint()..color = Colors.white,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(badgeRect, const Radius.circular(8)),
      Paint()
        ..color = const Color(0xFFFF0055)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    tp.paint(canvas, badgePos - Offset(tp.width / 2, tp.height / 2));
  }

  void _drawCornerSparkles(Canvas canvas, Rect rect) {
    const starStr = "✨";
    final tp = TextPainter(
      text: const TextSpan(text: starStr, style: TextStyle(fontSize: 14)),
      textDirection: TextDirection.ltr,
    )..layout();

    tp.paint(canvas, rect.topLeft - const Offset(8, 8));
    tp.paint(canvas, rect.topRight - const Offset(8, 8));
    tp.paint(canvas, rect.bottomLeft - const Offset(8, 8));
    tp.paint(canvas, rect.bottomRight - const Offset(8, 8));
  }

  void _drawHexagonFacets(Canvas canvas, double radius, Color facetColor) {
    final facetPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.3)
      ..style = PaintingStyle.fill;
    final innerR = radius * 0.55;
    final innerPath = _getRegularPolygonPath(6, innerR);
    canvas.drawPath(innerPath, facetPaint);

    final linePaint = Paint()
      ..color = facetColor.withValues(alpha: 0.7)
      ..strokeWidth = 1.5;
    for (int i = 0; i < 6; i++) {
      final angle = i * (math.pi / 3);
      canvas.drawLine(
        Offset(innerR * math.cos(angle), innerR * math.sin(angle)),
        Offset(radius * math.cos(angle), radius * math.sin(angle)),
        linePaint,
      );
    }
  }

  void _drawDirectRotationControls(Canvas canvas, PlacableItem item) {
    final metrics = item.calculateDeviation();
    final handleDistance = (item.size.height / 2) + 38.0;
    final rad = (item.rotationDegrees - 90.0) * (math.pi / 180.0);
    final handlePos = item.position + Offset(handleDistance * math.cos(rad), handleDistance * math.sin(rad));

    // Outer soft touch halo
    final haloPaint = Paint()
      ..color = const Color(0xFFFF70A6).withValues(alpha: 0.28)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(handlePos, 24, haloPaint);

    // Stalk line
    final stalkPaint = Paint()
      ..color = const Color(0xFFFF70A6)
      ..strokeWidth = 2.8;
    canvas.drawLine(item.position, handlePos, stalkPaint);

    final knobColor = (showAssistCues || pawsAssistActive)
        ? (metrics.isRotationPerfect ? const Color(0xFF06D6A0) : const Color(0xFFFFD166))
        : const Color(0xFFFF5D8F);

    // Knob body
    final knobPaint = Paint()
      ..color = knobColor
      ..style = PaintingStyle.fill;
    canvas.drawCircle(handlePos, 18, knobPaint);

    final knobBorder = Paint()
      ..color = Colors.white
      ..strokeWidth = 2.8
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(handlePos, 18, knobBorder);

    final iconText = (showAssistCues || pawsAssistActive)
        ? (metrics.isRotationPerfect ? "✓" : "↺")
        : "↺";

    final iconTp = TextPainter(
      text: TextSpan(
        text: iconText,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    iconTp.paint(canvas, handlePos - Offset(iconTp.width / 2, iconTp.height / 2));
  }

  void _drawItemStatusBadges(Canvas canvas) {
    for (int i = 0; i < level.items.length; i++) {
      final item = level.items[i];
      final metrics = item.calculateDeviation();
      final isSelected = i == selectedIndex;

      final badgePos = item.position + Offset(0, (item.size.height / 2) + 16);
      final isPassing = metrics.isWithinTenthPercent;
      final badgeColor = isPassing
          ? const Color(0xFF06D6A0)
          : (isSelected ? const Color(0xFFFF0055) : const Color(0xFFFF85A1));

      final statusText = metrics.primaryDiagnosticMessage;

      final tp = TextPainter(
        text: TextSpan(
          text: statusText,
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w900,
            color: badgeColor,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      final badgeRect = Rect.fromCenter(
        center: badgePos,
        width: tp.width + 14,
        height: tp.height + 7,
      );

      final bgPaint = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.fill;
      final borderPaint = Paint()
        ..color = badgeColor.withValues(alpha: 0.8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4;

      final rrect = RRect.fromRectAndRadius(badgeRect, const Radius.circular(8));
      canvas.drawRRect(rrect, bgPaint);
      canvas.drawRRect(rrect, borderPaint);

      tp.paint(canvas, badgePos - Offset(tp.width / 2, tp.height / 2));
    }
  }

  void _drawCategoryDetails(Canvas canvas, PlacableItem item, Rect rect) {
    final accentPaint = Paint()..color = item.secondaryColor;

    switch (item.category) {
      case ItemCategory.pictureFrame:
        final innerRect = rect.deflate(10);
        canvas.drawRRect(RRect.fromRectAndRadius(innerRect, const Radius.circular(8)), accentPaint);
        break;

      case ItemCategory.stationeryPen:
        final clipRect = Rect.fromLTWH(
          -rect.width / 4,
          -rect.height / 2 + 6,
          rect.width / 2,
          rect.height * 0.35,
        );
        canvas.drawRRect(RRect.fromRectAndRadius(clipRect, const Radius.circular(4)), accentPaint);
        break;

      default:
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _PrecisionPainter oldDelegate) => true;
}
