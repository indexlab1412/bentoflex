import 'dart:math' as math;
import 'package:flutter/material.dart';

enum ItemCategory {
  pictureFrame,
  stationeryPen,
  bentoBlock,
  spectrumBook,
  circuitCable,
  horologyGear,
  hexagonalTile,
  candyStar,
  triangleRuler,
  jigsawPiece,
  capsule,
  geometricShape,
}

class PlacableItem {
  final String id;
  final String title;
  final ItemCategory category;
  final Size size;
  final Color primaryColor;
  final Color secondaryColor;
  final String label;
  final int orderIndex; // Target order in sequence (for bookshelf, gradient, etc.)
  final List<Offset>? customPolygonPoints; // For geometric blocks
  final int shapeSides; // 1 = Circle, 3 = Triangle, 4 = Rectangle/Square, 5 = Pentagon, 6 = Hexagon
  final String? centerGraphic; // Cute centerpiece (🐱, 🍓, 🐰, 🍙, ⭐, etc.) for visual tilt orientation
  final Size? targetSize; // For micro-size bento detection

  // State
  Offset position;
  double rotationDegrees; // in degrees: 0.0 to 360.0
  bool isLocked;
  Offset velocity; // For kinetic bouncing physics (pixels/sec)
  bool isBouncing;
  bool isCaptured; // Touched/held by player

  // Target State
  final Offset targetPosition;
  final double targetRotationDegrees;

  PlacableItem({
    required this.id,
    required this.title,
    required this.category,
    required this.size,
    required this.primaryColor,
    required this.secondaryColor,
    required this.label,
    required this.orderIndex,
    required this.position,
    required this.rotationDegrees,
    required this.targetPosition,
    required this.targetRotationDegrees,
    this.customPolygonPoints,
    this.shapeSides = 4,
    this.centerGraphic,
    this.targetSize,
    this.isLocked = false,
    this.velocity = Offset.zero,
    this.isBouncing = false,
    this.isCaptured = false,
  });

  PlacableItem copyWith({
    Offset? position,
    double? rotationDegrees,
    bool? isLocked,
    Offset? velocity,
    bool? isBouncing,
    bool? isCaptured,
    Size? size,
  }) {
    return PlacableItem(
      id: id,
      title: title,
      category: category,
      size: size ?? this.size,
      primaryColor: primaryColor,
      secondaryColor: secondaryColor,
      label: label,
      orderIndex: orderIndex,
      customPolygonPoints: customPolygonPoints,
      shapeSides: shapeSides,
      centerGraphic: centerGraphic,
      targetSize: targetSize,
      position: position ?? this.position,
      rotationDegrees: rotationDegrees ?? this.rotationDegrees,
      targetPosition: targetPosition,
      targetRotationDegrees: targetRotationDegrees,
      isLocked: isLocked ?? this.isLocked,
      velocity: velocity ?? this.velocity,
      isBouncing: isBouncing ?? this.isBouncing,
      isCaptured: isCaptured ?? this.isCaptured,
    );
  }

  /// Calculates percentage deviation for this specific item against reference scale.
  /// Standard normalized scale is 400.0 logical pixels (diagonal ~565).
  ItemDeviationMetrics calculateDeviation({double referenceScale = 400.0}) {
    return calculateDeviationAgainstSlot(
      slotPosition: targetPosition,
      slotSize: targetSize ?? size,
      slotTargetRotation: targetRotationDegrees,
      slotShapeSides: shapeSides,
      referenceScale: referenceScale,
    );
  }

  /// Calculates deviation of this item against a specific slot's position, size, and rotation.
  ItemDeviationMetrics calculateDeviationAgainstSlot({
    required Offset slotPosition,
    required Size slotSize,
    required double slotTargetRotation,
    int? slotShapeSides,
    double referenceScale = 400.0,
  }) {
    // 1. Positional Euclidean Distance Error
    // slotPosition - position: Vector pointing FROM current TO slot
    final dxToTarget = slotPosition.dx - position.dx;
    final dyToTarget = slotPosition.dy - position.dy;
    final dist = math.sqrt(dxToTarget * dxToTarget + dyToTarget * dyToTarget);
    final posErrorPercent = (dist / referenceScale) * 100.0;

    // 2. Rotational Error (normalized to 360 deg)
    double dRot = (rotationDegrees - slotTargetRotation) % 360.0;
    if (dRot > 180.0) dRot -= 360.0;
    if (dRot < -180.0) dRot += 360.0;
    final absRot = dRot.abs();
    final rotErrorPercent = (absRot / 360.0) * 100.0;

    // 3. Size Error (for multi-item bento where user places wrong-sized shape in slot)
    final dW = (size.width - slotSize.width).abs();
    final dH = (size.height - slotSize.height).abs();
    final sizeErrorPercent = (math.max(dW, dH) / referenceScale) * 100.0;

    // 4. Shape Error (for master bento where shape category/sides must match)
    final shapeMismatch = (slotShapeSides != null && slotShapeSides != shapeSides);
    final shapeErrorPercent = shapeMismatch ? 50.0 : 0.0;

    // Composite error: Max component determines strict OCD failure!
    final maxDeviation = math.max(
      math.max(posErrorPercent, rotErrorPercent),
      math.max(sizeErrorPercent, shapeErrorPercent),
    );

    return ItemDeviationMetrics(
      vectorToTarget: Offset(dxToTarget, dyToTarget),
      euclideanDistance: dist,
      positionalErrorPercent: posErrorPercent,
      rotationalDeltaDegrees: dRot,
      rotationalErrorPercent: rotErrorPercent,
      sizeErrorPercent: sizeErrorPercent,
      compositeDeviationPercent: maxDeviation,
      isWithinTenthPercent: maxDeviation <= 0.10005,
    );
  }
}

class ItemDeviationMetrics {
  /// Vector pointing FROM current item position TO target position
  final Offset vectorToTarget;
  final double euclideanDistance;
  final double positionalErrorPercent;
  final double rotationalDeltaDegrees;
  final double rotationalErrorPercent;
  final double compositeDeviationPercent;
  final double sizeErrorPercent;
  final bool isWithinTenthPercent;

  ItemDeviationMetrics({
    required this.vectorToTarget,
    required this.euclideanDistance,
    required this.positionalErrorPercent,
    required this.rotationalDeltaDegrees,
    required this.rotationalErrorPercent,
    this.sizeErrorPercent = 0.0,
    required this.compositeDeviationPercent,
    required this.isWithinTenthPercent,
  });

  bool get isPositionPerfect => positionalErrorPercent <= 0.10005;
  bool get isRotationPerfect => rotationalErrorPercent <= 0.10005;
  bool get isSizePerfect => sizeErrorPercent <= 0.10005;

  String get horizontalDirectionHint {
    if (vectorToTarget.dx.abs() <= 0.4) return "Good ✨";
    return vectorToTarget.dx > 0
        ? (vectorToTarget.dx.abs() <= 6.0 ? "Bit Right →" : "Move Right →")
        : (vectorToTarget.dx.abs() <= 6.0 ? "Bit Left ←" : "Move Left ←");
  }

  String get verticalDirectionHint {
    if (vectorToTarget.dy.abs() <= 0.4) return "Good ✨";
    return vectorToTarget.dy > 0
        ? (vectorToTarget.dy.abs() <= 6.0 ? "Bit Down ↓" : "Move Down ↓")
        : (vectorToTarget.dy.abs() <= 6.0 ? "Bit Up ↑" : "Move Up ↑");
  }

  String get rotationHint {
    if (isRotationPerfect) return "Good 🌸";
    return rotationalDeltaDegrees > 0
        ? (rotationalDeltaDegrees.abs() <= 5.0 ? "Bit CCW ⟲" : "Tilt CCW ⟲")
        : (rotationalDeltaDegrees.abs() <= 5.0 ? "Bit CW ⟳" : "Tilt CW ⟳");
  }

  /// Compact friendly combined guidance line (e.g. "Bit Left ← • Bit CW ⟳")
  String get simpleFriendlyCues {
    if (isWithinTenthPercent) return "Good ✨ Perfect Harmony!";
    final cues = <String>[];
    if (!isRotationPerfect) cues.add(rotationHint);
    if (vectorToTarget.dx.abs() > 0.4) cues.add(horizontalDirectionHint);
    if (vectorToTarget.dy.abs() > 0.4) cues.add(verticalDirectionHint);
    if (cues.isEmpty) return "Good ✨";
    return cues.join(" • ");
  }

  /// Cute rating for ladies (hearts & sweet tier)
  String get harmonyHearts {
    if (isWithinTenthPercent) return "💖💖💖💖💖";
    if (compositeDeviationPercent <= 0.5) return "💖💖💖💖🤍";
    if (compositeDeviationPercent <= 1.5) return "💖💖💖🤍🤍";
    return "💖💖🤍🤍🤍";
  }

  String get harmonyBadgeLabel {
    if (isWithinTenthPercent) return "FLAWLESS ✨";
    if (compositeDeviationPercent <= 0.5) return "ALMOST 🌸";
    if (compositeDeviationPercent <= 1.5) return "GETTING CLOSE 🍬";
    return "NEEDS LOVE 🎀";
  }

  String get aestheticVisualHint {
    if (isWithinTenthPercent) return "In sweet harmony! ✨";
    if (!isSizePerfect) {
      return "Size Mismatch! Try a different slot 🍱";
    }
    if (!isRotationPerfect && !isPositionPerfect) {
      return "Straighten tilt & slide into place 🌸";
    }
    if (!isRotationPerfect) {
      return "Rotate gently until level 🌸";
    }
    if (vectorToTarget.dy.abs() > 0.4 && vectorToTarget.dx.abs() <= 0.4) {
      return vectorToTarget.dy > 0 ? "Lower onto the guide line 🌿" : "Raise onto the guide line 🌿";
    }
    if (vectorToTarget.dx > 0) return "Slide right to balance gap 💖";
    return "Slide left to balance gap 💖";
  }

  String get primaryDiagnosticMessage {
    if (isWithinTenthPercent) return "Good ✨ Perfect!";
    if (!isSizePerfect) return "Wrong Slot 🍱";
    if (!isRotationPerfect && !isPositionPerfect) {
      return "Straighten & Slide 🌸";
    }
    if (!isRotationPerfect) {
      return rotationHint;
    }
    return simpleFriendlyCues;
  }
}
