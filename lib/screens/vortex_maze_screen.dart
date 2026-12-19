// Vortex Maze: Concentric Rotating Dial Maze
// Connect a chain of area-preserving blobs from the Outer Rim to the Center Vortex.
// The middle ring periodically rotates Counter-Clockwise (CCW), shifting passage gates!

import 'dart:math';
import 'package:flutter/material.dart';
import '../services/audio_manager.dart';
import '../services/haptics_manager.dart';
import '../services/storage_manager.dart';

const int kSectors = 8; // 8 angular sectors: 0..7 (each 45 degrees)
const int kRings = 3;   // Ring 2 = Outer Rim, Ring 1 = Middle Rotating Dial, Ring 0 = Inner Core

// Palette for vortex elements
const kRingColors = [
  Color(0xFF2A2D45), // Inner Core wall
  Color(0xFF383358), // Middle Dial wall
  Color(0xFF242738), // Outer Rim wall
];

const kVortexColors = [
  Color(0xFFFF0055), // Strawberry Coral
  Color(0xFFF2A93B), // Honey Orange
  Color(0xFF06D6A0), // Emerald Glow
  Color(0xFF4DA3FF), // Cyan Energy
  Color(0xFFB07CFF), // Lavender Pulse
];

/// A shape-shifting blob with a FIXED AREA (e.g., 2, 4, 6)
/// that can span angular sectors (along a ring) or radial layers (bridging rings).
class VortexBlob {
  final int area; // Total cells occupied (fixed area)
  final int colorIndex;
  // Forms: (angularSpan, radialSpan) where angularSpan * radialSpan == area
  // e.g., Area 4: (4, 1) = 4 sectors wide arc; (2, 2) = 2 sectors x 2 rings; (1, 4) = 4 rings deep beam
  final List<(int, int)> forms;
  int formIndex;

  VortexBlob._(this.area, this.colorIndex, this.forms, this.formIndex);

  factory VortexBlob.random(Random rng) {
    const areas = [2, 3, 4, 4, 6];
    final a = areas[rng.nextInt(areas.length)];
    final validForms = <(int, int)>[];
    for (var w = 1; w <= 4; w++) {
      if (a % w == 0 && (a ~/ w) <= 3) {
        validForms.add((w, a ~/ w));
      }
    }
    // Fallback if none found
    if (validForms.isEmpty) validForms.add((2, 1));
    return VortexBlob._(
      a,
      rng.nextInt(kVortexColors.length),
      validForms,
      rng.nextInt(validForms.length),
    );
  }

  (int, int) get dims => forms[formIndex]; // (angularSpan, radialSpan)
  int get angularSpan => forms[formIndex].$1;
  int get radialSpan => forms[formIndex].$2;

  void wider() {
    // Increase angular span (spread along the ring arc)
    if (formIndex < forms.length - 1) {
      formIndex++;
    } else {
      formIndex = 0; // Wrap around
    }
  }

  void taller() {
    // Increase radial span (bridge deeper into inward rings)
    if (formIndex > 0) {
      formIndex--;
    } else {
      formIndex = forms.length - 1; // Wrap around
    }
  }

  void rotate() {
    final cur = dims;
    final revIdx = forms.indexOf((cur.$2, cur.$1));
    if (revIdx >= 0) {
      formIndex = revIdx;
    } else {
      wider(); // If exact transpose doesn't exist, step to next
    }
  }
}

/// Placed blob on the vortex board
class PlacedBlob {
  final int ring;        // Inward anchor ring (0 = core, 1 = mid, 2 = outer)
  final int sector;      // Starting sector (0..7)
  final int angularSpan; // How many sectors it spans along the ring
  final int radialSpan;  // How many rings it spans radially toward the core
  final int colorIndex;

  PlacedBlob({
    required this.ring,
    required this.sector,
    required this.angularSpan,
    required this.radialSpan,
    required this.colorIndex,
  });

  bool covers(int r, int s) {
    // Radial check: spans from ring down to ring - radialSpan + 1
    final minR = ring - radialSpan + 1;
    if (r > ring || r < minR) return false;

    // Angular check: spans across angularSpan sectors modulo 8
    for (var offset = 0; offset < angularSpan; offset++) {
      if ((sector + offset) % kSectors == s) return true;
    }
    return false;
  }
}

class VortexMazeScreen extends StatefulWidget {
  const VortexMazeScreen({super.key});

  @override
  State<VortexMazeScreen> createState() => _VortexMazeScreenState();
}

class _VortexMazeScreenState extends State<VortexMazeScreen>
    with SingleTickerProviderStateMixin {
  final _audio = AudioManager();
  final _haptics = HapticsManager();
  final _storage = StorageManager();
  final _rng = Random();

  late AnimationController _turnController;
  late Animation<double> _turnAnimation;

  // Board state
  // Ring 1 (Middle Dial) CCW offset in steps of 45 degrees (0..7)
  int dialOffset = 0;
  int rotationTurnCount = 0;
  final int rotationCadence = 3; // Rotates CCW every 3 blob placements

  // Gates: Openings that allow entering inward rings
  // Outer->Mid gate at sector 0; Mid->Core gate on dial at sector 3
  // Placed blobs
  final List<PlacedBlob> placedBlobs = [];

  // Blob queue
  late List<VortexBlob> blobQueue;
  int selectedQueueIndex = 0;

  // Game tracking
  int score = 0;
  int bestScore = 0;
  int moves = 0;
  bool reachedCenter = false;
  String statusMessage = "Bridge from Outer Rim to Center!";

  @override
  void initState() {
    super.initState();
    bestScore = _storage.getVortexHighScore();
    _turnController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _turnAnimation = CurvedAnimation(parent: _turnController, curve: Curves.easeInOutBack);
    _resetGame();
  }

  @override
  void dispose() {
    _turnController.dispose();
    super.dispose();
  }

  void _resetGame() {
    setState(() {
      dialOffset = 0;
      rotationTurnCount = 0;
      placedBlobs.clear();
      moves = 0;
      score = 0;
      reachedCenter = false;
      statusMessage = "Bridge from Outer Rim to Center!";
      blobQueue = List.generate(3, (_) => VortexBlob.random(_rng));
      selectedQueueIndex = 0;
    });
  }

  void _triggerCCWRotation() {
    final nextOffset = (dialOffset + 1) % kSectors;

    _audio.playSnap();
    _haptics.firmAlignmentClick();

    _turnController.forward(from: 0.0).then((_) {
      if (mounted) {
        setState(() {
          dialOffset = nextOffset;
        });
        _checkCenterConnection();
      }
    });
  }

  bool _canPlace(int ring, int sector, VortexBlob blob) {
    final d = blob.dims;
    // Radial span cannot exceed inward core (min ring >= 0)
    if (ring - d.$2 + 1 < 0) return false;

    // Check collision with already placed blobs
    for (var r = ring - d.$2 + 1; r <= ring; r++) {
      for (var a = 0; a < d.$1; a++) {
        final sec = (sector + a) % kSectors;
        for (final p in placedBlobs) {
          if (p.covers(r, sec)) return false;
        }
      }
    }
    return true;
  }

  void _placeBlobAt(int ring, int sector) {
    if (reachedCenter) return;
    final blob = blobQueue[selectedQueueIndex];

    if (!_canPlace(ring, sector, blob)) {
      setState(() => statusMessage = "Overlap! Choose an open sector.");
      _audio.playClick();
      _haptics.deviationWarning();
      return;
    }

    setState(() {
      placedBlobs.add(PlacedBlob(
        ring: ring,
        sector: sector,
        angularSpan: blob.angularSpan,
        radialSpan: blob.radialSpan,
        colorIndex: blob.colorIndex,
      ));

      moves++;
      score += blob.area * 10;
      rotationTurnCount++;

      // Refill used queue slot
      blobQueue[selectedQueueIndex] = VortexBlob.random(_rng);

      // Check win condition
      _checkCenterConnection();

      // Check CCW dial rotation trigger
      if (rotationTurnCount >= rotationCadence && !reachedCenter) {
        rotationTurnCount = 0;
        statusMessage = "🌀 Middle Dial rotated CCW!";
        _triggerCCWRotation();
      } else {
        final turnsLeft = rotationCadence - rotationTurnCount;
        statusMessage = "Placed! Dial turns CCW in $turnsLeft move${turnsLeft == 1 ? '' : 's'}.";
        _audio.playSnap();
        _haptics.gridSnapTick();
      }
    });
  }

  void _checkCenterConnection() {
    // Check if there is any blob reaching Core (Ring 0) and any blob touching Rim (Ring 2)
    final touchesOuter = placedBlobs.any((b) => b.covers(2, 0) || b.covers(2, 1) || b.covers(2, 7));
    final touchesCore = placedBlobs.any((b) => b.covers(0, 0) || b.covers(0, 1) || b.covers(0, 2) || b.covers(0, 3));

    if (touchesOuter && touchesCore) {
      reachedCenter = true;
      score += 500;
      if (score > bestScore) {
        bestScore = score;
        _storage.saveVortexHighScore(bestScore);
      }
      statusMessage = "🌟 VORTEX CONVERGENCE ACHIEVED!";
      _audio.playSuccess();
      _haptics.levelMasteredRhythm();
    }
  }

  void _modifyBlob(void Function(VortexBlob) fn) {
    setState(() {
      fn(blobQueue[selectedQueueIndex]);
    });
    _audio.playClick();
    _haptics.tickNudge();
  }

  @override
  Widget build(BuildContext context) {
    final activeBlob = blobQueue[selectedQueueIndex];

    return Scaffold(
      backgroundColor: const Color(0xFF13151F),
      appBar: AppBar(
        backgroundColor: const Color(0xFF13151F),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white, size: 20),
          onPressed: () {
            _audio.playClick();
            _haptics.tickNudge();
            Navigator.of(context).pop();
          },
        ),
        title: const Column(
          children: [
            Text(
              "VORTEX MAZE",
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.2,
                color: Color(0xFF06D6A0),
              ),
            ),
            Text(
              "Concentric CCW Rotating Rings",
              style: TextStyle(fontSize: 10, color: Colors.white60, fontWeight: FontWeight.w500),
            ),
          ],
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Colors.white70),
            tooltip: "Reset Maze",
            onPressed: () {
              _audio.playClick();
              _haptics.tickNudge();
              _resetGame();
            },
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(builder: (context, c) {
          final dialSide = min(c.maxWidth - 24, min(c.maxHeight - 250, 360.0));

          return Center(
            child: SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Header Status Banner
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1D2132),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                "SCORE",
                                style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: Colors.white54),
                              ),
                              Text(
                                "$score",
                                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Colors.white),
                              ),
                            ],
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFF262A3E),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFF06D6A0).withValues(alpha: 0.5)),
                            ),
                            child: Row(
                              children: [
                                const Text("🌀 CCW Turn: ", style: TextStyle(fontSize: 11, color: Colors.white70)),
                                Text(
                                  "${rotationCadence - rotationTurnCount} moves",
                                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Color(0xFF06D6A0)),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              const Text(
                                "BEST",
                                style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: Colors.white54),
                              ),
                              Text(
                                "$bestScore",
                                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Color(0xFF06D6A0)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),

                    // Status Text
                    Text(
                      statusMessage,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: reachedCenter ? const Color(0xFF06D6A0) : Colors.white70,
                      ),
                    ),
                    const SizedBox(height: 8),

                    // Concentric Dial Canvas
                    GestureDetector(
                      onTapUp: (details) {
                        final center = Offset(dialSide / 2, dialSide / 2);
                        final touch = details.localPosition;
                        final delta = touch - center;
                        final dist = delta.distance;
                        final maxR = dialSide / 2;

                        if (dist > maxR) return;

                        // Identify ring (0=core, 1=mid, 2=outer)
                        int ring;
                        if (dist < maxR * 0.35) {
                          ring = 0; // Core
                        } else if (dist < maxR * 0.70) {
                          ring = 1; // Mid Dial
                        } else {
                          ring = 2; // Outer Rim
                        }

                        // Identify sector (0..7)
                        var angle = atan2(delta.dy, delta.dx); // -pi..pi
                        if (angle < 0) angle += 2 * pi;
                        final sector = (angle / (2 * pi / kSectors)).floor() % kSectors;

                        _placeBlobAt(ring, sector);
                      },
                      child: AnimatedBuilder(
                        animation: _turnController,
                        builder: (context, _) {
                          return CustomPaint(
                            size: Size(dialSide, dialSide),
                            painter: VortexDialPainter(
                              dialOffset: dialOffset,
                              turnProgress: _turnAnimation.value,
                              placedBlobs: placedBlobs,
                              previewBlob: activeBlob,
                              hasWon: reachedCenter,
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Blob Queue Selection Tray
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        for (var i = 0; i < 3; i++)
                          _buildBlobQueueSlot(i, blobQueue[i], i == selectedQueueIndex),
                      ],
                    ),
                    const SizedBox(height: 8),

                    // Reshape Buttons: Taller, Rotate, Wider
                    Row(
                      children: [
                        Expanded(
                          child: _buildActionButton(
                            icon: Icons.unfold_more_rounded,
                            label: "Radial (Inward)",
                            tooltip: "Stretch blob inward toward center rings",
                            onPressed: () => _modifyBlob((b) => b.taller()),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _buildActionButton(
                            icon: Icons.rotate_right_rounded,
                            label: "Rotate",
                            tooltip: "Rotate shape dimensions",
                            onPressed: () => _modifyBlob((b) => b.rotate()),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _buildActionButton(
                            icon: Icons.sync_alt_rounded,
                            label: "Arc (Wider)",
                            tooltip: "Stretch blob along the ring arc",
                            onPressed: () => _modifyBlob((b) => b.wider()),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildBlobQueueSlot(int index, VortexBlob blob, bool isSelected) {
    final d = blob.dims;
    return GestureDetector(
      onTap: () {
        setState(() => selectedQueueIndex = index);
        _audio.playClick();
        _haptics.tickNudge();
      },
      child: Container(
        width: 96,
        height: 72,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFF1D2232),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected ? const Color(0xFF06D6A0) : Colors.white12,
            width: isSelected ? 2 : 1,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: const Color(0xFF06D6A0).withValues(alpha: 0.3),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              decoration: BoxDecoration(
                color: kVortexColors[blob.colorIndex].withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                "${d.$1} Arc × ${d.$2} Ring",
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  color: kVortexColors[blob.colorIndex],
                ),
              ),
            ),
            const SizedBox(height: 3),
            Text(
              "Area: ${blob.area}c",
              style: const TextStyle(fontSize: 10, color: Colors.white60, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionButton({
    required IconData icon,
    required String label,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return Tooltip(
      message: tooltip,
      child: FilledButton.tonalIcon(
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFF1D2232),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        onPressed: onPressed,
        icon: Icon(icon, size: 16, color: const Color(0xFF06D6A0)),
        label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 11)),
      ),
    );
  }
}

/// Custom painter for rendering concentric rings, gates, and placed blobs
class VortexDialPainter extends CustomPainter {
  final int dialOffset;
  final double turnProgress;
  final List<PlacedBlob> placedBlobs;
  final VortexBlob previewBlob;
  final bool hasWon;

  VortexDialPainter({
    required this.dialOffset,
    required this.turnProgress,
    required this.placedBlobs,
    required this.previewBlob,
    required this.hasWon,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = size.width / 2;
    final rCore = maxR * 0.35;
    final rMid = maxR * 0.70;
    final rOuter = maxR * 0.98;

    // Draw background outer disc
    canvas.drawCircle(center, rOuter, Paint()..color = const Color(0xFF161926));

    // Draw ring bands
    final ringRadii = [rCore, rMid, rOuter];
    final prevRadii = [0.0, rCore, rMid];

    // Paint ring backgrounds
    for (var r = 0; r < 3; r++) {
      final paint = Paint()
        ..color = kRingColors[r]
        ..style = PaintingStyle.fill;
      canvas.drawCircle(center, ringRadii[r], paint);
    }

    // Paint CCW rotation indicator and gear notches on Middle Ring
    final dialAngle = (dialOffset + turnProgress) * (2 * pi / kSectors);
    final dialPaint = Paint()
      ..color = const Color(0xFF4A4470)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    final rDial = (rCore + rMid) / 2;
    canvas.drawCircle(center, rDial, dialPaint);

    // Draw dynamic CCW tick marks pointing inward/outward along middle dial
    final notchPaint = Paint()
      ..color = const Color(0xFF06D6A0).withValues(alpha: 0.5)
      ..strokeWidth = 2.0;
    for (var i = 0; i < kSectors; i++) {
      final a = dialAngle + i * (2 * pi / kSectors);
      final p1 = center + Offset(cos(a) * (rDial - 4), sin(a) * (rDial - 4));
      final p2 = center + Offset(cos(a) * (rDial + 4), sin(a) * (rDial + 4));
      canvas.drawLine(p1, p2, notchPaint);
    }

    // Paint sector divider lines
    final linePaint = Paint()
      ..color = Colors.white10
      ..strokeWidth = 1.0;
    for (var s = 0; s < kSectors; s++) {
      final angle = s * (2 * pi / kSectors);
      final pStart = center + Offset(cos(angle) * rCore, sin(angle) * rCore);
      final pEnd = center + Offset(cos(angle) * rOuter, sin(angle) * rOuter);
      canvas.drawLine(pStart, pEnd, linePaint);
    }

    // Paint Core Goal Vortex
    final corePaint = Paint()
      ..color = hasWon ? const Color(0xFF06D6A0) : const Color(0xFFFF0055).withValues(alpha: 0.8)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, rCore * 0.6, corePaint);

    final coreGlow = Paint()
      ..color = (hasWon ? const Color(0xFF06D6A0) : const Color(0xFFFF0055)).withValues(alpha: 0.3)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);
    canvas.drawCircle(center, rCore * 0.75, coreGlow);

    // Core Icon
    final textPainter = TextPainter(
      text: TextSpan(
        text: hasWon ? "✨" : "🎯",
        style: TextStyle(fontSize: rCore * 0.4),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    textPainter.paint(
      canvas,
      center - Offset(textPainter.width / 2, textPainter.height / 2),
    );

    // Paint placed blobs
    for (final blob in placedBlobs) {
      _paintBlob(canvas, center, ringRadii, prevRadii, blob);
    }

    // Draw Ring Dividers
    final borderPaint = Paint()
      ..color = Colors.white24
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawCircle(center, rCore, borderPaint);
    canvas.drawCircle(center, rMid, borderPaint);
    canvas.drawCircle(center, rOuter, borderPaint);
  }

  void _paintBlob(
    Canvas canvas,
    Offset center,
    List<double> outerR,
    List<double> innerR,
    PlacedBlob blob,
  ) {
    final startAngle = blob.sector * (2 * pi / kSectors);
    final sweepAngle = blob.angularSpan * (2 * pi / kSectors);

    final maxRingIdx = blob.ring;
    final minRingIdx = blob.ring - blob.radialSpan + 1;

    final ro = outerR[maxRingIdx] - 2;
    final ri = innerR[minRingIdx] + 2;

    final path = Path();
    path.arcTo(
      Rect.fromCircle(center: center, radius: ro),
      startAngle,
      sweepAngle,
      false,
    );
    path.arcTo(
      Rect.fromCircle(center: center, radius: ri),
      startAngle + sweepAngle,
      -sweepAngle,
      false,
    );
    path.close();

    final blobColor = kVortexColors[blob.colorIndex];
    canvas.drawPath(path, Paint()..color = blobColor.withValues(alpha: 0.85));
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white70
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(covariant VortexDialPainter old) => true;
}
