import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/game_item.dart';
import '../models/level_config.dart';
import 'game_screen.dart';

class SandboxScreen extends StatefulWidget {
  const SandboxScreen({super.key});

  @override
  State<SandboxScreen> createState() => _SandboxScreenState();
}

class _SandboxScreenState extends State<SandboxScreen> {
  double _tolerance = 0.100;
  int _itemCount = 4;
  ItemCategory _theme = ItemCategory.pictureFrame;

  LevelConfig _generateCustomLevel() {
    final rand = math.Random();
    final items = <PlacableItem>[];

    final colors = [
      const Color(0xFFFF85A1), // Pink
      const Color(0xFF70B6FF), // Sky blue
      const Color(0xFF06D6A0), // Mint
      const Color(0xFFB392F0), // Lilac
      const Color(0xFFFFD166), // Butter
      const Color(0xFFFF9E79), // Peach
      const Color(0xFFFF70A6), // Strawberry
      const Color(0xFFCCA8FF), // Lavender
    ];

    final emojis = ["🐱", "🐰", "🐻", "🌸", "🧁", "🍓", "⭐", "🎀"];

    for (int i = 0; i < _itemCount; i++) {
      final col = i % 2;
      final row = i ~/ 2;

      final targetX = 120.0 + (col * 140.0);
      final targetY = 130.0 + (row * 120.0);

      final offsetX = (rand.nextDouble() * 60.0 - 30.0);
      final offsetY = (rand.nextDouble() * 60.0 - 30.0);
      final messyAngle = (rand.nextDouble() * 30.0 - 15.0);

      items.add(
        PlacableItem(
          id: "sandbox_item_$i",
          title: "Sweetie ${i + 1}",
          category: _theme,
          size: const Size(80, 80),
          primaryColor: colors[i % colors.length],
          secondaryColor: Colors.white,
          label: emojis[i % emojis.length],
          orderIndex: i,
          position: Offset(targetX + offsetX, targetY + offsetY),
          rotationDegrees: messyAngle,
          targetPosition: Offset(targetX, targetY),
          targetRotationDegrees: 0.0,
        ),
      );
    }

    return LevelConfig(
      id: 999,
      title: "Sweet Sandbox",
      subtitle: "Tolerance: ${_tolerance.toStringAsFixed(3)}%",
      iconEmoji: "🧁",
      description: "Custom sweet challenge calibrated to ${_tolerance.toStringAsFixed(3)}%! Zero margin for error.",
      targetRequirement: "Align all $_itemCount sweet elements with ≤ ${_tolerance.toStringAsFixed(3)}% error.",
      tip: "Turn Cues OFF to test your pure hardcore precision visual skill!",
      toleranceThresholdPercent: _tolerance,
      items: items,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFFDF9),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFFF9F5),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, size: 18, color: Color(0xFF4A343D)),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(
          "SWEET SANDBOX CALIBRATOR",
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.8,
            color: Color(0xFF2E2028),
          ),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "PRECISION TOLERANCE THRESHOLD",
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.0,
                  color: Color(0xFFFF5D8F),
                ),
              ),
              const SizedBox(height: 10),

              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _toleranceChip("0.500% (Sweet)", 0.500),
                  _toleranceChip("0.100% (Strict)", 0.100),
                  _toleranceChip("0.050% (Surgical)", 0.050),
                  _toleranceChip("0.010% (Insane)", 0.010),
                ],
              ),

              const SizedBox(height: 24),

              const Text(
                "OBJECT COUNT",
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.0,
                  color: Color(0xFFFF5D8F),
                ),
              ),
              const SizedBox(height: 8),

              Row(
                children: [3, 4, 6].map((count) {
                  final isSel = _itemCount == count;
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: InkWell(
                        onTap: () => setState(() => _itemCount = count),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          decoration: BoxDecoration(
                            color: isSel ? const Color(0xFFFF70A6) : Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isSel ? const Color(0xFFFF5D8F) : const Color(0xFFFFCCD5),
                              width: 1.5,
                            ),
                          ),
                          child: Center(
                            child: Text(
                              "$count Items",
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: isSel ? FontWeight.bold : FontWeight.w600,
                                color: isSel ? Colors.white : const Color(0xFF4A343D),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),

              const SizedBox(height: 24),

              const Text(
                "OBJECT THEME",
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.0,
                  color: Color(0xFFFF5D8F),
                ),
              ),
              const SizedBox(height: 8),

              Row(
                children: [
                  _themeChip("🐱 Pastel Kitties", ItemCategory.pictureFrame),
                  const SizedBox(width: 8),
                  _themeChip("🧁 Sweet Macarons", ItemCategory.bentoBlock),
                  const SizedBox(width: 8),
                  _themeChip("🍬 Gummy Sweets", ItemCategory.circuitCable),
                ],
              ),

              const Spacer(),

              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    final level = _generateCustomLevel();
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => GameScreen(initialLevel: level),
                      ),
                    );
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF06D6A0),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    elevation: 4,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: const Text(
                    "GENERATE CUTE MESS & PLAY 💖",
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _toleranceChip(String label, double val) {
    final isSel = (_tolerance - val).abs() < 0.001;
    return InkWell(
      onTap: () => setState(() => _tolerance = val),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: isSel ? const Color(0xFFFF70A6) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSel ? const Color(0xFFFF5D8F) : const Color(0xFFFFCCD5),
            width: 1.5,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: isSel ? FontWeight.bold : FontWeight.w600,
            color: isSel ? Colors.white : const Color(0xFF4A343D),
          ),
        ),
      ),
    );
  }

  Widget _themeChip(String label, ItemCategory cat) {
    final isSel = _theme == cat;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _theme = cat),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: isSel ? const Color(0xFFFF70A6) : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSel ? const Color(0xFFFF5D8F) : const Color(0xFFFFCCD5),
              width: 1.5,
            ),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isSel ? FontWeight.bold : FontWeight.w600,
                color: isSel ? Colors.white : const Color(0xFF4A343D),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
