import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../services/haptics_manager.dart';
import '../services/audio_manager.dart';

class GrimeParticle {
  final int id;
  Offset pos;
  final double radius;
  final Color color;
  final String icon;
  bool isCleaned;

  GrimeParticle({
    required this.id,
    required this.pos,
    required this.radius,
    required this.color,
    required this.icon,
    this.isCleaned = false,
  });
}

class MirroredDeskItem {
  final String id;
  final String name;
  final String emoji;
  final Size size;
  final Color color;
  Offset leftRefPos;
  double leftRefAngle;
  Offset rightPos;
  double rightAngle;
  Offset targetRightPos;
  double targetRightAngle;

  MirroredDeskItem({
    required this.id,
    required this.name,
    required this.emoji,
    required this.size,
    required this.color,
    required this.leftRefPos,
    required this.leftRefAngle,
    required this.rightPos,
    required this.rightAngle,
    required this.targetRightPos,
    required this.targetRightAngle,
  });
}

class RitualsScreen extends StatefulWidget {
  const RitualsScreen({super.key});

  @override
  State<RitualsScreen> createState() => _RitualsScreenState();
}

class _RitualsScreenState extends State<RitualsScreen> with SingleTickerProviderStateMixin {
  int _activeScenario = 0; // 0: Stove & Departure, 1: Cleanroom, 2: 3-Click Deadbolt, 3: Mirror Symmetry
  final HapticsManager _haptics = HapticsManager();
  final AudioManager _audio = AudioManager();

  // -------------------------------------------------------------
  // SCENARIO 0: GAS STOVE DIAL & THERMAL PALM CHECK
  // -------------------------------------------------------------
  double _stoveKnobAngle = 145.0; // 145 = HIGH, 0 = OFF
  bool _stoveFlameOff = false;
  double _burnerTempC = 175.0;
  bool _isPalmHolding = false;
  bool _thermalCheckPassed = false;
  bool _stoveVerified = false;
  bool _tapTight = false;
  bool _windowLatched = false;
  bool _ironUnplugged = false;

  // -------------------------------------------------------------
  // SCENARIO 1: FORENSIC MICRO-PARTICLE CLEANROOM
  // -------------------------------------------------------------
  late List<GrimeParticle> _particles;
  int _activeCleanTool = 0; // 0: Sponge, 1: Spray, 2: Loupe Tweezers
  bool _sprayFoamActive = false;
  bool _uvLampActive = false;
  Offset? _activeTouchPos;

  // -------------------------------------------------------------
  // SCENARIO 2: 3-TURN DEADBOLT KEYWAY
  // -------------------------------------------------------------
  double _keyRotationAngle = 0.0; // 0 to 1080 deg
  int _deadboltTurnsDone = 0; // 0, 1, 2, 3
  bool _deadlockSealed = false;

  // -------------------------------------------------------------
  // SCENARIO 3: BILATERAL MIRROR SYMMETRY DESK
  // -------------------------------------------------------------
  late List<MirroredDeskItem> _deskItems;
  int _selectedDeskItem = 0;

  @override
  void initState() {
    super.initState();
    _initParticles();
    _initDeskItems();
  }

  void _initParticles() {
    final rng = math.Random(42);
    _particles = List.generate(32, (i) {
      final px = 40.0 + rng.nextDouble() * 260.0;
      final py = 50.0 + rng.nextDouble() * 220.0;
      final types = [
        {"icon": "🐾", "color": const Color(0xFF8D6E63), "r": 10.0},
        {"icon": "💧", "color": const Color(0xFF64B5F6), "r": 7.0},
        {"icon": "🦠", "color": const Color(0xFF81C784), "r": 6.0},
        {"icon": "✨", "color": const Color(0xFFFFB74D), "r": 5.0},
      ];
      final chosen = types[i % types.length];
      return GrimeParticle(
        id: i,
        pos: Offset(px, py),
        radius: chosen["r"] as double,
        color: chosen["color"] as Color,
        icon: chosen["icon"] as String,
      );
    });
  }

  void _initDeskItems() {
    _deskItems = [
      MirroredDeskItem(
        id: "pen",
        name: "Fountain Pen",
        emoji: "✒️",
        size: const Size(20, 100),
        color: const Color(0xFFFF85A1),
        leftRefPos: const Offset(65, 80),
        leftRefAngle: -35.0,
        rightPos: const Offset(230, 110),
        rightAngle: 12.0,
        targetRightPos: const Offset(275, 80),
        targetRightAngle: 35.0,
      ),
      MirroredDeskItem(
        id: "hex_sticky",
        name: "Hexagon Sticky",
        emoji: "🍵",
        size: const Size(60, 60),
        color: const Color(0xFF06D6A0),
        leftRefPos: const Offset(70, 190),
        leftRefAngle: 0.0,
        rightPos: const Offset(250, 230),
        rightAngle: -15.0,
        targetRightPos: const Offset(270, 190),
        targetRightAngle: 0.0,
      ),
      MirroredDeskItem(
        id: "tape",
        name: "Washi Tape Roll",
        emoji: "🎀",
        size: const Size(55, 55),
        color: const Color(0xFFFFD166),
        leftRefPos: const Offset(80, 290),
        leftRefAngle: 15.0,
        rightPos: const Offset(220, 280),
        rightAngle: 45.0,
        targetRightPos: const Offset(260, 290),
        targetRightAngle: -15.0,
      ),
    ];
  }

  double get _cleanlinessPercent {
    final cleaned = _particles.where((p) => p.isCleaned).length;
    return (cleaned / _particles.length) * 100.0;
  }

  double get _dirtLevelPercent => 100.0 - _cleanlinessPercent;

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
          "OCD RITUALS & PEACE OF MIND",
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.8,
            color: Color(0xFF2E2028),
          ),
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop = constraints.maxWidth >= 720;

            final tabsBar = SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  _scenarioTab(0, "🏠 The Leaving Ritual", "Stove Dial & Palm Check"),
                  const SizedBox(width: 8),
                  _scenarioTab(1, "🫧 Spotless Cleanroom", "Forensic Micro-Particles"),
                  const SizedBox(width: 8),
                  _scenarioTab(2, "🔐 3-Click Deadbolt", "Tumbler Keyway 360°"),
                  const SizedBox(width: 8),
                  _scenarioTab(3, "🪞 Mirror Symmetry", "Bilateral Desk Alignment"),
                ],
              ),
            );

            Widget activeContent;
            switch (_activeScenario) {
              case 0:
                activeContent = _buildStoveAndDepartureScenario();
                break;
              case 1:
                activeContent = _buildCleanroomScenario();
                break;
              case 2:
                activeContent = _buildDeadboltScenario();
                break;
              case 3:
                activeContent = _buildMirrorSymmetryScenario();
                break;
              default:
                activeContent = _buildStoveAndDepartureScenario();
            }

            if (isDesktop) {
              return Column(
                children: [
                  tabsBar,
                  const Divider(color: Color(0xFFFFCCD5), height: 1),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: activeContent,
                    ),
                  ),
                ],
              );
            }

            return Column(
              children: [
                tabsBar,
                const Divider(color: Color(0xFFFFCCD5), height: 1),
                Expanded(child: activeContent),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _scenarioTab(int idx, String title, String subtitle) {
    final isSel = _activeScenario == idx;
    return InkWell(
      onTap: () {
        _haptics.tickNudge();
        _audio.playClick();
        setState(() => _activeScenario = idx);
      },
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
        decoration: BoxDecoration(
          color: isSel ? const Color(0xFFFF70A6) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSel ? const Color(0xFFFF5D8F) : const Color(0xFFFFCCD5),
            width: 1.5,
          ),
          boxShadow: [
            if (isSel)
              BoxShadow(
                color: const Color(0xFFFF70A6).withValues(alpha: 0.3),
                blurRadius: 6,
              ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w900,
                color: isSel ? Colors.white : const Color(0xFF2E2028),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 9,
                color: isSel ? Colors.white70 : const Color(0xFF8A6B75),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // =========================================================================
  // SCENARIO 0: THE DEPARTURE RITUAL (ROTARY STOVE DIAL & THERMAL PALM CHECK)
  // =========================================================================
  Widget _buildStoveAndDepartureScenario() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Scenario Header
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFFFFF0F5), Color(0xFFFFF9E6)]),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFFFCCD5)),
            ),
            child: const Row(
              children: [
                Text("🍳", style: TextStyle(fontSize: 26)),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "THE DEPARTURE RITUAL",
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: Color(0xFFFF0055)),
                      ),
                      SizedBox(height: 2),
                      Text(
                        "Physically grip the gas knob, rotate it to OFF, and feel the burner with your palm to verify room temperature!",
                        style: TextStyle(fontSize: 10.5, color: Color(0xFF5A444D), height: 1.3),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // Interactive Gas Stove Burner & Rotary Dial
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: _stoveVerified ? const Color(0xFF06D6A0) : const Color(0xFFFFCCD5), width: 2),
              boxShadow: [
                BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 10),
              ],
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          "GAS BURNER 1 (MAIN)",
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: Color(0xFF2E2028)),
                        ),
                        Text(
                          _stoveFlameOff ? "Flame Extinguished ✓" : "Flame ACTIVE 🔥",
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: _stoveFlameOff ? const Color(0xFF06D6A0) : const Color(0xFFFF0055),
                          ),
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: _burnerTempC <= 25.0 ? const Color(0xFF06D6A0) : const Color(0xFFFF5D8F),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        "${_burnerTempC.toStringAsFixed(0)}°C ${ _burnerTempC <= 25 ? "SAFE ROOM TEMP" : "HOT!" }",
                        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.white),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 16),

                // Burner Ring with Flame and Palm Touch
                GestureDetector(
                  onLongPressStart: (_) {
                    if (!_stoveFlameOff) return;
                    setState(() => _isPalmHolding = true);
                    _haptics.tickNudge();
                    _audio.playClick();
                    _startThermalCooling();
                  },
                  onLongPressEnd: (_) {
                    setState(() => _isPalmHolding = false);
                  },
                  child: Container(
                    width: 170,
                    height: 170,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFF2E2E38),
                      border: Border.all(
                        color: _stoveFlameOff ? (_burnerTempC <= 25 ? const Color(0xFF06D6A0) : Colors.orange) : const Color(0xFFFF3366),
                        width: 4,
                      ),
                      boxShadow: [
                        if (!_stoveFlameOff)
                          BoxShadow(color: const Color(0xFFFF3366).withValues(alpha: 0.5), blurRadius: 20, spreadRadius: 4),
                        if (_burnerTempC <= 25)
                          BoxShadow(color: const Color(0xFF06D6A0).withValues(alpha: 0.3), blurRadius: 16),
                      ],
                    ),
                    child: Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            !_stoveFlameOff ? "🔥" : (_isPalmHolding ? "✋" : (_thermalCheckPassed ? "❄️" : "♨️")),
                            style: const TextStyle(fontSize: 48),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            !_stoveFlameOff
                                ? "BURNING"
                                : (_thermalCheckPassed
                                    ? "COLD & SAFE ✓"
                                    : (_isPalmHolding ? "CHECKING HEAT..." : "HOLD PALM HERE")),
                            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 20),

                // Physical Rotary Dial
                const Text(
                  "ROTATE KNOB COUNTER-CLOCKWISE TO OFF (0°)",
                  style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: Color(0xFF8A6B75)),
                ),
                const SizedBox(height: 8),

                GestureDetector(
                  onPanUpdate: (details) {
                    if (_stoveVerified) return;
                    setState(() {
                      _stoveKnobAngle = math.max(0.0, math.min(180.0, _stoveKnobAngle - details.delta.dx));
                      if (_stoveKnobAngle <= 1.0 && !_stoveFlameOff) {
                        _stoveFlameOff = true;
                        _haptics.itemPerfectionSnap();
                        _audio.playLock();
                      } else {
                        _haptics.tickNudge();
                      }
                    });
                  },
                  child: Container(
                    width: 100,
                    height: 100,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        colors: [Color(0xFFE0E0E6), Color(0xFFB0B0B8)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      boxShadow: [
                        BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 8, offset: const Offset(0, 3)),
                      ],
                    ),
                    child: Transform.rotate(
                      angle: (_stoveKnobAngle - 90.0) * (math.pi / 180.0),
                      child: Center(
                        child: Container(
                          width: 8,
                          height: 50,
                          decoration: BoxDecoration(
                            color: const Color(0xFFFF0055),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 8),
                Text(
                  "Knob Angle: ${_stoveKnobAngle.toStringAsFixed(1)}° (${_stoveFlameOff ? "OFF" : "ON"})",
                  style: const TextStyle(fontSize: 11, fontFamily: 'monospace', fontWeight: FontWeight.w800, color: Color(0xFF4A343D)),
                ),
              ],
            ),
          ),

          // Intrusive Thought Popup when cooled
          if (_thermalCheckPassed && !_stoveVerified) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF3CD),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFFFC107), width: 1.5),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Text("🧠", style: TextStyle(fontSize: 18)),
                      SizedBox(width: 8),
                      Text("INTRUSIVE THOUGHT STRIKES!", style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Color(0xFF856404))),
                    ],
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    "\"Wait... did you really turn it off, or did it slip back? Jiggle the knob to prove it's locked solid!\"",
                    style: TextStyle(fontSize: 10.5, color: Color(0xFF533F03)),
                  ),
                  const SizedBox(height: 8),
                  ElevatedButton(
                    onPressed: () {
                      _haptics.itemPerfectionSnap();
                      _audio.playSuccess();
                      setState(() {
                        _stoveVerified = true;
                      });
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF06D6A0),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: const Text("JIGGLE & VERIFY SOLID SAFETY ✓", style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 16),

          // Secondary Household Checks
          _checkToggle("🚰 Dripping Water Tap", "Tighten the brass faucet washer", _tapTight, () {
            setState(() => _tapTight = !_tapTight);
          }),
          _checkToggle("🪟 Living Room Window", "Latch the dual safety locks", _windowLatched, () {
            setState(() => _windowLatched = !_windowLatched);
          }),
          _checkToggle("🔌 Clothes Iron Plug", "Disconnect 240V plug from socket", _ironUnplugged, () {
            setState(() => _ironUnplugged = !_ironUnplugged);
          }),
        ],
      ),
    );
  }

  void _startThermalCooling() {
    Future.doWhile(() async {
      await Future.delayed(const Duration(milliseconds: 100));
      if (!_isPalmHolding || !mounted) return false;
      setState(() {
        _burnerTempC = math.max(22.0, _burnerTempC - 8.0);
        if (_burnerTempC <= 23.0) {
          _thermalCheckPassed = true;
          _haptics.itemPerfectionSnap();
          _audio.playLock();
        } else {
          _haptics.tickNudge();
        }
      });
      return _burnerTempC > 22.0 && _isPalmHolding;
    });
  }

  Widget _checkToggle(String title, String desc, bool done, VoidCallback onToggle) {
    return InkWell(
      onTap: () {
        _haptics.tickNudge();
        _audio.playClick();
        onToggle();
      },
      borderRadius: BorderRadius.circular(14),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: done ? const Color(0xFFE8FAF5) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: done ? const Color(0xFF06D6A0) : const Color(0xFFFFCCD5)),
        ),
        child: Row(
          children: [
            Icon(done ? Icons.check_circle : Icons.radio_button_unchecked, color: done ? const Color(0xFF06D6A0) : Colors.black26),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: done ? const Color(0xFF06D6A0) : const Color(0xFF2E2028))),
                  Text(desc, style: const TextStyle(fontSize: 9.5, color: Color(0xFF8A6B75))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // =========================================================================
  // SCENARIO 1: FORENSIC MICRO-PARTICLE CLEANROOM
  // =========================================================================
  Widget _buildCleanroomScenario() {
    final remainingCount = _particles.where((p) => !p.isCleaned).length;
    final isSterile = remainingCount == 0;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Status
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: isSterile ? const Color(0xFF06D6A0) : const Color(0xFFFFCCD5)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isSterile ? "100.0% PURE STERILE ✨" : "CONTAMINATION DETECTED!",
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                          color: isSterile ? const Color(0xFF06D6A0) : const Color(0xFFFF0055),
                        ),
                      ),
                      Text(
                        "Scrub every microscopic speck off the marble table down to strictly 0.0%!",
                        style: TextStyle(fontSize: 10, color: Colors.grey.shade700),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: isSterile ? const Color(0xFF06D6A0) : const Color(0xFFFF0055),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    "${_dirtLevelPercent.toStringAsFixed(1)}% DIRT ($remainingCount left)",
                    style: const TextStyle(fontSize: 11, fontFamily: 'monospace', fontWeight: FontWeight.w900, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // Particle Scrubbing Canvas
          Expanded(
            child: GestureDetector(
              onPanStart: (details) => _handleScrubTouch(details.localPosition),
              onPanUpdate: (details) => _handleScrubTouch(details.localPosition),
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFDFB),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isSterile ? const Color(0xFF06D6A0) : const Color(0xFFFFCCD5),
                    width: 2.0,
                  ),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10),
                  ],
                ),
                child: CustomPaint(
                  painter: _ParticleCanvasPainter(
                    particles: _particles,
                    touchPos: _activeTouchPos,
                    tool: _activeCleanTool,
                    sprayFoam: _sprayFoamActive,
                    uvLamp: _uvLampActive,
                  ),
                ),
              ),
            ),
          ),

          const SizedBox(height: 12),

          // Tools: Sponge, Antiseptic Foam, UV Lamp
          Row(
            children: [
              _toolBtn(0, "🧽 Sponge Wipe", Icons.cleaning_services),
              const SizedBox(width: 8),
              _toolBtn(1, "🫧 Foaming Spray", Icons.water_drop),
              const SizedBox(width: 8),
              _toolBtn(2, "💡 UV Lamp", Icons.lightbulb),
            ],
          ),
        ],
      ),
    );
  }

  void _handleScrubTouch(Offset localPos) {
    setState(() {
      _activeTouchPos = localPos;
      final scrubRadius = _activeCleanTool == 0 ? 32.0 : (_activeCleanTool == 1 ? 55.0 : 18.0);

      bool cleanedAny = false;
      for (final p in _particles) {
        if (!p.isCleaned && (p.pos - localPos).distance <= scrubRadius) {
          p.isCleaned = true;
          cleanedAny = true;
        }
      }

      if (cleanedAny) {
        _haptics.tickNudge();
        if (_particles.every((p) => p.isCleaned)) {
          _haptics.itemPerfectionSnap();
          _audio.playSuccess();
        }
      }
    });
  }

  Widget _toolBtn(int idx, String title, IconData icon) {
    final isSel = _activeCleanTool == idx;
    return Expanded(
      child: ElevatedButton.icon(
        onPressed: () {
          _haptics.tickNudge();
          _audio.playClick();
          setState(() {
            _activeCleanTool = idx;
            if (idx == 1) _sprayFoamActive = true;
            if (idx == 2) _uvLampActive = !_uvLampActive;
          });
        },
        icon: Icon(icon, size: 14),
        label: Text(title, style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800)),
        style: ElevatedButton.styleFrom(
          backgroundColor: isSel ? const Color(0xFFFF70A6) : Colors.white,
          foregroundColor: isSel ? Colors.white : const Color(0xFF4A343D),
          elevation: isSel ? 2 : 0,
          side: const BorderSide(color: Color(0xFFFFCCD5)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          padding: const EdgeInsets.symmetric(vertical: 10),
        ),
      ),
    );
  }

  // =========================================================================
  // SCENARIO 2: 3-TURN DEADBOLT KEYWAY
  // =========================================================================
  Widget _buildDeadboltScenario() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _deadlockSealed ? const Color(0xFF06D6A0) : const Color(0xFFFFCCD5)),
            ),
            child: Row(
              children: [
                const Text("🔐", style: TextStyle(fontSize: 26)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "THE 3-TURN DEADBOLT RITUAL",
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: _deadlockSealed ? const Color(0xFF06D6A0) : const Color(0xFFFF0055)),
                      ),
                      const Text(
                        "Slide the key into the cylinder, then rotate 3 full 360° turns until deadlocked!",
                        style: TextStyle(fontSize: 10, color: Color(0xFF5A444D)),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: _deadlockSealed ? const Color(0xFF06D6A0) : const Color(0xFFFF70A6),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    "$_deadboltTurnsDone / 3 TURNS",
                    style: const TextStyle(fontSize: 11, fontFamily: 'monospace', fontWeight: FontWeight.w900, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // Deadbolt Lock Machine
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: const Color(0xFF333340),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: _deadlockSealed ? const Color(0xFF06D6A0) : Colors.black26, width: 2),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Deadbolt bar extending into frame
                  Positioned(
                    right: 40,
                    child: Container(
                      width: 40 + (_deadboltTurnsDone * 25.0),
                      height: 36,
                      decoration: BoxDecoration(
                        color: const Color(0xFFD4AF37),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                      child: const Center(
                        child: Text("BOLT", style: TextStyle(fontSize: 8, fontWeight: FontWeight.w900, color: Colors.black)),
                      ),
                    ),
                  ),

                  // Rotary Key Cylinder
                  GestureDetector(
                    onPanUpdate: (details) {
                      if (_deadlockSealed) return;
                      setState(() {
                        _keyRotationAngle += details.delta.dx * 1.5;
                        final turns = (_keyRotationAngle / 360.0).floor();
                        if (turns > _deadboltTurnsDone && _deadboltTurnsDone < 3) {
                          _deadboltTurnsDone = turns;
                          _haptics.itemPerfectionSnap();
                          _audio.playLock();
                          if (_deadboltTurnsDone >= 3) {
                            _deadlockSealed = true;
                            _audio.playSuccess();
                          }
                        } else {
                          _haptics.tickNudge();
                        }
                      });
                    },
                    child: Container(
                      width: 140,
                      height: 140,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(colors: [Color(0xFFFFD166), Color(0xFFD4AF37)]),
                        boxShadow: [
                          BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 10),
                        ],
                      ),
                      child: Transform.rotate(
                        angle: _keyRotationAngle * (math.pi / 180.0),
                        child: Center(
                          child: Container(
                            width: 12,
                            height: 70,
                            decoration: BoxDecoration(
                              color: const Color(0xFF2E2028),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Center(
                              child: Text("🔑", style: TextStyle(fontSize: 16)),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                  Positioned(
                    bottom: 20,
                    child: Text(
                      _deadlockSealed ? "DOOR DEADLOCKED WITH 3 PERFECT TURNS ✓" : "ROTATE KEY 360° (TURN $_deadboltTurnsDone/3)",
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Colors.white70),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // SCENARIO 3: BILATERAL MIRROR SYMMETRY DESK
  // =========================================================================
  Widget _buildMirrorSymmetryScenario() {
    double totalSymmetryDev = 0.0;
    for (final item in _deskItems) {
      final posErr = (item.rightPos - item.targetRightPos).distance;
      final rotErr = (item.rightAngle - item.targetRightAngle).abs();
      totalSymmetryDev += (posErr / 300.0) * 100.0 + (rotErr / 360.0) * 100.0;
    }
    final avgDev = totalSymmetryDev / _deskItems.length;
    final isSymmetrical = avgDev <= 0.100;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: isSymmetrical ? const Color(0xFF06D6A0) : const Color(0xFFFFCCD5)),
            ),
            child: Row(
              children: [
                const Text("🪞", style: TextStyle(fontSize: 26)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "BILATERAL MIRROR SYMMETRY",
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: isSymmetrical ? const Color(0xFF06D6A0) : const Color(0xFFFF0055)),
                      ),
                      const Text(
                        "Arrange the messy right-side items to reflect the left-side items with 0.1% accuracy!",
                        style: TextStyle(fontSize: 10, color: Color(0xFF5A444D)),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: isSymmetrical ? const Color(0xFF06D6A0) : const Color(0xFFFF70A6),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    "${avgDev.toStringAsFixed(3)}% DEV",
                    style: const TextStyle(fontSize: 11, fontFamily: 'monospace', fontWeight: FontWeight.w900, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFFFCCD5)),
              ),
              child: Stack(
                children: [
                  // Center Mirror Laser Plumb Line
                  Align(
                    alignment: Alignment.center,
                    child: Container(
                      width: 2,
                      color: const Color(0xFFFF5D8F).withValues(alpha: 0.6),
                    ),
                  ),

                  // Left Side Items (Reference)
                  for (final item in _deskItems)
                    Positioned(
                      left: item.leftRefPos.dx,
                      top: item.leftRefPos.dy,
                      child: Transform.rotate(
                        angle: item.leftRefAngle * (math.pi / 180.0),
                        child: _deskItemBadge(item, isInteractive: false),
                      ),
                    ),

                  // Right Side Items (Interactive Draggable)
                  for (int i = 0; i < _deskItems.length; i++)
                    Positioned(
                      left: _deskItems[i].rightPos.dx,
                      top: _deskItems[i].rightPos.dy,
                      child: GestureDetector(
                        onPanUpdate: (details) {
                          setState(() {
                            _selectedDeskItem = i;
                            _deskItems[i].rightPos += details.delta;
                            _haptics.tickNudge();
                          });
                        },
                        child: Transform.rotate(
                          angle: _deskItems[i].rightAngle * (math.pi / 180.0),
                          child: _deskItemBadge(_deskItems[i], isInteractive: true, isSelected: _selectedDeskItem == i),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 10),

          // Micro-Rotation Buttons for Selected Right Item
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                "Rotate '${_deskItems[_selectedDeskItem].name}': ",
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF4A343D)),
              ),
              IconButton(
                icon: const Icon(Icons.rotate_left, color: Color(0xFFFF70A6)),
                onPressed: () {
                  setState(() => _deskItems[_selectedDeskItem].rightAngle -= 2.0);
                  _haptics.tickNudge();
                },
              ),
              IconButton(
                icon: const Icon(Icons.rotate_right, color: Color(0xFFFF70A6)),
                onPressed: () {
                  setState(() => _deskItems[_selectedDeskItem].rightAngle += 2.0);
                  _haptics.tickNudge();
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _deskItemBadge(MirroredDeskItem item, {required bool isInteractive, bool isSelected = false}) {
    return Container(
      width: item.size.width + 30,
      height: item.size.height,
      decoration: BoxDecoration(
        color: item.color.withValues(alpha: isInteractive ? 0.9 : 0.6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isSelected ? const Color(0xFFFF0055) : Colors.white,
          width: isSelected ? 2.5 : 1.2,
        ),
        boxShadow: [
          BoxShadow(color: item.color.withValues(alpha: 0.3), blurRadius: 6),
        ],
      ),
      child: Center(
        child: Text(item.emoji, style: const TextStyle(fontSize: 20)),
      ),
    );
  }
}

class _ParticleCanvasPainter extends CustomPainter {
  final List<GrimeParticle> particles;
  final Offset? touchPos;
  final int tool;
  final bool sprayFoam;
  final bool uvLamp;

  _ParticleCanvasPainter({
    required this.particles,
    required this.touchPos,
    required this.tool,
    required this.sprayFoam,
    required this.uvLamp,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Marble countertop grid
    final gridPaint = Paint()
      ..color = const Color(0xFFF3EAEF)
      ..strokeWidth = 1.0;
    for (double x = 0; x < size.width; x += 30) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y < size.height; y += 30) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // UV Lamp illumination tint
    if (uvLamp) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width, size.height),
        Paint()..color = const Color(0xFF6B21A8).withValues(alpha: 0.15),
      );
    }

    // Draw Grime Particles
    for (final p in particles) {
      if (p.isCleaned) continue;

      final pPaint = Paint()
        ..color = uvLamp ? const Color(0xFF00FFCC) : p.color
        ..style = PaintingStyle.fill;
      canvas.drawCircle(p.pos, p.radius, pPaint);

      final tp = TextPainter(
        text: TextSpan(text: p.icon, style: TextStyle(fontSize: p.radius * 1.5)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, p.pos - Offset(tp.width / 2, tp.height / 2));
    }

    // Touch Scrub Indicator
    if (touchPos != null) {
      final scrubR = tool == 0 ? 32.0 : (tool == 1 ? 55.0 : 18.0);
      final scrubPaint = Paint()
        ..color = const Color(0xFFFF70A6).withValues(alpha: 0.25)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(touchPos!, scrubR, scrubPaint);

      final ringPaint = Paint()
        ..color = const Color(0xFFFF5D8F)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0;
      canvas.drawCircle(touchPos!, scrubR, ringPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _ParticleCanvasPainter oldDelegate) => true;
}
