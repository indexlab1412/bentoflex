import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/level_config.dart';
import '../services/haptics_manager.dart';
import '../services/audio_manager.dart';
import '../widgets/precision_canvas.dart';
import '../widgets/vernier_console.dart';
import '../widgets/deviation_hud.dart';
import '../widgets/magnifier_loupe.dart';

class RushScreen extends StatefulWidget {
  const RushScreen({super.key});

  @override
  State<RushScreen> createState() => _RushScreenState();
}

class _RushScreenState extends State<RushScreen> {
  final List<LevelConfig> _allLevels = LevelRepository.getLevels();
  int _currentLevelIdx = 0;
  late LevelConfig _currentLevel;
  int _selectedItemIndex = 0;
  bool _showGhostGuides = true;
  bool _showLaserLevel = true;
  bool _showMagnifier = false;
  bool _showAssistCues = false; // Pro Mode by default!
  bool _isSidePanelOpen = true;
  final TransformationController _zoomController = TransformationController();
  final ScrollController _sideScrollController = ScrollController();

  // Countdown timer
  int _secondsRemaining = 50;
  Timer? _countdownTimer;
  bool _isGameOver = false;
  int _levelsCleared = 0;
  String? _bonusMessage;

  final HapticsManager _haptics = HapticsManager();
  final AudioManager _audio = AudioManager();
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _startRushLevel(_currentLevelIdx);
    _audio.startBgm();
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _focusNode.dispose();
    _zoomController.dispose();
    _sideScrollController.dispose();
    super.dispose();
  }

  void _startRushLevel(int idx) {
    _currentLevelIdx = idx;
    _currentLevel = _allLevels[idx].clone();
    _selectedItemIndex = 0;
    _startTimer();
  }

  void _startTimer() {
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      setState(() {
        if (_secondsRemaining > 0) {
          _secondsRemaining--;
          if (_secondsRemaining <= 10) {
            _haptics.tickNudge(); // Heartbeat tick
          }
        } else {
          _isGameOver = true;
          _countdownTimer?.cancel();
          _haptics.deviationWarning();
        }
      });
    });
  }



  void _addBonusTime(int seconds) {
    setState(() {
      _secondsRemaining += seconds;
      _bonusMessage = "+${seconds}s TIME BONUS! 🍬";
    });
    Future.delayed(const Duration(milliseconds: 1200), () {
      if (mounted) {
        setState(() => _bonusMessage = null);
      }
    });
  }

  void _onItemPositionNudged(Offset delta) {
    if (_isGameOver) return;
    setState(() {
      final item = _currentLevel.items[_selectedItemIndex];
      item.position += delta;
    });
    _checkItemPerfection();
  }

  void _onItemRotationNudged(double deltaDegrees) {
    if (_isGameOver) return;
    setState(() {
      final item = _currentLevel.items[_selectedItemIndex];
      item.rotationDegrees = (item.rotationDegrees + deltaDegrees) % 360.0;
      if (item.rotationDegrees < 0) item.rotationDegrees += 360.0;
    });
    _checkItemPerfection();
  }

  void _onSnapRightAngle() {
    if (_isGameOver) return;
    setState(() {
      final item = _currentLevel.items[_selectedItemIndex];
      item.rotationDegrees = (item.rotationDegrees / 90.0).roundToDouble() * 90.0 % 360.0;
    });
    _checkItemPerfection();
  }

  void _onSnapGrid() {
    if (_isGameOver) return;
    setState(() {
      final item = _currentLevel.items[_selectedItemIndex];
      const gridSize = 10.0;
      final sx = (item.position.dx / gridSize).roundToDouble() * gridSize;
      final sy = (item.position.dy / gridSize).roundToDouble() * gridSize;
      item.position = Offset(sx, sy);
    });
    _checkItemPerfection();
  }

  void _onItemCanvasChanged(int index, Offset newPos, double newRot) {
    if (_isGameOver) return;
    setState(() {
      _currentLevel.items[index].position = newPos;
      _currentLevel.items[index].rotationDegrees = newRot;
    });
    _checkItemPerfection();
  }

  void _checkItemPerfection() {
    final item = _currentLevel.items[_selectedItemIndex];
    final metrics = item.calculateDeviation();
    if (metrics.isWithinTenthPercent && !item.isLocked) {
      item.isLocked = true;
      _haptics.itemPerfectionSnap();
      _audio.playLock();
      _addBonusTime(5); // +5s for each piece perfectly locked!
    }
  }

  void _onValidateAndSeal() {
    if (_isGameOver) return;
    final result = _currentLevel.evaluateLevelDeviation();
    if (result.passedStrictStandard) {
      _levelsCleared++;
      _haptics.levelMasteredRhythm();
      _audio.playSuccess();
      _addBonusTime(15); // +15s bonus for clearing whole level!

      if (_currentLevelIdx + 1 < _allLevels.length) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF06D6A0),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            content: Text("LEVEL ${_currentLevel.id} CLEARED! +15s Bonus! Next up! 🍬"),
            duration: const Duration(seconds: 2),
          ),
        );
        setState(() {
          _startRushLevel(_currentLevelIdx + 1);
        });
      } else {
        // Beat all levels!
        _countdownTimer?.cancel();
        _showVictoryDialog();
      }
    }
  }

  void _showVictoryDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFFFF9F5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text("⏱️ RUSH CHAMPION!", textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w900, color: Color(0xFFFF0055))),
        content: Text("You beat the clock across all levels with $_secondsRemaining seconds to spare!\nTotal Levels Cleared: $_levelsCleared", textAlign: TextAlign.center),
        actions: [
          ElevatedButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              Navigator.of(context).pop();
            },
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF06D6A0)),
            child: const Text("SWEET! BACK TO MAP"),
          ),
        ],
      ),
    );
  }

  void _handleKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent || _isGameOver) return;

    double step = 0.1;
    if (HardwareKeyboard.instance.isShiftPressed) {
      step = 1.0;
    } else if (HardwareKeyboard.instance.isAltPressed) {
      step = 0.01;
    }

    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      _onItemPositionNudged(Offset(0, -step));
    } else if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      _onItemPositionNudged(Offset(0, step));
    } else if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _onItemPositionNudged(Offset(-step, 0));
    } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      _onItemPositionNudged(Offset(step, 0));
    } else if (event.logicalKey == LogicalKeyboardKey.keyQ) {
      final rotStep = HardwareKeyboard.instance.isShiftPressed ? 0.01 : 0.1;
      _onItemRotationNudged(-rotStep);
    } else if (event.logicalKey == LogicalKeyboardKey.keyE) {
      final rotStep = HardwareKeyboard.instance.isShiftPressed ? 0.01 : 0.1;
      _onItemRotationNudged(rotStep);
    } else if (event.logicalKey == LogicalKeyboardKey.tab) {
      setState(() {
        _selectedItemIndex = (_selectedItemIndex + 1) % _currentLevel.items.length;
      });
    } else if (event.logicalKey == LogicalKeyboardKey.enter) {
      _onValidateAndSeal();
    }
  }

  @override
  Widget build(BuildContext context) {
    final devResult = _currentLevel.evaluateLevelDeviation();
    final isCriticalTime = _secondsRemaining <= 10;

    return KeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Scaffold(
        backgroundColor: const Color(0xFFFFFDF9),
        appBar: AppBar(
          backgroundColor: isCriticalTime ? const Color(0xFFFFE6EC) : const Color(0xFFFFF9F5),
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new, size: 18, color: Color(0xFF4A343D)),
            onPressed: () => Navigator.of(context).pop(),
          ),
          title: Row(
            children: [
              const Text("⏱️", style: TextStyle(fontSize: 18)),
              const SizedBox(width: 8),
              const Flexible(
                child: Text(
                  "SUGAR RUSH TIME ATTACK",
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Color(0xFF2E2028)),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              // Countdown Display
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: isCriticalTime ? const Color(0xFFFF0055) : const Color(0xFF06D6A0),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: (isCriticalTime ? const Color(0xFFFF0055) : const Color(0xFF06D6A0)).withValues(alpha: 0.4),
                      blurRadius: 8,
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.timer, size: 14, color: Colors.white),
                    const SizedBox(width: 4),
                    Text(
                      "$_secondsRemaining s",
                      style: const TextStyle(fontSize: 14, fontFamily: 'monospace', fontWeight: FontWeight.w900, color: Colors.white),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              icon: Icon(_isSidePanelOpen ? Icons.view_sidebar : Icons.view_sidebar_outlined, color: const Color(0xFFFF70A6)),
              tooltip: "Toggle Controls Dock",
              onPressed: () {
                _haptics.tickNudge();
                setState(() => _isSidePanelOpen = !_isSidePanelOpen);
              },
            ),
            IconButton(
              icon: const Icon(Icons.zoom_out_map, size: 20, color: Color(0xFF8A6B75)),
              tooltip: "Reset View (100%)",
              onPressed: () {
                _haptics.tickNudge();
                _zoomController.value = Matrix4.identity();
              },
            ),
          ],
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isDesktop = constraints.maxWidth >= 800;

              final canvasWidget = InteractiveViewer(
                transformationController: _zoomController,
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
                            onItemSelected: (idx) => setState(() => _selectedItemIndex = idx),
                            onItemChanged: _onItemCanvasChanged,
                            showGhostGuides: _showGhostGuides,
                            showLaserLevel: _showLaserLevel,
                            showAssistCues: _showAssistCues,
                          ),
                          if (_showMagnifier)
                            MagnifierLoupe(
                              initialPosition: const Offset(190, 200),
                              onClose: () => setState(() => _showMagnifier = false),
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
                onSelectIndex: (idx) => setState(() => _selectedItemIndex = idx),
                showGhostGuides: _showGhostGuides,
                showLaserLevel: _showLaserLevel,
                showMagnifier: _showMagnifier,
                showAssistCues: _showAssistCues,
                onToggleGhosts: () => setState(() => _showGhostGuides = !_showGhostGuides),
                onToggleLaser: () => setState(() => _showLaserLevel = !_showLaserLevel),
                onToggleMagnifier: () => setState(() => _showMagnifier = !_showMagnifier),
                onToggleAssistCues: () => setState(() => _showAssistCues = !_showAssistCues),
                onValidateAndSeal: _onValidateAndSeal,
              );

              final consoleWidget = VernierConsole(
                items: _currentLevel.items,
                selectedIndex: _selectedItemIndex,
                onItemSelected: (idx) => setState(() => _selectedItemIndex = idx),
                onNudgePosition: _onItemPositionNudged,
                onNudgeRotation: _onItemRotationNudged,
                onSnapZeroAngle: () {},
                onSnapRightAngle: _onSnapRightAngle,
                onSnapGrid: _onSnapGrid,
              );

              Widget content;
              if (isDesktop) {
                final sideWidth = math.min(380.0, constraints.maxWidth * 0.40);
                content = Row(
                  children: [
                    Expanded(
                      child: Container(
                        color: Colors.white,
                        child: Stack(
                          children: [
                            canvasWidget,
                            if (!_isSidePanelOpen)
                              Positioned(
                                top: 12,
                                right: 12,
                                child: ElevatedButton.icon(
                                  onPressed: () => setState(() => _isSidePanelOpen = true),
                                  icon: const Icon(Icons.settings, size: 14),
                                  label: const Text("CONTROLS", style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFFFF70A6),
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (_isSidePanelOpen)
                      SizedBox(
                        width: sideWidth,
                        child: Container(
                          decoration: const BoxDecoration(
                            color: Color(0xFFFFF9F5),
                            border: Border(left: BorderSide(color: Color(0xFFFFCCD5), width: 1.5)),
                          ),
                          child: Scrollbar(
                            controller: _sideScrollController,
                            thumbVisibility: true,
                            child: SingleChildScrollView(
                              controller: _sideScrollController,
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                              child: Column(
                                children: [
                                  hudWidget,
                                  consoleWidget,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              } else {
                content = Column(
                  children: [
                    hudWidget,
                    Expanded(child: canvasWidget),
                    consoleWidget,
                  ],
                );
              }

              return Stack(
                children: [
                  content,
                  if (_bonusMessage != null)
                    Positioned(
                      top: 100,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                          decoration: BoxDecoration(
                            color: const Color(0xFF06D6A0),
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: [
                              BoxShadow(color: const Color(0xFF06D6A0).withValues(alpha: 0.4), blurRadius: 10),
                            ],
                          ),
                          child: Text(
                            _bonusMessage!,
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Colors.white),
                          ),
                        ),
                      ),
                    ),
                  if (_isGameOver)
                    Container(
                      color: Colors.black.withValues(alpha: 0.65),
                      child: Center(
                        child: Container(
                          margin: const EdgeInsets.all(24),
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF9F5),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: const Color(0xFFFF0055), width: 2),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text("⏰", style: TextStyle(fontSize: 48)),
                              const SizedBox(height: 8),
                              const Text("TIME'S UP!", style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Color(0xFFFF0055))),
                              const SizedBox(height: 8),
                              Text("You managed to clear $_levelsCleared level(s) under extreme time pressure!", textAlign: TextAlign.center),
                              const SizedBox(height: 16),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: () => Navigator.of(context).pop(),
                                      child: const Text("Exit to Map"),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: ElevatedButton(
                                      onPressed: () {
                                        setState(() {
                                          _isGameOver = false;
                                          _secondsRemaining = 50;
                                          _levelsCleared = 0;
                                          _startRushLevel(0);
                                        });
                                      },
                                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFF5D8F)),
                                      child: const Text("TRY AGAIN 🍬", style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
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
