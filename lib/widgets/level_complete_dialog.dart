import 'package:flutter/material.dart';
import '../services/haptics_manager.dart';
import '../services/audio_manager.dart';

class LevelCompleteDialog extends StatelessWidget {
  final int levelId;
  final String levelTitle;
  final double finalDeviationPercent;
  final int microAdjustmentsCount;
  final Duration elapsedTime;
  final VoidCallback onNextLevel;
  final VoidCallback onReplay;
  final VoidCallback onSelectLevel;

  const LevelCompleteDialog({
    super.key,
    required this.levelId,
    required this.levelTitle,
    required this.finalDeviationPercent,
    required this.microAdjustmentsCount,
    required this.elapsedTime,
    required this.onNextLevel,
    required this.onReplay,
    required this.onSelectLevel,
  });

  String _getPrecisionRank() {
    if (finalDeviationPercent <= 0.020) return "PURE SWEETNESS ⭐⭐⭐";
    if (finalDeviationPercent <= 0.050) return "SUGAR PERFECTION ⭐⭐";
    return "CANDY HARMONY ⭐";
  }

  @override
  Widget build(BuildContext context) {
    final rank = _getPrecisionRank();
    final timeStr =
        "${elapsedTime.inMinutes.toString().padLeft(2, '0')}:${(elapsedTime.inSeconds % 60).toString().padLeft(2, '0')}";

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF9F6),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: const Color(0xFFFF85A1), width: 3),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFFF70A6).withValues(alpha: 0.35),
              blurRadius: 30,
              spreadRadius: 4,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Certified badge icon
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFFF85A1), Color(0xFFFFD166)],
                ),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFFF85A1).withValues(alpha: 0.4),
                    blurRadius: 12,
                  ),
                ],
              ),
              child: const Center(
                child: Text("🍬", style: TextStyle(fontSize: 40)),
              ),
            ),

            const SizedBox(height: 14),

            const Text(
              "SWEET PERFECTION!",
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.5,
                color: Color(0xFFFF0055),
              ),
            ),

            const SizedBox(height: 4),

            Text(
              levelTitle,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: Color(0xFF2E2028),
              ),
            ),

            const SizedBox(height: 16),

            // Telemetry Box
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFFFCCD5), width: 1.5),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        "HARMONY SCORE:",
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF8A6B75)),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            finalDeviationPercent <= 0.020
                                ? "💖💖💖💖💖"
                                : (finalDeviationPercent <= 0.050 ? "💖💖💖💖✨" : "💖💖💖💖🌸"),
                            style: const TextStyle(fontSize: 14),
                          ),
                          Text(
                            finalDeviationPercent <= 0.020
                                ? "FLAWLESS ✨"
                                : (finalDeviationPercent <= 0.050 ? "PURE SWEET ⭐" : "HARMONY 🍬"),
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF06D6A0),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const Divider(color: Color(0xFFFFE6EC), height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        "RANK:",
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF8A6B75)),
                      ),
                      Text(
                        rank,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFFFF70A6),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        "MICRO-NUDGES:",
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF8A6B75)),
                      ),
                      Text(
                        "$microAdjustmentsCount actions",
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF2E2028)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        "TIME TAKEN:",
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF8A6B75)),
                      ),
                      Text(
                        timeStr,
                        style: const TextStyle(
                          fontSize: 12,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF2E2028),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // Action Buttons
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      HapticsManager().tickNudge();
                      AudioManager().playClick();
                      onReplay();
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF8A6B75),
                      side: const BorderSide(color: Color(0xFFFFCCD5), width: 1.5),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text("REPLAY", style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () {
                      HapticsManager().tickNudge();
                      AudioManager().playClick();
                      onNextLevel();
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF06D6A0),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      elevation: 4,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text(
                      "NEXT LEVEL 🍬",
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () {
                HapticsManager().tickNudge();
                onSelectLevel();
              },
              child: const Text(
                "Back to Sweet Map",
                style: TextStyle(color: Color(0xFF8A6B75), fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
