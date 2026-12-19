import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/level_config.dart';
import '../services/haptics_manager.dart';
import '../services/audio_manager.dart';
import '../services/storage_manager.dart';
import '../widgets/precision_canvas.dart';
import '../widgets/vernier_console.dart';
import '../widgets/deviation_hud.dart';
import '../widgets/magnifier_loupe.dart';
import '../widgets/level_complete_dialog.dart';

class GameScreen extends StatefulWidget {
  final LevelConfig initialLevel;

  const GameScreen({
    super.key,
    required this.initialLevel,
  });

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  late LevelConfig _currentLevel;
  int _selectedItemIndex = 0;
  bool _showGhostGuides = true;
  bool _showLaserLevel = true;
  bool _showMagnifier = false;
  bool _showAssistCues = false; // Pro Mode by default!
  bool _pawsAssistActive = false; // Frustration relief cues
  int _remainingSeals = 3; // 3-Strike rule for Pro Mode!
  bool _isCanvasInteracting = false; // Locks canvas motion during drag/touch
  int _microNudgesCount = 0;
  bool _isSidePanelOpen = true; // Collapsible studio dock on desktop
  bool _isMobileControlsOpen = false; // Full fine-controls drawer on mobile
  bool _isZoomedIn = false; // 2.2x Quick Zoom for Fat Thumb precision!
  double _nudgeStep = 1.0; // 1.0px or 0.1px micro-stepping

  final TransformationController _zoomController = TransformationController();
  final ScrollController _sideScrollController = ScrollController();

  // Settings & Scalability ("Up The Game")
  int _shapeConcurrency = 1;
  double _bounceSpeedMultiplier = 1.0;

  // Stopwatch & Timed Rush
  late DateTime _startTime;
  Timer? _tickerTimer;
  Duration _elapsed = Duration.zero;
  int? _secondsRemaining;

  // Kinetic Physics Engine
  Timer? _physicsTimer;

  final HapticsManager _haptics = HapticsManager();
  final AudioManager _audio = AudioManager();
  final StorageManager _storage = StorageManager();
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _loadLevel(widget.initialLevel);
    _audio.startBgm();
  }

  void _loadLevel(LevelConfig config) {
    _currentLevel = config.clone();
    _selectedItemIndex = 0;
    _microNudgesCount = 0;
    _pawsAssistActive = false;
    _remainingSeals = 3;
    _isCanvasInteracting = false;
    _isZoomedIn = false;
    _zoomController.value = Matrix4.identity();
    _startTime = DateTime.now();
    _elapsed = Duration.zero;

    if (config.timeLimitSeconds != null) {
      _secondsRemaining = config.timeLimitSeconds;
    } else {
      _secondsRemaining = null;
    }

    _tickerTimer?.cancel();
    _tickerTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() {
          _elapsed = DateTime.now().difference(_startTime);
          if (_secondsRemaining != null) {
            if (_secondsRemaining! > 0) {
              _secondsRemaining = _secondsRemaining! - 1;
              if (_secondsRemaining! <= 10) {
                _audio.playClick();
                _haptics.tickNudge();
              }
            } else {
              _onTimeExpired();
            }
          }
        });
      }
    });

    _startPhysicsLoop();
  }

  void _startPhysicsLoop() {
    _physicsTimer?.cancel();
    if (!_currentLevel.isKineticBounce) return;

    _physicsTimer = Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!mounted) return;
      bool hasMoving = false;
      const dt = 0.016;

      for (final item in _currentLevel.items) {
        if (item.isBouncing && !item.isCaptured && !item.isLocked) {
          hasMoving = true;
          final effectiveVelocity = item.velocity * _bounceSpeedMultiplier;
          var newPos = item.position + effectiveVelocity * dt;

          final halfW = item.size.width / 2;
          final halfH = item.size.height / 2;
          final canvasW = _currentLevel.canvasSize.width;
          final canvasH = _currentLevel.canvasSize.height;

          double vx = item.velocity.dx;
          double vy = item.velocity.dy;

          if (newPos.dx - halfW <= 12) {
            newPos = Offset(12 + halfW, newPos.dy);
            vx = vx.abs();
          } else if (newPos.dx + halfW >= canvasW - 12) {
            newPos = Offset(canvasW - 12 - halfW, newPos.dy);
            vx = -vx.abs();
          }

          if (newPos.dy - halfH <= 24) {
            newPos = Offset(newPos.dx, 24 + halfH);
            vy = vy.abs();
          } else if (newPos.dy + halfH >= canvasH - 24) {
            newPos = Offset(newPos.dx, canvasH - 24 - halfH);
            vy = -vy.abs();
          }

          item.position = newPos;
          item.velocity = Offset(vx, vy);
        }
      }

      if (hasMoving) {
        setState(() {});
      }
    });
  }

  void _onTimeExpired() {
    _tickerTimer?.cancel();
    _physicsTimer?.cancel();
    _haptics.deviationWarning();
    _audio.playClick();

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFFFF9F5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Text("⏰", style: TextStyle(fontSize: 24)),
            SizedBox(width: 8),
            Text("Rush Timer Expired!", style: TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF2E2028))),
          ],
        ),
        content: const Text(
          "The timer reached 0s before alignment was sealed. Don't worry, breathe and try again!",
          style: TextStyle(color: Color(0xFF5A444D)),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.pop(context);
            },
            child: const Text("Back to Map", style: TextStyle(color: Color(0xFF8A6B75))),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              _loadLevel(_currentLevel);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFF70A6),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text("Try Again 💖", style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _toggleQuickZoom() {
    _haptics.tickNudge();
    setState(() {
      if (!_isZoomedIn) {
        final item = _currentLevel.items[_selectedItemIndex];
        final canvasSize = _currentLevel.canvasSize;
        final targetCenter = item.targetPosition;

        final matrix = Matrix4.identity()
          ..translateByDouble(canvasSize.width / 2, canvasSize.height / 2, 0.0, 1.0)
          ..scaleByDouble(2.2, 2.2, 1.0, 1.0)
          ..translateByDouble(-targetCenter.dx, -targetCenter.dy, 0.0, 1.0);
        _zoomController.value = matrix;
        _isZoomedIn = true;
      } else {
        _zoomController.value = Matrix4.identity();
        _isZoomedIn = false;
      }
    });
  }

  @override
  void dispose() {
    _tickerTimer?.cancel();
    _physicsTimer?.cancel();
    _focusNode.dispose();
    _zoomController.dispose();
    _sideScrollController.dispose();
    super.dispose();
  }

  void _onItemPositionNudged(Offset delta) {
    _haptics.tickNudge();
    _audio.playClick();
    setState(() {
      _microNudgesCount++;
      final item = _currentLevel.items[_selectedItemIndex];
      final newX = double.parse((item.position.dx + delta.dx).toStringAsFixed(3));
      final newY = double.parse((item.position.dy + delta.dy).toStringAsFixed(3));
      item.position = Offset(newX, newY);
    });
    _checkItemPerfection();
  }

  void _onItemRotationNudged(double deltaDegrees) {
    _haptics.tickNudge();
    _audio.playClick();
    setState(() {
      _microNudgesCount++;
      final item = _currentLevel.items[_selectedItemIndex];
      item.rotationDegrees = (item.rotationDegrees + deltaDegrees) % 360.0;
      if (item.rotationDegrees < 0) item.rotationDegrees += 360.0;
      item.rotationDegrees = double.parse(item.rotationDegrees.toStringAsFixed(3));
    });
    _checkItemPerfection();
  }

  void _onSnapZeroAngle() {
    _haptics.tickNudge();
    _audio.playSnap();
    setState(() {
      _microNudgesCount++;
      final item = _currentLevel.items[_selectedItemIndex];
      item.rotationDegrees = 0.0;
    });
    _checkItemPerfection();
  }

  void _onSnapRightAngle() {
    _haptics.tickNudge();
    _audio.playSnap();
    setState(() {
      _microNudgesCount++;
      final item = _currentLevel.items[_selectedItemIndex];
      item.rotationDegrees = (item.rotationDegrees / 90.0).roundToDouble() * 90.0 % 360.0;
    });
    _checkItemPerfection();
  }

  void _onSnapGrid() {
    _haptics.tickNudge();
    _audio.playSnap();
    setState(() {
      _microNudgesCount++;
      final item = _currentLevel.items[_selectedItemIndex];
      const gridSize = 10.0;
      final sx = (item.position.dx / gridSize).roundToDouble() * gridSize;
      final sy = (item.position.dy / gridSize).roundToDouble() * gridSize;
      item.position = Offset(sx, sy);
    });
    _checkItemPerfection();
  }

  void _onItemCanvasChanged(int index, Offset newPos, double newRot) {
    setState(() {
      _currentLevel.items[index].position = newPos;
      _currentLevel.items[index].rotationDegrees = newRot;
    });
    _checkItemPerfection();
  }

  void _checkItemPerfection() {
    if (!_showAssistCues && !_pawsAssistActive) return;
    final item = _currentLevel.items[_selectedItemIndex];
    final metrics = item.calculateDeviation();
    if (metrics.isWithinTenthPercent) {
      _haptics.itemPerfectionSnap();
    }
  }

  void _onValidateAndSeal() {
    final result = _currentLevel.evaluateLevelDeviation();
    if (result.passedStrictStandard) {
      _tickerTimer?.cancel();
      _physicsTimer?.cancel();
      _haptics.levelMasteredRhythm();
      _audio.playSuccess();
      _storage.recordCompletion(_currentLevel.id, result.maxDeviationPercent);

      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => LevelCompleteDialog(
          levelId: _currentLevel.id,
          levelTitle: _currentLevel.title,
          finalDeviationPercent: result.maxDeviationPercent,
          microAdjustmentsCount: _microNudgesCount,
          elapsedTime: _elapsed,
          onNextLevel: () {
            Navigator.of(ctx).pop();
            _advanceToNextLevel();
          },
          onReplay: () {
            Navigator.of(ctx).pop();
            setState(() {
              _loadLevel(_currentLevel);
            });
          },
          onSelectLevel: () {
            Navigator.of(ctx).pop();
            Navigator.of(context).pop();
          },
        ),
      );
    } else {
      // In Pro Mode (!showAssistCues): Consume 1 wax seal strike!
      if (!_showAssistCues) {
        setState(() {
          _remainingSeals--;
        });
        if (_remainingSeals <= 0) {
          _haptics.deviationWarning();
          _audio.playClick();
          _showAllSealsBrokenDialog();
          return;
        }
      }

      // ALWAYS CLICKABLE & RESPONSIVE: Give immediate tactile feedback & show inspection breakdown!
      _haptics.deviationWarning();
      _audio.playClick();
      _showInspectionReportModal(result);
    }
  }

  void _showAllSealsBrokenDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFFFF9F5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Text("💔", style: TextStyle(fontSize: 24)),
            SizedBox(width: 8),
            Text(
              "All 3 Seals Broken",
              style: TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF2E2028), fontSize: 16),
            ),
          ],
        ),
        content: const Text(
          "All 3 validation seals were used! Pro mode requires stillness and an exact eye. Take a breath and try again, or switch to Assist Cues to practice with laser crosshairs and magnetic detents.",
          style: TextStyle(color: Color(0xFF5A444D), fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              setState(() {
                _showAssistCues = true;
                _remainingSeals = 3;
              });
            },
            child: const Text("Practice in Cues 🌸", style: TextStyle(color: Color(0xFF06D6A0), fontWeight: FontWeight.bold)),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              setState(() {
                _loadLevel(_currentLevel);
              });
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFF70A6),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text("Try Again 💖", style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _showInspectionReportModal(LevelDeviationResult result) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFFFF9F5),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFE6EC),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.search, color: Color(0xFFFF5D8F), size: 22),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "PRO INSPECTION ✨",
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF2E2028),
                          ),
                        ),
                        Text(
                          "Visual Harmony & Fit Assessment",
                          style: TextStyle(fontSize: 11, color: Color(0xFF8A6B75)),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFF5D8F).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          !_showAssistCues
                              ? (_remainingSeals == 2 ? "❤️❤️🖤" : "❤️🖤🖤")
                              : result.harmonyHearts,
                          style: const TextStyle(fontSize: 11),
                        ),
                        Text(
                          !_showAssistCues
                              ? "$_remainingSeals/3 SEALS LEFT"
                              : result.harmonyStatusText,
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            color: Color(0xFFFF5D8F),
                            fontSize: 9.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                "Sweet Harmony requires all items to be in place. Here are gentle tips:",
                style: TextStyle(fontSize: 12, color: Color(0xFF5A444D)),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _currentLevel.items.length,
                  separatorBuilder: (context, index) => const SizedBox(height: 6),
                  itemBuilder: (context, index) {
                    final item = _currentLevel.items[index];
                    final m = item.calculateDeviation();
                    final pass = m.isWithinTenthPercent;

                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: pass ? const Color(0xFF06D6A0) : const Color(0xFFFFCCD5),
                          width: pass ? 1.5 : 1.0,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            pass ? Icons.check_circle : Icons.favorite_border,
                            color: pass ? const Color(0xFF06D6A0) : const Color(0xFFFF5D8F),
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "${item.centerGraphic ?? item.label} ${item.title}",
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF2E2028)),
                                ),
                                Text(
                                  pass ? "✓ Perfect Harmony ✨" : m.primaryDiagnosticMessage,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold,
                                    color: pass ? const Color(0xFF0F5132) : const Color(0xFFFF0055),
                                  ),
                                ),
                                if (!pass) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    m.simpleFriendlyCues,
                                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Color(0xFF8A6B75)),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                m.harmonyHearts,
                                style: const TextStyle(fontSize: 10),
                              ),
                              Text(
                                m.harmonyBadgeLabel,
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                  color: pass ? const Color(0xFF06D6A0) : const Color(0xFFFF5D8F),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        setState(() => _pawsAssistActive = true);
                        _haptics.tickNudge();
                      },
                      icon: const Text("🐾", style: TextStyle(fontSize: 14)),
                      label: Text(
                        _pawsAssistActive ? "HINTS ACTIVE" : "PAWS ASSIST ✨",
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFFF0055),
                        side: const BorderSide(color: Color(0xFFFF5D8F), width: 1.5),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(ctx),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFFF70A6),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: const Text("TWEAK & ADJUST 💖", style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
    );
  }

  void _advanceToNextLevel() {
    final allLevels = LevelRepository.getLevels(shapeConcurrency: _shapeConcurrency);
    final nextIdx = allLevels.indexWhere((l) => l.id == _currentLevel.id + 1);
    if (nextIdx != -1) {
      setState(() {
        _loadLevel(allLevels[nextIdx]);
      });
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF06D6A0),
          content: Text(
            "ALL SWEET LEVELS COMPLETED! True Master of Precision Harmony 🍬",
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      );
    }
  }

  void _handleKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return;

    double step = _nudgeStep;
    if (HardwareKeyboard.instance.isShiftPressed) {
      step = 5.0;
    } else if (HardwareKeyboard.instance.isAltPressed) {
      step = 0.05;
    }

    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      _onItemPositionNudged(Offset(0, -step));
    } else if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      _onItemPositionNudged(Offset(0, step));
    } else if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _onItemPositionNudged(Offset(-step, 0));
    } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      _onItemPositionNudged(Offset(step, 0));
    } else if (event.logicalKey == LogicalKeyboardKey.bracketLeft) {
      _onItemRotationNudged(-step);
    } else if (event.logicalKey == LogicalKeyboardKey.bracketRight) {
      _onItemRotationNudged(step);
    }
  }

  void _showGameCalibratorModal() {
    _haptics.tickNudge();
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFFFFF9F5),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 24 + MediaQuery.of(context).viewPadding.bottom),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text("🎛️", style: TextStyle(fontSize: 22)),
                      const SizedBox(width: 10),
                      const Text(
                        "CHALLENGE CALIBRATOR",
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF2E2028),
                          letterSpacing: 0.5,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.close, size: 20, color: Color(0xFF8A6B75)),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    "SHAPES CONCURRENCY (UP THE GAME):",
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFFFF0055)),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [1, 2, 3].map((count) {
                      final isSelected = _shapeConcurrency == count;
                      return Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: ChoiceChip(
                            label: Text(
                              count == 1 ? "1 Shape" : "$count Shapes",
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: isSelected ? Colors.white : const Color(0xFF5A444D),
                              ),
                            ),
                            selected: isSelected,
                            selectedColor: const Color(0xFFFF70A6),
                            backgroundColor: Colors.white,
                            onSelected: (val) {
                              if (val) {
                                setModalState(() => _shapeConcurrency = count);
                                setState(() {
                                  _shapeConcurrency = count;
                                  final reloaded = LevelRepository.getLevels(shapeConcurrency: count);
                                  _loadLevel(reloaded[_currentLevel.id - 1]);
                                });
                              }
                            },
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    "KINETIC BOUNCING VELOCITY:",
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF0077B6)),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      _speedChip("0.5x Gentle", 0.5, setModalState),
                      _speedChip("1.0x Playful", 1.0, setModalState),
                      _speedChip("1.5x Speedy", 1.5, setModalState),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    "ASSISTANCE MODE:",
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF6B21A8)),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: const Text("Pro (Visual) ✨", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          selected: !_showAssistCues,
                          selectedColor: const Color(0xFFFF5D8F),
                          backgroundColor: Colors.white,
                          onSelected: (val) {
                            if (val) {
                              setModalState(() {});
                              setState(() => _showAssistCues = false);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          label: const Text("Assist Cues 🌸", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          selected: _showAssistCues,
                          selectedColor: const Color(0xFF06D6A0),
                          backgroundColor: Colors.white,
                          onSelected: (val) {
                            if (val) {
                              setModalState(() {});
                              setState(() => _showAssistCues = true);
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _speedChip(String label, double mult, StateSetter setModalState) {
    final isSelected = (_bounceSpeedMultiplier - mult).abs() < 0.05;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: ChoiceChip(
          label: Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: isSelected ? Colors.white : const Color(0xFF5A444D),
            ),
          ),
          selected: isSelected,
          selectedColor: const Color(0xFF0096C7),
          backgroundColor: Colors.white,
          onSelected: (val) {
            if (val) {
              setModalState(() => _bounceSpeedMultiplier = mult);
              setState(() => _bounceSpeedMultiplier = mult);
            }
          },
        ),
      ),
    );
  }

  void _showHelpModal() {
    _haptics.tickNudge();
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFFFFF9F5),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.of(context).viewPadding.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(_currentLevel.iconEmoji, style: const TextStyle(fontSize: 26)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _currentLevel.title,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF2E2028),
                          ),
                        ),
                        Text(
                          _currentLevel.subtitle,
                          style: const TextStyle(fontSize: 11, color: Color(0xFF8A6B75)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                _currentLevel.description,
                style: const TextStyle(fontSize: 13, height: 1.35, color: Color(0xFF5A444D)),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFE6EC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFFB4C8)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.lightbulb, color: Color(0xFFFF0055), size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _currentLevel.tip,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF4A343D),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFFF70A6),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: const Text("GOT IT 💖", style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // Quick On-Canvas Micro-Nudge Button Helper
  Widget _buildQuickNudgeBtn({
    required Widget child,
    required VoidCallback onTap,
    Color bgColor = const Color(0xFFFFF0F5),
  }) {
    return InkWell(
      onTap: () {
        _haptics.tickNudge();
        onTap();
      },
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFFFCCD5), width: 1.0),
        ),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final devResult = _currentLevel.evaluateLevelDeviation();
    final rotStep = _nudgeStep == 0.1 ? 0.1 : 0.5;

    return KeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Scaffold(
        backgroundColor: const Color(0xFFFFFDF9), // Pastel sweet background
        appBar: AppBar(
          backgroundColor: const Color(0xFFFFF9F5),
          elevation: 0,
          titleSpacing: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new, size: 18, color: Color(0xFF4A343D)),
            onPressed: () => Navigator.of(context).pop(),
          ),
          title: Row(
            children: [
              Text(_currentLevel.iconEmoji, style: const TextStyle(fontSize: 18)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _currentLevel.title.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 13,
                    letterSpacing: 0.8,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF2E2028),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
          actions: [
            // Music Mute / Unmute Toggle
            IconButton(
              icon: Icon(
                _audio.isMusicEnabled ? Icons.music_note : Icons.music_off,
                size: 20,
                color: _audio.isMusicEnabled ? const Color(0xFFFF5D8F) : const Color(0xFFB0A0A6),
              ),
              tooltip: _audio.isMusicEnabled ? "Mute Background Music" : "Play Background Music",
              onPressed: () {
                _haptics.tickNudge();
                setState(() {
                  _audio.toggleMusic();
                });
              },
            ),
            // Calibrator Settings (Up the Game)
            IconButton(
              icon: const Icon(Icons.tune, size: 20, color: Color(0xFFFF70A6)),
              tooltip: "Up the Game / Settings",
              onPressed: _showGameCalibratorModal,
            ),
            IconButton(
              icon: Icon(_isSidePanelOpen ? Icons.view_sidebar : Icons.view_sidebar_outlined, color: const Color(0xFFFF70A6)),
              tooltip: "Toggle Controls Dock",
              onPressed: () {
                _haptics.tickNudge();
                setState(() => _isSidePanelOpen = !_isSidePanelOpen);
              },
            ),
            IconButton(
              icon: Icon(
                _isZoomedIn ? Icons.zoom_out : Icons.zoom_in,
                size: 22,
                color: _isZoomedIn ? const Color(0xFFFF0055) : const Color(0xFF8A6B75),
              ),
              tooltip: _isZoomedIn ? "Full Canvas View" : "2.2X Micro-Zoom",
              onPressed: _toggleQuickZoom,
            ),
            IconButton(
              icon: const Icon(Icons.info_outline, size: 20, color: Color(0xFF8A6B75)),
              onPressed: _showHelpModal,
            ),
            IconButton(
              icon: const Icon(Icons.restart_alt, size: 20, color: Color(0xFF8A6B75)),
              onPressed: () {
                _haptics.tickNudge();
                setState(() {
                  _loadLevel(_currentLevel);
                });
              },
            ),
          ],
        ),
        body: SafeArea(
          bottom: false, // Bottom navigation padding handled gracefully in footer!
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isDesktop = constraints.maxWidth >= 800;

              // LOCKED CANVAS MOTION: panEnabled & scaleEnabled are FALSE while dragging/touching/tilting!
              final canvasWidget = InteractiveViewer(
                transformationController: _zoomController,
                panEnabled: !_isCanvasInteracting,
                scaleEnabled: !_isCanvasInteracting,
                minScale: 0.6,
                maxScale: 3.5,
                boundaryMargin: const EdgeInsets.all(40),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.contain,
                    child: SizedBox(
                      width: _currentLevel.canvasSize.width,
                      height: _currentLevel.canvasSize.height,
                      child: Stack(
                        children: [
                          PrecisionCanvas(
                            level: _currentLevel,
                            selectedIndex: _selectedItemIndex,
                            onItemSelected: (idx) {
                              setState(() => _selectedItemIndex = idx);
                            },
                            onItemChanged: _onItemCanvasChanged,
                            showGhostGuides: _showGhostGuides,
                            showLaserLevel: _showLaserLevel,
                            showAssistCues: _showAssistCues,
                            pawsAssistActive: _pawsAssistActive,
                            onInteractionStart: () {
                              if (!_isCanvasInteracting) {
                                setState(() => _isCanvasInteracting = true);
                              }
                            },
                            onInteractionEnd: () {
                              if (_isCanvasInteracting) {
                                setState(() => _isCanvasInteracting = false);
                              }
                            },
                          ),
                          if (_showMagnifier)
                            MagnifierLoupe(
                              initialPosition: const Offset(190, 200),
                              onClose: () {
                                setState(() => _showMagnifier = false);
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              );

              final hudWidget = DeviationHud(
                level: _currentLevel,
                result: devResult,
                selectedIndex: _selectedItemIndex,
                onSelectIndex: (idx) {
                  setState(() => _selectedItemIndex = idx);
                },
                showGhostGuides: _showGhostGuides,
                showLaserLevel: _showLaserLevel,
                showMagnifier: _showMagnifier,
                showAssistCues: _showAssistCues,
                pawsAssistActive: _pawsAssistActive,
                remainingSeals: _remainingSeals,
                onToggleGhosts: () {
                  setState(() => _showGhostGuides = !_showGhostGuides);
                },
                onToggleLaser: () {
                  setState(() => _showLaserLevel = !_showLaserLevel);
                },
                onToggleMagnifier: () {
                  setState(() => _showMagnifier = !_showMagnifier);
                },
                onToggleAssistCues: () {
                  setState(() => _showAssistCues = !_showAssistCues);
                },
                onTogglePawsAssist: () {
                  setState(() => _pawsAssistActive = !_pawsAssistActive);
                },
                onValidateAndSeal: _onValidateAndSeal,
              );

              final consoleWidget = VernierConsole(
                items: _currentLevel.items,
                selectedIndex: _selectedItemIndex,
                onItemSelected: (idx) {
                  setState(() => _selectedItemIndex = idx);
                },
                onNudgePosition: _onItemPositionNudged,
                onNudgeRotation: _onItemRotationNudged,
                onSnapZeroAngle: _onSnapZeroAngle,
                onSnapRightAngle: _onSnapRightAngle,
                onSnapGrid: _onSnapGrid,
              );

              // Timed Rush Countdown Banner
              Widget? timerBanner;
              if (_secondsRemaining != null) {
                final isUrgent = _secondsRemaining! <= 10;
                timerBanner = Container(
                  margin: const EdgeInsets.fromLTRB(16, 6, 16, 4),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: isUrgent
                          ? [const Color(0xFFFF4D6D), const Color(0xFFFF758F)]
                          : [const Color(0xFFFFF0F5), const Color(0xFFFFE6EC)],
                    ),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isUrgent ? const Color(0xFFFF0055) : const Color(0xFFFFB4C8),
                      width: 1.5,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.timer,
                        color: isUrgent ? Colors.white : const Color(0xFFFF0055),
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        "RUSH CLOCK: ${_secondsRemaining}s",
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.8,
                          color: isUrgent ? Colors.white : const Color(0xFFFF0055),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        isUrgent ? "HURRY UP! ⏳" : "FAST SEATING ⚡",
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: isUrgent ? Colors.white : const Color(0xFF8A6B75),
                        ),
                      ),
                    ],
                  ),
                );
              }

              // Kinetic Bounce Banner
              Widget? bounceBanner;
              if (_currentLevel.isKineticBounce) {
                bounceBanner = Container(
                  margin: const EdgeInsets.fromLTRB(16, 6, 16, 4),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8F4FD),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFF90E0EF), width: 1.2),
                  ),
                  child: const Row(
                    children: [
                      Text("🧶", style: TextStyle(fontSize: 16)),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          "KINETIC BOUNCE: Tap moving shape to catch, rotate & slot!",
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xFF0077B6)),
                        ),
                      ),
                    ],
                  ),
                );
              }

              if (isDesktop) {
                final sideWidth = math.min(380.0, constraints.maxWidth * 0.40);
                return Row(
                  children: [
                    Expanded(
                      child: Container(
                        color: Colors.white,
                        child: Column(
                          children: [
                            hudWidget,
                            ?timerBanner,
                            ?bounceBanner,
                            Expanded(child: canvasWidget),
                          ],
                        ),
                      ),
                    ),
                    if (_isSidePanelOpen)
                      Container(
                        width: sideWidth,
                        decoration: const BoxDecoration(
                          color: Color(0xFFFFF9F5),
                          border: Border(left: BorderSide(color: Color(0xFFFFCCD5), width: 1.5)),
                        ),
                        child: Scrollbar(
                          controller: _sideScrollController,
                          thumbVisibility: true,
                          child: SingleChildScrollView(
                            controller: _sideScrollController,
                            padding: const EdgeInsets.all(12),
                            child: consoleWidget,
                          ),
                        ),
                      ),
                  ],
                );
              }

              // ==========================================
              // MOBILE LAYOUT (FULL SCREEN + SAFEAREA INSETS)
              // ==========================================
              return Column(
                children: [
                  hudWidget,
                  ?timerBanner,
                  ?bounceBanner,
                  Expanded(
                    child: GestureDetector(
                      onDoubleTap: _toggleQuickZoom,
                      child: Stack(
                        children: [
                          Positioned.fill(child: canvasWidget),

                          // Floating Quick Zoom Button (Fat Thumb Relief!)
                          Positioned(
                            bottom: 8,
                            left: 8,
                            child: InkWell(
                              onTap: _toggleQuickZoom,
                              borderRadius: BorderRadius.circular(16),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: _isZoomedIn ? const Color(0xFFFF0055) : Colors.white.withValues(alpha: 0.95),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: _isZoomedIn ? Colors.white : const Color(0xFFFFCCD5),
                                    width: 1.2,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.08),
                                      blurRadius: 6,
                                    ),
                                  ],
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      _isZoomedIn ? Icons.zoom_out : Icons.zoom_in,
                                      size: 15,
                                      color: _isZoomedIn ? Colors.white : const Color(0xFFFF0055),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      _isZoomedIn ? "1.0X FULL" : "2.2X ZOOM",
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: _isZoomedIn ? Colors.white : const Color(0xFFFF0055),
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),

                          // Floating Quick Recenter Hint
                          Positioned(
                            bottom: 8,
                            right: 8,
                            child: InkWell(
                              onTap: () {
                                _haptics.tickNudge();
                                _zoomController.value = Matrix4.identity();
                                setState(() => _isZoomedIn = false);
                              },
                              borderRadius: BorderRadius.circular(16),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.95),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: const Color(0xFFFFCCD5)),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.05),
                                      blurRadius: 6,
                                    ),
                                  ],
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.center_focus_strong, size: 14, color: Color(0xFFFF70A6)),
                                    SizedBox(width: 4),
                                    Text(
                                      "Reset View",
                                      style: TextStyle(fontSize: 10, color: Color(0xFF8A6B75), fontWeight: FontWeight.bold),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // ==========================================
                  // MOBILE CONTROLS & BOTTOM BAR (WITH ANDROID SAFEAREA!)
                  // ==========================================
                  SafeArea(
                    top: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_isMobileControlsOpen)
                          Container(
                            height: 250,
                            decoration: const BoxDecoration(
                              color: Color(0xFFFFF9F5),
                              border: Border(top: BorderSide(color: Color(0xFFFFCCD5), width: 1.5)),
                            ),
                            child: Column(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                  color: const Color(0xFFFBF4F7),
                                  child: Row(
                                    children: [
                                      const Text(
                                        "PRECISION CONTROLS",
                                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Color(0xFFFF0055)),
                                      ),
                                      const Spacer(),
                                      IconButton(
                                        icon: const Icon(Icons.close, size: 18, color: Color(0xFF8A6B75)),
                                        onPressed: () => setState(() => _isMobileControlsOpen = false),
                                      ),
                                    ],
                                  ),
                                ),
                                Expanded(
                                  child: SingleChildScrollView(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    child: consoleWidget,
                                  ),
                                ),
                              ],
                            ),
                          )
                        else ...[
                          // Quick On-Screen Micro-Nudge Dock (The "Fat Thumb Saver"!)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: const BoxDecoration(
                              color: Color(0xFFFFF9F5),
                              border: Border(top: BorderSide(color: Color(0xFFFFE0E8), width: 1.0)),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                // Step Size Toggle (Friendly words instead of px!)
                                _buildQuickNudgeBtn(
                                  onTap: () {
                                    setState(() => _nudgeStep = (_nudgeStep == 1.0 ? 0.1 : 1.0));
                                  },
                                  bgColor: _nudgeStep == 0.1 ? const Color(0xFFFFCCD5) : Colors.white,
                                  child: Text(
                                    _nudgeStep == 0.1 ? "Tiny 🐾" : "Gentle 🌸",
                                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Color(0xFFFF0055)),
                                  ),
                                ),
                                // Micro Nudge Buttons
                                _buildQuickNudgeBtn(
                                  onTap: () => _onItemPositionNudged(Offset(-_nudgeStep, 0)),
                                  child: const Text("←", style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                                ),
                                _buildQuickNudgeBtn(
                                  onTap: () => _onItemPositionNudged(Offset(_nudgeStep, 0)),
                                  child: const Text("→", style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                                ),
                                _buildQuickNudgeBtn(
                                  onTap: () => _onItemPositionNudged(Offset(0, -_nudgeStep)),
                                  child: const Text("↑", style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                                ),
                                _buildQuickNudgeBtn(
                                  onTap: () => _onItemPositionNudged(Offset(0, _nudgeStep)),
                                  child: const Text("↓", style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                                ),
                                const SizedBox(width: 4),
                                // Micro Rotation Buttons: friendly words instead of degrees!
                                _buildQuickNudgeBtn(
                                  onTap: () => _onItemRotationNudged(-rotStep),
                                  child: Text(_nudgeStep == 0.1 ? "Bit ⟲" : "Tilt ⟲", style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                ),
                                _buildQuickNudgeBtn(
                                  onTap: () => _onItemRotationNudged(rotStep),
                                  child: Text(_nudgeStep == 0.1 ? "⟳ Bit" : "⟳ Tilt", style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                ),
                                const SizedBox(width: 4),
                                _buildQuickNudgeBtn(
                                  onTap: _onSnapZeroAngle,
                                  bgColor: const Color(0xFFE8FAF5),
                                  child: const Text("Level 🌸", style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Color(0xFF0F5132))),
                                ),
                              ],
                            ),
                          ),

                          // Sleek Mobile Bottom Action Bar (Fully above Android Nav Bar!)
                          Container(
                            height: 48,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: const BoxDecoration(
                              color: Color(0xFFFFF9F5),
                              border: Border(top: BorderSide(color: Color(0xFFFFCCD5), width: 1.0)),
                            ),
                            child: Row(
                              children: [
                                ElevatedButton.icon(
                                  onPressed: () {
                                    _haptics.tickNudge();
                                    setState(() => _isMobileControlsOpen = true);
                                  },
                                  icon: const Icon(Icons.dialpad, size: 14),
                                  label: const Text("FULL CONSOLE", style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFFF3EAEF),
                                    foregroundColor: const Color(0xFF4A343D),
                                    elevation: 0,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  ),
                                ),
                                const Spacer(),
                                // In Pro mode (!showAssistCues): Button stays pink "CHECK & SEAL 💖" so it doesn't give away alignment!
                                // In Assist Cues mode (showAssistCues): Shows live green "SEAL LEVEL ✨" when passing!
                                () {
                                  final showLiveGreen = _showAssistCues && devResult.passedStrictStandard;
                                  return ElevatedButton.icon(
                                    onPressed: _onValidateAndSeal,
                                    icon: Icon(
                                      showLiveGreen ? Icons.stars : Icons.favorite_rounded,
                                      size: 14,
                                    ),
                                    label: Text(
                                      showLiveGreen
                                          ? "SEAL LEVEL ✨"
                                          : (_showAssistCues ? "CHECK ACCURACY 🔍" : "CHECK & SEAL ($_remainingSeals/3) 💖"),
                                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900),
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: showLiveGreen
                                          ? const Color(0xFF06D6A0)
                                          : const Color(0xFFFF70A6),
                                      foregroundColor: Colors.white,
                                      elevation: 2,
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                    ),
                                  );
                                }(),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
