import 'package:flutter/material.dart';
import 'game_item.dart';

class LevelConfig {
  final int id;
  final String title;
  final String subtitle;
  final String description;
  final String targetRequirement;
  final double toleranceThresholdPercent; // Default 0.100%
  final List<PlacableItem> items;
  final Size canvasSize;
  final bool hasGhostGuides;
  final String tip;
  final String iconEmoji;

  // Geometric Hardcore & Gameplay Properties
  final int shapeSides; // 1 = Circle, 3 = Triangle, 4 = Quad, 5 = Pentagon, 6 = Hexagon
  final String shapeFamilyName;
  final int? timeLimitSeconds; // For Timed Rush levels
  final bool isKineticBounce; // For Bouncing levels
  final bool isDeceptiveBento; // For micro-size discrimination levels

  LevelConfig({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.description,
    required this.targetRequirement,
    this.toleranceThresholdPercent = 0.100, // Strict 0.1% rule
    required this.items,
    this.canvasSize = const Size(380, 420),
    this.hasGhostGuides = true,
    required this.tip,
    this.iconEmoji = "🍬",
    this.shapeSides = 4,
    this.shapeFamilyName = "Sweet Levels",
    this.timeLimitSeconds,
    this.isKineticBounce = false,
    this.isDeceptiveBento = false,
  });

  /// Deep copy to allow fresh level restarts
  LevelConfig clone() {
    return LevelConfig(
      id: id,
      title: title,
      subtitle: subtitle,
      description: description,
      targetRequirement: targetRequirement,
      toleranceThresholdPercent: toleranceThresholdPercent,
      canvasSize: canvasSize,
      hasGhostGuides: hasGhostGuides,
      tip: tip,
      iconEmoji: iconEmoji,
      shapeSides: shapeSides,
      shapeFamilyName: shapeFamilyName,
      timeLimitSeconds: timeLimitSeconds,
      isKineticBounce: isKineticBounce,
      isDeceptiveBento: isDeceptiveBento,
      items: items.map((e) => e.copyWith()).toList(),
    );
  }

  /// Calculates composite level deviation.
  LevelDeviationResult evaluateLevelDeviation() {
    double maxDeviation = 0.0;
    double sumDeviation = 0.0;
    bool allPassed = true;
    final itemMetrics = <ItemDeviationMetrics>[];

    if (items.length <= 1) {
      for (final item in items) {
        final metrics = item.calculateDeviation(referenceScale: 400.0);
        itemMetrics.add(metrics);
        if (metrics.compositeDeviationPercent > maxDeviation) {
          maxDeviation = metrics.compositeDeviationPercent;
        }
        sumDeviation += metrics.compositeDeviationPercent;
        if (metrics.compositeDeviationPercent > toleranceThresholdPercent) {
          allPassed = false;
        }
      }
    } else {
      // Multi-item level: Slots are the target configurations of all items in the level.
      // Check which slot each item is currently placed in/closest to.
      final occupiedSlotIndices = <int>{};

      for (int i = 0; i < items.length; i++) {
        final item = items[i];
        int bestSlotIdx = -1;
        double bestDist = double.infinity;

        for (int s = 0; s < items.length; s++) {
          final slotTarget = items[s].targetPosition;
          final d = (item.position - slotTarget).distance;
          if (d < bestDist) {
            bestDist = d;
            bestSlotIdx = s;
          }
        }

        ItemDeviationMetrics metrics;
        if (bestSlotIdx != -1 && bestDist <= 35.0) {
          final slot = items[bestSlotIdx];
          occupiedSlotIndices.add(bestSlotIdx);
          metrics = item.calculateDeviationAgainstSlot(
            slotPosition: slot.targetPosition,
            slotSize: slot.targetSize ?? slot.size,
            slotTargetRotation: slot.targetRotationDegrees,
            slotShapeSides: slot.shapeSides,
            referenceScale: 400.0,
          );
        } else {
          // Unslotted (e.g. still in staging tray)
          metrics = item.calculateDeviation(referenceScale: 400.0);
        }

        itemMetrics.add(metrics);
        if (metrics.compositeDeviationPercent > maxDeviation) {
          maxDeviation = metrics.compositeDeviationPercent;
        }
        sumDeviation += metrics.compositeDeviationPercent;
        if (metrics.compositeDeviationPercent > toleranceThresholdPercent) {
          allPassed = false;
        }
      }

      // All slots must be uniquely filled!
      if (occupiedSlotIndices.length < items.length) {
        allPassed = false;
      }
    }

    final avgDeviation = items.isNotEmpty ? sumDeviation / items.length : 0.0;

    return LevelDeviationResult(
      maxDeviationPercent: maxDeviation,
      averageDeviationPercent: avgDeviation,
      passedStrictStandard: allPassed,
      itemMetrics: itemMetrics,
      toleranceThresholdPercent: toleranceThresholdPercent,
    );
  }
}

class LevelDeviationResult {
  final double maxDeviationPercent;
  final double averageDeviationPercent;
  final bool passedStrictStandard;
  final List<ItemDeviationMetrics> itemMetrics;
  final double toleranceThresholdPercent;

  LevelDeviationResult({
    required this.maxDeviationPercent,
    required this.averageDeviationPercent,
    required this.passedStrictStandard,
    required this.itemMetrics,
    required this.toleranceThresholdPercent,
  });

  String get harmonyHearts {
    if (passedStrictStandard) return "💖💖💖💖💖";
    if (maxDeviationPercent <= 0.5) return "💖💖💖💖🤍";
    if (maxDeviationPercent <= 1.5) return "💖💖💖🤍🤍";
    return "💖💖🤍🤍🤍";
  }

  String get harmonyStatusText {
    if (passedStrictStandard) return "FLAWLESS ✨";
    if (maxDeviationPercent <= 0.5) return "SO CLOSE! 🌸";
    if (maxDeviationPercent <= 1.5) return "GETTING SWEET 🍬";
    return "ADJUSTING 🎀";
  }
}

class LevelRepository {
  static List<LevelConfig> getLevels({int shapeConcurrency = 1}) {
    return [
      _buildLevel1(shapeConcurrency),
      _buildLevel2(shapeConcurrency),
      _buildLevel3(shapeConcurrency),
      _buildLevel4(shapeConcurrency),
      _buildLevel5(shapeConcurrency),
      _buildLevel6(shapeConcurrency),
      _buildLevel7(shapeConcurrency),
      _buildLevel8(shapeConcurrency),
      _buildLevel9(shapeConcurrency),
      _buildLevel10(shapeConcurrency),
      _buildLevel11(shapeConcurrency),
      _buildLevel12(shapeConcurrency),
    ];
  }

  // ==========================================
  // TIER 1: CIRCLE (1 SIDE / CURVED BOUNDARY)
  // ==========================================

  /// Level 1: Circle (1 Side) - Marshmallow Kitty Badge (Static Hardcore)
  static LevelConfig _buildLevel1(int shapeConcurrency) {
    final items = <PlacableItem>[
      PlacableItem(
        id: "circle_kitty_main",
        title: "Marshmallow Kitty",
        category: ItemCategory.geometricShape,
        shapeSides: 1,
        centerGraphic: "🐱",
        size: const Size(90, 90),
        primaryColor: const Color(0xFFFF85A1), // Strawberry glaze
        secondaryColor: const Color(0xFFFFF0F3),
        label: "🐱",
        orderIndex: 0,
        position: const Offset(190, 184), // Near slot (190, 210)
        rotationDegrees: 24.5, // Clockwise < 90°
        targetPosition: const Offset(190, 210),
        targetRotationDegrees: 0.0,
      ),
    ];

    if (shapeConcurrency >= 2) {
      items.add(
        PlacableItem(
          id: "circle_bunny_extra",
          title: "Pastel Bunny Badge",
          category: ItemCategory.geometricShape,
          shapeSides: 1,
          centerGraphic: "🐰",
          size: const Size(82, 82),
          primaryColor: const Color(0xFFB392F0),
          secondaryColor: const Color(0xFFF7F3FF),
          label: "🐰",
          orderIndex: 1,
          position: const Offset(85, 345),
          rotationDegrees: 28.0,
          targetPosition: const Offset(85, 210),
          targetRotationDegrees: 0.0,
        ),
      );
    }
    if (shapeConcurrency >= 3) {
      items.add(
        PlacableItem(
          id: "circle_bear_extra",
          title: "Minty Bear Badge",
          category: ItemCategory.geometricShape,
          shapeSides: 1,
          centerGraphic: "🐻",
          size: const Size(82, 82),
          primaryColor: const Color(0xFF06D6A0),
          secondaryColor: const Color(0xFFE8FAF5),
          label: "🐻",
          orderIndex: 2,
          position: const Offset(295, 345),
          rotationDegrees: 22.0,
          targetPosition: const Offset(295, 210),
          targetRotationDegrees: 0.0,
        ),
      );
    }

    return LevelConfig(
      id: 1,
      title: "Marshmallow Kitty Badge",
      subtitle: "Circle Tier (1-Side) • Static Seating",
      iconEmoji: "🐱",
      shapeSides: 1,
      shapeFamilyName: "Circle Tier",
      description:
          "The cute Marshmallow Kitty badge is tilted and resting near the slot! Rotate the kitty until upright (0.00°) and center it flush in the carved dish.",
      targetRequirement: "Upright kitty face (0.00°), centered in mold dish (≤ 0.100% error).",
      tip: "Watch the kitty's ears and eyes! When they sit level, the tilt is at pure 0.00°.",
      items: items,
    );
  }

  /// Level 2: Circle (1 Side) - Strawberry Macaron Sprint (Timed Rush)
  static LevelConfig _buildLevel2(int shapeConcurrency) {
    final items = <PlacableItem>[
      PlacableItem(
        id: "circle_rush_berry",
        title: "Strawberry Macaron",
        category: ItemCategory.geometricShape,
        shapeSides: 1,
        centerGraphic: "🍓",
        size: const Size(92, 92),
        primaryColor: const Color(0xFFFF5D8F),
        secondaryColor: const Color(0xFFFFF0F5),
        label: "🍓",
        orderIndex: 0,
        position: const Offset(190, 184), // Near slot (190, 210)
        rotationDegrees: 30.0, // Clockwise < 90°
        targetPosition: const Offset(190, 210),
        targetRotationDegrees: 0.0,
      ),
    ];

    if (shapeConcurrency >= 2) {
      items.add(
        PlacableItem(
          id: "circle_rush_matcha",
          title: "Matcha Macaron",
          category: ItemCategory.geometricShape,
          shapeSides: 1,
          centerGraphic: "🍵",
          size: const Size(86, 86),
          primaryColor: const Color(0xFF06D6A0),
          secondaryColor: const Color(0xFFE8FAF5),
          label: "🍵",
          orderIndex: 1,
          position: const Offset(90, 345),
          rotationDegrees: 25.0,
          targetPosition: const Offset(90, 210),
          targetRotationDegrees: 0.0,
        ),
      );
    }

    return LevelConfig(
      id: 2,
      title: "Sweet Macaron Sprint",
      subtitle: "Circle Tier (1-Side) • Timed Rush (40s)",
      iconEmoji: "🍓",
      shapeSides: 1,
      shapeFamilyName: "Circle Tier",
      timeLimitSeconds: 40,
      description:
          "Beat the clock! The bakery timer is ticking down. Rotate the sweet strawberry macaron so the green stem is straight up and seat it into the mold before time expires.",
      targetRequirement: "Upright stem (0.00°), seated flush before 40 seconds expires!",
      tip: "Tapping the rotation handle gives fine micro-control while racing the clock.",
      items: items,
    );
  }

  /// Level 3: Circle (1 Side) - Deceptive Macaron Bento (Micro-Size Challenge)
  static LevelConfig _buildLevel3(int shapeConcurrency) {
    return LevelConfig(
      id: 3,
      title: "Deceptive Macaron Bento",
      subtitle: "Circle Tier (1-Side) • Micro-Size Sorting",
      iconEmoji: "🍱",
      shapeSides: 1,
      shapeFamilyName: "Circle Tier",
      isDeceptiveBento: true,
      description:
          "Four pastel macarons with subtly different diameters (68px, 76px, 84px, 92px). Examine the molds closely to figure out which slot matches each sweet!",
      targetRequirement: "Zero size mismatch, upright faces (0.00°), all ≤ 0.100% error.",
      tip: "All slots look nearly identical! Test the fit: if it overlaps, it's too big; if there is a gap, it's too small.",
      items: [
        PlacableItem(
          id: "circle_s",
          title: "Petit Macaron (68px)",
          category: ItemCategory.geometricShape,
          shapeSides: 1,
          centerGraphic: "🐱",
          size: const Size(68, 68),
          targetSize: const Size(68, 68),
          primaryColor: const Color(0xFFFFB4C8),
          secondaryColor: const Color(0xFFFFF0F5),
          label: "🐱",
          orderIndex: 0,
          position: const Offset(145, 358), // In staging tray, scrambled away from slots
          rotationDegrees: 18.0, // Clockwise < 90°
          targetPosition: const Offset(105, 145),
          targetRotationDegrees: 0.0,
        ),
        PlacableItem(
          id: "circle_m",
          title: "Medium Macaron (76px)",
          category: ItemCategory.geometricShape,
          shapeSides: 1,
          centerGraphic: "🐰",
          size: const Size(76, 76),
          targetSize: const Size(76, 76),
          primaryColor: const Color(0xFFB392F0),
          secondaryColor: const Color(0xFFF7F3FF),
          label: "🐰",
          orderIndex: 1,
          position: const Offset(325, 358), // In staging tray, scrambled away from slots
          rotationDegrees: 28.5, // Clockwise < 90°
          targetPosition: const Offset(275, 145),
          targetRotationDegrees: 0.0,
        ),
        PlacableItem(
          id: "circle_l",
          title: "Large Macaron (84px)",
          category: ItemCategory.geometricShape,
          shapeSides: 1,
          centerGraphic: "🐻",
          size: const Size(84, 84),
          targetSize: const Size(84, 84),
          primaryColor: const Color(0xFF06D6A0),
          secondaryColor: const Color(0xFFE8FAF5),
          label: "🐻",
          orderIndex: 2,
          position: const Offset(55, 358), // In staging tray, scrambled away from slots
          rotationDegrees: 22.0, // Clockwise < 90°
          targetPosition: const Offset(105, 275),
          targetRotationDegrees: 0.0,
        ),
        PlacableItem(
          id: "circle_xl",
          title: "Jumbo Macaron (92px)",
          category: ItemCategory.geometricShape,
          shapeSides: 1,
          centerGraphic: "🍓",
          size: const Size(92, 92),
          targetSize: const Size(92, 92),
          primaryColor: const Color(0xFFFF9E79),
          secondaryColor: const Color(0xFFFFF3ED),
          label: "🍓",
          orderIndex: 3,
          position: const Offset(235, 358), // In staging tray, scrambled away from slots
          rotationDegrees: 34.0, // Clockwise < 90°
          targetPosition: const Offset(275, 275),
          targetRotationDegrees: 0.0,
        ),
      ],
    );
  }

  /// Level 4: Circle (1 Side) - Kinetic Bouncing Yarn Kitty (Physics)
  static LevelConfig _buildLevel4(int shapeConcurrency) {
    final items = <PlacableItem>[
      PlacableItem(
        id: "circle_bounce_yarn",
        title: "Bouncing Yarn Kitty",
        category: ItemCategory.geometricShape,
        shapeSides: 1,
        centerGraphic: "🧶",
        size: const Size(86, 86),
        primaryColor: const Color(0xFFFF70A6),
        secondaryColor: const Color(0xFFFFF0F6),
        label: "🧶",
        orderIndex: 0,
        position: const Offset(190, 180),
        velocity: const Offset(160, 120),
        isBouncing: true,
        rotationDegrees: 30.0,
        targetPosition: const Offset(190, 230),
        targetRotationDegrees: 0.0,
      ),
    ];

    if (shapeConcurrency >= 2) {
      items.add(
        PlacableItem(
          id: "circle_bounce_extra",
          title: "Bouncing Blossom Ball",
          category: ItemCategory.geometricShape,
          shapeSides: 1,
          centerGraphic: "🌸",
          size: const Size(80, 80),
          primaryColor: const Color(0xFFFFB4C8),
          secondaryColor: const Color(0xFFFFF0F5),
          label: "🌸",
          orderIndex: 1,
          position: const Offset(90, 180),
          velocity: const Offset(-140, -130),
          isBouncing: true,
          rotationDegrees: 25.0,
          targetPosition: const Offset(90, 230),
          targetRotationDegrees: 0.0,
        ),
      );
    }

    return LevelConfig(
      id: 4,
      title: "Bouncing Yarn Kitty",
      subtitle: "Circle Tier (1-Side) • Kinetic Bouncing",
      iconEmoji: "🧶",
      shapeSides: 1,
      shapeFamilyName: "Circle Tier",
      isKineticBounce: true,
      description:
          "The playful kitty yarn ball is bouncing around the screen! Catch it with your finger, stop its momentum, rotate the yarn label upright, and drop it into the cozy basket mold!",
      targetRequirement: "Catch bouncing yarn, rotate upright (0.00°), drop flush in basket.",
      tip: "Tap and hold the moving yarn ball to freeze its velocity, then smoothly rotate and seat it.",
      items: items,
    );
  }

  // ==========================================
  // TIER 2: TRIANGLE (3 SIDES / VERTEX PRECISION)
  // ==========================================

  /// Level 5: Triangle (3 Sides) - Cute Kitty Onigiri (Static Hardcore)
  static LevelConfig _buildLevel5(int shapeConcurrency) {
    final items = <PlacableItem>[
      PlacableItem(
        id: "tri_kitty_onigiri",
        title: "Kitty Onigiri",
        category: ItemCategory.geometricShape,
        shapeSides: 3,
        centerGraphic: "🍙",
        size: const Size(96, 96),
        primaryColor: const Color(0xFFE8FAF5),
        secondaryColor: const Color(0xFF2E2028),
        label: "🍙",
        orderIndex: 0,
        position: const Offset(190, 188), // Near slot (190, 215)
        rotationDegrees: 28.0, // Clockwise < 90°
        targetPosition: const Offset(190, 215),
        targetRotationDegrees: 0.0,
      ),
    ];

    if (shapeConcurrency >= 2) {
      items.add(
        PlacableItem(
          id: "tri_shortcake_extra",
          title: "Berry Shortcake",
          category: ItemCategory.geometricShape,
          shapeSides: 3,
          centerGraphic: "🍰",
          size: const Size(88, 88),
          primaryColor: const Color(0xFFFF85A1),
          secondaryColor: const Color(0xFFFFF0F3),
          label: "🍰",
          orderIndex: 1,
          position: const Offset(90, 345),
          rotationDegrees: 34.0,
          targetPosition: const Offset(90, 215),
          targetRotationDegrees: 0.0,
        ),
      );
    }

    return LevelConfig(
      id: 5,
      title: "Cute Kitty Onigiri",
      subtitle: "Triangle Tier (3-Sides) • Static Seating",
      iconEmoji: "🍙",
      shapeSides: 3,
      shapeFamilyName: "Triangle Tier",
      description:
          "A tasty triangular kitty onigiri with seaweed ears! Rotate the triangle upright (0.00°) and align its 3 vertices into the matching triangular bento mold.",
      targetRequirement: "3-vertex alignment, upright apex (0.00°), ≤ 0.100% error.",
      tip: "The apex vertex must point straight up at 12 o'clock to seat flush.",
      items: items,
    );
  }

  /// Level 6: Triangle (3 Sides) - Shortcake Rush (Timed Rush)
  static LevelConfig _buildLevel6(int shapeConcurrency) {
    return LevelConfig(
      id: 6,
      title: "Strawberry Shortcake Rush",
      subtitle: "Triangle Tier (3-Sides) • Timed Rush (45s)",
      iconEmoji: "🍰",
      shapeSides: 3,
      shapeFamilyName: "Triangle Tier",
      timeLimitSeconds: 45,
      description:
          "Afternoon cafe rush! Two delicious triangular cake slices must be rotated and slotted into the display tray before the timer runs out.",
      targetRequirement: "Align both cake slices to 0.00° before 45 seconds expires!",
      tip: "Align the left slice first, then rotate the right slice into place.",
      items: [
        PlacableItem(
          id: "cake_left",
          title: "Matcha Shortcake",
          category: ItemCategory.geometricShape,
          shapeSides: 3,
          centerGraphic: "🍵",
          size: const Size(88, 88),
          primaryColor: const Color(0xFF06D6A0),
          secondaryColor: const Color(0xFFE8FAF5),
          label: "🍵",
          orderIndex: 0,
          position: const Offset(120, 345), // In staging tray, away from slot (120, 215)
          rotationDegrees: 24.0, // Clockwise < 90°
          targetPosition: const Offset(120, 215),
          targetRotationDegrees: 0.0,
        ),
        PlacableItem(
          id: "cake_right",
          title: "Strawberry Shortcake",
          category: ItemCategory.geometricShape,
          shapeSides: 3,
          centerGraphic: "🍰",
          size: const Size(88, 88),
          primaryColor: const Color(0xFFFF85A1),
          secondaryColor: const Color(0xFFFFF0F5),
          label: "🍰",
          orderIndex: 1,
          position: const Offset(260, 345), // In staging tray, away from slot (260, 215)
          rotationDegrees: 36.0, // Clockwise < 90°
          targetPosition: const Offset(260, 215),
          targetRotationDegrees: 0.0,
        ),
      ],
    );
  }

  /// Level 7: Triangle (3 Sides) - Deceptive Triangular Bento
  static LevelConfig _buildLevel7(int shapeConcurrency) {
    return LevelConfig(
      id: 7,
      title: "Deceptive Triangular Bento",
      subtitle: "Triangle Tier (3-Sides) • Micro-Size Bento",
      iconEmoji: "📐",
      shapeSides: 3,
      shapeFamilyName: "Triangle Tier",
      isDeceptiveBento: true,
      description:
          "Three triangular treats with subtly different edge lengths (72px, 84px, 96px). Discern the micro-sizes and slot each into its exact carved mold!",
      targetRequirement: "Zero size mismatch, upright vertices (0.00°), ≤ 0.100% error.",
      tip: "The slots look identical! Compare the triangle edge lengths carefully to find the right cavity.",
      items: [
        PlacableItem(
          id: "tri_s",
          title: "Petit Tri (72px)",
          category: ItemCategory.geometricShape,
          shapeSides: 3,
          centerGraphic: "🐱",
          size: const Size(72, 72),
          targetSize: const Size(72, 72),
          primaryColor: const Color(0xFFFFB4C8),
          secondaryColor: const Color(0xFFFFF0F5),
          label: "🐱",
          orderIndex: 0,
          position: const Offset(285, 345), // In staging tray, scrambled (slot is 95, 210)
          rotationDegrees: 18.0, // Clockwise < 90°
          targetPosition: const Offset(95, 210),
          targetRotationDegrees: 0.0,
        ),
        PlacableItem(
          id: "tri_m",
          title: "Medium Tri (84px)",
          category: ItemCategory.geometricShape,
          shapeSides: 3,
          centerGraphic: "🐰",
          size: const Size(84, 84),
          targetSize: const Size(84, 84),
          primaryColor: const Color(0xFFB392F0),
          secondaryColor: const Color(0xFFF7F3FF),
          label: "🐰",
          orderIndex: 1,
          position: const Offset(95, 345), // In staging tray, scrambled (slot is 190, 210)
          rotationDegrees: 26.0, // Clockwise < 90°
          targetPosition: const Offset(190, 210),
          targetRotationDegrees: 0.0,
        ),
        PlacableItem(
          id: "tri_l",
          title: "Large Tri (96px)",
          category: ItemCategory.geometricShape,
          shapeSides: 3,
          centerGraphic: "🐻",
          size: const Size(96, 96),
          targetSize: const Size(96, 96),
          primaryColor: const Color(0xFFFFD166),
          secondaryColor: const Color(0xFFFFFBEA),
          label: "🐻",
          orderIndex: 2,
          position: const Offset(190, 345), // In staging tray, scrambled (slot is 285, 210)
          rotationDegrees: 34.0, // Clockwise < 90°
          targetPosition: const Offset(285, 210),
          targetRotationDegrees: 0.0,
        ),
      ],
    );
  }

  /// Level 8: Triangle (3 Sides) - Kinetic Bouncing Prism
  static LevelConfig _buildLevel8(int shapeConcurrency) {
    return LevelConfig(
      id: 8,
      title: "Kinetic Prism Ricochet",
      subtitle: "Triangle Tier (3-Sides) • Bouncing Physics",
      iconEmoji: "🔺",
      shapeSides: 3,
      shapeFamilyName: "Triangle Tier",
      isKineticBounce: true,
      description:
          "A sparkling triangular prism is bouncing off the walls! Catch it mid-flight, rotate it to the matching triangle angle, and slot it into the carved velvet.",
      targetRequirement: "Catch bouncing triangle, align angle (0.00°), drop in mold.",
      tip: "Wait for the triangle to bounce near the center before grabbing it.",
      items: [
        PlacableItem(
          id: "tri_bounce_prism",
          title: "Bouncing Prism",
          category: ItemCategory.geometricShape,
          shapeSides: 3,
          centerGraphic: "⭐",
          size: const Size(90, 90),
          primaryColor: const Color(0xFF70B6FF),
          secondaryColor: const Color(0xFFF0F7FF),
          label: "⭐",
          orderIndex: 0,
          position: const Offset(190, 175),
          velocity: const Offset(150, -140),
          isBouncing: true,
          rotationDegrees: 32.0,
          targetPosition: const Offset(190, 230),
          targetRotationDegrees: 0.0,
        ),
      ],
    );
  }

  // ==========================================
  // TIER 3: QUADRILATERAL (4 SIDES / WALL GALLERY)
  // ==========================================

  /// Level 9: Quadrilateral (4 Sides) - Pastel Kitty Gallery (Iconic Classic)
  static LevelConfig _buildLevel9(int shapeConcurrency) {
    return LevelConfig(
      id: 9,
      title: "Pastel Kitty Wall Gallery",
      subtitle: "Quadrilateral Tier (4-Sides) • Portrait Alignment",
      iconEmoji: "🐱",
      shapeSides: 4,
      shapeFamilyName: "Quadrilateral Tier",
      description:
          "The iconic classic! Three framed pastel portraits of Strawberry Bunny, Lilac Kitty, and Minty Bear are tumbled on the nursery wall. Straighten all 3 to 0.00° along the baseline!",
      targetRequirement: "Zero tilt (0.00°), identical waterline (Y=190), equal spacing.",
      tip: "Tap the rotation knob or use the vernier dial to align to 0.00°.",
      items: [
        PlacableItem(
          id: "frame_left",
          title: "Strawberry Bunny",
          category: ItemCategory.pictureFrame,
          shapeSides: 4,
          centerGraphic: "🐰",
          size: const Size(80, 110),
          primaryColor: const Color(0xFFFF85A1),
          secondaryColor: const Color(0xFFFFF0F3),
          label: "🐰",
          orderIndex: 0,
          position: const Offset(75, 330), // In staging tray, away from slot (75, 190)
          rotationDegrees: 14.5, // Clockwise < 90°
          targetPosition: const Offset(75, 190),
          targetRotationDegrees: 0.0,
        ),
        PlacableItem(
          id: "frame_mid",
          title: "Lilac Kitty",
          category: ItemCategory.pictureFrame,
          shapeSides: 4,
          centerGraphic: "🐱",
          size: const Size(95, 130),
          primaryColor: const Color(0xFFB392F0),
          secondaryColor: const Color(0xFFF7F3FF),
          label: "🐱",
          orderIndex: 1,
          position: const Offset(190, 330), // In staging tray, away from slot (190, 190)
          rotationDegrees: 22.0, // Clockwise < 90°
          targetPosition: const Offset(190, 190),
          targetRotationDegrees: 0.0,
        ),
        PlacableItem(
          id: "frame_right",
          title: "Minty Bear",
          category: ItemCategory.pictureFrame,
          shapeSides: 4,
          centerGraphic: "🐻",
          size: const Size(80, 110),
          primaryColor: const Color(0xFF5CD8B2),
          secondaryColor: const Color(0xFFE8FAF4),
          label: "🐻",
          orderIndex: 2,
          position: const Offset(305, 330), // In staging tray, away from slot (305, 190)
          rotationDegrees: 18.5, // Clockwise < 90°
          targetPosition: const Offset(305, 190),
          targetRotationDegrees: 0.0,
        ),
      ],
    );
  }

  /// Level 10: Quadrilateral (4 Sides) - Bento Box Tile Rush (Timed Rush)
  static LevelConfig _buildLevel10(int shapeConcurrency) {
    return LevelConfig(
      id: 10,
      title: "Bento Box Tile Rush",
      subtitle: "Quadrilateral Tier (4-Sides) • Timed Rush (45s)",
      iconEmoji: "🗄️",
      shapeSides: 4,
      shapeFamilyName: "Quadrilateral Tier",
      timeLimitSeconds: 45,
      description:
          "Fast-paced bento tiling! Four pastel square tiles must be leveled and snapped into the lunchbox matrix before the countdown finishes.",
      targetRequirement: "All 4 squares level (0.00°), seated in grid within 45 seconds.",
      tip: "Move quickly! Lock each corner before fine-tuning the angles.",
      items: [
        PlacableItem(
          id: "tile_1",
          title: "Peach Tile",
          category: ItemCategory.geometricShape,
          shapeSides: 4,
          centerGraphic: "🍑",
          size: const Size(74, 74),
          primaryColor: const Color(0xFFFF9E79),
          secondaryColor: const Color(0xFFFFF3ED),
          label: "🍑",
          orderIndex: 0,
          position: const Offset(55, 360), // In staging tray, scrambled away from slots
          rotationDegrees: 18.0, // Clockwise < 90°
          targetPosition: const Offset(120, 145),
          targetRotationDegrees: 0.0,
        ),
        PlacableItem(
          id: "tile_2",
          title: "Matcha Tile",
          category: ItemCategory.geometricShape,
          shapeSides: 4,
          centerGraphic: "🍵",
          size: const Size(74, 74),
          primaryColor: const Color(0xFF06D6A0),
          secondaryColor: const Color(0xFFE8FAF5),
          label: "🍵",
          orderIndex: 1,
          position: const Offset(145, 360), // In staging tray, scrambled away from slots
          rotationDegrees: 28.0, // Clockwise < 90°
          targetPosition: const Offset(260, 145),
          targetRotationDegrees: 0.0,
        ),
        PlacableItem(
          id: "tile_3",
          title: "Berry Tile",
          category: ItemCategory.geometricShape,
          shapeSides: 4,
          centerGraphic: "🫐",
          size: const Size(74, 74),
          primaryColor: const Color(0xFF70B6FF),
          secondaryColor: const Color(0xFFF0F7FF),
          label: "🫐",
          orderIndex: 2,
          position: const Offset(235, 360), // In staging tray, scrambled away from slots
          rotationDegrees: 15.0, // Clockwise < 90°
          targetPosition: const Offset(120, 275),
          targetRotationDegrees: 0.0,
        ),
        PlacableItem(
          id: "tile_4",
          title: "Lemon Tile",
          category: ItemCategory.geometricShape,
          shapeSides: 4,
          centerGraphic: "🍋",
          size: const Size(74, 74),
          primaryColor: const Color(0xFFFFD166),
          secondaryColor: const Color(0xFFFFFBEA),
          label: "🍋",
          orderIndex: 3,
          position: const Offset(325, 360), // In staging tray, scrambled away from slots
          rotationDegrees: 24.0, // Clockwise < 90°
          targetPosition: const Offset(260, 275),
          targetRotationDegrees: 0.0,
        ),
      ],
    );
  }

  // ==========================================
  // TIER 4: PENTAGON (5 SIDES / APEX GEOMETRY)
  // ==========================================

  /// Level 11: Pentagon (5 Sides) - Sugar Star Sweetie
  static LevelConfig _buildLevel11(int shapeConcurrency) {
    return LevelConfig(
      id: 11,
      title: "Sugar Star Sweetie",
      subtitle: "Pentagon Tier (5-Sides) • Apex Orientation",
      iconEmoji: "⭐",
      shapeSides: 5,
      shapeFamilyName: "Pentagon Tier",
      description:
          "A delightful 5-sided sweet star! Rotate the top apex upright (0.00°) and seat it into the molded star cavity with zero margin for error.",
      targetRequirement: "Apex pointing straight up (0.00°), seated flush (≤ 0.100%).",
      tip: "A 5-sided polygon has 72° symmetry. Match the smiling face upright!",
      items: [
        PlacableItem(
          id: "penta_star",
          title: "Golden Sugar Star",
          category: ItemCategory.geometricShape,
          shapeSides: 5,
          centerGraphic: "⭐",
          size: const Size(96, 96),
          primaryColor: const Color(0xFFFFD166),
          secondaryColor: const Color(0xFFFFFBEA),
          label: "⭐",
          orderIndex: 0,
          position: const Offset(190, 188), // Near slot (190, 215)
          rotationDegrees: 26.0, // Clockwise < 90°
          targetPosition: const Offset(190, 215),
          targetRotationDegrees: 0.0,
        ),
      ],
    );
  }

  // ==========================================
  // TIER 5: HEXAGON & MASTER HARMONY (6+ SIDES)
  // ==========================================

  /// Level 12: Master Bento (All Shapes Harmonic Fit)
  static LevelConfig _buildLevel12(int shapeConcurrency) {
    return LevelConfig(
      id: 12,
      title: "Grand Master Bento",
      subtitle: "Master Tier • Shapes of All Sides (1, 3, 4, 6)",
      iconEmoji: "👑",
      shapeSides: 6,
      shapeFamilyName: "Master Tier",
      description:
          "The ultimate OCD harmony! Fit Circle (1), Triangle (3), Square (4), and Hexagon (6) together into one master geometric bento box.",
      targetRequirement: "Align all 4 geometric sweets with ≤ 0.100% micro-precision!",
      tip: "Check each piece's center motif to ensure zero tilt across all shapes.",
      items: [
        PlacableItem(
          id: "master_circle",
          title: "Circle (1)",
          category: ItemCategory.geometricShape,
          shapeSides: 1,
          centerGraphic: "🐱",
          size: const Size(78, 78),
          primaryColor: const Color(0xFFFF85A1),
          secondaryColor: const Color(0xFFFFF0F3),
          label: "🐱",
          orderIndex: 0,
          position: const Offset(235, 360), // In staging tray, scrambled away from slots
          rotationDegrees: 20.0, // Clockwise < 90°
          targetPosition: const Offset(110, 145),
          targetRotationDegrees: 0.0,
        ),
        PlacableItem(
          id: "master_tri",
          title: "Triangle (3)",
          category: ItemCategory.geometricShape,
          shapeSides: 3,
          centerGraphic: "🍙",
          size: const Size(78, 78),
          primaryColor: const Color(0xFF06D6A0),
          secondaryColor: const Color(0xFFE8FAF5),
          label: "🍙",
          orderIndex: 1,
          position: const Offset(55, 360), // In staging tray, scrambled away from slots
          rotationDegrees: 30.0, // Clockwise < 90°
          targetPosition: const Offset(270, 145),
          targetRotationDegrees: 0.0,
        ),
        PlacableItem(
          id: "master_square",
          title: "Square (4)",
          category: ItemCategory.geometricShape,
          shapeSides: 4,
          centerGraphic: "🐻",
          size: const Size(78, 78),
          primaryColor: const Color(0xFFFFD166),
          secondaryColor: const Color(0xFFFFFBEA),
          label: "🐻",
          orderIndex: 2,
          position: const Offset(325, 360), // In staging tray, scrambled away from slots
          rotationDegrees: 18.0, // Clockwise < 90°
          targetPosition: const Offset(110, 275),
          targetRotationDegrees: 0.0,
        ),
        PlacableItem(
          id: "master_hex",
          title: "Hexagon (6)",
          category: ItemCategory.geometricShape,
          shapeSides: 6,
          centerGraphic: "🍯",
          size: const Size(78, 78),
          primaryColor: const Color(0xFFB392F0),
          secondaryColor: const Color(0xFFF7F3FF),
          label: "🍯",
          orderIndex: 3,
          position: const Offset(145, 360), // In staging tray, scrambled away from slots
          rotationDegrees: 26.0, // Clockwise < 90°
          targetPosition: const Offset(270, 275),
          targetRotationDegrees: 0.0,
        ),
      ],
    );
  }
}
