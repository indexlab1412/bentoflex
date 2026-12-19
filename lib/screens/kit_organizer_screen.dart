import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../services/haptics_manager.dart';
import '../services/audio_manager.dart';

/// Represents a molded recessed cavity in a kit or organizer tray.
class KitSlot {
  final String id;
  final String name;
  final Offset position;
  final Size size;
  final String expectedItemId;
  final String shapeType;
  final int heightOrderRank; // 1 = tallest to N = shortest
  final String displayCategory; // E.g. "Mirror", "Brush"

  const KitSlot({
    required this.id,
    required this.name,
    required this.position,
    required this.size,
    required this.expectedItemId,
    required this.shapeType,
    this.heightOrderRank = 1,
    this.displayCategory = "",
  });
}

/// Represents an item that can be dragged into slots and cleaned.
class KitItem {
  final String id;
  final String name;
  final String targetSlotId;
  final Size size;
  final String shapeType;
  final Color primaryColor;
  final Color secondaryColor;
  final Color accentColor;
  final String emoji;
  final String details;
  final int heightOrderIndex; // 1 (tallest) .. 7 (shortest)
  final double heightPx;

  // Placement & physics state
  bool isPlaced;
  bool isSnapped; // True if seated in slot
  bool isTrueAligned; // True only if 0.0° tilt
  String? currentSlotId;
  Offset currentPos;
  double currentTilt; // Degrees: 2.0 when initially snapped, 0.0 when true-aligned
  int zIndex;

  // Smudge, Contamination & Micro-smudge state
  double smudgeLevel; // 0.0 (clean) to 1.0 (dirty)
  bool hasFingerprint; // Micro-fingerprint
  bool isMicroSmudge; // Hidden unless inspected under Glare
  bool isMicroDiscovered; // Revealed by Glare inspection

  KitItem({
    required this.id,
    required this.name,
    required this.targetSlotId,
    required this.size,
    required this.shapeType,
    required this.primaryColor,
    required this.secondaryColor,
    required this.accentColor,
    required this.emoji,
    required this.details,
    required this.heightOrderIndex,
    required this.heightPx,
    this.isPlaced = false,
    this.isSnapped = false,
    this.isTrueAligned = false,
    this.currentSlotId,
    Offset? initialPos,
    this.currentTilt = 0.0,
    this.zIndex = 0,
    this.smudgeLevel = 0.0,
    this.hasFingerprint = false,
    this.isMicroSmudge = false,
    this.isMicroDiscovered = false,
  }) : currentPos = initialPos ?? Offset.zero;

  KitItem clone() {
    return KitItem(
      id: id,
      name: name,
      targetSlotId: targetSlotId,
      size: size,
      shapeType: shapeType,
      primaryColor: primaryColor,
      secondaryColor: secondaryColor,
      accentColor: accentColor,
      emoji: emoji,
      details: details,
      heightOrderIndex: heightOrderIndex,
      heightPx: heightPx,
      isPlaced: isPlaced,
      isSnapped: isSnapped,
      isTrueAligned: isTrueAligned,
      currentSlotId: currentSlotId,
      initialPos: currentPos,
      currentTilt: currentTilt,
      zIndex: zIndex,
      smudgeLevel: smudgeLevel,
      hasFingerprint: hasFingerprint,
      isMicroSmudge: isMicroSmudge,
      isMicroDiscovered: isMicroDiscovered,
    );
  }
}

/// A complete organizing theme scenario.
class KitScenario {
  final String id;
  final String title;
  final String subtitle;
  final String emoji;
  final Color themeColor;
  final Size boardSize;
  final Rect trayArea; // The molded case bounding rect
  final Rect messyArea; // The messy table bounding rect
  final List<KitSlot> slots;
  final List<KitItem> items;

  const KitScenario({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.emoji,
    required this.themeColor,
    required this.boardSize,
    required this.trayArea,
    required this.messyArea,
    required this.slots,
    required this.items,
  });
}

class KitOrganizerScreen extends StatefulWidget {
  const KitOrganizerScreen({super.key});

  @override
  State<KitOrganizerScreen> createState() => _KitOrganizerScreenState();
}

class _KitOrganizerScreenState extends State<KitOrganizerScreen> {
  final HapticsManager _haptics = HapticsManager();
  final AudioManager _audio = AudioManager();

  int _selectedScenarioIdx = 0;
  late List<KitScenario> _scenarios;
  late KitScenario _activeScenario;
  late List<KitItem> _activeItems;

  // Draggable items
  KitItem? _draggingItem;
  Offset _dragTouchOffset = Offset.zero;
  String _lastFeedbackText = "Clean smudges with the cloth, then place items into the tray from Tallest to Shortest.";
  bool _isCompleted = false;
  final bool _isHardcoreMode = false;
  int _highestZIndex = 100;

  // Gameplay mechanics & tension engine
  bool _isCalmMode = false;
  bool _isGlareMode = false; // Glare inspection to reveal micro-smudges
  double _anxietyMeter = 0.02; // 0.0 to 1.0 thin bar
  int _comboCount = 0; // Pitch raises with consecutive snaps

  // Cleaning cloth & station
  Offset _clothPos = const Offset(310, 480);
  bool _isDraggingCloth = false;
  Offset _clothDragOffset = Offset.zero;
  double _clothDirtLevel = 0.0; // 0.0 (fresh) to 1.0 (grimy streaks)
  bool _isRinsingCloth = false;
  final Rect _rinseBowlRect = const Rect.fromLTWH(295, 360, 110, 95);

  // Pressure spike disruptors
  bool _flyActive = false;
  Offset _flyPos = const Offset(200, 120);
  double _flyTimer = 0.0;
  double _flyCooldown = 0.0;
  String? _flyTargetItemId;
  double _shelfDisruptorTilt = 0.0;

  // Tickers & Timers
  Timer? _gameLoopTimer;
  Timer? _startDelayTimer;
  DateTime _lastHeartbeatTime = DateTime.now();

  @override
  void initState() {
    super.initState();
    _initScenarios();
    _loadScenario(0);
    // 0-3 seconds: Calm opening, meter starts creeping at 3s
    _startDelayTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) _startGameLoop();
    });
  }

  @override
  void dispose() {
    _startDelayTimer?.cancel();
    _gameLoopTimer?.cancel();
    super.dispose();
  }

  void _startGameLoop() {
    if (_gameLoopTimer != null && _gameLoopTimer!.isActive) return;
    _gameLoopTimer?.cancel();
    _gameLoopTimer = Timer.periodic(const Duration(milliseconds: 150), (timer) {
      if (!mounted) return;
      _tickGameEngine();
    });
  }

  void _tickGameEngine() {
    if (_isCompleted) return;

    setState(() {
      // 1. Gentle anxiety meter creep (balanced so player is never rushed)
      if (!_isCalmMode) {
        _anxietyMeter = math.min(1.0, _anxietyMeter + 0.0003);
      }

      // 2. Contamination: If smudged brush/item is sitting near clean items on table
      _checkContamination();

      // 3. Heartbeat audio & haptic pulse when meter > 50%
      if (!_isCalmMode && _anxietyMeter >= 0.50) {
        final now = DateTime.now();
        final intervalMs = _anxietyMeter >= 0.75 ? 1200 : 1800;
        if (now.difference(_lastHeartbeatTime).inMilliseconds > intervalMs) {
          _lastHeartbeatTime = now;
          _audio.playHeartbeat();
          _haptics.heartbeatThump();
        }
      }

      // 4. Pressure spike (>75%): Fly disruptor spawns with cooldown
      if (!_isCalmMode && _anxietyMeter >= 0.75) {
        _shelfDisruptorTilt = 1.0;
        _tickFlyDisruptor();
      } else {
        _shelfDisruptorTilt = 0.0;
        _flyActive = false;
        if (_flyCooldown > 0.0) _flyCooldown -= 0.15;
      }
    });
  }

  void _checkContamination() {
    for (final source in _activeItems) {
      if (source.isPlaced || source.smudgeLevel < 0.40) continue;

      final srcCenter = source.currentPos + Offset(source.size.width / 2, source.size.height / 2);

      for (final target in _activeItems) {
        if (target.id == source.id || target.isPlaced) continue;

        final tgtCenter = target.currentPos + Offset(target.size.width / 2, target.size.height / 2);
        final dist = (srcCenter - tgtCenter).distance;

        // Proximity contamination within 72px!
        if (dist < 72.0 && target.smudgeLevel < 0.85) {
          target.smudgeLevel = math.min(0.85, target.smudgeLevel + 0.002);
          if (target.smudgeLevel > 0.15) {
            _lastFeedbackText = "⚠️ Contamination spreading from ${source.name}! Keep items apart on the table.";
          }
        }
      }
    }
  }

  void _tickFlyDisruptor() {
    if (_flyCooldown > 0.0) {
      _flyCooldown -= 0.15;
      return;
    }

    if (!_flyActive) {
      final placedItems = _activeItems.where((it) => it.isPlaced && it.isSnapped).toList();
      if (placedItems.isNotEmpty) {
        final target = placedItems[math.Random().nextInt(placedItems.length)];
        _flyActive = true;
        _flyTargetItemId = target.id;
        _flyPos = target.currentPos + Offset(target.size.width / 2, target.size.height / 2);
        _flyTimer = 0.0;
        _audio.playFlyBuzz();
        _lastFeedbackText = "🪰 FLY ALERT! Tap to swat fly away from ${target.name}!";
      }
    } else {
      _flyTimer += 0.15;
      _flyPos += Offset(math.sin(_flyTimer * 4) * 1.2, math.cos(_flyTimer * 3) * 1.2);

      // Generous 7.0 seconds window for player to swat the fly!
      if (_flyTimer >= 7.0 && _flyTargetItemId != null) {
        final target = _activeItems.firstWhere((it) => it.id == _flyTargetItemId);
        target.smudgeLevel = 0.65;
        _flyActive = false;
        _flyTargetItemId = null;
        _flyCooldown = 30.0; // 30 seconds cooldown!
        _lastFeedbackText = "The fly re-dirtied ${target.name}! Wipe it clean with the cloth.";
        _audio.playRejectionWobble();
        _haptics.deviationWarning();
      }
    }
  }

  void _shooFly() {
    if (_flyActive) {
      setState(() {
        _flyActive = false;
        _flyTargetItemId = null;
        _flyTimer = 0.0;
        _flyCooldown = 35.0; // 35 seconds cooldown after swatting!
        _lastFeedbackText = "💨 SWATTED! The fly was shooed away! Items are safe.";
        if (!_isCalmMode) {
          _anxietyMeter = math.max(0.0, _anxietyMeter - 0.12); // Rewarding drop in anxiety!
        }
      });
      _audio.playClick();
      _haptics.itemPerfectionSnap();
    }
  }

  void _initScenarios() {
    _scenarios = [
      // Scenario 0: Velvet Vanity Dressing Case - The 7 Cosmetic Items Driver!
      KitScenario(
        id: "cosmetics",
        title: "Velvet Vanity Dressing Case",
        subtitle: "Sort irregular brushes, curved eyelash curler, teardrop sponge & heart compact",
        emoji: "💄",
        themeColor: const Color(0xFFFF5D8F),
        boardSize: const Size(420, 700),
        trayArea: const Rect.fromLTWH(12, 12, 396, 320),
        messyArea: const Rect.fromLTWH(12, 350, 396, 335),
        slots: const [
          // Order: Tallest to Shortest (1 to 7) - NO 'px' labels! Clean categories!
          KitSlot(
            id: "slot_mirror",
            name: "Ornate Hand Mirror",
            position: Offset(20, 20),
            size: Size(75, 165),
            expectedItemId: "item_mirror",
            shapeType: "mirror",
            heightOrderRank: 1,
            displayCategory: "Mirror",
          ),
          KitSlot(
            id: "slot_long_brush",
            name: "Long Sable Brush",
            position: Offset(105, 20),
            size: Size(30, 160),
            expectedItemId: "item_long_brush",
            shapeType: "long_brush",
            heightOrderRank: 2,
            displayCategory: "Brush",
          ),
          KitSlot(
            id: "slot_curler",
            name: "Eyelash Curler",
            position: Offset(148, 55),
            size: Size(75, 115),
            expectedItemId: "item_curler",
            shapeType: "curler",
            heightOrderRank: 3,
            displayCategory: "Curler",
          ),
          KitSlot(
            id: "slot_perfume",
            name: "Atomizer Perfume",
            position: Offset(234, 65),
            size: Size(65, 105),
            expectedItemId: "item_perfume",
            shapeType: "perfume",
            heightOrderRank: 4,
            displayCategory: "Perfume",
          ),
          KitSlot(
            id: "slot_lipstick",
            name: "Ruby Lipstick",
            position: Offset(312, 75),
            size: Size(45, 95),
            expectedItemId: "item_lipstick",
            shapeType: "lipstick",
            heightOrderRank: 5,
            displayCategory: "Lipstick",
          ),
          KitSlot(
            id: "slot_heart",
            name: "Heart Compact",
            position: Offset(48, 200),
            size: Size(85, 85),
            expectedItemId: "item_heart",
            shapeType: "heart",
            heightOrderRank: 6,
            displayCategory: "Compact",
          ),
          KitSlot(
            id: "slot_sponge",
            name: "Teardrop Sponge",
            position: Offset(155, 200),
            size: Size(65, 85),
            expectedItemId: "item_sponge",
            shapeType: "teardrop",
            heightOrderRank: 7,
            displayCategory: "Sponge",
          ),
        ],
        items: [
          KitItem(
            id: "item_mirror",
            name: "Ornate Hand Mirror",
            targetSlotId: "slot_mirror",
            size: const Size(75, 165),
            shapeType: "mirror",
            primaryColor: const Color(0xFFFFD166),
            secondaryColor: const Color(0xFFF0F8FF),
            accentColor: const Color(0xFFB8977E),
            emoji: "🪞",
            details: "Beveled glass with filigree rococo gold frame",
            heightOrderIndex: 1,
            heightPx: 165,
            smudgeLevel: 0.0,
          ),
          KitItem(
            id: "item_long_brush",
            name: "Long Sable Brush",
            targetSlotId: "slot_long_brush",
            size: const Size(30, 160),
            shapeType: "long_brush",
            primaryColor: const Color(0xFF5A189A),
            secondaryColor: const Color(0xFF9D4EDD),
            accentColor: const Color(0xFFFFD166),
            emoji: "🖌️",
            details: "Slim sable detailing brush with gold ferrule",
            heightOrderIndex: 2,
            heightPx: 160,
            smudgeLevel: 0.75, // Smudged!
          ),
          KitItem(
            id: "item_curler",
            name: "Eyelash Curler",
            targetSlotId: "slot_curler",
            size: const Size(75, 115),
            shapeType: "curler",
            primaryColor: const Color(0xFFE29578),
            secondaryColor: const Color(0xFFFFDDD2),
            accentColor: const Color(0xFF006D77),
            emoji: "✨",
            details: "Rose-gold steel hinge with silicone cushion pad",
            heightOrderIndex: 3,
            heightPx: 115,
            smudgeLevel: 0.0,
          ),
          KitItem(
            id: "item_perfume",
            name: "Atomizer Perfume",
            targetSlotId: "slot_perfume",
            size: const Size(65, 105),
            shapeType: "perfume",
            primaryColor: const Color(0xFFB5179E),
            secondaryColor: const Color(0xFFF72585),
            accentColor: const Color(0xFFFFD166),
            emoji: "🧴",
            details: "Cut crystal bottle with gold pump bulb",
            heightOrderIndex: 4,
            heightPx: 105,
            smudgeLevel: 0.65, // Smudged!
          ),
          KitItem(
            id: "item_lipstick",
            name: "Ruby Bullet Lipstick",
            targetSlotId: "slot_lipstick",
            size: const Size(45, 95),
            shapeType: "lipstick",
            primaryColor: const Color(0xFFD90429),
            secondaryColor: const Color(0xFF2B2D42),
            accentColor: const Color(0xFFFFD166),
            emoji: "💄",
            details: "Heavy magnetic black lacquer and polished ruby tip",
            heightOrderIndex: 5,
            heightPx: 95,
            smudgeLevel: 0.0,
            hasFingerprint: true, // Micro-fingerprint
            isMicroSmudge: true,
          ),
          KitItem(
            id: "item_heart",
            name: "Heart Compact",
            targetSlotId: "slot_heart",
            size: const Size(85, 85),
            shapeType: "heart",
            primaryColor: const Color(0xFFFF758F),
            secondaryColor: const Color(0xFFFF4D6D),
            accentColor: const Color(0xFFFFD166),
            emoji: "💖",
            details: "Enamelled blush compact with gilded latch",
            heightOrderIndex: 6,
            heightPx: 85,
            smudgeLevel: 0.85, // Smudged!
          ),
          KitItem(
            id: "item_sponge",
            name: "Teardrop Sponge",
            targetSlotId: "slot_sponge",
            size: const Size(65, 85),
            shapeType: "teardrop",
            primaryColor: const Color(0xFFFF85A1),
            secondaryColor: const Color(0xFFFBB1BD),
            accentColor: const Color(0xFFFFC6FF),
            emoji: "🧽",
            details: "Velvety latex-free precision blender sponge",
            heightOrderIndex: 7,
            heightPx: 85,
            smudgeLevel: 0.0,
          ),
        ],
      ),
      // Scenario 1: Gunmetal Hardware Tackle Case
      KitScenario(
        id: "hardware",
        title: "Gunmetal Hardware Tackle Case",
        subtitle: "Recessed foam cutouts for precision mechanics",
        emoji: "🔧",
        themeColor: const Color(0xFF4361EE),
        boardSize: const Size(420, 700),
        trayArea: const Rect.fromLTWH(12, 12, 396, 320),
        messyArea: const Rect.fromLTWH(12, 350, 396, 335),
        slots: const [
          KitSlot(
            id: "slot_scissors",
            name: "Precision Shear",
            position: Offset(24, 25),
            size: Size(95, 160),
            expectedItemId: "item_scissors",
            shapeType: "scissors",
            heightOrderRank: 1,
            displayCategory: "Shear",
          ),
          KitSlot(
            id: "slot_wrench",
            name: "Micro Caliper",
            position: Offset(130, 25),
            size: Size(45, 140),
            expectedItemId: "item_wrench",
            shapeType: "long_brush",
            heightOrderRank: 2,
            displayCategory: "Caliper",
          ),
        ],
        items: [
          KitItem(
            id: "item_scissors",
            name: "Precision Shear",
            targetSlotId: "slot_scissors",
            size: const Size(95, 160),
            shapeType: "scissors",
            primaryColor: const Color(0xFF3A0CA3),
            secondaryColor: const Color(0xFF4CC9F0),
            accentColor: const Color(0xFFFFD166),
            emoji: "✂️",
            details: "Titanium nitride shear",
            heightOrderIndex: 1,
            heightPx: 160,
          ),
          KitItem(
            id: "item_wrench",
            name: "Micro Caliper",
            targetSlotId: "slot_wrench",
            size: const Size(45, 140),
            shapeType: "long_brush",
            primaryColor: const Color(0xFF4895EF),
            secondaryColor: const Color(0xFF4CC9F0),
            accentColor: const Color(0xFF2B2D42),
            emoji: "🔩",
            details: "Stainless micro caliper",
            heightOrderIndex: 2,
            heightPx: 140,
          ),
        ],
      ),
      // Scenario 2: Pastel Drafting Bento Case
      KitScenario(
        id: "stationery",
        title: "Pastel Drafting Bento Case",
        subtitle: "Japanese stationery fitted precisely",
        emoji: "📐",
        themeColor: const Color(0xFF06D6A0),
        boardSize: const Size(420, 700),
        trayArea: const Rect.fromLTWH(12, 12, 396, 320),
        messyArea: const Rect.fromLTWH(12, 350, 396, 335),
        slots: const [
          KitSlot(
            id: "slot_triangle",
            name: "Drafting Triangle",
            position: Offset(24, 25),
            size: Size(130, 130),
            expectedItemId: "item_triangle",
            shapeType: "triangle",
            heightOrderRank: 1,
            displayCategory: "Triangle",
          ),
        ],
        items: [
          KitItem(
            id: "item_triangle",
            name: "Drafting Triangle",
            targetSlotId: "slot_triangle",
            size: const Size(130, 130),
            shapeType: "triangle",
            primaryColor: const Color(0xFF4CC9F0),
            secondaryColor: const Color(0xFFFFF0F5),
            accentColor: const Color(0xFF7209B7),
            emoji: "📐",
            details: "45-degree drafting triangle",
            heightOrderIndex: 1,
            heightPx: 130,
          ),
        ],
      ),
    ];
  }

  void _loadScenario(int index) {
    setState(() {
      _selectedScenarioIdx = index;
      _activeScenario = _scenarios[index];
      _activeItems = _activeScenario.items.map((it) => it.clone()).toList();
      _draggingItem = null;
      _lastFeedbackText = "Clean smudges with the cloth, then place items into the tray from Tallest to Shortest.";
      _isCompleted = false;
      _highestZIndex = 100;
      _anxietyMeter = 0.02;
      _comboCount = 0;
      _clothDirtLevel = 0.0;
      _clothPos = const Offset(310, 480);
      _flyActive = false;
      _scatterItemsInMessyArea();
    });
  }

  void _scatterItemsInMessyArea() {
    final area = _activeScenario.messyArea;
    final rng = math.Random(101 + _selectedScenarioIdx);

    final offsets = [
      Offset(area.left + 15, area.top + 30),
      Offset(area.left + 105, area.top + 20),
      Offset(area.left + 155, area.top + 60),
      Offset(area.left + 235, area.top + 35),
      Offset(area.left + 25, area.top + 160),
      Offset(area.left + 115, area.top + 175),
      Offset(area.left + 215, area.top + 165),
    ];

    for (int i = 0; i < _activeItems.length; i++) {
      final item = _activeItems[i];
      if (item.isPlaced) continue;

      final basePos = offsets[i % offsets.length];
      final jitterX = (rng.nextDouble() * 14.0 - 7.0);
      final jitterY = (rng.nextDouble() * 12.0 - 6.0);
      final tilt = (rng.nextDouble() * 24.0 - 12.0);

      item.currentPos = _clampPosToArea(basePos + Offset(jitterX, jitterY), item.size, area);
      item.currentTilt = tilt;
      item.isPlaced = false;
      item.isSnapped = false;
      item.isTrueAligned = false;
      item.currentSlotId = null;
      item.zIndex = i;
    }
  }

  void _retrieveAllLooseItems() {
    setState(() {
      final area = _activeScenario.messyArea;
      double curX = area.left + 16;
      double curY = area.top + 24;

      for (final item in _activeItems) {
        if (!item.isPlaced) {
          item.currentPos = Offset(curX, curY);
          item.currentTilt = 0.0;
          curX += item.size.width + 16;
          if (curX > area.right - 80) {
            curX = area.left + 16;
            curY += 90;
          }
        }
      }
      _lastFeedbackText = "Arranged all loose items neatly onto the dressing table.";
    });
    _haptics.tickNudge();
  }

  Offset _clampPosToArea(Offset pos, Size itemSize, Rect area) {
    final maxX = area.right - itemSize.width - 4;
    final maxY = area.bottom - itemSize.height - 4;
    return Offset(
      pos.dx.clamp(area.left + 4, math.max(area.left + 4, maxX)),
      pos.dy.clamp(area.top + 4, math.max(area.top + 4, maxY)),
    );
  }

  Offset _clampToBoard(Offset pos, Size itemSize) {
    final maxX = _activeScenario.boardSize.width - itemSize.width - 8;
    final maxY = _activeScenario.boardSize.height - itemSize.height - 8;
    return Offset(
      pos.dx.clamp(8.0, math.max(8.0, maxX)),
      pos.dy.clamp(8.0, math.max(8.0, maxY)),
    );
  }

  void _onPointerDown(PointerDownEvent event) {
    _startGameLoop();
    final localPos = event.localPosition;

    // 1. FAIL-SAFE FLY SWAT (120px radius or upper tray touch) - Shoo fly and NEVER touch item underneath!
    if (_flyActive) {
      if ((localPos - _flyPos).distance < 120.0 || localPos.dy < _activeScenario.trayArea.bottom + 20) {
        _shooFly();
        return;
      }
    }

    // 2. Cleaning Cloth Hit
    final clothRect = Rect.fromCircle(center: _clothPos, radius: 45.0);
    if (clothRect.contains(localPos)) {
      if (_clothDirtLevel > 0.05) {
        _rinseCloth();
        return;
      }
      setState(() {
        _isDraggingCloth = true;
        _clothDragOffset = localPos - _clothPos;
      });
      _haptics.tickNudge();
      return;
    }

    // 3. Porcelain Rinse Bowl Hit
    if (_rinseBowlRect.contains(localPos)) {
      _rinseCloth();
      return;
    }

    // 4. Hit test items in reverse z-order
    final sortedByZ = List<KitItem>.from(_activeItems)
      ..sort((a, b) => b.zIndex.compareTo(a.zIndex));

    for (final item in sortedByZ) {
      final itemRect = Rect.fromLTWH(
        item.currentPos.dx,
        item.currentPos.dy,
        item.size.width,
        item.size.height,
      );

      if (itemRect.inflate(14.0).contains(localPos)) {
        // A. Placed items: tap only true-aligns!
        if (item.isPlaced && item.isSnapped) {
          if (!item.isTrueAligned && item.currentTilt.abs() > 0.4) {
            _nudgeToTrueAlignment(item);
            return;
          }
          _haptics.tickNudge();
          _lastFeedbackText = "${item.name} is seated flush and true-aligned at 0.0°! ✨";
          return;
        }

        // B. Unplaced item: grab to drag
        setState(() {
          _draggingItem = item;
          _dragTouchOffset = localPos - item.currentPos;
          _highestZIndex++;
          item.zIndex = _highestZIndex;
        });
        _haptics.tickNudge();
        return;
      }
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    final localPos = event.localPosition;

    // A. Dragging Cleaning Cloth
    if (_isDraggingCloth) {
      setState(() {
        _clothPos = localPos - _clothDragOffset;
      });
      _scrubWithCloth(_clothPos);
      if (_rinseBowlRect.contains(_clothPos)) {
        _rinseCloth();
      }
      return;
    }

    // B. Dragging Item
    if (_draggingItem == null) return;

    final item = _draggingItem!;
    setState(() {
      item.currentPos = _clampToBoard(localPos - _dragTouchOffset, item.size);
      item.currentTilt = 0.0;
    });

    final itemCenter = item.currentPos + Offset(item.size.width / 2, item.size.height / 2);
    for (final slot in _activeScenario.slots) {
      final slotCenter = slot.position + Offset(slot.size.width / 2, slot.size.height / 2);
      if ((slotCenter - itemCenter).distance < 45.0) {
        if (slot.id == item.targetSlotId) {
          _haptics.hoverSlotTick();
        }
        break;
      }
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    if (_isDraggingCloth) {
      setState(() {
        _isDraggingCloth = false;
      });
      if (_rinseBowlRect.contains(_clothPos)) {
        _rinseCloth();
      }
      return;
    }

    if (_draggingItem == null) return;

    final item = _draggingItem!;
    final itemCenter = item.currentPos + Offset(item.size.width / 2, item.size.height / 2);

    KitSlot? nearestSlot;
    double minDistance = double.infinity;

    for (final slot in _activeScenario.slots) {
      final slotCenter = slot.position + Offset(slot.size.width / 2, slot.size.height / 2);
      final dist = (slotCenter - itemCenter).distance;
      if (dist < 60.0 && dist < minDistance) {
        minDistance = dist;
        nearestSlot = slot;
      }
    }

    if (nearestSlot != null) {
      final targetSlot = nearestSlot;
      if (targetSlot.id == item.targetSlotId) {
        final unplacedTallerItems = _activeItems.where(
          (other) => other.heightOrderIndex < item.heightOrderIndex && !other.isSnapped,
        ).toList();

        if (unplacedTallerItems.isNotEmpty) {
          final tallerNames = unplacedTallerItems.map((e) => "${e.emoji} ${e.name}").join(', ');
          setState(() {
            item.isPlaced = false;
            item.isSnapped = false;
            item.currentSlotId = null;
            item.currentTilt = (math.Random().nextBool() ? 12.0 : -12.0);
            item.currentPos = _clampPosToArea(
              Offset(
                _activeScenario.messyArea.left + 30 + math.Random().nextDouble() * 180,
                _activeScenario.messyArea.top + 30 + math.Random().nextDouble() * 140,
              ),
              item.size,
              _activeScenario.messyArea,
            );
            _lastFeedbackText = "❌ Order Logic: Place taller items ($tallerNames) before ${item.name}!";
            if (!_isCalmMode) {
              _anxietyMeter = math.min(1.0, _anxietyMeter + 0.04);
            }
          });
          _haptics.rejectionWobble();
          _audio.playRejectionWobble();
        } else {
          setState(() {
            item.isPlaced = true;
            item.isSnapped = true;
            item.isTrueAligned = false;
            item.currentSlotId = targetSlot.id;
            item.currentPos = targetSlot.position;
            item.currentTilt = 2.0; // 2° tilt!
            _lastFeedbackText = "✓ Snapped into slot #${targetSlot.heightOrderRank}! Notice the slight 2° tilt? Tap it to click into 0.0° true alignment.";
            if (!_isCalmMode) {
              _anxietyMeter = math.max(0.0, _anxietyMeter - 0.04);
            }
          });
          _audio.playClick();
          _haptics.itemPerfectionSnap();
        }
      } else {
        setState(() {
          item.isPlaced = false;
          item.isSnapped = false;
          item.currentSlotId = null;
          item.currentTilt = 12.0;
          _lastFeedbackText = "❌ Wrong molded cavity! This silhouette doesn't match ${item.name}.";
          if (!_isCalmMode) {
            _anxietyMeter = math.min(1.0, _anxietyMeter + 0.03);
          }
        });
        _haptics.rejectionWobble();
        _audio.playRejectionWobble();
      }
    } else {
      setState(() {
        item.isPlaced = false;
        item.isSnapped = false;
        item.isTrueAligned = false;
        item.currentSlotId = null;
        item.currentTilt = (math.Random().nextDouble() * 16.0 - 8.0);
        item.currentPos = _clampPosToArea(item.currentPos, item.size, _activeScenario.messyArea);
        _lastFeedbackText = "${item.name} is resting on the dressing table. Drag it into its slot above!";
      });
      _haptics.tickNudge();
    }

    setState(() {
      _draggingItem = null;
    });

    _checkCompletion();
  }

  void _nudgeToTrueAlignment(KitItem item) {
    setState(() {
      item.currentTilt = 0.0;
      item.isTrueAligned = true;
      _comboCount++;
      _lastFeedbackText = "✨ TRUE ALIGNMENT (0.0°)! Firm lock achieved. Combo: x$_comboCount!";
      if (!_isCalmMode) {
        _anxietyMeter = math.max(0.0, _anxietyMeter - 0.06);
      }
    });
    _haptics.firmAlignmentClick();
    _audio.playComboSnap(_comboCount);
    _checkCompletion();
  }

  void _scrubWithCloth(Offset brushPos) {
    for (final item in _activeItems) {
      final itemRect = Rect.fromLTWH(item.currentPos.dx, item.currentPos.dy, item.size.width, item.size.height);

      if (itemRect.inflate(12.0).contains(brushPos)) {
        if (_clothDirtLevel >= 0.55) {
          setState(() {
            item.smudgeLevel = math.min(1.0, item.smudgeLevel + 0.05);
            _lastFeedbackText = "⚠️ The cloth is grimy! Tap the 💧 Rinse Bowl to wash it before wiping!";
            if (!_isCalmMode) {
              _anxietyMeter = math.min(1.0, _anxietyMeter + 0.02);
            }
          });
          _haptics.deviationWarning();
          return;
        }

        if (item.smudgeLevel > 0.0 || (item.hasFingerprint && item.isMicroDiscovered)) {
          setState(() {
            item.smudgeLevel = math.max(0.0, item.smudgeLevel - 0.24);
            if (item.smudgeLevel == 0.0 && item.hasFingerprint && item.isMicroDiscovered) {
              item.hasFingerprint = false;
            }
            _clothDirtLevel = math.min(1.0, _clothDirtLevel + 0.10);
            _lastFeedbackText = "Squeak! Wiping ${item.name}... Smudge fading in layers. (Cloth: ${(_clothDirtLevel * 100).toInt()}% dirty)";
            if (!_isCalmMode) {
              _anxietyMeter = math.max(0.0, _anxietyMeter - 0.03);
            }
          });
          _audio.playWipeSqueak();
          _haptics.tickNudge();
        }
        return;
      }
    }
  }

  void _rinseCloth() {
    if (_isRinsingCloth) return;
    setState(() {
      _isRinsingCloth = true;
      _clothDirtLevel = 0.0;
      _clothPos = const Offset(340, 410);
      _flyActive = false; // Rinsing cloth clears the air
      _flyCooldown = 25.0; // 25s cooldown
      _lastFeedbackText = "🫧 CLOTH CLEANED & READY FOR USE! 100% spotless fresh.";
      if (!_isCalmMode) {
        _anxietyMeter = math.max(0.0, _anxietyMeter - 0.18); // Big anxiety relief!
      }
    });
    _audio.playRinseWater();
    _haptics.itemPerfectionSnap();

    Future.delayed(const Duration(milliseconds: 1200), () {
      if (mounted) {
        setState(() {
          _isRinsingCloth = false;
        });
      }
    });
  }

  void _checkCompletion() {
    final allPlaced = _activeItems.every((it) => it.isSnapped);
    final allClean = _activeItems.every((it) => it.smudgeLevel <= 0.05 && (!it.hasFingerprint || it.isMicroDiscovered == false));

    if (allPlaced && allClean && !_isCompleted) {
      setState(() {
        _isCompleted = true;
        _anxietyMeter = 0.0;
        _shelfDisruptorTilt = 0.0;
        _flyActive = false;
        _lastFeedbackText = "🎉 FLAWLESS! Warm chord resolves. Every cosmetic is clean and perfectly placed!";
      });

      _audio.playWarmReliefChord();
      _haptics.levelMasteredRhythm();
      _showCompletionDialog();
    }
  }

  void _showCompletionDialog() {
    final allAligned = _activeItems.every((it) => it.isTrueAligned || it.currentTilt.abs() < 0.2);
    final allClean = _activeItems.every((it) => it.smudgeLevel <= 0.01 && !it.hasFingerprint);

    int stars = 1;
    if (allClean) stars = 2;
    if (allClean && allAligned) stars = 3;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFFFF9F5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Row(
          children: [
            Text(_activeScenario.emoji, style: const TextStyle(fontSize: 28)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                "${_activeScenario.title} Complete!",
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Color(0xFF2E2028)),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (int i = 1; i <= 3; i++)
                  Icon(
                    Icons.star_rounded,
                    size: 38,
                    color: i <= stars ? const Color(0xFFFFD166) : const Color(0xFFE0D5D9),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFE8FDF5),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFF06D6A0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildStarRow("★ 1 Star", "All 7 cosmetics placed in height order", true),
                  _buildStarRow("★ 2 Stars", "All smudges & fingerprints wiped spotless", allClean),
                  _buildStarRow("★ 3 Stars", "Every item true-aligned with 0.0° tilt", allAligned),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _loadScenario(_selectedScenarioIdx);
            },
            child: const Text("REPLAY", style: TextStyle(color: Color(0xFF8A6B75), fontWeight: FontWeight.bold)),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              final nextIdx = (_selectedScenarioIdx + 1) % _scenarios.length;
              _loadScenario(nextIdx);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: _activeScenario.themeColor,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: const Text("NEXT ORGANIZER", style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildStarRow(String label, String detail, bool earned) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(earned ? Icons.check_circle : Icons.radio_button_unchecked, size: 14, color: earned ? const Color(0xFF06D6A0) : const Color(0xFF9E9E9E)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              "$label: $detail",
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: earned ? const Color(0xFF0F5132) : const Color(0xFF757575),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showHelpDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFFFF9F5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Row(
          children: [
            Text("💄", style: TextStyle(fontSize: 24)),
            SizedBox(width: 8),
            Text("How to Play", style: TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF2E2028))),
          ],
        ),
        content: const SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("1. CLEAN SMUDGES", style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: Color(0xFFFF5D8F))),
              Text("Drag the cloth over smudged items to wipe them clean. If the cloth gets dirty, dip it into the 💧 Water Rinse Bowl to wash it!\n", style: TextStyle(fontSize: 12, height: 1.3)),

              Text("2. TALL-TO-SHORT ORDER LOGIC", style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: Color(0xFFFF5D8F))),
              Text("Place items from tallest to shortest into the upper tray slots:\n#1 Mirror → #2 Brush → #3 Curler → #4 Perfume → #5 Lipstick → #6 Compact → #7 Sponge.\nShorter items reject if placed out of order!\n", style: TextStyle(fontSize: 12, height: 1.3)),

              Text("3. FIX THE 2° TILT (TRUE ALIGNMENT)", style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: Color(0xFFFF5D8F))),
              Text("When an item snaps into a slot, it locks with a 2° tilt. Tap it once to click into 0.0° true alignment for combo chimes and 3 stars!\n", style: TextStyle(fontSize: 12, height: 1.3)),

              Text("4. SHOO FLIES AWAY", style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: Color(0xFFFF5D8F))),
              Text("When a fly buzzes in, tap it or the top banner to swat it away before it dirties placed items!\n", style: TextStyle(fontSize: 12, height: 1.3)),

              Text("5. CATCH GLARE FOR MICRO-SMUDGES", style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: Color(0xFFFF5D8F))),
              Text("Tap the ☀️ Glare button to reveal hidden micro-fingerprints under angled light reflection.", style: TextStyle(fontSize: 12, height: 1.3)),
            ],
          ),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFF5D8F)),
            child: const Text("GOT IT 💖", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final snappedCount = _activeItems.where((it) => it.isSnapped).length;
    final sortedItems = List<KitItem>.from(_activeItems)
      ..sort((a, b) => a.zIndex.compareTo(b.zIndex));

    final saturation = _isCalmMode || _isCompleted ? 1.0 : math.max(0.45, 1.0 - (_anxietyMeter - 0.20) * 0.70);
    final vignetteOpacity = _isCalmMode || _isCompleted ? 0.0 : (_anxietyMeter > 0.20 ? math.min(0.65, (_anxietyMeter - 0.20) * 0.90) : 0.0);

    return Scaffold(
      backgroundColor: const Color(0xFFFAF6F0),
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
            Text(_activeScenario.emoji, style: const TextStyle(fontSize: 20)),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _activeScenario.title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF2E2028),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    "Tactile Molded Kit • $snappedCount/${_activeItems.length} Flush",
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: _activeScenario.themeColor),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.help_outline, size: 21, color: Color(0xFF8A6B75)),
            tooltip: "Game Rules & Guide",
            onPressed: _showHelpDialog,
          ),
          IconButton(
            icon: Icon(
              _isCalmMode ? Icons.spa : Icons.bolt,
              size: 20,
              color: _isCalmMode ? const Color(0xFF06D6A0) : const Color(0xFFFF5D8F),
            ),
            tooltip: _isCalmMode ? "Zen Mode Active (No Anxiety)" : "Toggle Calm / Anxiety Mode",
            onPressed: () {
              _haptics.tickNudge();
              setState(() {
                _isCalmMode = !_isCalmMode;
                if (_isCalmMode) {
                  _anxietyMeter = 0.0;
                  _flyActive = false;
                  _shelfDisruptorTilt = 0.0;
                }
              });
            },
          ),
          IconButton(
            icon: Icon(
              _isGlareMode ? Icons.wb_sunny : Icons.wb_sunny_outlined,
              size: 20,
              color: _isGlareMode ? const Color(0xFFFFD166) : const Color(0xFF8A6B75),
            ),
            tooltip: "Glare Reflection (Inspect Fingerprints)",
            onPressed: () {
              _haptics.tickNudge();
              setState(() {
                _isGlareMode = !_isGlareMode;
                if (_isGlareMode) {
                  for (final it in _activeItems) {
                    if (it.isMicroSmudge) it.isMicroDiscovered = true;
                  }
                  _lastFeedbackText = "☀️ Glare mode active: Catching reflection on fingerprints!";
                }
              });
            },
          ),
          IconButton(
            icon: const Icon(Icons.grid_view_rounded, size: 20, color: Color(0xFF8A6B75)),
            tooltip: "Arrange Loose Items on Table",
            onPressed: _retrieveAllLooseItems,
          ),
          PopupMenuButton<int>(
            tooltip: "Choose Organizer Scenario",
            icon: Icon(Icons.shelves, color: _activeScenario.themeColor),
            onSelected: _loadScenario,
            itemBuilder: (ctx) => [
              for (int i = 0; i < _scenarios.length; i++)
                PopupMenuItem(
                  value: i,
                  child: Row(
                    children: [
                      Text(_scenarios[i].emoji, style: const TextStyle(fontSize: 18)),
                      const SizedBox(width: 8),
                      Text(_scenarios[i].title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    ],
                  ),
                ),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.restart_alt, size: 20, color: Color(0xFF8A6B75)),
            tooltip: "Reset Scenario",
            onPressed: () {
              _haptics.tickNudge();
              _loadScenario(_selectedScenarioIdx);
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // 1. ANXIETY METER: Thin bar along top
            _buildAnxietyMeterHeader(),

            // 2. FIXED-HEIGHT FEEDBACK BANNER (Prevents any up/down screen layout shifting!)
            _buildFixedFeedbackBanner(),

            // 3. CENTRAL STATIC ORGANIZING BOARD (100% stable, never shifts on tap!)
            Expanded(
              child: ColorFiltered(
                colorFilter: ColorFilter.matrix(_getSaturationMatrix(saturation)),
                child: Stack(
                  children: [
                    Center(
                      child: FittedBox(
                        fit: BoxFit.contain,
                        child: Container(
                          width: _activeScenario.boardSize.width,
                          height: _activeScenario.boardSize.height,
                          margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF7EBE1), // Beechwood dressing table
                            borderRadius: BorderRadius.circular(28),
                            border: Border.all(color: const Color(0xFFE4C9B5), width: 4),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.12),
                                blurRadius: 24,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: Listener(
                            onPointerDown: _onPointerDown,
                            onPointerMove: _onPointerMove,
                            onPointerUp: _onPointerUp,
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                // A. BRIGHT ILLUMINATED LUXURY SATIN/VELVET TRAY (Clearly visible on all phones!)
                                Positioned(
                                  left: _activeScenario.trayArea.left,
                                  top: _activeScenario.trayArea.top,
                                  width: _activeScenario.trayArea.width,
                                  height: _activeScenario.trayArea.height,
                                  child: Transform.rotate(
                                    angle: _shelfDisruptorTilt * (math.pi / 180.0),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        gradient: const LinearGradient(
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                          colors: [
                                            Color(0xFF6B3B59), // Warm rich lit plum/rose velvet
                                            Color(0xFF4C243D), // Deep burgundy jewel tone
                                          ],
                                        ),
                                        borderRadius: BorderRadius.circular(22),
                                        border: Border.all(color: const Color(0xFFFFD166), width: 2.5), // Polished gold rim
                                        boxShadow: [
                                          BoxShadow(
                                            color: const Color(0xFF6B3B59).withValues(alpha: 0.35),
                                            blurRadius: 14,
                                            offset: const Offset(0, 4),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),

                                // B. Brass Divider Rail between Velvet Case and Messy Table
                                Positioned(
                                  left: 24,
                                  top: _activeScenario.trayArea.bottom + 6,
                                  width: _activeScenario.boardSize.width - 48,
                                  height: 6,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      gradient: const LinearGradient(
                                        colors: [Color(0xFFE0C097), Color(0xFFFFD166), Color(0xFFB8977E)],
                                      ),
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                  ),
                                ),

                                // C. Messy Dressing Table Label
                                Positioned(
                                  left: 24,
                                  top: _activeScenario.trayArea.bottom + 16,
                                  child: const Row(
                                    children: [
                                      Icon(Icons.inventory_2_outlined, size: 13, color: Color(0xFF8A6B75)),
                                      SizedBox(width: 5),
                                      Text(
                                        "DRESSING TABLE • UNSORTED PILE",
                                        style: TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: 0.8,
                                          color: Color(0xFF8A6B75),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),

                                // D. Porcelain Rinse Water Bowl on Dressing Table (Clearly Labeled!)
                                Positioned(
                                  left: _rinseBowlRect.left,
                                  top: _rinseBowlRect.top,
                                  width: _rinseBowlRect.width,
                                  height: _rinseBowlRect.height,
                                  child: _buildRinseBowl(),
                                ),

                                // E. Molded Recessed Cavities with Beautiful Illumination (NO 'px' text!)
                                for (final slot in _activeScenario.slots)
                                  Positioned(
                                    left: slot.position.dx,
                                    top: slot.position.dy,
                                    width: slot.size.width,
                                    height: slot.size.height,
                                    child: Transform.rotate(
                                      angle: _shelfDisruptorTilt * (math.pi / 180.0),
                                      child: _buildRecessedMold(slot),
                                    ),
                                  ),

                                // F. Placed & Scattered Items in Z-Order with Visual Dirt Chips
                                for (final item in sortedItems)
                                  Positioned(
                                    left: item.currentPos.dx,
                                    top: item.currentPos.dy,
                                    child: Transform.rotate(
                                      angle: (item.currentTilt + (item.isPlaced ? _shelfDisruptorTilt : 0.0)) * (math.pi / 180.0),
                                      child: _buildItemWidget(item),
                                    ),
                                  ),

                                // G. Cleaning Cloth with Direct Status and Tap Action
                                Positioned(
                                  left: _clothPos.dx - 36,
                                  top: _clothPos.dy - 36,
                                  child: _buildCleaningCloth(),
                                ),

                                // H. Large Swattable Fly Disruptor with Fail-Safe Swat Hitbox
                                if (_flyActive)
                                  Positioned(
                                    left: _flyPos.dx - 45,
                                    top: _flyPos.dy - 45,
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: _shooFly,
                                      child: Container(
                                        width: 90,
                                        height: 90,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: Colors.red.withValues(alpha: 0.18),
                                          shape: BoxShape.circle,
                                          border: Border.all(color: Colors.redAccent, width: 2.5),
                                        ),
                                        child: const Column(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Text("🪰", style: TextStyle(fontSize: 32)),
                                            Text(
                                              "TAP TO SWAT!",
                                              style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w900, color: Colors.red),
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
                      ),
                    ),

                    // Top Fly Alert Swat Banner (Fail-Safe: Tap anywhere on banner to swat fly!)
                    if (_flyActive)
                      Positioned(
                        top: 10,
                        left: 20,
                        right: 20,
                        child: GestureDetector(
                          onTap: _shooFly,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            decoration: BoxDecoration(
                              color: const Color(0xFFD90429),
                              borderRadius: BorderRadius.circular(14),
                              boxShadow: [
                                BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 10),
                              ],
                            ),
                            child: const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text("🪰", style: TextStyle(fontSize: 20)),
                                SizedBox(width: 8),
                                Text(
                                  "FLY ALERT! TAP HERE TO SWAT AWAY!",
                                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                    // Vignette Overlay for Pressure Spike
                    if (vignetteOpacity > 0.0)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: RadialGradient(
                                center: Alignment.center,
                                radius: 0.9,
                                colors: [
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: vignetteOpacity * 0.4),
                                  Colors.black.withValues(alpha: vignetteOpacity),
                                ],
                                stops: const [0.55, 0.85, 1.0],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAnxietyMeterHeader() {
    final pct = (_anxietyMeter * 100).toInt();
    final color = _isCalmMode
        ? const Color(0xFF06D6A0)
        : (_anxietyMeter < 0.20
            ? const Color(0xFF48CAE4)
            : (_anxietyMeter < 0.70 ? const Color(0xFFFFB703) : const Color(0xFFD90429)));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(
                    _isCalmMode ? Icons.spa : Icons.favorite,
                    size: 13,
                    color: color,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    _isCalmMode ? "ZEN CALM MODE" : "ANXIETY METER • $pct%",
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.6,
                      color: color,
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Text(
                    "Combo: x$_comboCount",
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF8A6B75)),
                  ),
                  const SizedBox(width: 10),
                  GestureDetector(
                    onTap: _showHelpDialog,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFCCD5),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        "Guide 📖",
                        style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFF5A189A)),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 3),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: _isCalmMode ? 0.0 : _anxietyMeter,
              minHeight: 4,
              backgroundColor: const Color(0xFFE9ECEF),
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ],
      ),
    );
  }

  /// STRICT FIXED-HEIGHT BANNER (48px) - Absolutely prevents the screen from bouncing up and down!
  Widget _buildFixedFeedbackBanner() {
    return Container(
      height: 48, // Fixed height guarantees zero vertical shifts!
      margin: const EdgeInsets.fromLTRB(14, 2, 14, 2),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFFCCD5), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 4,
          ),
        ],
      ),
      child: Row(
        children: [
          const Icon(Icons.tips_and_updates, size: 16, color: Color(0xFFFFB703)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _lastFeedbackText,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.bold,
                color: Color(0xFF2E2028),
                height: 1.25,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRinseBowl() {
    return GestureDetector(
      onTap: _rinseCloth,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFFE0FBFC),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFF48CAE4), width: 2.5),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0077B6).withValues(alpha: 0.18),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              margin: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFF90E0EF).withValues(alpha: _isRinsingCloth ? 0.85 : 0.5),
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(_isRinsingCloth ? "🫧" : "💧", style: const TextStyle(fontSize: 22)),
                const Text(
                  "WATER BOWL",
                  style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w900, color: Color(0xFF03045E), letterSpacing: 0.5),
                ),
                Text(
                  _isRinsingCloth ? "CLEANING..." : "Dip cloth to clean",
                  style: TextStyle(
                    fontSize: 7.5,
                    fontWeight: FontWeight.bold,
                    color: _clothDirtLevel > 0.4 ? Colors.red.shade800 : const Color(0xFF0077B6),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCleaningCloth() {
    final isDirty = _clothDirtLevel >= 0.55;
    return GestureDetector(
      onTap: () {
        if (_clothDirtLevel > 0.05) _rinseCloth();
      },
      child: Container(
        width: 74,
        height: 74,
        decoration: BoxDecoration(
          color: isDirty ? const Color(0xFFE29578) : const Color(0xFFFFF9F5),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isDirty ? const Color(0xFF9C4A2F) : const Color(0xFF06D6A0),
            width: 2.5,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: _isDraggingCloth ? 0.35 : 0.16),
              blurRadius: _isDraggingCloth ? 14 : 6,
              offset: Offset(0, _isDraggingCloth ? 8 : 2),
            ),
          ],
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(isDirty ? "🧻💦" : "🧻✨", style: const TextStyle(fontSize: 22)),
                Text(
                  isDirty ? "DIRTY" : "READY TO USE",
                  style: TextStyle(
                    fontSize: 7,
                    fontWeight: FontWeight.w900,
                    color: isDirty ? const Color(0xFF5E3023) : const Color(0xFF0F5132),
                  ),
                ),
                Container(
                  margin: const EdgeInsets.only(top: 2),
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  decoration: BoxDecoration(
                    color: isDirty ? Colors.red.shade900 : const Color(0xFF06D6A0),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    isDirty ? "TAP TO RINSE" : "CLEAN",
                    style: const TextStyle(fontSize: 6.5, fontWeight: FontWeight.w900, color: Colors.white),
                  ),
                ),
              ],
            ),
            if (_clothDirtLevel > 0.05)
              Positioned(
                bottom: 3,
                child: Container(
                  width: 48,
                  height: 3,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(2),
                  ),
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: _clothDirtLevel,
                    child: Container(
                      decoration: BoxDecoration(
                        color: isDirty ? Colors.red : Colors.brown,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecessedMold(KitSlot slot) {
    final seatedItem = _activeItems.firstWhere(
      (it) => it.isPlaced && it.currentSlotId == slot.id,
      orElse: () => KitItem(
        id: "",
        name: "",
        targetSlotId: "",
        size: Size.zero,
        shapeType: "",
        primaryColor: Colors.transparent,
        secondaryColor: Colors.transparent,
        accentColor: Colors.transparent,
        emoji: "",
        details: "",
        heightOrderIndex: 0,
        heightPx: 0,
      ),
    );

    final isSnapped = seatedItem.id.isNotEmpty && seatedItem.isSnapped;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: CustomPaint(
            size: slot.size,
            painter: _MoldedSlotPainter(
              shapeType: slot.shapeType,
              isSnapped: isSnapped,
            ),
          ),
        ),
        // Slot Ordinal & Category Name Badge (NO 'px' text!)
        if (!isSnapped)
          Positioned(
            bottom: 3,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: const Color(0xFFFFD166), width: 0.8),
                ),
                child: Text(
                  "#${slot.heightOrderRank} ${slot.displayCategory}",
                  style: const TextStyle(fontSize: 7.5, fontWeight: FontWeight.w900, color: Color(0xFFFFD166)),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildItemWidget(KitItem item) {
    final isHoveredOrDragging = _draggingItem?.id == item.id;
    final isDirty = item.smudgeLevel > 0.05;

    // Placed items in slots remain perfectly steady, flush, and tranquil (zero shaking).
    return Container(
      width: item.size.width,
      height: item.size.height,
        decoration: BoxDecoration(
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isHoveredOrDragging ? 0.35 : (item.isSnapped ? 0.08 : 0.22)),
              blurRadius: isHoveredOrDragging ? 18.0 : (item.isSnapped ? 4.0 : 10.0),
              offset: Offset(0, isHoveredOrDragging ? 12.0 : (item.isSnapped ? 2.0 : 6.0)),
            ),
          ],
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // 1. Vector rendered item artwork
            Positioned.fill(
              child: CustomPaint(
                painter: _ItemArtPainter(item: item),
              ),
            ),

            // 2. High-Contrast Powder & Grease Smudge Overlays
            if (isDirty)
              Positioned.fill(
                child: CustomPaint(
                  painter: _SmudgeOverlayPainter(
                    smudgeLevel: item.smudgeLevel,
                  ),
                ),
              ),

            // 3. Clear Visible Dirt Badge
            if (isDirty && !item.isPlaced)
              Positioned(
                top: -8,
                left: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD90429),
                    borderRadius: BorderRadius.circular(6),
                    boxShadow: [
                      BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 3),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text("🧹", style: TextStyle(fontSize: 8)),
                      const SizedBox(width: 2),
                      Text(
                        "${(item.smudgeLevel * 100).toInt()}% DIRT",
                        style: const TextStyle(fontSize: 7.5, fontWeight: FontWeight.w900, color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ),

            // 4. Clean Gleam Badge
            if (!isDirty && !item.hasFingerprint && !item.isPlaced)
              Positioned(
                top: -6,
                right: -2,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  decoration: BoxDecoration(
                    color: const Color(0xFF06D6A0),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text(
                    "✨ CLEAN",
                    style: TextStyle(fontSize: 7, fontWeight: FontWeight.bold, color: Colors.white),
                  ),
                ),
              ),

            // 5. Micro-Fingerprint Indicator
            if (item.hasFingerprint)
              Positioned(
                left: item.size.width * 0.2,
                top: item.size.height * 0.35,
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: (_isGlareMode || item.isMicroDiscovered)
                        ? Colors.amber.withValues(alpha: 0.8)
                        : Colors.white.withValues(alpha: 0.35),
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    "🐾",
                    style: TextStyle(
                      fontSize: (_isGlareMode || item.isMicroDiscovered) ? 14 : 9,
                    ),
                  ),
                ),
              ),

            // 6. Glare Light Reflection Sheen
            if (_isGlareMode)
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Colors.white.withValues(alpha: 0.45),
                        Colors.transparent,
                        Colors.white.withValues(alpha: 0.25),
                      ],
                    ),
                  ),
                ),
              ),

            // 7. True-Alignment Status Indicator
            if (item.isSnapped && !_isHardcoreMode)
              Positioned(
                top: 2,
                right: 2,
                child: Container(
                  padding: const EdgeInsets.all(2.5),
                  decoration: BoxDecoration(
                    color: item.isTrueAligned ? const Color(0xFF06D6A0) : const Color(0xFFFFB703),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    item.isTrueAligned ? Icons.check : Icons.rotate_right,
                    size: 9,
                    color: Colors.white,
                  ),
                ),
              ),
          ],
        ),
      );
  }

  List<double> _getSaturationMatrix(double sat) {
    final invSat = 1.0 - sat;
    final r = 0.213 * invSat;
    final g = 0.715 * invSat;
    final b = 0.072 * invSat;

    return <double>[
      r + sat, g, b, 0, 0,
      r, g + sat, b, 0, 0,
      r, g, b + sat, 0, 0,
      0, 0, 0, 1, 0,
    ];
  }
}

/// Custom painter for prominent, clearly visible cosmetic smudges & powder streaks
class _SmudgeOverlayPainter extends CustomPainter {
  final double smudgeLevel;

  _SmudgeOverlayPainter({required this.smudgeLevel});

  @override
  void paint(Canvas canvas, Size size) {
    final opacity = math.min(0.85, 0.25 + smudgeLevel * 0.60);

    final powderPaint = Paint()
      ..color = const Color(0xFFEBE0D0).withValues(alpha: opacity)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.5);

    final powderPath = Path();
    powderPath.addOval(Rect.fromCenter(
      center: Offset(size.width * 0.5, size.height * 0.45),
      width: size.width * 0.75,
      height: size.height * 0.45,
    ));
    canvas.drawPath(powderPath, powderPaint);

    final greasePaint = Paint()
      ..color = const Color(0xFF6B4226).withValues(alpha: opacity * 0.7)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.0);

    canvas.drawCircle(Offset(size.width * 0.48, size.height * 0.45), math.min(size.width, size.height) * 0.22, greasePaint);

    final streakPaint = Paint()
      ..color = Colors.white.withValues(alpha: opacity * 0.8)
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(
      Offset(size.width * 0.2, size.height * 0.38),
      Offset(size.width * 0.8, size.height * 0.48),
      streakPaint,
    );

    canvas.drawLine(
      Offset(size.width * 0.3, size.height * 0.52),
      Offset(size.width * 0.7, size.height * 0.56),
      streakPaint..strokeWidth = 1.4,
    );
  }

  @override
  bool shouldRepaint(covariant _SmudgeOverlayPainter oldDelegate) =>
      oldDelegate.smudgeLevel != smudgeLevel;
}

/// Custom painter for the clearly illuminated velvet molded cavity slot.
class _MoldedSlotPainter extends CustomPainter {
  final String shapeType;
  final bool isSnapped;

  _MoldedSlotPainter({
    required this.shapeType,
    required this.isSnapped,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final path = _getContourPath(shapeType, size.width, size.height);

    // Deep cavity recessed background - clearly visible contrast against the tray!
    final cavityPaint = Paint()
      ..color = isSnapped ? const Color(0xFF23101C) : const Color(0xFF281320)
      ..style = PaintingStyle.fill;
    canvas.drawPath(path, cavityPaint);

    // Deep inner shadow along rim
    final innerShadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..maskFilter = const MaskFilter.blur(BlurStyle.inner, 3.5);
    canvas.drawPath(path, innerShadowPaint);

    // Bright illuminated champagne gold rim bevel (Crystal clear at any phone brightness!)
    final rimPaint = Paint()
      ..color = isSnapped ? const Color(0xFF06D6A0) : const Color(0xFFFFD166)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawPath(path, rimPaint);

    // Subtle faint silhouette watermark inside empty slot
    if (!isSnapped) {
      final ghostPaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.16)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0;
      canvas.drawPath(path, ghostPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _MoldedSlotPainter oldDelegate) =>
      oldDelegate.shapeType != shapeType || oldDelegate.isSnapped != isSnapped;
}

/// Custom painter for the detailed physical item artwork.
class _ItemArtPainter extends CustomPainter {
  final KitItem item;

  _ItemArtPainter({required this.item});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    switch (item.shapeType) {
      case 'long_brush':
        _drawLongBrush(canvas, w, h);
        break;
      case 'teardrop':
        _drawTeardropSponge(canvas, w, h);
        break;
      case 'heart':
        _drawHeartCompact(canvas, w, h);
        break;
      case 'curler':
        _drawEyelashCurler(canvas, w, h);
        break;
      case 'mirror':
        _drawHandMirror(canvas, w, h);
        break;
      case 'perfume':
        _drawPerfumeFlacon(canvas, w, h);
        break;
      case 'lipstick':
        _drawLipstickBullet(canvas, w, h);
        break;
      case 'scissors':
        _drawScissors(canvas, w, h);
        break;
      case 'triangle':
        _drawTriangle(canvas, w, h);
        break;
      default:
        _drawRoundedItem(canvas, w, h);
        break;
    }
  }

  void _drawLongBrush(Canvas canvas, double w, double h) {
    final handlePath = Path();
    handlePath.moveTo(w * 0.35, h);
    handlePath.lineTo(w * 0.65, h);
    handlePath.lineTo(w * 0.60, 48);
    handlePath.lineTo(w * 0.40, 48);
    handlePath.close();

    final handlePaint = Paint()
      ..shader = LinearGradient(
        colors: [item.primaryColor, item.secondaryColor],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawPath(handlePath, handlePaint);

    final ferruleRect = Rect.fromLTWH(w * 0.32, 28, w * 0.36, 20);
    final ferrulePaint = Paint()..color = const Color(0xFFD4AF37);
    canvas.drawRRect(RRect.fromRectAndRadius(ferruleRect, const Radius.circular(2)), ferrulePaint);

    final bristlePath = Path();
    bristlePath.moveTo(w * 0.34, 28);
    bristlePath.lineTo(w * 0.50, 2);
    bristlePath.lineTo(w * 0.66, 28);
    bristlePath.close();

    final bristlePaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF2E2028), Color(0xFF8A6B75)],
      ).createShader(Rect.fromLTWH(0, 0, w, 28));
    canvas.drawPath(bristlePath, bristlePaint);
  }

  void _drawTeardropSponge(Canvas canvas, double w, double h) {
    final path = _getTeardropPath(w, h);
    final spongePaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.3, -0.4),
        radius: 0.9,
        colors: [item.secondaryColor, item.primaryColor, item.accentColor],
      ).createShader(Rect.fromLTWH(0, 0, w, h));

    canvas.drawPath(path, spongePaint);

    final borderPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.6)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    canvas.drawPath(path, borderPaint);
  }

  void _drawHeartCompact(Canvas canvas, double w, double h) {
    final path = _getHeartPath(w, h);

    final bodyPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.2, -0.3),
        radius: 0.8,
        colors: [Colors.white.withValues(alpha: 0.8), item.primaryColor, item.secondaryColor],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawPath(path, bodyPaint);

    final goldRim = Paint()
      ..color = const Color(0xFFFFD166)
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    canvas.drawPath(path, goldRim);

    final claspPaint = Paint()..color = const Color(0xFFFFD166);
    canvas.drawCircle(Offset(w / 2, h * 0.82), 4.5, claspPaint);
  }

  void _drawEyelashCurler(Canvas canvas, double w, double h) {
    final steelPaint = Paint()
      ..color = const Color(0xFFD4AF37)
      ..strokeWidth = 3.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(Offset(w * 0.28, h - 16), 14, steelPaint);
    canvas.drawCircle(Offset(w * 0.72, h - 16), 14, steelPaint);

    canvas.drawLine(Offset(w * 0.32, h - 30), Offset(w * 0.50, h * 0.55), steelPaint);
    canvas.drawLine(Offset(w * 0.68, h - 30), Offset(w * 0.50, h * 0.55), steelPaint);

    canvas.drawCircle(Offset(w * 0.50, h * 0.55), 3.5, Paint()..color = const Color(0xFF5A444D));

    canvas.drawLine(Offset(w * 0.50, h * 0.55), Offset(w * 0.22, 22), steelPaint);
    canvas.drawLine(Offset(w * 0.50, h * 0.55), Offset(w * 0.78, 22), steelPaint);

    final clampPath = Path();
    clampPath.moveTo(w * 0.15, 20);
    clampPath.quadraticBezierTo(w * 0.50, 4, w * 0.85, 20);
    canvas.drawPath(clampPath, steelPaint..strokeWidth = 5.0);

    final padPath = Path();
    padPath.moveTo(w * 0.18, 24);
    padPath.quadraticBezierTo(w * 0.50, 10, w * 0.82, 24);
    canvas.drawPath(padPath, Paint()..color = item.accentColor..strokeWidth = 3.0..style = PaintingStyle.stroke);
  }

  void _drawHandMirror(Canvas canvas, double w, double h) {
    final mirrorH = h * 0.65;

    final handlePath = Path();
    handlePath.moveTo(w * 0.42, mirrorH - 6);
    handlePath.lineTo(w * 0.58, mirrorH - 6);
    handlePath.lineTo(w * 0.62, h - 14);
    handlePath.lineTo(w * 0.50, h - 2);
    handlePath.lineTo(w * 0.38, h - 14);
    handlePath.close();

    final goldPaint = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFFFFD166), Color(0xFFB8977E), Color(0xFFFFE3A8)],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawPath(handlePath, goldPaint);

    final ovalRect = Rect.fromLTWH(3, 4, w - 6, mirrorH);
    canvas.drawOval(ovalRect, goldPaint);

    final innerRect = Rect.fromLTWH(9, 10, w - 18, mirrorH - 12);
    final glassPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFF8FDFF), Color(0xFFD0E8F2), Color(0xFFAFD3E8)],
      ).createShader(innerRect);
    canvas.drawOval(innerRect, glassPaint);

    final glarePath = Path();
    glarePath.moveTo(16, mirrorH * 0.45);
    glarePath.lineTo(w - 16, mirrorH * 0.20);
    final glarePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.8)
      ..strokeWidth = 3.0;
    canvas.drawPath(glarePath, glarePaint);
  }

  void _drawPerfumeFlacon(Canvas canvas, double w, double h) {
    final capRect = RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.38, 4, w * 0.24, 16), const Radius.circular(3));
    canvas.drawRRect(capRect, Paint()..color = const Color(0xFFFFD166));

    final nozzleRect = Rect.fromLTWH(w * 0.44, 20, w * 0.12, 12);
    canvas.drawRect(nozzleRect, Paint()..color = const Color(0xFFB8977E));

    final bottleRect = RRect.fromRectAndRadius(Rect.fromLTWH(6, 32, w - 12, h - 36), const Radius.circular(16));
    final glassPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [item.secondaryColor.withValues(alpha: 0.8), item.primaryColor],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawRRect(bottleRect, glassPaint);

    final facetPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.4)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    canvas.drawRRect(bottleRect, facetPaint);
  }

  void _drawLipstickBullet(Canvas canvas, double w, double h) {
    final baseRect = RRect.fromRectAndRadius(Rect.fromLTWH(4, h * 0.42, w - 8, h * 0.58), const Radius.circular(5));
    final casePaint = Paint()
      ..shader = LinearGradient(
        colors: [item.secondaryColor, const Color(0xFF1B1B1E)],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawRRect(baseRect, casePaint);

    final goldBand = Rect.fromLTWH(4, h * 0.38, w - 8, 8);
    canvas.drawRect(goldBand, Paint()..color = const Color(0xFFFFD166));

    final bulletPath = Path();
    bulletPath.moveTo(w * 0.22, h * 0.38);
    bulletPath.lineTo(w * 0.78, h * 0.38);
    bulletPath.lineTo(w * 0.78, h * 0.14);
    bulletPath.lineTo(w * 0.22, 6);
    bulletPath.close();

    final redPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [const Color(0xFFFF4D6D), item.primaryColor],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawPath(bulletPath, redPaint);
  }

  void _drawScissors(Canvas canvas, double w, double h) {
    final handlePaint = Paint()
      ..color = item.primaryColor
      ..strokeWidth = 7.0
      ..style = PaintingStyle.stroke;

    canvas.drawCircle(Offset(w * 0.28, h - 26), 18, handlePaint);
    canvas.drawOval(Rect.fromLTWH(w * 0.54, h - 50, 36, 44), handlePaint);

    final bladePaint = Paint()
      ..color = const Color(0xFFC0C0C0)
      ..strokeWidth = 5.0
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(Offset(w * 0.32, h - 45), Offset(w * 0.65, 10), bladePaint);
    canvas.drawLine(Offset(w * 0.68, h - 45), Offset(w * 0.35, 10), bladePaint);

    canvas.drawCircle(Offset(w * 0.50, h * 0.45), 4, Paint()..color = const Color(0xFFFFD166));
  }

  void _drawTriangle(Canvas canvas, double w, double h) {
    final path = Path();
    path.moveTo(4, h - 4);
    path.lineTo(w - 4, h - 4);
    path.lineTo(4, 4);
    path.close();

    final fillPaint = Paint()..color = item.primaryColor;
    canvas.drawPath(path, fillPaint);

    final cutout = Path();
    cutout.moveTo(20, h - 16);
    cutout.lineTo(w - 36, h - 16);
    cutout.lineTo(20, 36);
    cutout.close();
    canvas.drawPath(cutout, Paint()..color = Colors.white.withValues(alpha: 0.8));
  }

  void _drawRoundedItem(Canvas canvas, double w, double h) {
    final rrect = RRect.fromRectAndRadius(Rect.fromLTWH(4, 4, w - 8, h - 8), const Radius.circular(12));
    canvas.drawRRect(rrect, Paint()..color = item.primaryColor);
  }

  @override
  bool shouldRepaint(covariant _ItemArtPainter oldDelegate) => true;
}

// Geometric Silhouette Path Helpers
Path _getContourPath(String shapeType, double w, double h) {
  switch (shapeType) {
    case 'heart':
      return _getHeartPath(w, h);
    case 'teardrop':
      return _getTeardropPath(w, h);
    case 'curler':
      return _getCurlerPath(w, h);
    case 'mirror':
      return _getMirrorPath(w, h);
    case 'scissors':
      return _getScissorsPath(w, h);
    case 'triangle':
      return _getTrianglePath(w, h);
    default:
      return Path()..addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, h), const Radius.circular(12)));
  }
}

Path _getHeartPath(double w, double h) {
  final path = Path();
  path.moveTo(w / 2, h * 0.86);
  path.cubicTo(w * 0.05, h * 0.60, 0, h * 0.22, w * 0.28, h * 0.08);
  path.cubicTo(w * 0.42, 0, w / 2, h * 0.18, w / 2, h * 0.26);
  path.cubicTo(w / 2, h * 0.18, w * 0.58, 0, w * 0.72, h * 0.08);
  path.cubicTo(w, h * 0.22, w * 0.95, h * 0.60, w / 2, h * 0.86);
  path.close();
  return path;
}

Path _getTeardropPath(double w, double h) {
  final path = Path();
  path.moveTo(w / 2, 2);
  path.cubicTo(w * 0.88, h * 0.35, w, h * 0.70, w * 0.76, h * 0.94);
  path.cubicTo(w * 0.62, h, w * 0.38, h, w * 0.24, h * 0.94);
  path.cubicTo(0, h * 0.70, w * 0.12, h * 0.35, w / 2, 2);
  path.close();
  return path;
}

Path _getCurlerPath(double w, double h) {
  final path = Path();
  path.addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.1, 0, w * 0.8, 30), const Radius.circular(12)));
  path.addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.35, 25, w * 0.30, h - 55), const Radius.circular(6)));
  path.addOval(Rect.fromLTWH(0, h - 35, w * 0.45, 35));
  path.addOval(Rect.fromLTWH(w * 0.55, h - 35, w * 0.45, 35));
  return path;
}

Path _getMirrorPath(double w, double h) {
  final path = Path();
  path.addOval(Rect.fromLTWH(0, 0, w, h * 0.65));
  path.addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.38, h * 0.60, w * 0.24, h * 0.40), const Radius.circular(8)));
  return path;
}

Path _getScissorsPath(double w, double h) {
  final path = Path();
  path.addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.25, 0, w * 0.50, h * 0.65), const Radius.circular(8)));
  path.addOval(Rect.fromLTWH(0, h - 45, w * 0.45, 45));
  path.addOval(Rect.fromLTWH(w * 0.50, h - 55, w * 0.50, 55));
  return path;
}

Path _getTrianglePath(double w, double h) {
  final path = Path();
  path.moveTo(0, h);
  path.lineTo(w, h);
  path.lineTo(0, 0);
  path.close();
  return path;
}
