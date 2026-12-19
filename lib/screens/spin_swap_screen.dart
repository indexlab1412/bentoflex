import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import '../main.dart';
import '../models/quadrant_blackout.dart';
import '../services/ad_service.dart';
import '../services/audio_manager.dart';
import '../services/haptics_manager.dart';
import '../services/leaderboard_service.dart';
import '../services/storage_manager.dart';
import '../widgets/global_scoreboard_dialog.dart';
import 'settings_screen.dart';

const int kSpinGrid = 7;

const List<Color> kSpinPalette = <Color>[
  Color(0xFFEF5B5B), // 0: Strawberry Red
  Color(0xFFF2A93B), // 1: Warm Honey
  Color(0xFF4CC38A), // 2: Matcha Green
  Color(0xFF4DA3FF), // 3: Berry Blue
  Color(0xFFB07CFF), // 4: Lavender Purple
  Color(0xFFFF7EB6), // 5: Sweet Pink
];

const List<String> kSpinColorEmojis = <String>[
  '🍓',
  '🍯',
  '🍵',
  '🫐',
  '🍇',
  '🌸',
];

enum SpinPhysicsMode { gravityCascade, fixedLayout }

enum SpinSpecialType { none, lineSlicer, wasabiBomb, rainbowMaki }

class SpinTile {
  final int id;
  int primaryColor;
  final int? secondaryColor;
  int quarterTurns; // 0..3 logical orientation (even = Horizontal ══, odd = Vertical ║║)
  int totalVisualTurns; // Monotonic quarter-turns for smooth 90° CW rotation animation
  SpinSpecialType specialType;
  bool isBonus;
  bool isFrozen;
  int? bombFuse;
  bool isPopping;
  bool isShockwaved;
  bool hasSingleRotated;
  bool isMirrorLinked;
  bool isGroupRotor;

  SpinTile({
    required this.id,
    required this.primaryColor,
    this.secondaryColor,
    this.quarterTurns = 0,
    this.totalVisualTurns = 0,
    this.specialType = SpinSpecialType.none,
    this.isBonus = false,
    this.isFrozen = false,
    this.bombFuse,
    this.isPopping = false,
    this.isShockwaved = false,
    this.hasSingleRotated = false,
    this.isMirrorLinked = false,
    this.isGroupRotor = false,
  });

  /// Fixed primary color (never changes randomly on rotation).
  int get activeColor => primaryColor;

  /// Even quarterTurns = Horizontal Stripe (══), Odd quarterTurns = Vertical Stripe (║║).
  bool get isHorizontal => quarterTurns.isEven;

  bool get isLineHorizontal => quarterTurns.isEven;

  void rotateClockwise() {
    quarterTurns = (quarterTurns + 1) & 3;
    totalVisualTurns += 1;
  }

  SpinTile copy() {
    return SpinTile(
      id: id,
      primaryColor: primaryColor,
      secondaryColor: secondaryColor,
      quarterTurns: quarterTurns,
      totalVisualTurns: totalVisualTurns,
      specialType: specialType,
      isBonus: isBonus,
      isFrozen: isFrozen,
      bombFuse: bombFuse,
      isPopping: isPopping,
      isShockwaved: isShockwaved,
      hasSingleRotated: hasSingleRotated,
      isMirrorLinked: isMirrorLinked,
      isGroupRotor: isGroupRotor,
    );
  }
}

class SpinHintMove {
  final bool isQuadSpin;
  final bool isSingleSpin;
  final int r1;
  final int c1;
  final int r2;
  final int c2;

  const SpinHintMove.swap(this.r1, this.c1, this.r2, this.c2)
      : isQuadSpin = false,
        isSingleSpin = false;
  const SpinHintMove.quad(this.r1, this.c1)
      : isQuadSpin = true,
        isSingleSpin = false,
        r2 = r1 + 1,
        c2 = c1 + 1;
  const SpinHintMove.single(this.r1, this.c1)
      : isQuadSpin = false,
        isSingleSpin = true,
        r2 = r1,
        c2 = c1;
}

class SpinMatchResult {
  final Set<int> matchedIndices;
  final Map<int, SpinSpecialType> forgedSpecials;
  final Map<int, int> forgedColors;

  const SpinMatchResult({
    required this.matchedIndices,
    required this.forgedSpecials,
    required this.forgedColors,
  });

  bool get isEmpty => matchedIndices.isEmpty;
}

class _SpinSnapshot {
  final List<SpinTile?> board;
  final int score;
  final int movesRemaining;
  final int torqueWaves;
  final double feverCharge;
  final int feverTurnsRemaining;
  final int nextTileId;
  final QuadrantBlackoutState? blackoutState;

  _SpinSnapshot({
    required this.board,
    required this.score,
    required this.movesRemaining,
    required this.torqueWaves,
    required this.feverCharge,
    required this.feverTurnsRemaining,
    required this.nextTileId,
    this.blackoutState,
  });
}

/// Pure, bounds-checked board engine for directional stripe matching & rotation.
class SpinBoardEngine {
  static int idx(int r, int c) => r * kSpinGrid + c;

  static bool inBounds(int r, int c) =>
      r >= 0 && r < kSpinGrid && c >= 0 && c < kSpinGrid;

  static bool _matchesHorizontally(SpinTile t, int color) =>
      t.activeColor == color && (t.isHorizontal || t.specialType != SpinSpecialType.none);

  static bool _matchesVertically(SpinTile t, int color) =>
      t.activeColor == color && (!t.isHorizontal || t.specialType != SpinSpecialType.none);

  /// Swaps two orthogonal cells in-place if both are in bounds (preserves orientation).
  static bool swapCells(List<SpinTile?> board, int r1, int c1, int r2, int c2) {
    if (!inBounds(r1, c1) || !inBounds(r2, c2)) return false;
    final dr = (r1 - r2).abs();
    final dc = (c1 - c2).abs();
    if (dr + dc != 1) return false;
    final i1 = idx(r1, c1);
    final i2 = idx(r2, c2);
    if (board[i1] == null && board[i2] == null) return false;
    final tmp = board[i1];
    board[i1] = board[i2];
    board[i2] = tmp;
    return true;
  }

  /// Returns the mirror-symmetric board index across the center of the 7x7 board.
  static int mirrorIndex(int index) {
    final r = index ~/ kSpinGrid;
    final c = index % kSpinGrid;
    return idx(kSpinGrid - 1 - r, kSpinGrid - 1 - c);
  }

  /// Applies Mirror-Link and Group-Cluster obstacle rotations triggered by rotating [rotatedIndices].
  /// Uses O(1) index sets to avoid N+1 scans.
  static Set<int> applyLinkedRotations(
    List<SpinTile?> board,
    Iterable<int> rotatedIndices, {
    bool enableMirror = false,
    bool enableGroup = false,
  }) {
    if (!enableMirror && !enableGroup) return const {};
    final rotatedSet = rotatedIndices.toSet();
    final extraTargets = <int>{};
    const dirs = [
      [-1, 0],
      [1, 0],
      [0, -1],
      [0, 1],
    ];

    for (final cellIdx in rotatedSet) {
      if (cellIdx < 0 || cellIdx >= board.length) continue;
      final tile = board[cellIdx];
      if (tile == null) continue;

      if (enableMirror && tile.isMirrorLinked) {
        final mIdx = mirrorIndex(cellIdx);
        if (mIdx != cellIdx && !rotatedSet.contains(mIdx) && board[mIdx] != null) {
          extraTargets.add(mIdx);
        }
      }

      if (enableGroup && tile.isGroupRotor) {
        final r = cellIdx ~/ kSpinGrid;
        final c = cellIdx % kSpinGrid;
        for (final d in dirs) {
          final nr = r + d[0];
          final nc = c + d[1];
          if (!inBounds(nr, nc)) continue;
          final nIdx = idx(nr, nc);
          if (!rotatedSet.contains(nIdx) && board[nIdx] != null) {
            extraTargets.add(nIdx);
          }
        }
      }
    }

    for (final tIdx in extraTargets) {
      final target = board[tIdx];
      if (target == null) continue;
      if (target.isFrozen) {
        target.isFrozen = false;
      } else {
        target.rotateClockwise();
      }
      target.isShockwaved = true;
    }
    return extraTargets;
  }

  /// Rotates a single tile 90° CW if it has not yet used its 1-time single rotation.
  static bool rotateSingleTileOnce(
    List<SpinTile?> board,
    int cellIdx, {
    bool enableMirror = false,
    bool enableGroup = false,
    Set<int>? linkedAffected,
  }) {
    if (cellIdx < 0 || cellIdx >= board.length) return false;
    final tile = board[cellIdx];
    if (tile == null || tile.hasSingleRotated || tile.isFrozen) return false;

    tile.rotateClockwise();
    tile.hasSingleRotated = true;
    final affected = applyLinkedRotations(
      board,
      [cellIdx],
      enableMirror: enableMirror,
      enableGroup: enableGroup,
    );
    linkedAffected?.addAll(affected);
    return true;
  }

  /// Rotates a 2x2 quad clockwise: TL -> TR -> BR -> BL -> TL and spins each tile 90° CW (══ <-> ║║).
  static bool rotateQuad(
    List<SpinTile?> board,
    int topR,
    int leftC, {
    bool enableMirror = false,
    bool enableGroup = false,
    Set<int>? linkedAffected,
  }) {
    if (topR < 0 || topR >= kSpinGrid - 1 || leftC < 0 || leftC >= kSpinGrid - 1) {
      return false;
    }
    final tlIdx = idx(topR, leftC);
    final trIdx = idx(topR, leftC + 1);
    final brIdx = idx(topR + 1, leftC + 1);
    final blIdx = idx(topR + 1, leftC);

    final tl = board[tlIdx];
    final tr = board[trIdx];
    final br = board[brIdx];
    final bl = board[blIdx];

    if (tl == null && tr == null && br == null && bl == null) return false;

    board[trIdx] = tl;
    board[brIdx] = tr;
    board[blIdx] = br;
    board[tlIdx] = bl;

    for (final tile in [tl, tr, br, bl]) {
      tile?.rotateClockwise();
    }

    final affected = applyLinkedRotations(
      board,
      [tlIdx, trIdx, brIdx, blIdx],
      enableMirror: enableMirror,
      enableGroup: enableGroup,
    );
    linkedAffected?.addAll(affected);
    return true;
  }

  /// Scans horizontal runs (requiring Horizontal ══ stripes) & vertical runs (requiring Vertical ║║ stripes).
  static SpinMatchResult findMatches(List<SpinTile?> board) {
    final List<Set<int>> hRuns = [];
    final List<Set<int>> vRuns = [];

    // Horizontal runs: require matching color AND horizontal orientation (══)
    for (int r = 0; r < kSpinGrid; r++) {
      int c = 0;
      while (c < kSpinGrid) {
        final tile = board[idx(r, c)];
        if (tile == null || ! _matchesHorizontally(tile, tile.activeColor)) {
          c++;
          continue;
        }
        final color = tile.activeColor;
        int end = c + 1;
        while (end < kSpinGrid) {
          final next = board[idx(r, end)];
          if (next != null && _matchesHorizontally(next, color)) {
            end++;
          } else {
            break;
          }
        }
        if (end - c >= 3) {
          hRuns.add({for (int k = c; k < end; k++) idx(r, k)});
        }
        c = end;
      }
    }

    // Vertical runs: require matching color AND vertical orientation (║║)
    for (int c = 0; c < kSpinGrid; c++) {
      int r = 0;
      while (r < kSpinGrid) {
        final tile = board[idx(r, c)];
        if (tile == null || !_matchesVertically(tile, tile.activeColor)) {
          r++;
          continue;
        }
        final color = tile.activeColor;
        int end = r + 1;
        while (end < kSpinGrid) {
          final next = board[idx(end, c)];
          if (next != null && _matchesVertically(next, color)) {
            end++;
          } else {
            break;
          }
        }
        if (end - r >= 3) {
          vRuns.add({for (int k = r; k < end; k++) idx(k, c)});
        }
        r = end;
      }
    }

    final matched = <int>{};
    final forgedSpecials = <int, SpinSpecialType>{};
    final forgedColors = <int, int>{};

    for (final run in hRuns) {
      matched.addAll(run);
    }
    for (final run in vRuns) {
      matched.addAll(run);
    }

    // Detect T/L intersections -> Wasabi Bomb
    final usedInIntersection = <int>{};
    for (final hr in hRuns) {
      for (final vr in vRuns) {
        final overlap = hr.intersection(vr);
        if (overlap.isNotEmpty) {
          final anchor = overlap.first;
          final tile = board[anchor];
          if (tile != null) {
            forgedSpecials[anchor] = SpinSpecialType.wasabiBomb;
            forgedColors[anchor] = tile.activeColor;
            usedInIntersection.addAll(hr);
            usedInIntersection.addAll(vr);
          }
        }
      }
    }

    // Detect straight 5+ -> Rainbow Maki, straight 4 -> Line Slicer
    for (final run in [...hRuns, ...vRuns]) {
      if (run.any(usedInIntersection.contains)) continue;
      if (run.length >= 5) {
        final anchor = run.elementAt(run.length ~/ 2);
        final tile = board[anchor];
        if (tile != null) {
          forgedSpecials[anchor] = SpinSpecialType.rainbowMaki;
          forgedColors[anchor] = tile.activeColor;
        }
      } else if (run.length == 4) {
        final anchor = run.elementAt(1);
        final tile = board[anchor];
        if (tile != null) {
          forgedSpecials[anchor] = SpinSpecialType.lineSlicer;
          forgedColors[anchor] = tile.activeColor;
        }
      }
    }

    return SpinMatchResult(
      matchedIndices: matched,
      forgedSpecials: forgedSpecials,
      forgedColors: forgedColors,
    );
  }

  /// Expands matched cells by triggering any special combo tiles inside them.
  static Set<int> expandSpecialEffects(
    List<SpinTile?> board,
    Set<int> initialCleared, {
    Set<int>? superTorqueTargets,
  }) {
    final totalCleared = Set<int>.from(initialCleared);
    final queue = List<int>.from(initialCleared);
    final processed = <int>{};

    while (queue.isNotEmpty) {
      final cellIdx = queue.removeLast();
      if (!processed.add(cellIdx)) continue;
      final tile = board[cellIdx];
      if (tile == null || tile.specialType == SpinSpecialType.none) continue;

      final r = cellIdx ~/ kSpinGrid;
      final c = cellIdx % kSpinGrid;

      if (tile.specialType == SpinSpecialType.lineSlicer) {
        if (tile.isLineHorizontal) {
          for (int k = 0; k < kSpinGrid; k++) {
            final target = idx(r, k);
            if (board[target] != null && totalCleared.add(target)) {
              queue.add(target);
            }
          }
        } else {
          for (int k = 0; k < kSpinGrid; k++) {
            final target = idx(k, c);
            if (board[target] != null && totalCleared.add(target)) {
              queue.add(target);
            }
          }
        }
      } else if (tile.specialType == SpinSpecialType.wasabiBomb) {
        for (int dr = -1; dr <= 1; dr++) {
          for (int dc = -1; dc <= 1; dc++) {
            if (inBounds(r + dr, c + dc)) {
              final target = idx(r + dr, c + dc);
              if (board[target] != null && totalCleared.add(target)) {
                queue.add(target);
              }
            }
          }
        }
        if (superTorqueTargets != null) {
          for (int dr = -2; dr <= 2; dr++) {
            for (int dc = -2; dc <= 2; dc++) {
              if (dr.abs() == 2 || dc.abs() == 2) {
                if (inBounds(r + dr, c + dc)) {
                  superTorqueTargets.add(idx(r + dr, c + dc));
                }
              }
            }
          }
        }
      } else if (tile.specialType == SpinSpecialType.rainbowMaki) {
        final targetColor = tile.activeColor;
        for (int i = 0; i < board.length; i++) {
          final other = board[i];
          if (other != null && other.activeColor == targetColor) {
            if (totalCleared.add(i)) {
              queue.add(i);
            }
          }
        }
      }
    }
    return totalCleared;
  }

  /// Rotates all surviving orthogonal neighbors of cleared cells by 90° CW (══ <-> ║║).
  /// Frozen neighbors crack their ice instead of rotating.
  static Set<int> applyTorqueShockwave(
    List<SpinTile?> board,
    Set<int> clearedIndices, {
    Set<int> extraRingIndices = const {},
  }) {
    final rotated = <int>{};
    const dirs = [
      [-1, 0],
      [1, 0],
      [0, -1],
      [0, 1],
    ];

    for (final cellIdx in clearedIndices) {
      final r = cellIdx ~/ kSpinGrid;
      final c = cellIdx % kSpinGrid;
      for (final d in dirs) {
        final nr = r + d[0];
        final nc = c + d[1];
        if (!inBounds(nr, nc)) continue;
        final nIdx = idx(nr, nc);
        if (!clearedIndices.contains(nIdx) && board[nIdx] != null) {
          rotated.add(nIdx);
        }
      }
    }

    for (final extraIdx in extraRingIndices) {
      if (!clearedIndices.contains(extraIdx) && board[extraIdx] != null) {
        rotated.add(extraIdx);
      }
    }

    for (final rIdx in rotated) {
      final t = board[rIdx];
      if (t == null) continue;
      if (t.isFrozen) {
        t.isFrozen = false;
      } else {
        t.rotateClockwise();
      }
    }
    return rotated;
  }

  /// Ticks all Chili Bombs down by 1 move. Returns indices of bombs that detonated (reached 0).
  static Set<int> tickBombs(List<SpinTile?> board) {
    final detonated = <int>{};
    for (int i = 0; i < board.length; i++) {
      final tile = board[i];
      if (tile != null && tile.bombFuse != null) {
        tile.bombFuse = tile.bombFuse! - 1;
        if (tile.bombFuse! <= 0) {
          detonated.add(i);
        }
      }
    }
    for (final bIdx in detonated) {
      final r = bIdx ~/ kSpinGrid;
      final c = bIdx % kSpinGrid;
      for (int dr = -1; dr <= 1; dr++) {
        for (int dc = -1; dc <= 1; dc++) {
          if (dr == 0 && dc == 0) continue;
          if (inBounds(r + dr, c + dc)) {
            board[idx(r + dr, c + dc)]?.rotateClockwise();
          }
        }
      }
      board[bIdx] = null;
    }
    return detonated;
  }

  /// Finds a valid move, prioritizing 2x2 Quad Spins, then 1-time Single Spins, then 1x1 Swaps.
  static SpinHintMove? findBestHint(List<SpinTile?> board, {Set<int> darkQuadrants = const {}}) {
    bool isDark(int r, int c) =>
        darkQuadrants.isNotEmpty &&
        darkQuadrants.contains(QuadrantBlackoutState.quadrantOf(r, c, kSpinGrid));

    // 1. Check 2x2 quad spins first (encourages rotation gameplay!)
    for (int r = 0; r < kSpinGrid - 1; r++) {
      for (int c = 0; c < kSpinGrid - 1; c++) {
        if (isDark(r, c) || isDark(r, c + 1) || isDark(r + 1, c) || isDark(r + 1, c + 1)) {
          continue;
        }
        final sim = board.map((t) => t?.copy()).toList();
        if (rotateQuad(sim, r, c) && !findMatches(sim).isEmpty) {
          return SpinHintMove.quad(r, c);
        }
      }
    }

    // 2. Check 1-time single-tile rotations
    for (int r = 0; r < kSpinGrid; r++) {
      for (int c = 0; c < kSpinGrid; c++) {
        if (isDark(r, c)) continue;
        final i = idx(r, c);
        final t = board[i];
        if (t == null || t.hasSingleRotated || t.isFrozen) continue;
        final sim = board.map((x) => x?.copy()).toList();
        if (rotateSingleTileOnce(sim, i) && !findMatches(sim).isEmpty) {
          return SpinHintMove.single(r, c);
        }
      }
    }

    // 3. Check 1x1 swaps
    for (int r = 0; r < kSpinGrid; r++) {
      for (int c = 0; c < kSpinGrid; c++) {
        if (isDark(r, c)) continue;
        final cur = board[idx(r, c)];
        if (cur == null) continue;
        if (c + 1 < kSpinGrid && !isDark(r, c + 1) && board[idx(r, c + 1)] != null) {
          if (cur.specialType == SpinSpecialType.rainbowMaki ||
              board[idx(r, c + 1)]!.specialType == SpinSpecialType.rainbowMaki) {
            return SpinHintMove.swap(r, c, r, c + 1);
          }
          swapCells(board, r, c, r, c + 1);
          final hasMatch = !findMatches(board).isEmpty;
          swapCells(board, r, c, r, c + 1);
          if (hasMatch) return SpinHintMove.swap(r, c, r, c + 1);
        }
        if (r + 1 < kSpinGrid && !isDark(r + 1, c) && board[idx(r + 1, c)] != null) {
          if (cur.specialType == SpinSpecialType.rainbowMaki ||
              board[idx(r + 1, c)]!.specialType == SpinSpecialType.rainbowMaki) {
            return SpinHintMove.swap(r, c, r + 1, c);
          }
          swapCells(board, r, c, r + 1, c);
          final hasMatch = !findMatches(board).isEmpty;
          swapCells(board, r, c, r + 1, c);
          if (hasMatch) return SpinHintMove.swap(r, c, r + 1, c);
        }
      }
    }
    return null;
  }
}

class SpinSwapScreen extends StatefulWidget {
  final SpinPhysicsMode initialMode;

  const SpinSwapScreen({
    super.key,
    this.initialMode = SpinPhysicsMode.gravityCascade,
  });

  @override
  State<SpinSwapScreen> createState() => _SpinSwapScreenState();
}

class _SpinSwapScreenState extends State<SpinSwapScreen>
    with TickerProviderStateMixin {
  final StorageManager _storage = StorageManager();
  final AudioManager _audio = AudioManager();
  final HapticsManager _haptics = HapticsManager();
  final Random _rng = Random();

  late SpinPhysicsMode _mode;
  late List<SpinTile?> _board;
  int _nextTileId = 1;

  int _score = 0;
  int _bestScore = 0;
  int _fixedStage = 1;
  int _movesRemaining = 999;
  int _comboChain = 0;
  int _torqueWaves = 0;
  double _feverCharge = 0.0;
  int _feverTurnsRemaining = 0;
  bool _isResolving = false;
  bool _isPaused = false;
  bool _isGameOver = false;
  bool _isStageCleared = false;

  int? _selectedIdx;
  int? _activeQuadTopR;
  int? _activeQuadLeftC;
  SpinHintMove? _activeHint;
  String _bannerText = 'Align ══ for Row Match or ║║ for Column Match! Swap or Spin ⟳!';
  Color _bannerColor = const Color(0xFF06D6A0);
  Timer? _bannerTimer;
  Timer? _hintTimer;

  final List<_SpinSnapshot> _undoStack = [];
  final QuadrantBlackoutState _blackout = QuadrantBlackoutState();
  Timer? _blackoutTimer;
  final ValueNotifier<double> _blackoutSecondsNotifier =
      ValueNotifier<double>(QuadrantBlackoutState.kDefaultSweepSeconds);
  Offset? _panStartLocal;
  int? _panStartCellIdx;
  bool _panHandled = false;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _bestScore = _storage.getSpinSwapHighScore();
    _fixedStage = _storage.getSpinSwapFixedStage();
    _initBoard();
    _startBlackoutTimer();
  }

  @override
  void dispose() {
    _bannerTimer?.cancel();
    _hintTimer?.cancel();
    _blackoutTimer?.cancel();
    _blackoutSecondsNotifier.dispose();
    super.dispose();
  }

  void _startBlackoutTimer() {
    _blackoutTimer?.cancel();
    _blackoutSecondsNotifier.value = QuadrantBlackoutState.kDefaultSweepSeconds;
    final bool isTest = WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (isTest) return;

    _blackoutTimer = Timer.periodic(const Duration(milliseconds: 100), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (!_storage.enableQuadrantBlackout ||
          _isPaused ||
          _isResolving ||
          _isGameOver ||
          _isStageCleared) {
        return;
      }
      final nextSec = _blackoutSecondsNotifier.value - 0.1;
      if (nextSec > 0.05) {
        _blackoutSecondsNotifier.value = nextSec;
        return;
      }
      _advanceBlackoutPhaseFromTimer();
    });
  }

  void _advanceBlackoutPhaseFromTimer() {
    if (!_storage.enableQuadrantBlackout || _isResolving) return;
    bool enteredSurge = false;
    setState(() {
      enteredSurge = _blackout.advanceTimerPhase(_rng, kSpinGrid);
      _blackoutSecondsNotifier.value = _blackout.activePhaseDurationSeconds;
    });
    if (enteredSurge) {
      _audio.playLock();
      _haptics.levelMasteredRhythm();
      _showNotification(
        '🌟 ALL LIGHTS ON (8s)! Full Board Open + 2× POINTS!',
        const Color(0xFFFFB703),
        durationMs: 2200,
      );
    } else {
      _showNotification(
        '🔦 Spotlight Rotated: ${_blackout.currentLitLabel}!',
        const Color(0xFF3A86FF),
        durationMs: 1200,
      );
    }
  }

  void _rotateSpotlightClockwise({bool fromTimer = false}) {
    if (!_storage.enableQuadrantBlackout || _isResolving) return;
    if (_blackout.isFullLightSurge) {
      _showNotification(
        '🌟 All 4 Quadrants are already LIT (2× PTS)!',
        const Color(0xFFFFB703),
        durationMs: 1200,
      );
      return;
    }
    setState(() {
      _blackout.rotateClockwise(_rng, kSpinGrid);
      _blackoutSecondsNotifier.value = _blackout.activePhaseDurationSeconds;
      if (!fromTimer) {
        _audio.playClick();
        _haptics.tickNudge();
      }
    });
    _showNotification(
      '🔦 Spotlight Rotated: ${_blackout.currentLitLabel}!',
      const Color(0xFF3A86FF),
      durationMs: 1200,
    );
  }

  void _togglePause() {
    _audio.playClick();
    _haptics.tickNudge();
    setState(() => _isPaused = !_isPaused);
  }

  void _showNotification(String text, Color color, {int durationMs = 1800}) {
    _bannerTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _bannerText = text;
      _bannerColor = color;
    });
    _bannerTimer = Timer(Duration(milliseconds: durationMs), () {
      if (!mounted) return;
      setState(() {
        _bannerText = _mode == SpinPhysicsMode.gravityCascade
            ? 'Match 3+ ══ Horizontally or ║║ Vertically! Swap or Spin ⟳!'
            : 'Fixed Mode: Spin ⟳ & Chain Torque Waves to clear all tiles!';
        _bannerColor = const Color(0xFF06D6A0);
      });
    });
  }

  SpinTile _createTile(
    int color, {
    int quarterTurns = 0,
    SpinSpecialType special = SpinSpecialType.none,
    bool isBonus = false,
    bool isFrozen = false,
    int? bombFuse,
  }) {
    return SpinTile(
      id: _nextTileId++,
      primaryColor: color,
      quarterTurns: quarterTurns & 3,
      totalVisualTurns: quarterTurns & 3,
      specialType: special,
      isBonus: isBonus,
      isFrozen: isFrozen,
      bombFuse: bombFuse,
    );
  }

  void _applyFeatureModifiers(SpinTile tile, {bool allowBomb = true}) {
    if (_storage.enableBonusTiles && tile.specialType == SpinSpecialType.none && _rng.nextDouble() < 0.12) {
      tile.isBonus = true;
    } else if (_storage.enableFrozenGlaze && !tile.isBonus && _rng.nextDouble() < 0.08) {
      tile.isFrozen = true;
    } else if (_storage.enableMirrorRotation && !tile.isBonus && !tile.isFrozen && _rng.nextDouble() < 0.08) {
      tile.isMirrorLinked = true;
    } else if (_storage.enableGroupRotation && !tile.isBonus && !tile.isFrozen && !tile.isMirrorLinked && _rng.nextDouble() < 0.08) {
      tile.isGroupRotor = true;
    } else if (allowBomb &&
        _storage.enableChiliBomb &&
        !tile.isBonus &&
        !tile.isFrozen &&
        !tile.isMirrorLinked &&
        !tile.isGroupRotor &&
        tile.specialType == SpinSpecialType.none) {
      final activeBombs = _board.where((t) => t != null && t.bombFuse != null).length;
      if (activeBombs < 2 && _rng.nextDouble() < 0.05) {
        tile.bombFuse = 5;
      }
    }
  }

  void _maybeSpawnPeriodicBomb() {
    if (!_storage.enableChiliBomb) return;
    final activeBombs = _board.where((t) => t != null && t.bombFuse != null).length;
    if (activeBombs >= 2) return;
    if (_rng.nextDouble() > 0.25) return;
    final candidates = <int>[];
    for (int i = 0; i < _board.length; i++) {
      final t = _board[i];
      if (t != null &&
          t.bombFuse == null &&
          !t.isFrozen &&
          !t.isBonus &&
          t.specialType == SpinSpecialType.none) {
        candidates.add(i);
      }
    }
    if (candidates.isNotEmpty) {
      final pick = candidates[_rng.nextInt(candidates.length)];
      _board[pick]!.bombFuse = 5;
    }
  }

  void _initBoard() {
    _undoStack.clear();
    _selectedIdx = null;
    _activeHint = null;
    _comboChain = 0;
    _torqueWaves = 0;
    _feverCharge = 0.0;
    _feverTurnsRemaining = 0;
    _isResolving = false;
    _isPaused = false;
    _isGameOver = false;
    _isStageCleared = false;

    if (_mode == SpinPhysicsMode.gravityCascade) {
      _score = 0;
      _movesRemaining = 999;
      _board = List<SpinTile?>.filled(kSpinGrid * kSpinGrid, null);
      _fillGravityBoardNoInitialMatches();
      if (_storage.enableQuadrantBlackout) {
        _blackout.reset(_rng, kSpinGrid);
      } else {
        _blackout.darkQuadrants.clear();
        _blackout.litCaches.clear();
      }
      if (SpinBoardEngine.findBestHint(_board, darkQuadrants: _blackout.darkQuadrants) == null) {
        _reshuffleBoard(silent: true);
      }
    } else {
      _score = 0;
      _movesRemaining = (14 + (_fixedStage ~/ 2)).clamp(14, 24);
      _board = _buildFixedStageBoard(_fixedStage);
      if (_storage.enableQuadrantBlackout) {
        _blackout.reset(_rng, kSpinGrid);
      } else {
        _blackout.darkQuadrants.clear();
        _blackout.litCaches.clear();
      }
    }
  }

  void _fillGravityBoardNoInitialMatches() {
    final colorCount = kSpinPalette.length;
    for (int r = 0; r < kSpinGrid; r++) {
      for (int c = 0; c < kSpinGrid; c++) {
        final color = _rng.nextInt(colorCount);
        int turns = _rng.nextInt(2); // 0 = Horizontal (══), 1 = Vertical (║║)
        final tile = _createTile(color, quarterTurns: turns);
        _applyFeatureModifiers(tile, allowBomb: false);
        _board[SpinBoardEngine.idx(r, c)] = tile;
      }
    }
    if (_storage.enableChiliBomb) {
      final r = 1 + _rng.nextInt(kSpinGrid - 2);
      final c = 1 + _rng.nextInt(kSpinGrid - 2);
      final t = _board[SpinBoardEngine.idx(r, c)];
      if (t != null) {
        t.isFrozen = false;
        t.isBonus = false;
        t.bombFuse = 5;
      }
    }
    // Break any starting matches by shifting tile colors (and rotating) so boards don't start with 1-turn clears
    for (int pass = 0; pass < 6; pass++) {
      final matches = SpinBoardEngine.findMatches(_board);
      if (matches.isEmpty) break;
      for (final m in matches.matchedIndices) {
        final t = _board[m];
        if (t != null) {
          t.primaryColor = (t.primaryColor + 1 + _rng.nextInt(colorCount - 1)) % colorCount;
          if (_rng.nextBool()) t.rotateClockwise();
        }
      }
    }
  }

  List<SpinTile?> _buildFixedStageBoard(int stage) {
    final seeded = Random(1000 + stage * 73);
    final board = List<SpinTile?>.filled(kSpinGrid * kSpinGrid, null);
    final colorCount = (4 + (stage ~/ 3)).clamp(4, kSpinPalette.length);

    final minRC = stage <= 2 ? 1 : 0;
    final maxRC = stage <= 2 ? 5 : 6;
    final baseColors = List<int>.generate(
      colorCount,
      (i) => (i + stage) % kSpinPalette.length,
    );

    for (int r = minRC; r <= maxRC; r++) {
      for (int c = minRC; c <= maxRC; c++) {
        if (stage > 2 && (r == 0 || r == 6) && (c == 0 || c == 6)) continue;
        final c1 = baseColors[seeded.nextInt(baseColors.length)];
        board[SpinBoardEngine.idx(r, c)] = _createTile(c1, quarterTurns: seeded.nextInt(2));
      }
    }

    for (int pass = 0; pass < 5; pass++) {
      final matches = SpinBoardEngine.findMatches(board);
      if (matches.isEmpty) break;
      for (final m in matches.matchedIndices) {
        final t = board[m];
        if (t != null) {
          t.primaryColor = (t.primaryColor + 1) % kSpinPalette.length;
          if (seeded.nextBool()) t.rotateClockwise();
        }
      }
    }

    if (stage >= 2) {
      final center = board[SpinBoardEngine.idx(3, 3)];
      if (center != null) {
        center.specialType = SpinSpecialType.lineSlicer;
      }
    }
    return board;
  }

  void _pushUndoSnapshot() {
    if (_undoStack.length >= 12) {
      _undoStack.removeAt(0);
    }
    _undoStack.add(
      _SpinSnapshot(
        board: _board.map((t) => t?.copy()).toList(),
        score: _score,
        movesRemaining: _movesRemaining,
        torqueWaves: _torqueWaves,
        feverCharge: _feverCharge,
        feverTurnsRemaining: _feverTurnsRemaining,
        nextTileId: _nextTileId,
        blackoutState: _storage.enableQuadrantBlackout ? _blackout.copy() : null,
      ),
    );
  }

  void _performUndo() {
    if (_isResolving || _isPaused || _undoStack.isEmpty) return;
    _audio.playClick();
    _haptics.tickNudge();
    final snap = _undoStack.removeLast();
    setState(() {
      _board = snap.board;
      _score = snap.score;
      _movesRemaining = snap.movesRemaining;
      _torqueWaves = snap.torqueWaves;
      _feverCharge = snap.feverCharge;
      _feverTurnsRemaining = snap.feverTurnsRemaining;
      _nextTileId = snap.nextTileId;
      if (snap.blackoutState != null && _storage.enableQuadrantBlackout) {
        _blackout.darkQuadrants
          ..clear()
          ..addAll(snap.blackoutState!.darkQuadrants);
        _blackout.rotationStep = snap.blackoutState!.rotationStep;
        _blackout.litCaches
          ..clear()
          ..addAll(snap.blackoutState!.litCaches);
      }
      _isGameOver = false;
      _isStageCleared = false;
      _selectedIdx = null;
      _activeHint = null;
    });
    _showNotification('↩️ Move Undone', const Color(0xFF4DA3FF), durationMs: 1200);
  }

  void _triggerHint() {
    if (_isResolving || _isPaused || _isGameOver || _isStageCleared) return;
    _audio.playClick();
    _haptics.tickNudge();
    final activeDark = _storage.enableQuadrantBlackout ? _blackout.darkQuadrants : const <int>{};
    final hint = SpinBoardEngine.findBestHint(_board, darkQuadrants: activeDark);
    if (hint == null) {
      _reshuffleBoard();
      return;
    }
    _hintTimer?.cancel();
    setState(() => _activeHint = hint);
    final msg = hint.isQuadSpin
        ? '💡 Hint: Tap the highlighted ⟳ 2×2 Rotor!'
        : hint.isSingleSpin
            ? '💡 Hint: Double-tap the highlighted tile for its 1× Single Spin!'
            : '💡 Hint: Swap the highlighted pair!';
    _showNotification(msg, const Color(0xFFFFD166), durationMs: 2200);
    _hintTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) setState(() => _activeHint = null);
    });
  }

  void _reshuffleBoard({bool silent = false}) {
    final tiles = _board.whereType<SpinTile>().toList();
    if (tiles.isEmpty) return;
    tiles.shuffle(_rng);
    int k = 0;
    for (int i = 0; i < _board.length; i++) {
      if (_board[i] != null) {
        _board[i] = tiles[k++];
      }
    }
    for (int guard = 0; guard < 10; guard++) {
      final matches = SpinBoardEngine.findMatches(_board);
      if (matches.isEmpty) break;
      for (final m in matches.matchedIndices) {
        final t = _board[m];
        if (t != null) {
          t.primaryColor = (t.primaryColor + 1) % kSpinPalette.length;
          if (_rng.nextBool()) t.rotateClockwise();
        }
      }
    }
    if (!silent) {
      _audio.playSnap();
      _haptics.gridSnapTick();
      if (mounted) {
        setState(() {});
        _showNotification('🔀 Tray Reshuffled!', const Color(0xFFB07CFF));
      }
    }
  }

  bool _isSpinCellDark(int r, int c) {
    if (!_storage.enableQuadrantBlackout) return false;
    return _blackout.isCellDark(r, c, kSpinGrid);
  }

  void _advanceBlackoutTurn() {
    if (!_storage.enableQuadrantBlackout) return;
    if (_mode == SpinPhysicsMode.gravityCascade &&
        SpinBoardEngine.findBestHint(_board, darkQuadrants: _blackout.darkQuadrants) == null) {
      for (int step = 0; step < 4; step++) {
        if (SpinBoardEngine.findBestHint(_board, darkQuadrants: QuadrantBlackoutState.clockwiseDarkSteps[step]) !=
            null) {
          _blackout.rotateClockwise(_rng, kSpinGrid, forcedStep: step);
          _blackoutSecondsNotifier.value = QuadrantBlackoutState.kDefaultSweepSeconds;
          break;
        }
      }
    }
  }

  Future<void> _handleSwapAttempt(int r1, int c1, int r2, int c2) async {
    if (_isResolving || _isPaused || _isGameOver || _isStageCleared) return;
    if (!SpinBoardEngine.inBounds(r1, c1) || !SpinBoardEngine.inBounds(r2, c2)) return;
    if (_isSpinCellDark(r1, c1) || _isSpinCellDark(r2, c2)) {
      _haptics.rejectionWobble();
      _audio.playRejectionWobble();
      _showNotification(
        '🌑 In Blackout! Play in ${_blackout.currentLitLabel} or tap 🔦 Spin ↻',
        const Color(0xFF3A86FF),
        durationMs: 1400,
      );
      return;
    }

    final i1 = SpinBoardEngine.idx(r1, c1);
    final i2 = SpinBoardEngine.idx(r2, c2);
    final t1 = _board[i1];
    final t2 = _board[i2];
    if (t1 == null && t2 == null) return;

    _pushUndoSnapshot();
    _isResolving = true;
    _selectedIdx = null;
    _activeHint = null;

    setState(() {
      SpinBoardEngine.swapCells(_board, r1, c1, r2, c2);
    });
    _audio.playSnap();
    _haptics.tickNudge();

    await Future.delayed(const Duration(milliseconds: 210));
    if (!mounted) return;

    if ((t1?.specialType == SpinSpecialType.rainbowMaki && t2 != null) ||
        (t2?.specialType == SpinSpecialType.rainbowMaki && t1 != null)) {
      final prismIdx = t1?.specialType == SpinSpecialType.rainbowMaki ? i2 : i1;
      final targetColor =
          (t1?.specialType == SpinSpecialType.rainbowMaki ? t2!.activeColor : t1!.activeColor);
      final cleared = <int>{prismIdx};
      for (int i = 0; i < _board.length; i++) {
        if (_board[i]?.activeColor == targetColor) {
          cleared.add(i);
        }
      }
      setState(() {
        _movesRemaining = (_movesRemaining - 1).clamp(0, 999);
      });
      await _resolveExplicitClear(cleared, forgedSpecials: {}, forgedColors: {});
      return;
    }

    final matches = SpinBoardEngine.findMatches(_board);
    if (matches.isEmpty) {
      if (_mode == SpinPhysicsMode.gravityCascade) {
        _undoStack.removeLast();
        _haptics.rejectionWobble();
        _audio.playRejectionWobble();
        setState(() {
          SpinBoardEngine.swapCells(_board, r1, c1, r2, c2);
          _isResolving = false;
        });
        _showNotification(
          'Stripes not aligned! Tap any ⟳ 2×2 Rotor to Spin & Flip ══ ↔ ║║!',
          const Color(0xFFFF7EB6),
          durationMs: 1600,
        );
        return;
      } else {
        setState(() {
          _movesRemaining = (_movesRemaining - 1).clamp(0, 999);
          _isResolving = false;
        });
        _processPostTurnBombs();
        _advanceBlackoutTurn();
        _checkEndConditions();
        return;
      }
    }

    setState(() {
      _movesRemaining = (_movesRemaining - 1).clamp(0, 999);
    });
    await _runCascadeLoop(initialMatches: matches);
  }

  Future<void> _handleQuadSpin(int topR, int leftC) async {
    if (_isResolving || _isPaused || _isGameOver || _isStageCleared) return;
    if (_isSpinCellDark(topR, leftC) ||
        _isSpinCellDark(topR, leftC + 1) ||
        _isSpinCellDark(topR + 1, leftC) ||
        _isSpinCellDark(topR + 1, leftC + 1)) {
      _haptics.rejectionWobble();
      _audio.playRejectionWobble();
      _showNotification(
        '🌑 Rotor in Blackout! Play in ${_blackout.currentLitLabel} or tap 🔦 Spin ↻',
        const Color(0xFF3A86FF),
        durationMs: 1400,
      );
      return;
    }
    _pushUndoSnapshot();
    _isResolving = true;
    _selectedIdx = null;
    _activeHint = null;

    final linkedAffected = <int>{};
    setState(() {
      _activeQuadTopR = topR;
      _activeQuadLeftC = leftC;
      SpinBoardEngine.rotateQuad(
        _board,
        topR,
        leftC,
        enableMirror: _storage.enableMirrorRotation,
        enableGroup: _storage.enableGroupRotation,
        linkedAffected: linkedAffected,
      );
      _movesRemaining = (_movesRemaining - 1).clamp(0, 999);
    });

    _audio.playSnap();
    _haptics.gridSnapTick();

    await Future.delayed(const Duration(milliseconds: 240));
    if (!mounted) return;

    setState(() {
      _activeQuadTopR = null;
      _activeQuadLeftC = null;
      for (final idx in linkedAffected) {
        _board[idx]?.isShockwaved = false;
      }
    });

    final matches = SpinBoardEngine.findMatches(_board);
    if (matches.isEmpty) {
      _isResolving = false;
      _showNotification(
        linkedAffected.isNotEmpty
            ? '🪞⚙️ 2×2 Spin triggered ${linkedAffected.length} Linked Rotations!'
            : '🔄 2×2 Spun (══ ↔ ║║ Flipped)!',
        const Color(0xFF4DA3FF),
        durationMs: 1200,
      );
      _processPostTurnBombs();
      _advanceBlackoutTurn();
      _checkEndConditions();
      return;
    }

    await _runCascadeLoop(initialMatches: matches);
  }

  Future<void> _handleSingleTileRotation(int r, int c) async {
    if (_isResolving || _isPaused || _isGameOver || _isStageCleared) return;
    if (_isSpinCellDark(r, c)) {
      _haptics.rejectionWobble();
      _audio.playRejectionWobble();
      _showNotification(
        '🌑 Tile in Blackout! Play in the 2 🔦 Lighted Zones.',
        const Color(0xFF3A86FF),
        durationMs: 1300,
      );
      setState(() => _selectedIdx = null);
      return;
    }
    final cellIdx = SpinBoardEngine.idx(r, c);
    final tile = _board[cellIdx];
    if (tile == null) return;

    if (tile.isFrozen) {
      _haptics.rejectionWobble();
      _audio.playRejectionWobble();
      _showNotification('🧊 Frozen! Crack ice with a match or Torque Wave first.', const Color(0xFF4DA3FF), durationMs: 1400);
      setState(() => _selectedIdx = null);
      return;
    }

    if (tile.hasSingleRotated) {
      _haptics.rejectionWobble();
      _audio.playRejectionWobble();
      _showNotification('🔒 1× Single Rotation already used on this block! Use ⟳ 2×2 Rotor.', const Color(0xFFFF7EB6), durationMs: 1500);
      setState(() => _selectedIdx = null);
      return;
    }

    _pushUndoSnapshot();
    _isResolving = true;
    _selectedIdx = null;
    _activeHint = null;

    final linkedAffected = <int>{};
    setState(() {
      SpinBoardEngine.rotateSingleTileOnce(
        _board,
        cellIdx,
        enableMirror: _storage.enableMirrorRotation,
        enableGroup: _storage.enableGroupRotation,
        linkedAffected: linkedAffected,
      );
      _movesRemaining = (_movesRemaining - 1).clamp(0, 999);
    });

    _audio.playSnap();
    _haptics.gridSnapTick();

    await Future.delayed(const Duration(milliseconds: 220));
    if (!mounted) return;

    setState(() {
      for (final idx in linkedAffected) {
        _board[idx]?.isShockwaved = false;
      }
    });

    final matches = SpinBoardEngine.findMatches(_board);
    if (matches.isEmpty) {
      _isResolving = false;
      final msg = tile.isMirrorLinked && linkedAffected.isNotEmpty
          ? '🪞 Mirror Link! Rotated tile + its symmetric twin!'
          : tile.isGroupRotor && linkedAffected.isNotEmpty
              ? '⚙️ Group Gear! Rotated tile + ${linkedAffected.length} neighbors!'
              : '↻ 1× Single Spin used! (Locked for this tile)';
      _showNotification(msg, const Color(0xFF00B4D8), durationMs: 1300);
      _processPostTurnBombs();
      _advanceBlackoutTurn();
      _checkEndConditions();
      return;
    }

    await _runCascadeLoop(initialMatches: matches);
  }

  Future<void> _runCascadeLoop({SpinMatchResult? initialMatches}) async {
    _comboChain = 0;
    SpinMatchResult? current = initialMatches ?? SpinBoardEngine.findMatches(_board);

    while (current != null && !current.isEmpty) {
      await _resolveExplicitClear(
        current.matchedIndices,
        forgedSpecials: current.forgedSpecials,
        forgedColors: current.forgedColors,
      );
      if (!mounted) return;
      current = SpinBoardEngine.findMatches(_board);
    }

    if (_mode == SpinPhysicsMode.gravityCascade &&
        SpinBoardEngine.findBestHint(_board) == null) {
      _reshuffleBoard();
    }

    if (mounted) {
      _processPostTurnBombs();
      _advanceBlackoutTurn();
      setState(() => _isResolving = false);
      _checkEndConditions();
    }
  }

  void _processPostTurnBombs() {
    if (!_storage.enableChiliBomb) return;
    final detonated = SpinBoardEngine.tickBombs(_board);
    if (detonated.isNotEmpty) {
      _audio.playRejectionWobble();
      _haptics.rejectionWobble();
      setState(() {
        _score = max(0, _score - 150 * detonated.length);
        if (_mode == SpinPhysicsMode.gravityCascade) {
          _applyGravityAndRefill();
        }
      });
      _showNotification(
        '💥 Chili Bomb Detonated! -${150 * detonated.length} PTS & Neighbors Spun!',
        const Color(0xFFFF0055),
        durationMs: 2200,
      );
    } else {
      _maybeSpawnPeriodicBomb();
      if (mounted) setState(() {});
    }
  }

  Future<void> _resolveExplicitClear(
    Set<int> matchedIndices, {
    required Map<int, SpinSpecialType> forgedSpecials,
    required Map<int, int> forgedColors,
  }) async {
    _comboChain++;
    final superTorqueRing = <int>{};
    final expandedCleared = SpinBoardEngine.expandSpecialEffects(
      _board,
      matchedIndices,
      superTorqueTargets: superTorqueRing,
    );

    for (final anchor in forgedSpecials.keys) {
      expandedCleared.remove(anchor);
    }

    // Separate Frozen tiles (2-hit armor: crack ice on 1st hit) from tiles that actually pop
    final crackedFrozen = <int>{};
    final poppingIndices = <int>{};
    int bonusCount = 0;
    int defusedBombs = 0;
    int cachesCollected = 0;

    for (final idx in expandedCleared) {
      final t = _board[idx];
      if (t == null) continue;
      if (t.isFrozen) {
        crackedFrozen.add(idx);
      } else {
        poppingIndices.add(idx);
        if (t.isBonus) bonusCount++;
        if (t.bombFuse != null) defusedBombs++;
        if (_storage.enableQuadrantBlackout && _blackout.litCaches.remove(idx) != null) {
          cachesCollected++;
        }
      }
    }

    final feverMultiplier =
        (_mode == SpinPhysicsMode.gravityCascade && _feverTurnsRemaining > 0) ? 3 : 1;
    final surgeMultiplier =
        (_storage.enableQuadrantBlackout && _blackout.isFullLightSurge) ? 2 : 1;
    final bonusMultiplier = bonusCount > 0 ? 2 : 1;
    final defuseBonusPts = defusedBombs * 200;
    final cacheBonusPts = cachesCollected * 150;
    final pointsEarned =
        (poppingIndices.length * 20 * _comboChain * feverMultiplier * bonusMultiplier +
                crackedFrozen.length * 10 +
                defuseBonusPts +
                cacheBonusPts) *
            surgeMultiplier;

    if (defusedBombs > 0) {
      _audio.playChiliDefuseChime();
      _haptics.itemPerfectionSnap();
    } else if (crackedFrozen.isNotEmpty) {
      _audio.playGlazeClearChime();
      _haptics.tickNudge();
    } else if (poppingIndices.length >= 6) {
      _audio.playWasabiClearChime();
      _haptics.itemPerfectionSnap();
    } else if (_comboChain >= 2) {
      _audio.playComboSnap(_comboChain);
      _haptics.itemPerfectionSnap();
    } else {
      _audio.playLock();
      _haptics.tickNudge();
    }

    bool triggeredFever = false;
    setState(() {
      _score += pointsEarned;
      if (_score > _bestScore && _mode == SpinPhysicsMode.gravityCascade) {
        _bestScore = _score;
      }
      if (bonusCount > 0 && _mode == SpinPhysicsMode.fixedLayout) {
        _movesRemaining = (_movesRemaining + bonusCount).clamp(0, 999);
      }
      if (_mode == SpinPhysicsMode.gravityCascade) {
        if (_feverTurnsRemaining > 0) {
          _feverTurnsRemaining--;
        } else {
          _feverCharge = min(
            1.0,
            _feverCharge +
                poppingIndices.length * 0.04 +
                (_comboChain > 1 ? 0.12 : 0.0) +
                (bonusCount > 0 ? 0.15 : 0.0),
          );
          if (_feverCharge >= 1.0) {
            _feverCharge = 0.0;
            _feverTurnsRemaining = 5;
            triggeredFever = true;
          }
        }
      }
      for (final idx in crackedFrozen) {
        _board[idx]?.isFrozen = false;
        _board[idx]?.isShockwaved = true;
      }
      for (final idx in poppingIndices) {
        _board[idx]?.isPopping = true;
      }
      forgedSpecials.forEach((anchor, special) {
        final color = forgedColors[anchor] ?? 0;
        _board[anchor] = _createTile(color, special: special);
      });
    });

    if (triggeredFever) {
      _audio.playSuccess();
      _haptics.levelMasteredRhythm();
      _showNotification('🔥 TORQUE FEVER! 3× SCORE FOR 5 CASCADES!', const Color(0xFFFF9E00), durationMs: 2200);
    } else if (defusedBombs > 0) {
      _showNotification('🌶️ CHILI BOMB DEFUSED! +$defuseBonusPts PTS!', const Color(0xFFFF8500));
    } else if (bonusCount > 0) {
      _showNotification('⭐ 2× GOLD BONUS! +$pointsEarned PTS!', const Color(0xFFFFD166));
    } else if (crackedFrozen.isNotEmpty) {
      _showNotification('🧊 Ice Cracked! Match again to clear!', const Color(0xFF4DA3FF));
    } else if (forgedSpecials.isNotEmpty) {
      final firstSpecial = forgedSpecials.values.first;
      final label = firstSpecial == SpinSpecialType.rainbowMaki
          ? '🌈 RAINBOW MAKI FORGED!'
          : firstSpecial == SpinSpecialType.wasabiBomb
              ? '💥 WASABI TORQUE BOMB!'
              : '⚡ ROTARY LINE SLICER!';
      _showNotification(label, const Color(0xFFFFD166));
    } else if (_comboChain >= 2) {
      _showNotification(
        '⚡ $_comboChain× TORQUE CASCADE! +$pointsEarned',
        const Color(0xFFFF0055),
      );
    }

    await Future.delayed(const Duration(milliseconds: 190));
    if (!mounted) return;

    setState(() {
      for (final idx in poppingIndices) {
        _board[idx] = null;
      }
      final shocked = SpinBoardEngine.applyTorqueShockwave(
        _board,
        poppingIndices,
        extraRingIndices: superTorqueRing,
      );
      if (shocked.isNotEmpty) {
        _torqueWaves++;
        for (final sIdx in shocked) {
          _board[sIdx]?.isShockwaved = true;
        }
      }
    });

    await Future.delayed(const Duration(milliseconds: 220));
    if (!mounted) return;

    setState(() {
      for (final tile in _board) {
        if (tile != null) tile.isShockwaved = false;
      }
    });

    if (_mode == SpinPhysicsMode.gravityCascade) {
      _applyGravityAndRefill();
      setState(() {});
      await Future.delayed(const Duration(milliseconds: 220));
    }
  }

  void _applyGravityAndRefill() {
    final colorCount = kSpinPalette.length;
    for (int c = 0; c < kSpinGrid; c++) {
      int writeRow = kSpinGrid - 1;
      for (int r = kSpinGrid - 1; r >= 0; r--) {
        final tile = _board[SpinBoardEngine.idx(r, c)];
        if (tile != null) {
          _board[SpinBoardEngine.idx(writeRow, c)] = tile;
          if (writeRow != r) {
            _board[SpinBoardEngine.idx(r, c)] = null;
          }
          writeRow--;
        }
      }
      for (int r = writeRow; r >= 0; r--) {
        final color = _rng.nextInt(colorCount);
        final tile = _createTile(
          color,
          quarterTurns: _rng.nextInt(2),
        );
        _applyFeatureModifiers(tile, allowBomb: false);
        _board[SpinBoardEngine.idx(r, c)] = tile;
      }
    }
  }

  void _checkEndConditions() {
    if (_mode == SpinPhysicsMode.gravityCascade) {
      _storage.saveSpinSwapHighScore(_score);
    } else {
      final remainingTiles = _board.whereType<SpinTile>().length;
      if (remainingTiles == 0) {
        _audio.playSuccess();
        _haptics.levelMasteredRhythm();
        _fixedStage++;
        _storage.saveSpinSwapFixedStage(_fixedStage);
        setState(() => _isStageCleared = true);
        _showEndDialog(
          title: 'Tray Cleared!',
          subtitle: 'Stage ${_fixedStage - 1} Mastered with $_movesRemaining moves left!',
          isVictory: true,
        );
      } else if (_movesRemaining <= 0) {
        _audio.playRejectionWobble();
        _haptics.rejectionWobble();
        setState(() => _isGameOver = true);
        _showEndDialog(
          title: 'Out of Moves',
          subtitle: '$remainingTiles bento tiles remaining. Use ⟳ 2×2 Spins!',
          isVictory: false,
        );
      }
    }
  }

  void _showEndDialog({
    required String title,
    required String subtitle,
    required bool isVictory,
  }) {
    final isLight = _storage.isLightTheme;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: isLight ? Colors.white : const Color(0xFF1E2130),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Row(
          children: [
            Text(isVictory ? '🏆' : '🍱', style: const TextStyle(fontSize: 26)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: isLight ? const Color(0xFF1B1E2E) : Colors.white,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          subtitle,
          style: TextStyle(
            color: isLight ? const Color(0xFF5A627A) : Colors.white70,
            fontSize: 14,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              Navigator.of(context).pop();
            },
            child: const Text('Back to Hub'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFF0055),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () {
              Navigator.of(ctx).pop();
              setState(_initBoard);
            },
            child: Text(
              _mode == SpinPhysicsMode.fixedLayout && isVictory
                  ? 'Next Stage'
                  : 'Play Again',
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
    );
  }

  void _showHowToPlayDialog() {
    final isLight = _storage.isLightTheme;
    _audio.playClick();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isLight ? Colors.white : const Color(0xFF1E2130),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          '🍣 How to Play Spin & Swap',
          style: TextStyle(
            color: isLight ? const Color(0xFF1B1E2E) : Colors.white,
            fontWeight: FontWeight.w900,
            fontSize: 17,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _helpLine('══ / ║║', 'Directional Maki Stripes',
                'Row matches require Horizontal (══) stripes; Column matches require Vertical (║║) stripes!', isLight),
            const SizedBox(height: 10),
            _helpLine('⟳', '2×2 Lazy Susan Spin & 1× Single Spin',
                'Tap any ⟳ rotor to spin 4 blocks 90° CW! Or double-tap a single block to rotate it ONCE (1×↻) — after that it locks!', isLight),
            const SizedBox(height: 10),
            _helpLine('🪞⚙️', 'Mirror & Group Obstacles',
                '🪞 Mirror tiles rotate their symmetric twin across the board. ⚙️ Group tiles rotate their adjacent neighbors!', isLight),
            const SizedBox(height: 10),
            _helpLine('👆', 'Tap or Swipe to Swap',
                'Tap two adjacent blocks (or swipe) to swap their positions while keeping their stripe direction.', isLight),
            const SizedBox(height: 10),
            _helpLine('⚡', 'Torque Shockwaves',
                'Every match flips neighboring stripes 90° (══ ↔ ║║) to spark chain reactions!', isLight),
          ],
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF06D6A0),
              foregroundColor: Colors.black,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Got It!', style: TextStyle(fontWeight: FontWeight.w900)),
          ),
        ],
      ),
    );
  }

  Widget _helpLine(String icon, String title, String desc, bool isLight) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(icon, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: isLight ? const Color(0xFF1B1E2E) : Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
              Text(
                desc,
                style: TextStyle(
                  color: isLight ? const Color(0xFF6B728E) : Colors.white70,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _onTileTap(int r, int c) {
    if (_isResolving || _isPaused || _isGameOver || _isStageCleared) return;
    final tappedIdx = SpinBoardEngine.idx(r, c);
    if (_board[tappedIdx] == null) return;

    if (_selectedIdx == null) {
      _haptics.tickNudge();
      setState(() => _selectedIdx = tappedIdx);
      return;
    }

    if (_selectedIdx == tappedIdx) {
      // Second tap triggers 1-time single-block rotation
      _handleSingleTileRotation(r, c);
      return;
    }

    final prevR = _selectedIdx! ~/ kSpinGrid;
    final prevC = _selectedIdx! % kSpinGrid;
    if ((prevR - r).abs() + (prevC - c).abs() == 1) {
      _handleSwapAttempt(prevR, prevC, r, c);
    } else {
      _haptics.tickNudge();
      setState(() => _selectedIdx = tappedIdx);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: appThemeNotifier,
      builder: (context, isLight, _) {
        final bgColor = isLight ? const Color(0xFFF4F6FB) : const Color(0xFF13151F);
        final cardBg = isLight ? Colors.white : const Color(0xFF1C1F2E);
        final borderCol = isLight ? const Color(0xFFE2E7F2) : const Color(0xFF2C314A);
        final textColor = isLight ? const Color(0xFF1B1E2E) : Colors.white;
        final subTextColor = isLight ? const Color(0xFF6B728E) : Colors.white60;

        return Scaffold(
          backgroundColor: bgColor,
          bottomNavigationBar: const SafeArea(
            top: false,
            child: AdMobBannerWidget(),
          ),
          body: SafeArea(
            child: Stack(
              children: [
                Column(
                  children: [
                    _buildTopBar(isLight, cardBg, borderCol, textColor),
                    _buildModeSwitcher(isLight, cardBg, borderCol, textColor, subTextColor),
                    _buildHudStrip(isLight, cardBg, borderCol, textColor, subTextColor),
                    _buildNotificationBanner(isLight),
                    Expanded(
                      child: Center(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final maxSide = min(constraints.maxWidth - 20, constraints.maxHeight - 8);
                            final boardSize = max(210.0, maxSide);
                            return _buildBoardCanvas(boardSize, isLight, cardBg, borderCol);
                          },
                        ),
                      ),
                    ),
                    _buildActionBar(isLight, cardBg, borderCol, textColor),
                  ],
                ),
                if (_isPaused) _buildPauseOverlay(isLight, cardBg, borderCol, textColor, subTextColor),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildPauseOverlay(
    bool isLight,
    Color cardBg,
    Color borderCol,
    Color textColor,
    Color subTextColor,
  ) {
    return Positioned.fill(
      child: Container(
        color: (isLight ? const Color(0xFFF4F6FB) : const Color(0xFF0D0F17)).withValues(alpha: 0.92),
        child: Center(
          child: Container(
            width: 310,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: borderCol, width: 1.5),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.pause_circle_filled_rounded, size: 42, color: Color(0xFF06D6A0)),
                const SizedBox(height: 8),
                Text(
                  'Game Paused',
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: textColor),
                ),
                const SizedBox(height: 4),
                Text(
                  'Score: $_score  •  Best: $_bestScore',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: subTextColor),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF06D6A0),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Resume Game', style: TextStyle(fontWeight: FontWeight.w900)),
                    onPressed: _togglePause,
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: textColor,
                      side: BorderSide(color: borderCol),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Restart', style: TextStyle(fontWeight: FontWeight.w700)),
                    onPressed: () {
                      _audio.playClick();
                      setState(_initBoard);
                    },
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFFF4D6D),
                      side: const BorderSide(color: Color(0xFFFF4D6D)),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.exit_to_app_rounded, size: 18),
                    label: const Text('Exit to Hub', style: TextStyle(fontWeight: FontWeight.w700)),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(bool isLight, Color cardBg, Color borderCol, Color textColor) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
      child: Row(
        children: [
          IconButton(
            onPressed: () {
              _audio.playClick();
              Navigator.of(context).pop();
            },
            icon: Icon(Icons.arrow_back_ios_new_rounded, color: textColor, size: 20),
            tooltip: 'Back',
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'SUSHI SPIN & SWAP',
                  style: TextStyle(
                    color: textColor,
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.5,
                  ),
                ),
                Text(
                  'Align ══ Rows & ║║ Cols • Spin ⟳',
                  style: TextStyle(
                    color: isLight ? const Color(0xFF6B728E) : Colors.white60,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: _togglePause,
            icon: Icon(
              _isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
              color: const Color(0xFF06D6A0),
              size: 21,
            ),
            tooltip: _isPaused ? 'Resume Game' : 'Pause Game',
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () {
              _audio.playClick();
              showGlobalScoreboardDialog(
                context,
                currentScore: _score,
                gridSize: kSpinGrid,
                initialGameId: LeaderboardService.gameSpinSwap,
              );
            },
            icon: Icon(
              Icons.emoji_events_rounded,
              color: isLight ? const Color(0xFFD97706) : const Color(0xFFFFD166),
              size: 20,
            ),
            tooltip: 'Scoreboard',
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () {
              _haptics.tickNudge();
              final next = !_storage.isLightTheme;
              _storage.setLightTheme(next);
              appThemeNotifier.value = next;
            },
            icon: Icon(
              isLight ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
              color: isLight ? const Color(0xFF4A4E69) : const Color(0xFFFFD166),
              size: 19,
            ),
            tooltip: 'Toggle Theme',
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () {
              _audio.playClick();
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SettingsScreen(isStandalone: true)),
              ).then((_) => setState(() {}));
            },
            icon: Icon(Icons.settings_rounded, color: textColor, size: 19),
            tooltip: 'Settings',
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: _showHowToPlayDialog,
            icon: Icon(Icons.help_outline_rounded, color: textColor, size: 20),
            tooltip: 'How to Play',
          ),
        ],
      ),
    );
  }

  Widget _buildModeSwitcher(
    bool isLight,
    Color cardBg,
    Color borderCol,
    Color textColor,
    Color subTextColor,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderCol),
        ),
        child: Row(
          children: [
            _modeTab(
              label: '🌊 Endless Fever',
              selected: _mode == SpinPhysicsMode.gravityCascade,
              onTap: () {
                if (_mode == SpinPhysicsMode.gravityCascade || _isResolving) return;
                _audio.playClick();
                _haptics.tickNudge();
                setState(() {
                  _mode = SpinPhysicsMode.gravityCascade;
                  _initBoard();
                });
              },
              isLight: isLight,
              subTextColor: subTextColor,
            ),
            _modeTab(
              label: '⚙️ Fixed Layout (Stage $_fixedStage)',
              selected: _mode == SpinPhysicsMode.fixedLayout,
              onTap: () {
                if (_mode == SpinPhysicsMode.fixedLayout || _isResolving) return;
                _audio.playClick();
                _haptics.tickNudge();
                setState(() {
                  _mode = SpinPhysicsMode.fixedLayout;
                  _initBoard();
                });
              },
              isLight: isLight,
              subTextColor: subTextColor,
            ),
          ],
        ),
      ),
    );
  }

  Widget _modeTab({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    required bool isLight,
    required Color subTextColor,
  }) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            gradient: selected
                ? const LinearGradient(colors: [Color(0xFFFF0055), Color(0xFFFF5D8F)])
                : null,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: selected ? Colors.white : subTextColor,
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHudStrip(
    bool isLight,
    Color cardBg,
    Color borderCol,
    Color textColor,
    Color subTextColor,
  ) {
    final isGravity = _mode == SpinPhysicsMode.gravityCascade;
    final thirdLabel = isGravity ? 'BEST' : 'TILES LEFT';
    final thirdVal = isGravity
        ? '$_bestScore'
        : '${_board.whereType<SpinTile>().length}';
    final movesLabel = isGravity ? 'MODE' : 'MOVES';
    final movesVal = isGravity ? '∞' : '$_movesRemaining';

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: (_feverTurnsRemaining > 0 && isGravity)
                ? const Color(0xFFFF9E00)
                : borderCol,
            width: (_feverTurnsRemaining > 0 && isGravity) ? 1.5 : 1.0,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _hudCell('SCORE', '$_score', const Color(0xFF06D6A0), subTextColor),
                _hudCell(movesLabel, movesVal, const Color(0xFFFF0055), subTextColor),
                _hudCell(thirdLabel, thirdVal, const Color(0xFFFFD166), subTextColor),
                _hudCell('TORQUE', '$_torqueWaves⚡', const Color(0xFF4DA3FF), subTextColor),
              ],
            ),
            if (isGravity) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Text(
                    _feverTurnsRemaining > 0
                        ? '🔥 FEVER 3× ($_feverTurnsRemaining)'
                        : '⚡ FEVER ${(_feverCharge * 100).round()}%',
                    style: TextStyle(
                      color: _feverTurnsRemaining > 0
                          ? const Color(0xFFFF9E00)
                          : subTextColor,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: _feverTurnsRemaining > 0
                            ? _feverTurnsRemaining / 5.0
                            : _feverCharge,
                        minHeight: 5,
                        backgroundColor: isLight
                            ? const Color(0xFFE5E9F2)
                            : const Color(0xFF282D42),
                        valueColor: AlwaysStoppedAnimation<Color>(
                          _feverTurnsRemaining > 0
                              ? const Color(0xFFFF9E00)
                              : const Color(0xFF06D6A0),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (_storage.enableBonusTiles ||
                _storage.enableFrozenGlaze ||
                _storage.enableChiliBomb ||
                _storage.enableMirrorRotation ||
                _storage.enableGroupRotation ||
                _storage.enableQuadrantBlackout) ...[
              const SizedBox(height: 5),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                alignment: WrapAlignment.center,
                children: [
                  if (_storage.enableQuadrantBlackout)
                    RepaintBoundary(
                      child: ValueListenableBuilder<double>(
                        valueListenable: _blackoutSecondsNotifier,
                        builder: (context, secsLeft, _) {
                          final isSurge = _blackout.isFullLightSurge;
                          return GestureDetector(
                            onTap: () => _rotateSpotlightClockwise(fromTimer: false),
                            child: _featurePill(
                              isSurge
                                  ? '🌟 ALL LIT 2× • ${secsLeft.ceil()}s'
                                  : '🔦 Spin ↻ ${secsLeft.ceil()}s (${_blackout.sweepsUntilFullLight}→🌟)',
                              isSurge ? const Color(0xFFFFB703) : const Color(0xFF3A86FF),
                              isLight,
                            ),
                          );
                        },
                      ),
                    ),
                  if (_storage.enableBonusTiles)
                    _featurePill('⭐ 2× Bonus', const Color(0xFFFFB703), isLight),
                  if (_storage.enableFrozenGlaze)
                    _featurePill('🧊 Frozen', const Color(0xFF4DA3FF), isLight),
                  if (_storage.enableChiliBomb)
                    _featurePill('🌶️ Bomb', const Color(0xFFFF8500), isLight),
                  if (_storage.enableMirrorRotation)
                    _featurePill('🪞 Mirror', const Color(0xFF00B4D8), isLight),
                  if (_storage.enableGroupRotation)
                    _featurePill('⚙️ Group', const Color(0xFF7B2CBF), isLight),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _featurePill(String label, Color color, bool isLight) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isLight ? 0.14 : 0.20),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.55), width: 0.8),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: isLight ? color.withValues(alpha: 0.95) : Colors.white,
          fontSize: 9,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _hudCell(String label, String val, Color accent, Color subTextColor) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            color: subTextColor,
            fontSize: 9,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          val,
          style: TextStyle(color: accent, fontSize: 15, fontWeight: FontWeight.w900),
        ),
      ],
    );
  }

  Widget _buildNotificationBanner(bool isLight) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: _bannerColor.withValues(alpha: isLight ? 0.14 : 0.2),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _bannerColor.withValues(alpha: 0.55)),
        ),
        child: Text(
          _bannerText,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: isLight ? const Color(0xFF1B1E2E) : Colors.white,
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }

  Widget _buildBoardCanvas(
    double boardSize,
    bool isLight,
    Color cardBg,
    Color borderCol,
  ) {
    const padding = 8.0;
    final innerSize = boardSize - padding * 2;
    final cell = innerSize / kSpinGrid;

    return RepaintBoundary(
      child: Container(
        width: boardSize,
        height: boardSize,
        padding: const EdgeInsets.all(padding),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: borderCol, width: 1.5),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isLight ? 0.06 : 0.28),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (details) {
            if (_isResolving || _isPaused || _isGameOver || _isStageCleared) return;
            final c = (details.localPosition.dx / cell).floor();
            final r = (details.localPosition.dy / cell).floor();
            if (!SpinBoardEngine.inBounds(r, c)) return;
            _panStartLocal = details.localPosition;
            _panStartCellIdx = SpinBoardEngine.idx(r, c);
            _panHandled = false;
          },
          onPanUpdate: (details) {
            if (_panHandled || _panStartLocal == null || _panStartCellIdx == null) return;
            final delta = details.localPosition - _panStartLocal!;
            if (delta.distance < cell * 0.35) return;
            _panHandled = true;
            final r = _panStartCellIdx! ~/ kSpinGrid;
            final c = _panStartCellIdx! % kSpinGrid;
            if (delta.dx.abs() > delta.dy.abs()) {
              _handleSwapAttempt(r, c, r, c + (delta.dx > 0 ? 1 : -1));
            } else {
              _handleSwapAttempt(r, c, r + (delta.dy > 0 ? 1 : -1), c);
            }
          },
          onPanEnd: (_) {
            _panStartLocal = null;
            _panStartCellIdx = null;
            _panHandled = false;
          },
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _SpinGridPainter(
                      cellColor: isLight
                          ? const Color(0xFFEDF1F8)
                          : const Color(0xFF141724),
                    ),
                  ),
                ),
              ),

              if (_activeQuadTopR != null && _activeQuadLeftC != null)
                Positioned(
                  left: _activeQuadLeftC! * cell,
                  top: _activeQuadTopR! * cell,
                  width: cell * 2,
                  height: cell * 2,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFFFD166), width: 2.5),
                      color: const Color(0xFFFFD166).withValues(alpha: 0.14),
                    ),
                  ),
                ),

              for (int i = 0; i < _board.length; i++)
                if (_board[i] != null) _buildAnimatedTile(_board[i]!, i, cell, isLight),

              if (_storage.enableQuadrantBlackout) ...[
                for (final entry in _blackout.litCaches.entries)
                  Positioned(
                    left: (entry.key % kSpinGrid) * cell + 3,
                    top: (entry.key ~/ kSpinGrid) * cell + 3,
                    child: IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
                        decoration: BoxDecoration(
                          color: const Color(0xFF3A86FF).withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          entry.value ? '🍣' : '🍱',
                          style: const TextStyle(fontSize: 9),
                        ),
                      ),
                    ),
                  ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _SpinBlackoutOverlayPainter(
                        darkQuadrants: _blackout.darkQuadrants,
                        isFullLightSurge: _blackout.isFullLightSurge,
                        isLight: isLight,
                      ),
                    ),
                  ),
                ),
              ],

              Positioned.fill(
                child: RepaintBoundary(
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (int r = 0; r < kSpinGrid - 1; r++)
                        for (int c = 0; c < kSpinGrid - 1; c++)
                          _buildRotorHub(r, c, cell, isLight),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAnimatedTile(SpinTile tile, int boardIdx, double cell, bool isLight) {
    final r = boardIdx ~/ kSpinGrid;
    final c = boardIdx % kSpinGrid;
    final isSelected = _selectedIdx == boardIdx;
    final isHinted = _activeHint != null &&
        ((!_activeHint!.isQuadSpin &&
                ((_activeHint!.r1 == r && _activeHint!.c1 == c) ||
                    (_activeHint!.r2 == r && _activeHint!.c2 == c))));

    final mainColor = kSpinPalette[tile.activeColor];

    return AnimatedPositioned(
      key: ValueKey<int>(tile.id),
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      left: c * cell + 3,
      top: r * cell + 3,
      width: cell - 6,
      height: cell - 6,
      child: GestureDetector(
        onTap: () => _onTileTap(r, c),
        child: AnimatedScale(
          duration: const Duration(milliseconds: 160),
          scale: tile.isPopping
              ? 0.15
              : (isSelected || isHinted)
                  ? 1.08
                  : 1.0,
          child: AnimatedRotation(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutBack,
            turns: tile.totalVisualTurns * 0.25,
            child: Container(
              decoration: BoxDecoration(
                color: mainColor,
                borderRadius: BorderRadius.circular(11),
                boxShadow: tile.isBonus
                    ? [
                        BoxShadow(
                          color: const Color(0xFFFFD166).withValues(alpha: 0.55),
                          blurRadius: 6,
                          spreadRadius: 0.5,
                        ),
                      ]
                    : null,
                border: Border.all(
                  color: tile.isFrozen
                      ? const Color(0xFF90E0EF)
                      : tile.bombFuse != null
                          ? const Color(0xFFFF0055)
                          : tile.isBonus
                              ? const Color(0xFFFFD166)
                              : tile.isShockwaved
                                  ? const Color(0xFF00F5D4)
                                  : (isSelected || isHinted)
                                      ? Colors.white
                                      : Colors.white.withValues(alpha: 0.35),
                  width: (tile.isFrozen || tile.bombFuse != null || tile.isBonus || tile.isShockwaved || isSelected || isHinted)
                      ? 2.8
                      : 1.2,
                ),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (tile.isBonus)
                    Positioned.fill(
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(9),
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              const Color(0xFFFFF3B0).withValues(alpha: 0.36),
                              Colors.transparent,
                              const Color(0xFFFFD166).withValues(alpha: 0.24),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (tile.bombFuse != null)
                    Positioned.fill(
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF3B0712).withValues(alpha: 0.40),
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                    ),
                  // Directional Maki Stripe Band (Horizontal at 0°; rotates to Vertical at 90°!)
                  Positioned(
                    left: 0,
                    right: 0,
                    height: (cell - 6) * 0.34,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.30),
                        border: Border.symmetric(
                          horizontal: BorderSide(
                            color: Colors.white.withValues(alpha: 0.78),
                            width: 1.4,
                          ),
                        ),
                      ),
                    ),
                  ),

                  if (tile.isFrozen)
                    Positioned.fill(
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF90E0EF).withValues(alpha: 0.34),
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                    ),

                  Center(
                    child: _buildTileCenterBadge(tile, cell),
                  ),

                  if (tile.isBonus)
                    Positioned(
                      top: 2,
                      right: 2,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 3.5, vertical: 1),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFD166),
                          borderRadius: BorderRadius.circular(4),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.3),
                              blurRadius: 2,
                            ),
                          ],
                        ),
                        child: const Text(
                          '⭐2×',
                          style: TextStyle(color: Colors.black, fontSize: 7.5, fontWeight: FontWeight.w900),
                        ),
                      ),
                    ),

                  if (tile.isFrozen)
                    const Positioned(
                      bottom: 1,
                      right: 2,
                      child: Text('🧊', style: TextStyle(fontSize: 9.5)),
                    ),

                  if (tile.isMirrorLinked)
                    const Positioned(
                      bottom: 1,
                      left: 2,
                      child: Text('🪞', style: TextStyle(fontSize: 9.0)),
                    ),

                  if (tile.isGroupRotor)
                    const Positioned(
                      bottom: 1,
                      left: 2,
                      child: Text('⚙️', style: TextStyle(fontSize: 9.0)),
                    ),

                  if (tile.hasSingleRotated && !tile.isFrozen)
                    Positioned(
                      top: 2,
                      left: 2,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 2.5, vertical: 0.5),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          '🔒',
                          style: TextStyle(fontSize: 7.0),
                        ),
                      ),
                    ),

                  if (tile.bombFuse != null)
                    Positioned(
                      top: 1,
                      left: 2,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 0.5),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFF0055),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          '🌶️${tile.bombFuse}',
                          style: const TextStyle(color: Colors.white, fontSize: 7.5, fontWeight: FontWeight.w900),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTileCenterBadge(SpinTile tile, double cell) {
    final fontSize = (cell * 0.40).clamp(11.0, 22.0);
    switch (tile.specialType) {
      case SpinSpecialType.lineSlicer:
        return Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            '↔',
            style: TextStyle(
              color: Colors.white,
              fontSize: fontSize,
              fontWeight: FontWeight.w900,
            ),
          ),
        );
      case SpinSpecialType.wasabiBomb:
        return Text('💥', style: TextStyle(fontSize: fontSize));
      case SpinSpecialType.rainbowMaki:
        return Text('🌈', style: TextStyle(fontSize: fontSize));
      case SpinSpecialType.none:
        return Text(
          kSpinColorEmojis[tile.activeColor],
          style: TextStyle(fontSize: fontSize * 0.82),
        );
    }
  }

  Widget _buildRotorHub(int topR, int leftC, double cell, bool isLight) {
    final hasAnyTile = _board[SpinBoardEngine.idx(topR, leftC)] != null ||
        _board[SpinBoardEngine.idx(topR, leftC + 1)] != null ||
        _board[SpinBoardEngine.idx(topR + 1, leftC)] != null ||
        _board[SpinBoardEngine.idx(topR + 1, leftC + 1)] != null;
    if (!hasAnyTile) return const SizedBox.shrink();

    final isHintedQuad = _activeHint != null &&
        _activeHint!.isQuadSpin &&
        _activeHint!.r1 == topR &&
        _activeHint!.c1 == leftC;
    final hubSize = (cell * 0.46).clamp(17.0, 25.0);

    return Positioned(
      left: (leftC + 1) * cell - hubSize / 2,
      top: (topR + 1) * cell - hubSize / 2,
      width: hubSize,
      height: hubSize,
      child: GestureDetector(
        onTap: () => _handleQuadSpin(topR, leftC),
        child: Container(
          decoration: BoxDecoration(
            color: isHintedQuad
                ? const Color(0xFFFFD166)
                : (isLight ? Colors.white : const Color(0xFF252A3E)),
            shape: BoxShape.circle,
            border: Border.all(
              color: isHintedQuad
                  ? const Color(0xFFFF0055)
                  : (isLight ? const Color(0xFFB8C0D6) : const Color(0xFF4A5378)),
              width: isHintedQuad ? 2.0 : 1.2,
            ),
          ),
          child: Center(
            child: Icon(
              Icons.rotate_right_rounded,
              size: hubSize * 0.68,
              color: isHintedQuad
                  ? Colors.black
                  : (isLight ? const Color(0xFF3B4058) : Colors.white70),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActionBar(
    bool isLight,
    Color cardBg,
    Color borderCol,
    Color textColor,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
      child: Row(
        children: [
          _actionBtn(
            icon: Icons.undo_rounded,
            label: 'Undo',
            enabled: _undoStack.isNotEmpty && !_isResolving && !_isPaused,
            onTap: _performUndo,
            cardBg: cardBg,
            borderCol: borderCol,
            textColor: textColor,
          ),
          const SizedBox(width: 8),
          _actionBtn(
            icon: Icons.lightbulb_outline_rounded,
            label: 'Hint',
            enabled: !_isResolving && !_isPaused && !_isGameOver && !_isStageCleared,
            onTap: _triggerHint,
            cardBg: cardBg,
            borderCol: borderCol,
            textColor: textColor,
          ),
          const SizedBox(width: 8),
          _actionBtn(
            icon: Icons.refresh_rounded,
            label: _mode == SpinPhysicsMode.gravityCascade ? 'New Game' : 'Reset Stage',
            enabled: !_isResolving && !_isPaused,
            onTap: () {
              _audio.playClick();
              _haptics.tickNudge();
              setState(_initBoard);
            },
            cardBg: cardBg,
            borderCol: borderCol,
            textColor: textColor,
          ),
        ],
      ),
    );
  }

  Widget _actionBtn({
    required IconData icon,
    required String label,
    required bool enabled,
    required VoidCallback onTap,
    required Color cardBg,
    required Color borderCol,
    required Color textColor,
  }) {
    return Expanded(
      child: Opacity(
        opacity: enabled ? 1.0 : 0.45,
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderCol),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 18, color: textColor),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SpinGridPainter extends CustomPainter {
  final Color cellColor;
  const _SpinGridPainter({required this.cellColor});

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / kSpinGrid;
    final paint = Paint()..color = cellColor;
    const radius = Radius.circular(10);
    for (int r = 0; r < kSpinGrid; r++) {
      for (int c = 0; c < kSpinGrid; c++) {
        final rect = Rect.fromLTWH(c * cell + 2, r * cell + 2, cell - 4, cell - 4);
        canvas.drawRRect(RRect.fromRectAndRadius(rect, radius), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_SpinGridPainter oldDelegate) => oldDelegate.cellColor != cellColor;
}

class _SpinBlackoutOverlayPainter extends CustomPainter {
  final Set<int> darkQuadrants;
  final bool isFullLightSurge;
  final bool isLight;
  const _SpinBlackoutOverlayPainter({
    required this.darkQuadrants,
    this.isFullLightSurge = false,
    required this.isLight,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (isFullLightSurge) {
      final fullRRect = RRect.fromRectAndRadius((Offset.zero & size).deflate(1.5), const Radius.circular(14));
      canvas.drawRRect(
        fullRRect,
        Paint()
          ..color = const Color(0xFFFFD166)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6,
      );
      final surgeTp = TextPainter(
        text: const TextSpan(
          text: '🌟 ALL LIT • 2× PTS',
          style: TextStyle(color: Colors.black, fontSize: 8.5, fontWeight: FontWeight.w900),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final tagRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(size.width - surgeTp.width - 16, 4, surgeTp.width + 10, 15),
        const Radius.circular(6),
      );
      canvas.drawRRect(tagRect, Paint()..color = const Color(0xFFFFD166));
      surgeTp.paint(canvas, Offset(tagRect.left + 5, tagRect.top + 2));
      return;
    }
    if (darkQuadrants.isEmpty) return;
    final cell = size.width / kSpinGrid;
    final mid = (kSpinGrid ~/ 2) * cell;
    final quadRects = [
      Rect.fromLTWH(0, 0, mid, mid),
      Rect.fromLTWH(mid, 0, size.width - mid, mid),
      Rect.fromLTWH(0, mid, mid, size.height - mid),
      Rect.fromLTWH(mid, mid, size.width - mid, size.height - mid),
    ];

    Rect? litBounds;
    Rect? darkBounds;
    for (int q = 0; q < 4; q++) {
      if (darkQuadrants.contains(q)) {
        darkBounds = darkBounds == null ? quadRects[q] : darkBounds.expandToInclude(quadRects[q]);
      } else {
        litBounds = litBounds == null ? quadRects[q] : litBounds.expandToInclude(quadRects[q]);
      }
    }

    if (litBounds != null) {
      final litRRect = RRect.fromRectAndRadius(litBounds.deflate(1.5), const Radius.circular(12));
      canvas.drawRRect(
        litRRect,
        Paint()
          ..color = const Color(0xFFFFD166).withValues(alpha: 0.90)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
      final tagTp = TextPainter(
        text: const TextSpan(
          text: '☀️ PLAY HERE',
          style: TextStyle(color: Colors.black, fontSize: 8.5, fontWeight: FontWeight.w900),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final tagRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(litBounds.right - tagTp.width - 14, litBounds.top + 4, tagTp.width + 10, 15),
        const Radius.circular(6),
      );
      canvas.drawRRect(tagRect, Paint()..color = const Color(0xFFFFD166));
      tagTp.paint(canvas, Offset(tagRect.left + 5, tagRect.top + 2));
    }

    if (darkBounds != null) {
      final darkRRect = RRect.fromRectAndRadius(darkBounds.deflate(1.0), const Radius.circular(12));
      canvas.drawRRect(
        darkRRect,
        Paint()
          ..color = (isLight ? const Color(0xFF0F172A) : const Color(0xFF05060B))
              .withValues(alpha: isLight ? 0.86 : 0.88),
      );
      canvas.save();
      canvas.clipRRect(darkRRect);
      final hatchPaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.09)
        ..strokeWidth = 1.6;
      final span = darkBounds.width + darkBounds.height;
      for (double d = -darkBounds.height; d < span; d += 14.0) {
        canvas.drawLine(
          Offset(darkBounds.left + d, darkBounds.top),
          Offset(darkBounds.left + d - darkBounds.height, darkBounds.bottom),
          hatchPaint,
        );
      }
      canvas.restore();
      canvas.drawRRect(
        darkRRect,
        Paint()
          ..color = const Color(0xFFFF4D6D).withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
      final lockTp = TextPainter(
        text: const TextSpan(
          text: '🔒 BLACKOUT',
          style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w900),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final pillRect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: darkBounds.center, width: lockTp.width + 14, height: 20),
        const Radius.circular(8),
      );
      canvas.drawRRect(pillRect, Paint()..color = const Color(0xFF1A1D2B).withValues(alpha: 0.92));
      lockTp.paint(canvas, Offset(darkBounds.center.dx - lockTp.width / 2, darkBounds.center.dy - lockTp.height / 2));
    }
  }

  @override
  bool shouldRepaint(_SpinBlackoutOverlayPainter oldDelegate) => true;
}
