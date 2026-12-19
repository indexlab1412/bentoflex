import 'dart:math';
import 'package:flutter/material.dart';
import '../main.dart';
import '../services/audio_manager.dart';
import '../services/haptics_manager.dart';

const int kMiniSushiGrid = 3;

const List<Color> kMiniSushiPalette = <Color>[
  Color(0xFFEF5B5B), // Strawberry
  Color(0xFFF2A93B), // Honey
  Color(0xFF4CC38A), // Matcha
  Color(0xFF4DA3FF), // Berry Blue
];

const List<String> kMiniSushiEmojis = <String>['🍓', '🍯', '🍵', '🫐'];

class MiniSushiTile {
  final int id;
  int color;
  int quarterTurns; // even = Horizontal (══), odd = Vertical (║║)
  int totalVisualTurns;
  bool hasSingleRotated;
  bool isMirrorLinked;
  bool isGroupRotor;

  MiniSushiTile({
    required this.id,
    required this.color,
    this.quarterTurns = 0,
    this.totalVisualTurns = 0,
    this.hasSingleRotated = false,
    this.isMirrorLinked = false,
    this.isGroupRotor = false,
  });

  bool get isHorizontal => quarterTurns.isEven;

  void rotateClockwise() {
    quarterTurns = (quarterTurns + 1) & 3;
    totalVisualTurns += 1;
  }

  MiniSushiTile copy() => MiniSushiTile(
        id: id,
        color: color,
        quarterTurns: quarterTurns,
        totalVisualTurns: totalVisualTurns,
        hasSingleRotated: hasSingleRotated,
        isMirrorLinked: isMirrorLinked,
        isGroupRotor: isGroupRotor,
      );
}

class SushiMoveResult {
  final int clearedCount;
  final int cascades;
  final int penaltySpawned;
  final bool wrongRotationTriggered;
  final bool allCleared;

  const SushiMoveResult({
    required this.clearedCount,
    required this.cascades,
    required this.penaltySpawned,
    required this.wrongRotationTriggered,
    required this.allCleared,
  });
}

/// Deterministic 3x3 Sushi Swap engine with Clear-All (9 -> 6 -> 3 -> 0),
/// gravity drops, and penalty refill drops on wrong-rotation matches.
class MiniSushiEngine {
  static int idx(int r, int c) => r * kMiniSushiGrid + c;

  static bool inBounds(int r, int c) =>
      r >= 0 && r < kMiniSushiGrid && c >= 0 && c < kMiniSushiGrid;

  static int mirrorIndex(int index) {
    final r = index ~/ kMiniSushiGrid;
    final c = index % kMiniSushiGrid;
    return idx(kMiniSushiGrid - 1 - r, kMiniSushiGrid - 1 - c);
  }

  static bool swapCells(List<MiniSushiTile?> board, int r1, int c1, int r2, int c2) {
    if (!inBounds(r1, c1) || !inBounds(r2, c2)) return false;
    if ((r1 - r2).abs() + (c1 - c2).abs() != 1) return false;
    final i1 = idx(r1, c1);
    final i2 = idx(r2, c2);
    if (board[i1] == null && board[i2] == null) return false;
    final tmp = board[i1];
    board[i1] = board[i2];
    board[i2] = tmp;
    return true;
  }

  static Set<int> applyLinkedRotations(
    List<MiniSushiTile?> board,
    Iterable<int> rotatedIndices, {
    bool enableMirror = false,
    bool enableGroup = false,
  }) {
    if (!enableMirror && !enableGroup) return const {};
    final rotatedSet = rotatedIndices.toSet();
    final extra = <int>{};
    const dirs = [[-1, 0], [1, 0], [0, -1], [0, 1]];

    for (final cellIdx in rotatedSet) {
      if (cellIdx < 0 || cellIdx >= board.length) continue;
      final t = board[cellIdx];
      if (t == null) continue;
      if (enableMirror && t.isMirrorLinked) {
        final mIdx = mirrorIndex(cellIdx);
        if (mIdx != cellIdx && !rotatedSet.contains(mIdx) && board[mIdx] != null) {
          extra.add(mIdx);
        }
      }
      if (enableGroup && t.isGroupRotor) {
        final r = cellIdx ~/ kMiniSushiGrid;
        final c = cellIdx % kMiniSushiGrid;
        for (final d in dirs) {
          final nr = r + d[0];
          final nc = c + d[1];
          if (!inBounds(nr, nc)) continue;
          final nIdx = idx(nr, nc);
          if (!rotatedSet.contains(nIdx) && board[nIdx] != null) extra.add(nIdx);
        }
      }
    }
    for (final i in extra) {
      board[i]?.rotateClockwise();
    }
    return extra;
  }

  /// Rotates a single tile 90° CW (unlimited rotations for Clear-All mode).
  static bool rotateTile(
    List<MiniSushiTile?> board,
    int cellIdx, {
    bool enableMirror = false,
    bool enableGroup = false,
  }) {
    if (cellIdx < 0 || cellIdx >= board.length) return false;
    final t = board[cellIdx];
    if (t == null) return false;
    t.rotateClockwise();
    applyLinkedRotations(board, [cellIdx], enableMirror: enableMirror, enableGroup: enableGroup);
    return true;
  }

  static bool rotateSingleOnce(
    List<MiniSushiTile?> board,
    int cellIdx, {
    bool enableMirror = false,
    bool enableGroup = false,
  }) {
    if (cellIdx < 0 || cellIdx >= board.length) return false;
    final t = board[cellIdx];
    if (t == null || t.hasSingleRotated) return false;
    t.rotateClockwise();
    t.hasSingleRotated = true;
    applyLinkedRotations(board, [cellIdx], enableMirror: enableMirror, enableGroup: enableGroup);
    return true;
  }

  static bool rotateQuad(
    List<MiniSushiTile?> board,
    int topR,
    int leftC, {
    bool enableMirror = false,
    bool enableGroup = false,
  }) {
    if (topR < 0 || topR >= kMiniSushiGrid - 1 || leftC < 0 || leftC >= kMiniSushiGrid - 1) {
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

    for (final t in [tl, tr, br, bl]) {
      t?.rotateClockwise();
    }
    applyLinkedRotations(
      board,
      [tlIdx, trIdx, brIdx, blIdx],
      enableMirror: enableMirror,
      enableGroup: enableGroup,
    );
    return true;
  }

  /// Drops all non-null tiles down to the lowest empty slots in each column.
  /// Returns true if any tile moved downward.
  static bool applyGravity(List<MiniSushiTile?> board) {
    bool moved = false;
    for (int c = 0; c < kMiniSushiGrid; c++) {
      int writeRow = kMiniSushiGrid - 1;
      for (int r = kMiniSushiGrid - 1; r >= 0; r--) {
        final tile = board[idx(r, c)];
        if (tile != null) {
          if (r != writeRow) {
            board[idx(writeRow, c)] = tile;
            board[idx(r, c)] = null;
            moved = true;
          }
          writeRow--;
        }
      }
    }
    return moved;
  }

  /// Returns matched indices if any row has 3 Horizontal (══) same-color tiles
  /// or any column has 3 Vertical (║║) same-color tiles.
  static Set<int> findMatches(List<MiniSushiTile?> board) {
    final matched = <int>{};
    for (int r = 0; r < kMiniSushiGrid; r++) {
      final a = board[idx(r, 0)];
      final b = board[idx(r, 1)];
      final c = board[idx(r, 2)];
      if (a != null &&
          b != null &&
          c != null &&
          a.isHorizontal &&
          b.isHorizontal &&
          c.isHorizontal &&
          a.color == b.color &&
          b.color == c.color) {
        matched.addAll([idx(r, 0), idx(r, 1), idx(r, 2)]);
      }
    }
    for (int c = 0; c < kMiniSushiGrid; c++) {
      final a = board[idx(0, c)];
      final b = board[idx(1, c)];
      final d = board[idx(2, c)];
      if (a != null &&
          b != null &&
          d != null &&
          !a.isHorizontal &&
          !b.isHorizontal &&
          !d.isHorizontal &&
          a.color == b.color &&
          b.color == d.color) {
        matched.addAll([idx(0, c), idx(1, c), idx(2, c)]);
      }
    }
    return matched;
  }

  /// Detects when 3 same-color tiles form a row or column with the WRONG rotation
  /// (e.g., vertical tile in a horizontal row, or horizontal tile in a vertical column).
  static Set<int> findWrongRotationMatches(List<MiniSushiTile?> board) {
    final wrong = <int>{};
    for (int r = 0; r < kMiniSushiGrid; r++) {
      final a = board[idx(r, 0)];
      final b = board[idx(r, 1)];
      final c = board[idx(r, 2)];
      if (a != null && b != null && c != null && a.color == b.color && b.color == c.color) {
        if (!(a.isHorizontal && b.isHorizontal && c.isHorizontal)) {
          wrong.addAll([idx(r, 0), idx(r, 1), idx(r, 2)]);
        }
      }
    }
    for (int c = 0; c < kMiniSushiGrid; c++) {
      final a = board[idx(0, c)];
      final b = board[idx(1, c)];
      final d = board[idx(2, c)];
      if (a != null && b != null && d != null && a.color == b.color && b.color == d.color) {
        if (!(!a.isHorizontal && !b.isHorizontal && !d.isHorizontal)) {
          wrong.addAll([idx(0, c), idx(1, c), idx(2, c)]);
        }
      }
    }
    return wrong;
  }

  static bool isAllCleared(List<MiniSushiTile?> board) => board.every((t) => t == null);

  static int remainingCount(List<MiniSushiTile?> board) =>
      board.where((t) => t != null).length;

  /// Spawns a new 3-block matching triplet from the top when empty slots >= 3
  /// (triggered by wrong-rotation matches or 3 consecutive non-clearing moves).
  static int spawnPenaltyTriplet(List<MiniSushiTile?> board, Random rng) {
    final emptyIndices = <int>[];
    for (int i = 0; i < board.length; i++) {
      if (board[i] == null) emptyIndices.add(i);
    }
    if (emptyIndices.length < 3) return 0;

    int maxId = 0;
    for (final t in board) {
      if (t != null && t.id > maxId) maxId = t.id;
    }

    final color = rng.nextInt(kMiniSushiPalette.length);
    for (int k = 0; k < 3; k++) {
      final targetIdx = emptyIndices[k];
      final turns = k == 1 ? 1 : 0; // Mixed orientation so it doesn't auto-clear immediately
      board[targetIdx] = MiniSushiTile(
        id: maxId + k + 1,
        color: color,
        quarterTurns: turns,
        totalVisualTurns: turns,
      );
    }
    applyGravity(board);
    return 3;
  }

  /// Resolves matches, gravity cascades, and penalty drops after a player move.
  static SushiMoveResult resolveAfterMove(
    List<MiniSushiTile?> board,
    Random rng, {
    required int movesSinceLastClear,
  }) {
    applyGravity(board);

    int totalCleared = 0;
    int cascades = 0;
    while (true) {
      final matches = findMatches(board);
      if (matches.isEmpty) break;
      cascades++;
      totalCleared += matches.length;
      for (final i in matches) {
        board[i] = null;
      }
      applyGravity(board);
    }

    int penaltySpawned = 0;
    bool wrongRotation = false;
    if (totalCleared == 0 && !isAllCleared(board)) {
      final wrong = findWrongRotationMatches(board);
      if (wrong.isNotEmpty) {
        wrongRotation = true;
        penaltySpawned = spawnPenaltyTriplet(board, rng);
      } else if (movesSinceLastClear >= 3 && remainingCount(board) <= 6) {
        penaltySpawned = spawnPenaltyTriplet(board, rng);
      }
    }

    return SushiMoveResult(
      clearedCount: totalCleared,
      cascades: cascades,
      penaltySpawned: penaltySpawned,
      wrongRotationTriggered: wrongRotation,
      allCleared: isAllCleared(board),
    );
  }

  /// Builds a guaranteed-clearable 3x3 board of 3 color triplets (9 blocks)
  /// with no initial valid or wrong-rotation match.
  static List<MiniSushiTile?> generatePuzzle(
    Random rng, {
    bool enableMirror = false,
    bool enableGroup = false,
  }) {
    final colors = List<int>.generate(kMiniSushiPalette.length, (i) => i)..shuffle(rng);
    final chosenColors = colors.take(3).toList();
    final colorPool = <int>[
      chosenColors[0], chosenColors[0], chosenColors[0],
      chosenColors[1], chosenColors[1], chosenColors[1],
      chosenColors[2], chosenColors[2], chosenColors[2],
    ];

    List<MiniSushiTile?> tiles = [];
    for (int attempt = 0; attempt < 25; attempt++) {
      colorPool.shuffle(rng);
      tiles = List<MiniSushiTile?>.generate(9, (i) {
        final turns = rng.nextInt(2);
        return MiniSushiTile(
          id: i + 1,
          color: colorPool[i],
          quarterTurns: turns,
          totalVisualTurns: turns,
        );
      });
      if (findMatches(tiles).isEmpty && findWrongRotationMatches(tiles).isEmpty) {
        break;
      }
    }

    // Fallback deterministic non-matching arrangement of 3 triplets
    if (findMatches(tiles).isNotEmpty || findWrongRotationMatches(tiles).isNotEmpty) {
      final fallbackColors = [
        chosenColors[0], chosenColors[1], chosenColors[2],
        chosenColors[1], chosenColors[2], chosenColors[0],
        chosenColors[2], chosenColors[0], chosenColors[1],
      ];
      tiles = List<MiniSushiTile?>.generate(9, (i) {
        final turns = (i % 2);
        return MiniSushiTile(
          id: i + 1,
          color: fallbackColors[i],
          quarterTurns: turns,
          totalVisualTurns: turns,
        );
      });
    }

    if (enableMirror && tiles[0] != null) {
      tiles[0]!.isMirrorLinked = true;
    }
    if (enableGroup && tiles[4] != null) {
      tiles[4]!.isGroupRotor = true;
    }
    return tiles;
  }
}

/// Interactive 3x3 Sushi Swap Puzzle Dialog for Maze Bridge Runner & Bento Row Clear.
class SushiGateDialog extends StatefulWidget {
  final List<MiniSushiTile?> initialBoard;
  final String gateName;
  final bool enableMirror;
  final bool enableGroup;
  final int? targetPiecesToClear;
  final String? rewardLabel;

  const SushiGateDialog({
    super.key,
    required this.initialBoard,
    required this.gateName,
    required this.enableMirror,
    required this.enableGroup,
    this.targetPiecesToClear,
    this.rewardLabel,
  });

  @override
  State<SushiGateDialog> createState() => _SushiGateDialogState();
}

class _SushiGateDialogState extends State<SushiGateDialog> {
  final AudioManager _audio = AudioManager();
  final HapticsManager _haptics = HapticsManager();
  final Random _rng = Random();
  late List<MiniSushiTile?> _board;
  int? _selectedIdx;
  int? _swipeStartIdx;
  Offset? _swipeStartPos;
  int _movesSinceLastClear = 0;
  int _clearedSoFar = 0;
  bool _solved = false;
  late String _hint;

  @override
  void initState() {
    super.initState();
    _board = widget.initialBoard.map((t) => t?.copy()).toList();
    _solved = MiniSushiEngine.isAllCleared(_board);
    final target = widget.targetPiecesToClear;
    _hint = target != null
        ? 'Clear $target sushi pieces to unlock row! Match 3 ══ Row or 3 ║║ Col.'
        : 'Clear all 9 blocks! Match 3 ══ in a Row or 3 ║║ in a Col. Swipe or tap to rotate!';
  }

  void _syncBackToCaller() {
    for (int i = 0; i < widget.initialBoard.length && i < _board.length; i++) {
      widget.initialBoard[i] = _board[i]?.copy();
    }
  }

  void _resolveMove() {
    _movesSinceLastClear++;
    final res = MiniSushiEngine.resolveAfterMove(
      _board,
      _rng,
      movesSinceLastClear: _movesSinceLastClear,
    );
    _syncBackToCaller();

    if (res.clearedCount > 0) {
      _movesSinceLastClear = 0;
      _clearedSoFar += res.clearedCount;
      _audio.playLock();
      _haptics.gridSnapTick();
    }

    final target = widget.targetPiecesToClear;
    final goalReached = target != null
        ? (_clearedSoFar >= target || res.allCleared)
        : res.allCleared;

    if (goalReached && !_solved) {
      _solved = true;
      _audio.playSuccess();
      _haptics.levelMasteredRhythm();
      setState(() {
        _hint = widget.rewardLabel ??
            (target != null
                ? '⚡ SUSHI SWAP CLEARED ($_clearedSoFar/$target)! Row Unlocked!'
                : '⚡ ALL CLEARED! Path Connected! +250 PTS & +1 🍵 Freeze!');
      });
      Future.delayed(const Duration(milliseconds: 480), () {
        if (mounted) Navigator.of(context).pop(true);
      });
      return;
    }

    if (res.penaltySpawned > 0) {
      _audio.playRejectionWobble();
      _haptics.deviationWarning();
      setState(() {
        _hint = res.wrongRotationTriggered
            ? '⚠️ Wrong rotation match! Gravity dropped +3 blocks!'
            : '⚠️ 3 moves without a clear! Gravity dropped +3 blocks!';
      });
    } else if (res.clearedCount > 0) {
      final left = target != null
          ? max(0, target - _clearedSoFar)
          : MiniSushiEngine.remainingCount(_board);
      setState(() {
        _hint = res.cascades > 1
            ? '🔥 ${res.cascades}× GRAVITY CASCADE! $left more to go!'
            : '✨ Cleared ${res.clearedCount}! $left more to clear!';
      });
    } else {
      setState(() {});
    }
  }

  void _onTileTap(int r, int c) {
    if (_solved) return;
    final i = MiniSushiEngine.idx(r, c);
    if (_board[i] == null) {
      if (_selectedIdx != null) {
        final pr = _selectedIdx! ~/ kMiniSushiGrid;
        final pc = _selectedIdx! % kMiniSushiGrid;
        if ((pr - r).abs() + (pc - c).abs() == 1) {
          MiniSushiEngine.swapCells(_board, pr, pc, r, c);
          _audio.playSnap();
          _haptics.tickNudge();
          _selectedIdx = null;
          _resolveMove();
          return;
        }
      }
      setState(() => _selectedIdx = null);
      return;
    }

    if (_selectedIdx == null) {
      _haptics.tickNudge();
      setState(() => _selectedIdx = i);
      return;
    }

    if (_selectedIdx == i) {
      MiniSushiEngine.rotateTile(
        _board,
        i,
        enableMirror: widget.enableMirror,
        enableGroup: widget.enableGroup,
      );
      _audio.playSnap();
      _haptics.gridSnapTick();
      _selectedIdx = null;
      _resolveMove();
      return;
    }

    final pr = _selectedIdx! ~/ kMiniSushiGrid;
    final pc = _selectedIdx! % kMiniSushiGrid;
    if ((pr - r).abs() + (pc - c).abs() == 1) {
      MiniSushiEngine.swapCells(_board, pr, pc, r, c);
      _audio.playSnap();
      _haptics.tickNudge();
      _selectedIdx = null;
      _resolveMove();
    } else {
      _haptics.tickNudge();
      setState(() => _selectedIdx = i);
    }
  }

  void _onTileSwipeStart(int r, int c, Offset pos) {
    if (_solved) return;
    final i = MiniSushiEngine.idx(r, c);
    if (_board[i] == null) return;
    _swipeStartIdx = i;
    _swipeStartPos = pos;
  }

  void _onTileSwipeUpdate(Offset pos) {
    if (_solved || _swipeStartIdx == null || _swipeStartPos == null) return;
    final delta = pos - _swipeStartPos!;
    if (delta.distance < 18) return;

    final r = _swipeStartIdx! ~/ kMiniSushiGrid;
    final c = _swipeStartIdx! % kMiniSushiGrid;
    int nr = r;
    int nc = c;
    if (delta.dx.abs() >= delta.dy.abs()) {
      nc += delta.dx > 0 ? 1 : -1;
    } else {
      nr += delta.dy > 0 ? 1 : -1;
    }
    _swipeStartIdx = null;
    _swipeStartPos = null;

    if (MiniSushiEngine.swapCells(_board, r, c, nr, nc)) {
      _audio.playSnap();
      _haptics.tickNudge();
      _selectedIdx = null;
      _resolveMove();
    }
  }

  void _onQuadSpin(int topR, int leftC) {
    if (_solved) return;
    if (!MiniSushiEngine.rotateQuad(
      _board,
      topR,
      leftC,
      enableMirror: widget.enableMirror,
      enableGroup: widget.enableGroup,
    )) {
      return;
    }
    _audio.playSnap();
    _haptics.gridSnapTick();
    _selectedIdx = null;
    _resolveMove();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: appThemeNotifier,
      builder: (context, isLight, _) {
        final cardBg = isLight ? Colors.white : const Color(0xFF1C1F2E);
        final textColor = isLight ? const Color(0xFF1B1E2E) : Colors.white;
        final subTextColor = isLight ? const Color(0xFF6B728E) : Colors.white70;
        const cell = 66.0;
        const boardSide = cell * kMiniSushiGrid;
        final remaining = MiniSushiEngine.remainingCount(_board);

        return Dialog(
          backgroundColor: Colors.transparent,
          child: SafeArea(
            child: Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: _solved ? const Color(0xFF06D6A0) : const Color(0xFF00B4D8),
                  width: 2,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Text('🍣', style: TextStyle(fontSize: 22)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.gateName,
                              style: TextStyle(
                                color: textColor,
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            Text(
                              widget.targetPiecesToClear != null
                                  ? 'Clear ${max(0, widget.targetPiecesToClear! - _clearedSoFar)} more pieces ($_clearedSoFar/${widget.targetPiecesToClear}) to Clear Row'
                                  : 'Clear All Blocks ($remaining left) to Connect Route',
                              style: TextStyle(color: subTextColor, fontSize: 11),
                            ),
                            if (widget.targetPiecesToClear != null) ...[
                              const SizedBox(height: 5),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: (_clearedSoFar / widget.targetPiecesToClear!).clamp(0.0, 1.0),
                                  minHeight: 5,
                                  backgroundColor: isLight ? const Color(0xFFE5E9F2) : const Color(0xFF282D42),
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    _solved ? const Color(0xFF06D6A0) : const Color(0xFF00B4D8),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(false),
                        icon: Icon(Icons.close_rounded, color: subTextColor),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: (_solved ? const Color(0xFF06D6A0) : const Color(0xFF00B4D8))
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _hint,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: textColor,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: boardSide,
                    height: boardSide,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        for (int i = 0; i < _board.length; i++)
                          _buildEmptySlot(i, cell, isLight),
                        for (int i = 0; i < _board.length; i++)
                          if (_board[i] != null) _buildTile(_board[i]!, i, cell),
                        for (int r = 0; r < kMiniSushiGrid - 1; r++)
                          for (int c = 0; c < kMiniSushiGrid - 1; c++)
                            _buildRotor(r, c, cell, isLight),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Swipe to Swap • Double-tap to Rotate • Wrong match drops +3 blocks!',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: subTextColor, fontSize: 10.5),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildEmptySlot(int i, double cell, bool isLight) {
    final r = i ~/ kMiniSushiGrid;
    final c = i % kMiniSushiGrid;
    return Positioned(
      left: c * cell + 3,
      top: r * cell + 3,
      width: cell - 6,
      height: cell - 6,
      child: GestureDetector(
        onTap: () => _onTileTap(r, c),
        child: Container(
          decoration: BoxDecoration(
            color: isLight ? const Color(0xFFD9F7EE) : const Color(0xFF153833),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: const Color(0xFF06D6A0).withValues(alpha: 0.35),
            ),
          ),
          child: const Center(
            child: Icon(Icons.arrow_downward_rounded, size: 16, color: Color(0xFF06D6A0)),
          ),
        ),
      ),
    );
  }

  Widget _buildTile(MiniSushiTile tile, int i, double cell) {
    final r = i ~/ kMiniSushiGrid;
    final c = i % kMiniSushiGrid;
    final isSel = _selectedIdx == i;
    return AnimatedPositioned(
      key: ValueKey<int>(tile.id),
      duration: const Duration(milliseconds: 180),
      left: c * cell + 3,
      top: r * cell + 3,
      width: cell - 6,
      height: cell - 6,
      child: GestureDetector(
        onTap: () => _onTileTap(r, c),
        onPanStart: (d) => _onTileSwipeStart(r, c, d.localPosition),
        onPanUpdate: (d) => _onTileSwipeUpdate(d.localPosition),
        onPanEnd: (_) {
          _swipeStartIdx = null;
          _swipeStartPos = null;
        },
        child: AnimatedRotation(
          duration: const Duration(milliseconds: 200),
          turns: tile.totalVisualTurns * 0.25,
          child: Container(
            decoration: BoxDecoration(
              color: kMiniSushiPalette[tile.color % kMiniSushiPalette.length],
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: isSel ? Colors.white : Colors.white.withValues(alpha: 0.4),
                width: isSel ? 2.8 : 1.2,
              ),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  height: (cell - 6) * 0.34,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.28),
                      border: Border.symmetric(
                        horizontal: BorderSide(
                          color: Colors.white.withValues(alpha: 0.78),
                          width: 1.3,
                        ),
                      ),
                    ),
                  ),
                ),
                Text(
                  kMiniSushiEmojis[tile.color % kMiniSushiEmojis.length],
                  style: const TextStyle(fontSize: 19),
                ),
                if (tile.isMirrorLinked)
                  const Positioned(bottom: 2, left: 3, child: Text('🪞', style: TextStyle(fontSize: 9))),
                if (tile.isGroupRotor)
                  const Positioned(bottom: 2, left: 3, child: Text('⚙️', style: TextStyle(fontSize: 9))),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRotor(int topR, int leftC, double cell, bool isLight) {
    const hub = 22.0;
    return Positioned(
      left: (leftC + 1) * cell - hub / 2,
      top: (topR + 1) * cell - hub / 2,
      width: hub,
      height: hub,
      child: GestureDetector(
        onTap: () => _onQuadSpin(topR, leftC),
        child: Container(
          decoration: BoxDecoration(
            color: isLight ? Colors.white : const Color(0xFF252A3E),
            shape: BoxShape.circle,
            border: Border.all(
              color: isLight ? const Color(0xFFB8C0D6) : const Color(0xFF4A5378),
            ),
          ),
          child: Icon(
            Icons.rotate_right_rounded,
            size: 15,
            color: isLight ? const Color(0xFF3B4058) : Colors.white70,
          ),
        ),
      ),
    );
  }
}
