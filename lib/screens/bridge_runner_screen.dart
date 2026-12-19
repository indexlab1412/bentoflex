// Maze Bridge Runner - 3rd Main Game: Extended Labyrinth Escape + Sushi Swap Gates
// An auto-runner sprints along a longer multi-sector procedural labyrinth.
// Build polyomino bridges over chasms, unlock Sushi Swap Rotary Gates, collect gems,
// and trigger Matcha Time-Freeze to guide the runner safely to the exit!

import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../main.dart';
import '../services/ad_service.dart';
import '../services/audio_manager.dart';
import '../services/haptics_manager.dart';
import '../services/leaderboard_service.dart';
import '../services/storage_manager.dart';
import '../widgets/global_scoreboard_dialog.dart';
import '../widgets/sushi_gate_dialog.dart';

const kColors = <Color>[
  Color(0xFFEF5B5B), // Strawberry Coral
  Color(0xFFF2A93B), // Warm Honey Orange
  Color(0xFF4CC38A), // Matcha Green
  Color(0xFF4DA3FF), // Berry Blue
  Color(0xFFB07CFF), // Lavender Purple
  Color(0xFFFF7EB6), // Sweet Macaron Pink
];

const kRunner = Color(0xFFFFD166); // Golden energetic runner

/// Dynamic finger anchor offset:
/// - If height <= 2 (e.g. 1x2): bottom of block is at fingertip (block extends upward above finger)
/// - If height >= 4 (e.g. 2x4): block is centered on the finger
/// - If height == 3: smoothly interpolated
double calculateTopAnchor(double fingerY, int h, double cell) {
  final blockH = h * cell;
  final factor = (h <= 2)
      ? 1.0
      : (h >= 4)
          ? 0.5
          : (1.0 - (h - 2) * 0.25);
  return fingerY - blockH * factor;
}

// ---------------------------------------------------------------- models

enum BridgeRunnerMode { endless, stages }

enum ShapeKind { rect, lShape, tShape, sShape }

class Gap {
  final int id;
  final String name;
  final Set<int> tiles;
  final Set<int> filledTiles = {};
  final bool isBigPit;
  final String hint;

  Gap({
    required this.id,
    required this.name,
    required this.tiles,
    this.isBigPit = false,
    this.hint = '',
  });

  bool get done => filledTiles.length >= tiles.length;
  int get remaining => tiles.length - filledTiles.length;

  int minX(int nCols) => tiles.isEmpty ? 0 : tiles.map((t) => t % nCols).reduce(min);
  int maxX(int nCols) => tiles.isEmpty ? 0 : tiles.map((t) => t % nCols).reduce(max);
  int minY(int nCols) => tiles.isEmpty ? 0 : tiles.map((t) => t ~/ nCols).reduce(min);
  int maxY(int nCols) => tiles.isEmpty ? 0 : tiles.map((t) => t ~/ nCols).reduce(max);
}

class SushiGate {
  final int id;
  final String name;
  final int pathStepIndex;
  final int topLeftX;
  final int topLeftY;
  final Set<int> tiles;
  final List<MiniSushiTile?> puzzleBoard;
  int movesSinceLastClear = 0;
  bool unlocked;

  SushiGate({
    required this.id,
    required this.name,
    required this.pathStepIndex,
    required this.topLeftX,
    required this.topLeftY,
    required this.tiles,
    required this.puzzleBoard,
    this.unlocked = false,
  });
}

class BridgePiece {
  final int id;
  final ShapeKind kind;
  final int area;
  final int color;
  List<(int, int)> relativeTiles;
  final List<(int, int)>? rectForms;
  int rectIdx;
  bool placed = false;
  List<int> placedTiles = [];
  bool isMirrorLinked;
  bool isGroupRotor;

  BridgePiece({
    required this.id,
    required this.kind,
    required this.area,
    required this.color,
    required this.relativeTiles,
    this.rectForms,
    this.rectIdx = 0,
    this.isMirrorLinked = false,
    this.isGroupRotor = false,
  });

  int get w => relativeTiles.map((t) => t.$1).reduce(max) + 1;
  int get h => relativeTiles.map((t) => t.$2).reduce(max) + 1;
  (int, int) get d => (w, h);

  List<(int, int)> get forms => rectForms ?? [(w, h)];

  String get displayName {
    switch (kind) {
      case ShapeKind.rect:
        return '$w×$h';
      case ShapeKind.lShape:
        return 'L-Shape';
      case ShapeKind.tShape:
        return 'T-Shape';
      case ShapeKind.sShape:
        return 'S-Shape';
    }
  }

  void rotate() {
    if (kind == ShapeKind.rect && rectForms != null && rectForms!.length > 1) {
      final curW = w, curH = h;
      final target = (curH, curW);
      final idx = rectForms!.indexOf(target);
      if (idx >= 0) {
        rectIdx = idx;
        _updateRectShape();
        return;
      }
    }
    final rotated = relativeTiles.map((t) => (-t.$2, t.$1)).toList();
    _normalize(rotated);
  }

  void mirror() {
    final curW = w;
    final mirrored = relativeTiles.map((t) => (curW - 1 - t.$1, t.$2)).toList();
    _normalize(mirrored);
  }

  void taller() {
    if (kind == ShapeKind.rect && rectForms != null && rectIdx > 0) {
      rectIdx--;
      _updateRectShape();
    }
  }

  void wider() {
    if (kind == ShapeKind.rect && rectForms != null && rectIdx < rectForms!.length - 1) {
      rectIdx++;
      _updateRectShape();
    }
  }

  void _updateRectShape() {
    if (rectForms == null) return;
    final (rw, rh) = rectForms![rectIdx];
    relativeTiles = [
      for (var y = 0; y < rh; y++)
        for (var x = 0; x < rw; x++) (x, y)
    ];
  }

  void _normalize(List<(int, int)> list) {
    final minX = list.map((t) => t.$1).reduce(min);
    final minY = list.map((t) => t.$2).reduce(min);
    relativeTiles = list.map((t) => (t.$1 - minX, t.$2 - minY)).toList();
  }
}

/// Extended rectangular mCols x mRows procedural maze;
/// each cell is 2x2 tiles with 1-tile walls -> nCols = 3*mCols+1, nRows = 3*mRows+1.
class Level {
  final int mCols;
  final int mRows;
  final int nCols;
  final int nRows;
  int get n => nCols;

  late final List<bool> floor = List.filled(nCols * nRows, false);
  late final List<(int, int)> path; // route cells, start -> exit
  final gaps = <Gap>[];
  final sushiGates = <SushiGate>[];
  final pieces = <BridgePiece>[];
  final onRoute = <int>{};
  final gapTiles = <int>{};
  final gemTiles = <int>{};
  final collectedGems = <int>{};

  // O(1) collision lookup maps (avoids N+1 per-frame scans)
  final Map<int, Gap> gapByTile = {};
  final Map<int, SushiGate> gateByTile = {};
  final Map<int, (SushiGate, int)> gridCellByTile = {};

  Level(
    this.mCols,
    Random r, {
    int? mRows,
    bool enableMirror = false,
    bool enableGroup = false,
  })  : mRows = mRows ?? mCols,
        nCols = 3 * mCols + 1,
        nRows = 3 * (mRows ?? mCols) + 1 {
    _build(r, enableMirror: enableMirror, enableGroup: enableGroup);
  }

  void _carve(int x, int y, int w, int h) {
    for (var j = y; j < y + h; j++) {
      for (var i = x; i < x + w; i++) {
        if (i >= 0 && i < nCols && j >= 0 && j < nRows) {
          floor[j * nCols + i] = true;
        }
      }
    }
  }

  void _build(
    Random r, {
    required bool enableMirror,
    required bool enableGroup,
  }) {
    // 1) Random perfect maze (recursive backtracker) over mCols x mRows
    final totalCells = mCols * mRows;
    final open = <int, List<int>>{};
    final seen = List.filled(totalCells, false)..[0] = true;
    final stack = [0];

    while (stack.isNotEmpty) {
      final cur = stack.last;
      final cx = cur % mCols;
      final cy = cur ~/ mCols;
      final nb = <int>[
        if (cx > 0) cur - 1,
        if (cx < mCols - 1) cur + 1,
        if (cy > 0) cur - mCols,
        if (cy < mRows - 1) cur + mCols,
      ].where((v) => !seen[v]).toList();
      if (nb.isEmpty) {
        stack.removeLast();
        continue;
      }
      final nx = nb[r.nextInt(nb.length)];
      seen[nx] = true;
      (open[cur] ??= []).add(nx);
      (open[nx] ??= []).add(cur);
      stack.add(nx);
    }

    for (var c = 0; c < totalCells; c++) {
      final x = c % mCols;
      final y = c ~/ mCols;
      _carve(3 * x + 1, 3 * y + 1, 2, 2);
      for (final o in open[c] ?? <int>[]) {
        if (o == c + 1) _carve(3 * x + 3, 3 * y + 1, 1, 2);
        if (o == c + mCols) _carve(3 * x + 1, 3 * y + 3, 2, 1);
      }
    }

    // 2) Route from top-left (0) to bottom-right (totalCells - 1) via BFS
    final prev = <int, int>{0: -1};
    final q = [0];
    for (var qi = 0; qi < q.length; qi++) {
      for (final o in open[q[qi]] ?? <int>[]) {
        if (!prev.containsKey(o)) {
          prev[o] = q[qi];
          q.add(o);
        }
      }
    }

    final route = <int>[];
    for (var c = totalCells - 1; c != -1; c = prev[c]!) {
      route.add(c);
    }
    path = route.reversed.map((c) => (c % mCols, c ~/ mCols)).toList();

    for (var k = 0; k < path.length; k++) {
      final (x, y) = path[k];
      for (var j = 0; j < 2; j++) {
        for (var i = 0; i < 2; i++) {
          onRoute.add((3 * y + 1 + j) * nCols + 3 * x + 1 + i);
        }
      }
      if (k > 0) {
        final (px, py) = path[k - 1];
        if (py == y) {
          final d0 = 3 * min<int>(x, px) + 3;
          onRoute..add((3 * y + 1) * nCols + d0)..add((3 * y + 2) * nCols + d0);
        } else {
          final d0 = 3 * min<int>(y, py) + 3;
          onRoute..add(d0 * nCols + 3 * x + 1)..add(d0 * nCols + 3 * x + 2);
        }
      }
    }

    var nextPieceId = 0;
    var nextGapId = 0;
    var nextGateId = 0;
    final usedSteps = <int>{0, path.length - 1};

    void registerGap(Gap g) {
      gaps.add(g);
      for (final tIdx in g.tiles) {
        gapTiles.add(tIdx);
        gapByTile[tIdx] = g;
      }
    }

    // 1) VERTICAL TRENCH (Needs TALLER ↕) — aligned on runner centerline (t1x + 1)
    final step1 = min(1, path.length - 2);
    usedSteps.add(step1);
    final (s1x, s1y) = path[step1];
    final t1x = 3 * s1x + 2;
    final t1y = 3 * s1y + 1;
    final trenchTiles = <int>{};
    for (var dy = 0; dy < 3; dy++) {
      final idx = (t1y + dy) * nCols + t1x;
      floor[idx] = true;
      onRoute.add(idx);
      trenchTiles.add(idx);
    }
    registerGap(Gap(
      id: nextGapId++,
      name: 'Vertical Trench',
      tiles: trenchTiles,
      hint: '↕ Stretch Taller',
    ));
    pieces.add(BridgePiece(
      id: nextPieceId++,
      kind: ShapeKind.rect,
      area: 3,
      color: 0,
      relativeTiles: [(0, 0), (1, 0), (2, 0)],
      rectForms: [(1, 3), (3, 1)],
      rectIdx: 1,
    ));

    // 2) HORIZONTAL CREVASSE (Needs WIDER ↔) — aligned on runner centerline (t2y + 1)
    final step2 = min(step1 + 2, path.length - 2);
    usedSteps.add(step2);
    final (s2x, s2y) = path[step2];
    final t2x = 3 * s2x + 1;
    final t2y = 3 * s2y + 2;
    final crevasseTiles = <int>{};
    for (var dx = 0; dx < 3; dx++) {
      final idx = t2y * nCols + (t2x + dx);
      floor[idx] = true;
      onRoute.add(idx);
      crevasseTiles.add(idx);
    }
    registerGap(Gap(
      id: nextGapId++,
      name: 'Horizontal Crevasse',
      tiles: crevasseTiles,
      hint: '↔ Stretch Wider',
    ));
    pieces.add(BridgePiece(
      id: nextPieceId++,
      kind: ShapeKind.rect,
      area: 3,
      color: 1,
      relativeTiles: [(0, 0), (0, 1), (0, 2)],
      rectForms: [(1, 3), (3, 1)],
      rectIdx: 0,
    ));

    // 3) CORNER L-CHASM (Needs ROTATE ↻) — spine passes through runner centerline (t3x + 1, t3y + 1)
    // Exact 180° rotation of L-piece [(0,0), (0,1), (0,2), (1,2)] -> [(1,0), (1,1), (1,2), (0,0)]
    final step3 = min(step2 + 2, path.length - 2);
    usedSteps.add(step3);
    final (s3x, s3y) = path[step3];
    final t3x = 3 * s3x + 1;
    final t3y = 3 * s3y + 1;
    final lPitTiles = <int>{
      (t3y + 0) * nCols + (t3x + 1),
      (t3y + 1) * nCols + (t3x + 1),
      (t3y + 2) * nCols + (t3x + 1),
      (t3y + 0) * nCols + t3x,
    };
    for (final idx in lPitTiles) {
      floor[idx] = true;
      onRoute.add(idx);
    }
    registerGap(Gap(
      id: nextGapId++,
      name: 'Corner L-Chasm',
      tiles: lPitTiles,
      hint: '↻ Rotate to Fit',
    ));
    final lPiece = BridgePiece(
      id: nextPieceId++,
      kind: ShapeKind.lShape,
      area: 4,
      color: 2,
      relativeTiles: [(0, 0), (0, 1), (0, 2), (1, 2)],
    );
    lPiece.rotate();
    lPiece.rotate();
    pieces.add(lPiece);

    // 5) PATHWAY GAP (4-tile corridor break)
    final pathStep = min(step3 + 2, path.length - 2);
    usedSteps.add(pathStep);
    final (pax, pay) = path[pathStep];
    final (pbx, pby) = path[pathStep + 1];
    final pathGapTiles = <int>{};
    if (pay == pby) {
      final gx = 3 * min<int>(pax, pbx) + 2;
      final gy = 3 * pay + 1;
      for (var dy = 0; dy < 2; dy++) {
        for (var dx = 0; dx < 2; dx++) {
          final idx = (gy + dy) * nCols + (gx + dx);
          floor[idx] = true;
          onRoute.add(idx);
          pathGapTiles.add(idx);
        }
      }
    } else {
      final gx = 3 * pax + 1;
      final gy = 3 * min<int>(pay, pby) + 2;
      for (var dy = 0; dy < 2; dy++) {
        for (var dx = 0; dx < 2; dx++) {
          final idx = (gy + dy) * nCols + (gx + dx);
          floor[idx] = true;
          onRoute.add(idx);
          pathGapTiles.add(idx);
        }
      }
    }
    registerGap(Gap(
      id: nextGapId++,
      name: 'Pathway Gap',
      tiles: pathGapTiles,
      hint: '🧩 Keystone Fit',
    ));
    pieces.add(BridgePiece(
      id: nextPieceId++,
      kind: ShapeKind.rect,
      area: 1,
      color: 0,
      relativeTiles: [(0, 0)],
      rectForms: [(1, 1)],
    ));
    pieces.add(BridgePiece(
      id: nextPieceId++,
      kind: ShapeKind.rect,
      area: 1,
      color: 1,
      relativeTiles: [(0, 0)],
      rectForms: [(1, 1)],
    ));
    pieces.add(BridgePiece(
      id: nextPieceId++,
      kind: ShapeKind.rect,
      area: 2,
      color: 2,
      relativeTiles: [(0, 0), (1, 0)],
      rectForms: [(2, 1), (1, 2)],
    ));

    // 6) BIG ODD CHASM (12 tiles: S-piece + L-piece + 2x2 box)
    // Only carve the exact 12 pit tiles so no empty floor corners remain inside the chamber.
    final midStep = max(pathStep + 2, min((path.length * 2) ~/ 3, path.length - 3));
    usedSteps.add(midStep);
    final (mx, my) = path[midStep];
    final bx = (3 * mx).clamp(1, nCols - 4);
    final by = (3 * my).clamp(1, nRows - 6);

    final bigPitTiles = <int>{
      (by + 0) * nCols + (bx + 1),
      (by + 0) * nCols + (bx + 2),
      (by + 1) * nCols + (bx + 0),
      (by + 1) * nCols + (bx + 1),
      (by + 2) * nCols + (bx + 1),
      (by + 2) * nCols + (bx + 2),
      (by + 3) * nCols + (bx + 1),
      (by + 3) * nCols + (bx + 2),
      (by + 2) * nCols + (bx + 0),
      (by + 3) * nCols + (bx + 0),
      (by + 4) * nCols + (bx + 0),
      (by + 4) * nCols + (bx + 1),
    };
    for (var dy = 0; dy < 5; dy++) {
      for (var dx = 0; dx < 3; dx++) {
        final idx = (by + dy) * nCols + (bx + dx);
        if (bigPitTiles.contains(idx)) {
          floor[idx] = true;
          onRoute.add(idx);
        } else {
          // Wall off unused 3x5 corners so there are no empty corners that don't need filling
          floor[idx] = false;
          onRoute.remove(idx);
        }
      }
    }
    registerGap(Gap(
      id: nextGapId++,
      name: 'Big Chasm',
      tiles: bigPitTiles,
      isBigPit: true,
      hint: '⭐ Grand Chamber Assembly',
    ));

    final sPiece = BridgePiece(
      id: nextPieceId++,
      kind: ShapeKind.sShape,
      area: 4,
      color: 4,
      relativeTiles: [(1, 0), (2, 0), (0, 1), (1, 1)],
    );
    sPiece.mirror();
    pieces.add(sPiece);

    final lPieceBig = BridgePiece(
      id: nextPieceId++,
      kind: ShapeKind.lShape,
      area: 4,
      color: 3,
      relativeTiles: [(0, 0), (0, 1), (0, 2), (1, 2)],
    );
    lPieceBig.rotate();
    pieces.add(lPieceBig);

    pieces.add(BridgePiece(
      id: nextPieceId++,
      kind: ShapeKind.rect,
      area: 4,
      color: 5,
      relativeTiles: [(0, 0), (0, 1), (0, 2), (0, 3)],
      rectForms: [(1, 4), (2, 2), (4, 1)],
      rectIdx: 0,
    ));

    // 7) IN-ROUTE 3x3 SUSHI CLEAR GRIDS (Placed on clear route sectors with zero gap overlap)
    int? findClearGateStep(int preferredStep) {
      bool isClear(int s) {
        if (s <= 0 || s >= path.length - 1 || usedSteps.contains(s)) return false;
        final (gx, gy) = path[s];
        final tlx = (3 * gx - 1).clamp(1, nCols - 7);
        final tly = (3 * gy - 1).clamp(1, nRows - 7);
        for (int dy = 0; dy < 6; dy++) {
          for (int dx = 0; dx < 6; dx++) {
            final tIdx = (tly + dy) * nCols + (tlx + dx);
            if (gapTiles.contains(tIdx) || gateByTile.containsKey(tIdx)) return false;
          }
        }
        return true;
      }

      if (isClear(preferredStep)) return preferredStep;
      for (int offset = 1; offset < path.length; offset++) {
        if (isClear(preferredStep + offset)) return preferredStep + offset;
        if (isClear(preferredStep - offset)) return preferredStep - offset;
      }
      return null;
    }

    final gate1Step = findClearGateStep(min(step2 + 1, path.length - 2));
    if (gate1Step != null) {
      usedSteps.add(gate1Step);
      _addSushiGateAt(gate1Step, nextGateId++, 'Sushi Grid Alpha', r, enableMirror, enableGroup);
    }
    final gate2Step = findClearGateStep(min(midStep + 2, path.length - 2));
    if (gate2Step != null) {
      usedSteps.add(gate2Step);
      _addSushiGateAt(gate2Step, nextGateId++, 'Sushi Grid Omega', r, enableMirror, enableGroup);
    }

    // 8) BONUS ROUTE GEMS along open route cells
    for (int k = 2; k < path.length - 1; k += 4) {
      if (usedSteps.contains(k)) continue;
      final (gx, gy) = path[k];
      final gIdx = (3 * gy + 1) * nCols + (3 * gx + 1);
      if (!gapTiles.contains(gIdx) && !gateByTile.containsKey(gIdx)) {
        gemTiles.add(gIdx);
      }
    }

    // Apply Mirror & Group obstacle badges to tray pieces when enabled
    if (enableMirror && pieces.length >= 2) {
      pieces[0].isMirrorLinked = true;
      pieces[1].isMirrorLinked = true;
    }
    if (enableGroup && pieces.length >= 3) {
      pieces[2].isGroupRotor = true;
    }

    pieces.shuffle(r);
  }

  void _addSushiGateAt(
    int stepIdx,
    int gateId,
    String name,
    Random r,
    bool enableMirror,
    bool enableGroup,
  ) {
    final (gx, gy) = path[stepIdx];
    final topLeftX = (3 * gx - 1).clamp(1, nCols - 7);
    final topLeftY = (3 * gy - 1).clamp(1, nRows - 7);

    // Carve a dedicated 6x6 chamber (3x3 sushi cells, each 2x2 maze tiles)
    _carve(topLeftX, topLeftY, 6, 6);

    final gTiles = <int>{};
    for (int cellR = 0; cellR < 3; cellR++) {
      for (int cellC = 0; cellC < 3; cellC++) {
        for (int dy = 0; dy < 2; dy++) {
          for (int dx = 0; dx < 2; dx++) {
            final tx = topLeftX + cellC * 2 + dx;
            final ty = topLeftY + cellR * 2 + dy;
            final tIdx = ty * nCols + tx;
            if (!gapTiles.contains(tIdx)) {
              gTiles.add(tIdx);
            }
          }
        }
      }
    }

    final gate = SushiGate(
      id: gateId,
      name: name,
      pathStepIndex: stepIdx,
      topLeftX: topLeftX,
      topLeftY: topLeftY,
      tiles: gTiles,
      puzzleBoard: MiniSushiEngine.generatePuzzle(
        r,
        enableMirror: enableMirror,
        enableGroup: enableGroup,
      ),
    );
    sushiGates.add(gate);
    for (int cellR = 0; cellR < 3; cellR++) {
      for (int cellC = 0; cellC < 3; cellC++) {
        final cellIdx = cellR * 3 + cellC;
        for (int dy = 0; dy < 2; dy++) {
          for (int dx = 0; dx < 2; dx++) {
            final tx = topLeftX + cellC * 2 + dx;
            final ty = topLeftY + cellR * 2 + dy;
            final tIdx = ty * nCols + tx;
            if (!gapTiles.contains(tIdx)) {
              gateByTile[tIdx] = gate;
              gridCellByTile[tIdx] = (gate, cellIdx);
            }
          }
        }
      }
    }
  }
}

// ---------------------------------------------------------------- screen

class BridgeRunnerScreen extends StatefulWidget {
  final BridgeRunnerMode initialMode;

  const BridgeRunnerScreen({
    super.key,
    this.initialMode = BridgeRunnerMode.endless,
  });

  @override
  State<BridgeRunnerScreen> createState() => _BridgeRunnerScreenState();
}

class _BridgeRunnerScreenState extends State<BridgeRunnerScreen> with SingleTickerProviderStateMixin {
  final rng = Random();
  final boardKey = GlobalKey();
  final _stackKey = GlobalKey();
  final _scrollController = ScrollController();
  final _audio = AudioManager();
  final _haptics = HapticsManager();
  final _storage = StorageManager();

  late final Ticker ticker = createTicker(_tick);
  Duration last = Duration.zero;
  late BridgeRunnerMode _mode = widget.initialMode;
  late Level level;
  final filled = <int, int>{}; // tile index -> color of the piece covering it
  final placements = <(BridgePiece, List<int>, int)>[]; // piece, tiles, gapIdx
  BridgePiece? sel, dragging;
  Offset? dragPos;
  int lv = 0, wave = 1, score = 0, best = 0;
  double dist = 0, speed = 0.50;
  double speedMultiplier = 1.0;
  double runnerWarmup = 6.0;
  double freezeSeconds = 0.0;
  int freezeCharges = 1;
  bool running = false, over = false, cleared = false, isPaused = false, _gateModalOpen = false;
  String why = '';
  String? _waveBannerText;

  // Direct on-maze 3x3 Sushi Grid swipe state
  bool _isSwipingMazeGrid = false;
  SushiGate? _mazeSwipeGate;
  int? _mazeSwipeCellIdx;
  Offset? _mazeSwipeStart;

  // Lightweight notifiers so 60fps runner motion only repaints BoardPainter + Radar,
  // avoiding full-tree rebuilds to keep the phone cool!
  final ValueNotifier<double> _distNotifier = ValueNotifier<double>(0.0);
  final ValueNotifier<int> _hudTickNotifier = ValueNotifier<int>(0);
  int _lastHudPercent = -1;
  int _lastWarmupSec = -1;
  int _lastFreezeSec = -1;

  @override
  void initState() {
    super.initState();
    best = _storage.getBridgeRunnerHighScore();
    _newLevel();
    ticker.start();
  }

  @override
  void dispose() {
    ticker.dispose();
    _scrollController.dispose();
    _distNotifier.dispose();
    _hudTickNotifier.dispose();
    super.dispose();
  }

  void _newLevel({bool keepRunning = false, double warmup = 6.0}) {
    final mCols = 6;
    final mRows = min(9 + lv, 12); // Longer multi-sector maze!
    level = Level(
      mCols,
      rng,
      mRows: mRows,
      enableMirror: _storage.enableMirrorRotation,
      enableGroup: _storage.enableGroupRotation,
    );
    filled.clear();
    placements.clear();
    sel = dragging = null;
    dragPos = null;
    dist = 0;
    _distNotifier.value = 0;
    speed = 0.50 + 0.06 * lv;
    speedMultiplier = 1.0;
    runnerWarmup = warmup;
    if (!keepRunning) {
      freezeSeconds = 0.0;
      freezeCharges = 1;
    }
    running = keepRunning;
    over = cleared = isPaused = _gateModalOpen = false;
    _isSwipingMazeGrid = false;
    _mazeSwipeGate = null;
    _mazeSwipeCellIdx = null;
    _mazeSwipeStart = null;
    _lastHudPercent = -1;
    _lastWarmupSec = -1;
    _lastFreezeSec = -1;
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  BridgePiece? get selPiece {
    if (sel != null && !sel!.placed) return sel;
    for (final p in level.pieces) {
      if (!p.placed) return p;
    }
    return null;
  }

  Offset _pos(double d) {
    final s = min(d ~/ 3, level.path.length - 2);
    final f = ((d - 3 * s) / 3).clamp(0.0, 1.0);
    final (ax, ay) = level.path[s];
    final (bx, by) = level.path[s + 1];
    return Offset(3 * (ax + (bx - ax) * f) + 2, 3 * (ay + (by - ay) * f) + 2);
  }

  void _tick(Duration e) {
    final dt = min(0.05, (e - last).inMicroseconds / 1e6);
    last = e;
    if (!running || over || cleared || isPaused || _gateModalOpen) return;

    if (runnerWarmup > 0) {
      runnerWarmup = max(0.0, runnerWarmup - dt);
      final wSec = runnerWarmup.ceil();
      if (wSec != _lastWarmupSec) {
        _lastWarmupSec = wSec;
        _hudTickNotifier.value++;
      }
      return;
    }

    if (freezeSeconds > 0) {
      freezeSeconds = max(0.0, freezeSeconds - dt);
      final fSec = freezeSeconds.ceil();
      if (fSec != _lastFreezeSec) {
        _lastFreezeSec = fSec;
        _hudTickNotifier.value++;
      }
      return;
    }

    // Auto accelerate to 4x when all bridges & gates are complete!
    final allGapsDone = level.gaps.every((g) => g.done);
    final allGatesOpen = level.sushiGates.every((g) => g.unlocked);
    if (allGapsDone && allGatesOpen && speedMultiplier < 4.0) {
      speedMultiplier = 4.0;
    }

    dist += speed * speedMultiplier * dt;
    _distNotifier.value = dist;

    final totalRouteLen = 3.0 * (level.path.length - 1);
    final pct = ((dist / totalRouteLen) * 100).clamp(0, 100).toInt();
    if (pct != _lastHudPercent) {
      _lastHudPercent = pct;
      _hudTickNotifier.value++;
    }

    final p = _pos(dist);

    // Smoothly auto-scroll maze to keep runner in view
    if (dragging == null && _scrollController.hasClients) {
      const t = 24.0;
      final runnerLocalY = p.dy * t;
      final maxScroll = _scrollController.position.maxScrollExtent;
      final targetY = (runnerLocalY - 140.0).clamp(0.0, maxScroll);
      if ((_scrollController.offset - targetY).abs() > 6.0) {
        _scrollController.jumpTo(targetY);
      }
    }

    final rx = p.dx.floor();
    final ry = p.dy.floor();
    final rIdx = ry * level.nCols + rx;

    // O(1) gem collection check
    if (level.gemTiles.contains(rIdx) && level.collectedGems.add(rIdx)) {
      score += 100;
      best = max(best, score);
      _storage.saveBridgeRunnerHighScore(best);
      _audio.playLock();
      _haptics.tickNudge();
      _hudTickNotifier.value++;
    }

    // O(1) Sushi Swap Gate check
    final gate = level.gateByTile[rIdx];
    if (gate != null && !gate.unlocked) {
      _openSushiGate(gate, fromCollision: true);
      return;
    }

    // O(1) Pit collision check
    final g = level.gapByTile[rIdx];
    if (g != null && !g.done) {
      setState(() {
        over = true;
        running = false;
        why = '${g.name} was incomplete (${g.remaining} tiles missing)! Full bridge required!';
        best = max(best, score);
      });
      _storage.saveBridgeRunnerHighScore(best);
      LeaderboardService().autoSubmitIfEligible(
        gameId: LeaderboardService.gameBridgeRunner,
        score: best,
        gridSize: level.nCols,
      );
      _audio.playRejectionWobble();
      _haptics.deviationWarning();
      return;
    }

    if (dist >= totalRouteLen) {
      if (_mode == BridgeRunnerMode.endless) {
        final clearedWave = wave;
        setState(() {
          lv++;
          wave++;
          score += 300;
          best = max(best, score);
          freezeCharges++;
          _waveBannerText = '⚡ WAVE $clearedWave CLEARED! +300 PTS • +1 🍵 Freeze';
          _newLevel(keepRunning: true, warmup: 2.5);
        });
        _storage.saveBridgeRunnerHighScore(best);
        _storage.saveBridgeRunnerBestStage(lv + 1);
        LeaderboardService().autoSubmitIfEligible(
          gameId: LeaderboardService.gameBridgeRunner,
          score: best,
          gridSize: level.nCols,
        );
        _audio.playSuccess();
        _haptics.levelMasteredRhythm();
        Future.delayed(const Duration(milliseconds: 2200), () {
          if (mounted) setState(() => _waveBannerText = null);
        });
      } else {
        setState(() {
          cleared = true;
          running = false;
          score += 300;
          best = max(best, score);
        });
        _storage.saveBridgeRunnerHighScore(best);
        _storage.saveBridgeRunnerBestStage(lv + 2);
        LeaderboardService().autoSubmitIfEligible(
          gameId: LeaderboardService.gameBridgeRunner,
          score: best,
          gridSize: level.nCols,
        );
        _audio.playSuccess();
        _haptics.levelMasteredRhythm();
      }
    }
  }

  Future<void> _openSushiGate(SushiGate gate, {bool fromCollision = false}) async {
    if (_gateModalOpen || gate.unlocked) return;
    setState(() => _gateModalOpen = true);

    final solved = await showDialog<bool>(
      context: context,
      barrierDismissible: !fromCollision,
      builder: (_) => SushiGateDialog(
        initialBoard: gate.puzzleBoard,
        gateName: gate.name,
        enableMirror: _storage.enableMirrorRotation,
        enableGroup: _storage.enableGroupRotation,
      ),
    );

    if (!mounted) return;
    setState(() {
      _gateModalOpen = false;
      if (solved == true) {
        gate.unlocked = true;
        score += fromCollision ? 150 : 250;
        best = max(best, score);
        freezeCharges++;
        freezeSeconds = max(freezeSeconds, 3.0);
        _storage.saveBridgeRunnerHighScore(best);
      }
    });
  }

  void _activateMatchaFreeze() {
    if (freezeCharges <= 0 || !running || over || cleared || isPaused) return;
    _audio.playSuccess();
    _haptics.itemPerfectionSnap();
    setState(() {
      freezeCharges--;
      freezeSeconds = 4.0;
    });
  }

  (int, int) _target(double t, BridgePiece p) {
    final box = boardKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || dragPos == null) return (-99, -99);
    final blockW = p.w * t;
    final topGlobal = calculateTopAnchor(dragPos!.dy, p.h, t);
    final leftGlobal = dragPos!.dx - blockW / 2;
    final localTopLeft = box.globalToLocal(Offset(leftGlobal, topGlobal));
    return ((localTopLeft.dx / t).round(), (localTopLeft.dy / t).round());
  }

  int? _findValidGap(int c, int r, BridgePiece p) {
    for (var gi = 0; gi < level.gaps.length; gi++) {
      final g = level.gaps[gi];
      if (g.done) continue;
      var allMatch = true;
      for (final (px, py) in p.relativeTiles) {
        final tx = c + px, ty = r + py;
        if (tx < 0 || ty < 0 || tx >= level.nCols || ty >= level.nRows) {
          allMatch = false;
          break;
        }
        final tileIdx = ty * level.nCols + tx;
        if (!g.tiles.contains(tileIdx) || filled.containsKey(tileIdx)) {
          allMatch = false;
          break;
        }
      }
      if (allMatch) return gi;
    }
    return null;
  }

  (int, int, int)? _findNearestValidSnap(int c, int r, BridgePiece p) {
    (int, int, int)? bestSnap;
    var bestDist = 2.5;
    for (var gi = 0; gi < level.gaps.length; gi++) {
      final g = level.gaps[gi];
      if (g.done) continue;
      final minX = g.minX(level.nCols);
      final maxX = g.maxX(level.nCols) - p.w + 1;
      final minY = g.minY(level.nCols);
      final maxY = g.maxY(level.nCols) - p.h + 1;
      for (var candR = minY; candR <= maxY; candR++) {
        for (var candC = minX; candC <= maxX; candC++) {
          var allMatch = true;
          for (final (px, py) in p.relativeTiles) {
            final tx = candC + px, ty = candR + py;
            if (tx < 0 || ty < 0 || tx >= level.nCols || ty >= level.nRows) {
              allMatch = false;
              break;
            }
            final tileIdx = ty * level.nCols + tx;
            if (!g.tiles.contains(tileIdx) || filled.containsKey(tileIdx)) {
              allMatch = false;
              break;
            }
          }
          if (allMatch) {
            final d = sqrt(pow(candC - c, 2) + pow(candR - r, 2));
            if (d < bestDist) {
              bestDist = d;
              bestSnap = (candC, candR, gi);
            }
          }
        }
      }
    }
    return bestSnap;
  }

  void _placePieceAt(BridgePiece p, int c, int r, int gapIdx) {
    final tiles = [
      for (final (px, py) in p.relativeTiles) (r + py) * level.nCols + (c + px)
    ];
    final g = level.gaps[gapIdx];
    setState(() {
      for (final i in tiles) {
        filled[i] = p.color;
        g.filledTiles.add(i);
      }
      p.placed = true;
      p.placedTiles = tiles;
      placements.add((p, tiles, gapIdx));

      if (g.done) {
        score += g.tiles.length * (g.isBigPit ? 30 : 20);
        final colors = g.tiles.map((t) => filled[t]).toSet();
        if (colors.length == 1 && g.tiles.length >= 3) {
          score += 200;
          freezeCharges++;
        }
        best = max(best, score);
        _storage.saveBridgeRunnerHighScore(best);
        if (level.gaps.every((gp) => gp.done) && level.sushiGates.every((gt) => gt.unlocked)) {
          speedMultiplier = 4.0;
        }
        _audio.playSuccess();
        _haptics.levelMasteredRhythm();
      } else {
        score += tiles.length * 10;
        best = max(best, score);
        _audio.playSnap();
        _haptics.gridSnapTick();
      }
    });
  }

  void _recallPiece(BridgePiece p) {
    if (!p.placed) return;
    setState(() {
      for (final i in p.placedTiles) {
        filled.remove(i);
        for (final g in level.gaps) {
          g.filledTiles.remove(i);
        }
      }
      p.placed = false;
      p.placedTiles.clear();
      placements.removeWhere((item) => item.$1 == p);
      sel = p;
    });
    _audio.playSnap();
    _haptics.tickNudge();
  }

  void _drop(double t) {
    final p = dragging;
    if (p == null) return;
    var (c, r) = _target(t, p);

    var validGap = _findValidGap(c, r, p);
    if (validGap == null) {
      final snap = _findNearestValidSnap(c, r, p);
      if (snap != null) {
        c = snap.$1;
        r = snap.$2;
        validGap = snap.$3;
      }
    }

    setState(() {
      dragging = null;
      dragPos = null;
    });

    if (validGap == null) {
      _audio.playClick();
      _haptics.deviationWarning();
      return;
    }

    _placePieceAt(p, c, r, validGap);
  }

  void _resolveSushiGridMove(SushiGate gate) {
    gate.movesSinceLastClear++;
    final res = MiniSushiEngine.resolveAfterMove(
      gate.puzzleBoard,
      rng,
      movesSinceLastClear: gate.movesSinceLastClear,
    );

    if (res.clearedCount > 0) {
      gate.movesSinceLastClear = 0;
      _audio.playLock();
      _haptics.gridSnapTick();
    }

    if (res.penaltySpawned > 0) {
      _audio.playRejectionWobble();
      _haptics.deviationWarning();
      _waveBannerText = res.wrongRotationTriggered
          ? '⚠️ Wrong rotation! +3 blocks dropped!'
          : '⚠️ 3 moves without clear! +3 blocks dropped!';
      Future.delayed(const Duration(milliseconds: 1600), () {
        if (mounted) setState(() => _waveBannerText = null);
      });
    }

    if (res.allCleared && !gate.unlocked) {
      gate.unlocked = true;
      score += 250;
      best = max(best, score);
      freezeCharges++;
      freezeSeconds = max(freezeSeconds, 3.0);
      _storage.saveBridgeRunnerHighScore(best);
      _audio.playSuccess();
      _haptics.levelMasteredRhythm();
      _waveBannerText = '🍣 ${gate.name} CLEARED! Path Connected! +250 PTS';
      Future.delayed(const Duration(milliseconds: 1800), () {
        if (mounted) setState(() => _waveBannerText = null);
      });
    }
    setState(() {});
  }

  void _onMazePointerDown(PointerDownEvent event, double t) {
    final tc = (event.localPosition.dx / t).floor();
    final tr = (event.localPosition.dy / t).floor();
    if (tc < 0 || tr < 0 || tc >= level.nCols || tr >= level.nRows) return;
    final tileIdx = tr * level.nCols + tc;
    final hit = level.gridCellByTile[tileIdx];
    if (hit == null) return;
    final (gate, cellIdx) = hit;
    if (gate.unlocked || gate.puzzleBoard[cellIdx] == null) return;

    setState(() {
      _isSwipingMazeGrid = true;
      _mazeSwipeGate = gate;
      _mazeSwipeCellIdx = cellIdx;
      _mazeSwipeStart = event.localPosition;
    });
  }

  void _onMazePointerMove(PointerMoveEvent event) {
    if (!_isSwipingMazeGrid ||
        _mazeSwipeGate == null ||
        _mazeSwipeCellIdx == null ||
        _mazeSwipeStart == null) {
      return;
    }
    final delta = event.localPosition - _mazeSwipeStart!;
    if (delta.distance < 16) return;

    final gate = _mazeSwipeGate!;
    final cellIdx = _mazeSwipeCellIdx!;
    final r = cellIdx ~/ kMiniSushiGrid;
    final c = cellIdx % kMiniSushiGrid;
    int nr = r;
    int nc = c;
    if (delta.dx.abs() >= delta.dy.abs()) {
      nc += delta.dx > 0 ? 1 : -1;
    } else {
      nr += delta.dy > 0 ? 1 : -1;
    }

    _mazeSwipeCellIdx = null;
    _mazeSwipeStart = null;

    if (MiniSushiEngine.swapCells(gate.puzzleBoard, r, c, nr, nc)) {
      _audio.playSnap();
      _haptics.tickNudge();
      _resolveSushiGridMove(gate);
    }
  }

  void _onMazePointerUp() {
    if (_isSwipingMazeGrid) {
      setState(() {
        _isSwipingMazeGrid = false;
        _mazeSwipeGate = null;
        _mazeSwipeCellIdx = null;
        _mazeSwipeStart = null;
      });
    }
  }

  void _onBoardTap(Offset localPos, double t) {
    final tc = (localPos.dx / t).floor();
    final tr = (localPos.dy / t).floor();
    if (tc < 0 || tr < 0 || tc >= level.nCols || tr >= level.nRows) return;
    final tileIdx = tr * level.nCols + tc;

    // Check if player tapped a tile inside a locked In-Route 3x3 Sushi Grid -> Rotate block!
    final gridHit = level.gridCellByTile[tileIdx];
    if (gridHit != null) {
      final (gate, cellIdx) = gridHit;
      if (!gate.unlocked) {
        if (gate.puzzleBoard[cellIdx] != null) {
          MiniSushiEngine.rotateTile(
            gate.puzzleBoard,
            cellIdx,
            enableMirror: _storage.enableMirrorRotation,
            enableGroup: _storage.enableGroupRotation,
          );
          _audio.playSnap();
          _haptics.gridSnapTick();
          _resolveSushiGridMove(gate);
        } else {
          _openSushiGate(gate);
        }
        return;
      }
    }

    // Check if player tapped an already placed piece -> RECALL back to tray!
    if (filled.containsKey(tileIdx)) {
      for (final p in level.pieces) {
        if (p.placed && p.placedTiles.contains(tileIdx)) {
          _recallPiece(p);
          return;
        }
      }
    }

    final p = selPiece;
    if (p == null) return;

    for (var gi = 0; gi < level.gaps.length; gi++) {
      final g = level.gaps[gi];
      if (!g.done && g.tiles.contains(tileIdx)) {
        final minX = g.minX(level.nCols);
        final maxX = g.maxX(level.nCols) - p.w + 1;
        final minY = g.minY(level.nCols);
        final maxY = g.maxY(level.nCols) - p.h + 1;
        for (var r = minY; r <= maxY; r++) {
          for (var c = minX; c <= maxX; c++) {
            if (_findValidGap(c, r, p) == gi) {
              _placePieceAt(p, c, r, gi);
              return;
            }
          }
        }
        for (var rot = 0; rot < 3; rot++) {
          p.rotate();
          for (var r = minY; r <= maxY; r++) {
            for (var c = minX; c <= maxX; c++) {
              if (_findValidGap(c, r, p) == gi) {
                _placePieceAt(p, c, r, gi);
                return;
              }
            }
          }
        }
      }
    }
  }

  void _undo() {
    if (placements.isEmpty) return;
    final (p, _, _) = placements.last;
    _recallPiece(p);
  }

  void _mod(void Function(BridgePiece) fn, {bool isRotation = false}) {
    final p = selPiece;
    if (p == null) return;
    setState(() {
      fn(p);
      // Mirror Rotation Obstacle: rotating a mirror-linked piece also rotates its twin
      if (isRotation && _storage.enableMirrorRotation && p.isMirrorLinked) {
        for (final other in level.pieces) {
          if (!other.placed && other.id != p.id && other.isMirrorLinked) {
            other.rotate();
          }
        }
      }
      // Group Rotation Obstacle: rotating a group-gear piece rotates the next unplaced piece
      if (isRotation && _storage.enableGroupRotation && p.isGroupRotor) {
        final unplaced = level.pieces.where((x) => !x.placed && x.id != p.id).toList();
        if (unplaced.isNotEmpty) {
          unplaced.first.rotate();
        }
      }
    });
    _audio.playClick();
    _haptics.tickNudge();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: appThemeNotifier,
      builder: (context, isLight, _) {
        final bgColor = isLight ? const Color(0xFFF4F6FB) : const Color(0xFF13151F);
        final barBg = isLight ? Colors.white : const Color(0xFF181B28);
        final panelBg = isLight ? Colors.white : const Color(0xFF161926);
        final cardBg = isLight ? const Color(0xFFF0F3FA) : const Color(0xFF1E2230);
        final borderCol = isLight ? const Color(0xFFE2E7F2) : const Color(0xFF2C324B);
        final textColor = isLight ? const Color(0xFF1B1E2E) : Colors.white;
        final subTextColor = isLight ? const Color(0xFF6B728E) : Colors.white60;

        const t = 24.0;
        final boardW = level.nCols * t;
        final boardH = level.nRows * t;

        final sp = selPiece;
        final unplacedPieces = level.pieces.where((p) => !p.placed).toList();

        (int, int, BridgePiece)? ghost;
        var ok = false;
        if (dragging != null && dragPos != null) {
          final (c, r) = _target(t, dragging!);
          ghost = (c, r, dragging!);
          ok = _findValidGap(c, r, dragging!) != null ||
              _findNearestValidSnap(c, r, dragging!) != null;
        }

        final doneGaps = level.gaps.where((g) => g.done).length;
        final lockedGates = level.sushiGates.where((g) => !g.unlocked).toList();
        final bigPit = level.gaps.firstWhere((g) => g.isBigPit, orElse: () => level.gaps.last);

        Widget? floating;
        if (dragging != null && dragPos != null) {
          final p = dragging!;
          final stackBox = _stackKey.currentContext?.findRenderObject() as RenderBox?;
          final localPos = stackBox != null ? stackBox.globalToLocal(dragPos!) : dragPos!;
          final blockW = p.w * t;
          final topLocal = calculateTopAnchor(localPos.dy, p.h, t);
          final leftLocal = localPos.dx - blockW / 2;
          floating = Positioned(
            left: leftLocal,
            top: topLocal,
            child: IgnorePointer(
              child: Material(
                color: Colors.transparent,
                elevation: 14,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(t * 0.25),
                    boxShadow: [
                      BoxShadow(
                        color: kColors[p.color % kColors.length].withValues(alpha: 0.6),
                        blurRadius: 14,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: PieceView(p, t),
                ),
              ),
            ),
          );
        }

        final totalRouteLen = 3.0 * (level.path.length - 1);

        return Scaffold(
          backgroundColor: bgColor,
          bottomNavigationBar: const SafeArea(
            top: false,
            child: AdMobBannerWidget(),
          ),
          appBar: AppBar(
            backgroundColor: barBg,
            elevation: 0,
            iconTheme: IconThemeData(color: textColor),
            title: Row(
              children: [
                const Text("🏃", style: TextStyle(fontSize: 20)),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "MAZE BRIDGE RUNNER",
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.9,
                          color: isLight ? const Color(0xFF7B2CBF) : const Color(0xFFFFD166),
                        ),
                      ),
                      Text(
                        _mode == BridgeRunnerMode.endless
                            ? "Endless Sprint • In-Route Sushi Grids"
                            : "Stage Chambers • In-Route Sushi Grids",
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 9.5, color: subTextColor),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                onPressed: () {
                  _audio.playClick();
                  showGlobalScoreboardDialog(
                    context,
                    currentScore: score,
                    gridSize: level.nCols,
                    initialGameId: LeaderboardService.gameBridgeRunner,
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
                onPressed: () {
                  _audio.playClick();
                  setState(() => isPaused = !isPaused);
                },
                icon: Icon(
                  isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                  color: textColor,
                  size: 22,
                ),
                tooltip: 'Pause',
              ),
            ],
          ),
          body: SafeArea(
            child: Stack(
              key: _stackKey,
              children: [
                Column(
                  children: [
                    // Mode Switch Bar (Endless Sprint vs Stage Chambers)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      color: barBg,
                      child: Row(
                        children: [
                          Expanded(
                            child: _buildModeChip(
                              label: '🌊 Endless Sprint',
                              selected: _mode == BridgeRunnerMode.endless,
                              isLight: isLight,
                              onTap: () {
                                if (_mode == BridgeRunnerMode.endless) return;
                                _audio.playClick();
                                setState(() {
                                  _mode = BridgeRunnerMode.endless;
                                  lv = 0;
                                  wave = 1;
                                  score = 0;
                                  _newLevel();
                                });
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _buildModeChip(
                              label: '🏛️ Stage Chambers',
                              selected: _mode == BridgeRunnerMode.stages,
                              isLight: isLight,
                              onTap: () {
                                if (_mode == BridgeRunnerMode.stages) return;
                                _audio.playClick();
                                setState(() {
                                  _mode = BridgeRunnerMode.stages;
                                  lv = 0;
                                  wave = 1;
                                  score = 0;
                                  _newLevel();
                                });
                              },
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Top Status Header & Big Chasm + Sushi Gate Pills
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      color: panelBg,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: cardBg,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: borderCol),
                            ),
                            child: Text(
                              _mode == BridgeRunnerMode.endless ? 'Wave $wave' : 'Maze ${lv + 1}',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w900,
                                color: isLight ? const Color(0xFF7B2CBF) : const Color(0xFFFFD166),
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: bigPit.done
                                  ? const Color(0xFF06D6A0).withValues(alpha: 0.25)
                                  : const Color(0xFFEF5B5B).withValues(alpha: 0.20),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: bigPit.done ? const Color(0xFF06D6A0) : const Color(0xFFEF5B5B),
                              ),
                            ),
                            child: Text(
                              bigPit.done ? '⭐ Big Chasm ✓' : '⭐ Big Chasm: ${bigPit.remaining}',
                              style: TextStyle(
                                fontSize: 10.5,
                                color: bigPit.done
                                    ? const Color(0xFF06D6A0)
                                    : (isLight ? const Color(0xFFD97706) : const Color(0xFFFFD166)),
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          if (lockedGates.isNotEmpty)
                            GestureDetector(
                              onTap: () => _openSushiGate(lockedGates.first),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF00B4D8).withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: const Color(0xFF00B4D8)),
                                ),
                                child: Text(
                                  '🍣 Gate (${lockedGates.length})',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w900,
                                    color: isLight ? const Color(0xFF0077B6) : const Color(0xFF90E0EF),
                                  ),
                                ),
                              ),
                            ),
                          GestureDetector(
                            onTap: _activateMatchaFreeze,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: freezeCharges > 0
                                    ? const Color(0xFF06D6A0).withValues(alpha: 0.2)
                                    : cardBg,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: freezeCharges > 0 ? const Color(0xFF06D6A0) : borderCol,
                                ),
                              ),
                              child: Text(
                                '🍵 Freeze ($freezeCharges)',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w900,
                                  color: freezeCharges > 0 ? const Color(0xFF06D6A0) : subTextColor,
                                ),
                              ),
                            ),
                          ),
                          Text(
                            'Pits $doneGaps/${level.gaps.length} • $score',
                            style: TextStyle(
                              fontSize: 11,
                              color: textColor,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Lightweight Route Radar & Warmup Banner (only updates on integer ticks)
                    ValueListenableBuilder<int>(
                      valueListenable: _hudTickNotifier,
                      builder: (context, _, _) {
                        final progressFrac = (dist / totalRouteLen).clamp(0.0, 1.0);
                        final progressPercent = (progressFrac * 100).toInt();
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                          color: freezeSeconds > 0
                              ? const Color(0xFF06D6A0).withValues(alpha: 0.18)
                              : runnerWarmup > 0
                                  ? const Color(0xFFFFD166).withValues(alpha: 0.16)
                                  : cardBg,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      freezeSeconds > 0
                                          ? '🍵 MATCHA FREEZE (${freezeSeconds.ceil()}s) — BUILD SAFELY!'
                                          : runnerWarmup > 0
                                              ? '⚡ SPRINT IN ${runnerWarmup.ceil()}s — ALLOCATE BRIDGES!'
                                              : (doneGaps == level.gaps.length && lockedGates.isEmpty
                                                  ? '🎉 ALL CLEAR! Runner dashing to exit ($progressPercent%)'
                                                  : '🏃 SPRINTING ($progressPercent%) • ${bigPit.done ? "Big Chasm ✓" : "Big Chasm: ${bigPit.remaining} left"}'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w900,
                                        color: freezeSeconds > 0
                                            ? const Color(0xFF06D6A0)
                                            : runnerWarmup > 0
                                                ? (isLight ? const Color(0xFFD97706) : const Color(0xFFFFD166))
                                                : textColor,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  if (runnerWarmup > 0 && running)
                                    GestureDetector(
                                      onTap: () => setState(() => runnerWarmup = 0),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFFD166),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: const Text(
                                          'GO NOW ⏩',
                                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.black),
                                        ),
                                      ),
                                    )
                                  else if (running)
                                    GestureDetector(
                                      onTap: () {
                                        setState(() {
                                          if (speedMultiplier < 2.5) {
                                            speedMultiplier = 3.0;
                                          } else if (speedMultiplier < 6.0) {
                                            speedMultiplier = 8.0;
                                          } else {
                                            speedMultiplier = 1.0;
                                          }
                                        });
                                        _audio.playClick();
                                        _haptics.tickNudge();
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: speedMultiplier > 1.0 ? const Color(0xFFFFD166) : cardBg,
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: borderCol),
                                        ),
                                        child: Text(
                                          '⏩ ${speedMultiplier.toInt()}X',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w900,
                                            color: speedMultiplier > 1.0 ? Colors.black : textColor,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              // Live Route Radar bar
                              ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: progressFrac,
                                  minHeight: 4,
                                  backgroundColor: isLight ? const Color(0xFFE2E7F2) : const Color(0xFF282D42),
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    freezeSeconds > 0 ? const Color(0xFF06D6A0) : const Color(0xFFFFD166),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),

                    // Expansive Scrollable Maze Viewport (RepaintBoundary isolated)
                    Expanded(
                      child: SingleChildScrollView(
                        controller: _scrollController,
                        physics: _isSwipingMazeGrid
                            ? const NeverScrollableScrollPhysics()
                            : const BouncingScrollPhysics(),
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: RepaintBoundary(
                              child: SizedBox(
                                key: boardKey,
                                width: boardW,
                                height: boardH,
                                child: Listener(
                                  onPointerDown: (e) => _onMazePointerDown(e, t),
                                  onPointerMove: _onMazePointerMove,
                                  onPointerUp: (_) => _onMazePointerUp(),
                                  onPointerCancel: (_) => _onMazePointerUp(),
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTapUp: (details) => _onBoardTap(details.localPosition, t),
                                    child: CustomPaint(
                                      painter: BoardPainter(
                                        lv: level,
                                        t: t,
                                        filled: filled,
                                        distNotifier: _distNotifier,
                                        posForDist: _pos,
                                        ghost: ghost,
                                        ghostOk: ok,
                                        isWarmingUp: runnerWarmup > 0,
                                        isLight: isLight,
                                        speedMultiplier: speedMultiplier,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),

                    // Bottom Controls: Swipeable Queue Tray + Tactile Action Buttons
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: panelBg,
                        border: Border(top: BorderSide(color: borderCol)),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            height: 102,
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: unplacedPieces.isEmpty
                                ? Center(
                                    child: Text(
                                      lockedGates.isEmpty
                                          ? "🎉 All Bridges & Sushi Grids Clear! Runner Sprints Safely!"
                                          : "🍣 Tap or Swipe Sushi Grid on the Maze to Clear!",
                                      style: const TextStyle(
                                        color: Color(0xFF06D6A0),
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  )
                                : ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    physics: const BouncingScrollPhysics(),
                                    padding: const EdgeInsets.symmetric(horizontal: 10),
                                    itemCount: unplacedPieces.length,
                                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                                    itemBuilder: (context, idx) {
                                      return SizedBox(
                                        width: 78,
                                        child: _slot(
                                          unplacedPieces[idx],
                                          sp,
                                          t,
                                          cardBg,
                                          borderCol,
                                          textColor,
                                          subTextColor,
                                        ),
                                      );
                                    },
                                  ),
                          ),
                          const SizedBox(height: 6),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                _buildButton(
                                  icon: Icons.swap_vert,
                                  label: 'Taller',
                                  color: const Color(0xFF4DA3FF),
                                  active: sp?.kind == ShapeKind.rect && (sp?.rectIdx ?? 0) > 0,
                                  cardBg: cardBg,
                                  onTap: () => _mod((p) => p.taller()),
                                ),
                                const SizedBox(width: 6),
                                _buildButton(
                                  icon: Icons.rotate_right,
                                  label: 'Rotate',
                                  color: const Color(0xFFFFD166),
                                  active: sp != null,
                                  cardBg: cardBg,
                                  onTap: () => _mod((p) => p.rotate(), isRotation: true),
                                ),
                                const SizedBox(width: 6),
                                _buildButton(
                                  icon: Icons.flip,
                                  label: 'Mirror',
                                  color: const Color(0xFFB07CFF),
                                  active: sp != null,
                                  cardBg: cardBg,
                                  onTap: () => _mod((p) => p.mirror()),
                                ),
                                const SizedBox(width: 6),
                                _buildButton(
                                  icon: Icons.swap_horiz,
                                  label: 'Wider',
                                  color: const Color(0xFF06D6A0),
                                  active: sp?.kind == ShapeKind.rect &&
                                      (sp?.rectIdx ?? 0) < (sp?.rectForms?.length ?? 1) - 1,
                                  cardBg: cardBg,
                                  onTap: () => _mod((p) => p.wider()),
                                ),
                                const SizedBox(width: 6),
                                _buildButton(
                                  icon: Icons.undo,
                                  label: 'Recall',
                                  color: const Color(0xFFFF70A6),
                                  active: placements.isNotEmpty,
                                  cardBg: cardBg,
                                  onTap: _undo,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                ?floating,

                if (_waveBannerText != null)
                  Positioned(
                    top: 56,
                    left: 20,
                    right: 20,
                    child: IgnorePointer(
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1C1F2E).withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: const Color(0xFFFFD166), width: 1.5),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.25),
                                blurRadius: 10,
                              ),
                            ],
                          ),
                          child: Text(
                            _waveBannerText!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Color(0xFFFFD166),
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                if (!running && !over && !cleared)
                  _overlay(
                    _mode == BridgeRunnerMode.endless
                        ? 'Endless Sprint • Wave $wave'
                        : 'Maze ${lv + 1} • Extended Run',
                    '• Longer Multi-Sector Labyrinth with ${level.gaps.length} Chasms & ${level.sushiGates.length} 🍣 In-Route Sushi Grids!\n• Tap blocks on the maze Sushi Grid to rotate (══ ↔ ║║) & swipe to swap. Clear all 9 blocks to connect the route!\n• Watch out: wrong-rotation matches drop +3 new blocks with gravity!',
                    'Start Sprint',
                    isLight,
                    () => setState(() {
                      running = true;
                      runnerWarmup = 6.0;
                    }),
                  ),
                if (over)
                  _overlay(
                    'The Runner Fell!',
                    '$why\n\nFinal Score: $score  |  Best: $best',
                    'Try Again',
                    isLight,
                    () {
                      setState(() {
                        lv = 0;
                        wave = 1;
                        score = 0;
                        _newLevel();
                      });
                    },
                    showMainMenu: true,
                  ),
                if (cleared)
                  _overlay(
                    'Chamber Mastered! 🏆',
                    'Brilliant bridge engineering & Sushi Gate mastery!\nScore: $score  |  Best: $best',
                    'Next Chamber',
                    isLight,
                    () {
                      setState(() {
                        lv++;
                        _newLevel();
                      });
                    },
                    showMainMenu: true,
                  ),
                if (isPaused)
                  _overlay(
                    'Game Paused ⏸',
                    'Inspect the extended maze route, solve 🍣 Sushi Gates, and plan your bridges.',
                    'Resume Sprint',
                    isLight,
                    () => setState(() => isPaused = false),
                    showMainMenu: true,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildModeChip({
    required String label,
    required bool selected,
    required bool isLight,
    required VoidCallback onTap,
  }) {
    final activeBg = isLight ? const Color(0xFF7B2CBF) : const Color(0xFFFFD166);
    final activeFg = isLight ? Colors.white : Colors.black;
    final inactiveBg = isLight ? const Color(0xFFF0F3FA) : const Color(0xFF1E2230);
    final inactiveFg = isLight ? const Color(0xFF5A627A) : Colors.white70;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 10),
        decoration: BoxDecoration(
          color: selected ? activeBg : inactiveBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? activeBg
                : (isLight ? const Color(0xFFE2E7F2) : const Color(0xFF2C324B)),
          ),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w900,
            color: selected ? activeFg : inactiveFg,
          ),
        ),
      ),
    );
  }

  Widget _buildButton({
    required IconData icon,
    required String label,
    required Color color,
    required bool active,
    required Color cardBg,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: active ? onTap : null,
      borderRadius: BorderRadius.circular(10),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 150),
        opacity: active ? 1.0 : 0.35,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color.withValues(alpha: active ? 0.65 : 0.25)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: 15),
              const SizedBox(width: 4),
              Text(label, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _overlay(
    String title,
    String sub,
    String btn,
    bool isLight,
    VoidCallback onTap, {
    bool showMainMenu = false,
  }) {
    final cardBg = isLight ? Colors.white : const Color(0xFF1C1F2E);
    final borderCol = isLight ? const Color(0xFFE2E7F2) : const Color(0xFF333852);
    final textColor = isLight ? const Color(0xFF1B1E2E) : Colors.white;
    final subColor = isLight ? const Color(0xFF5A627A) : Colors.white70;

    return Positioned.fill(
      child: Container(
        color: Colors.black.withValues(alpha: 0.72),
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 340),
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: borderCol),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: TextStyle(fontSize: 23, fontWeight: FontWeight.w900, color: textColor)),
                const SizedBox(height: 10),
                Text(sub, textAlign: TextAlign.center, style: TextStyle(color: subColor, fontSize: 12.5, height: 1.45)),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFFFD166),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: onTap,
                    child: Text(btn, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                  ),
                ),
                if (showMainMenu) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: textColor,
                        side: BorderSide(color: borderCol),
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.home_rounded, size: 18),
                      label: const Text('Main Menu', style: TextStyle(fontWeight: FontWeight.w800)),
                      onPressed: () {
                        _audio.playClick();
                        Navigator.of(context).pop();
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _slot(
    BridgePiece p,
    BridgePiece? sp,
    double t,
    Color cardBg,
    Color borderCol,
    Color textColor,
    Color subTextColor,
  ) {
    final isSel = p == sp;
    final isDraggingThis = dragging == p;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (isSel) {
          _mod((piece) => piece.rotate(), isRotation: true);
        } else {
          setState(() => sel = p);
          _haptics.tickNudge();
        }
      },
      onVerticalDragStart: (d) => setState(() {
        sel = p;
        dragging = p;
        dragPos = d.globalPosition;
        _haptics.tickNudge();
      }),
      onVerticalDragUpdate: (d) => setState(() => dragPos = d.globalPosition),
      onVerticalDragEnd: (_) => _drop(t),
      onVerticalDragCancel: () => setState(() {
        dragging = null;
        dragPos = null;
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSel ? const Color(0xFFFFD166) : borderCol,
            width: isSel ? 2 : 1,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    '${p.isMirrorLinked ? "🪞" : p.isGroupRotor ? "⚙️" : ""}${p.displayName}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 8.5, color: textColor, fontWeight: FontWeight.bold),
                  ),
                ),
                Text(
                  '${p.area}p',
                  style: TextStyle(fontSize: 8.5, color: subTextColor, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            Expanded(
              child: Center(
                child: isDraggingThis
                    ? const SizedBox()
                    : FittedBox(
                        fit: BoxFit.contain,
                        child: Padding(
                          padding: const EdgeInsets.all(2.0),
                          child: PieceView(p, 16.0),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- painting

class PieceView extends StatelessWidget {
  final BridgePiece piece;
  final double cell;
  const PieceView(this.piece, this.cell, {super.key});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(piece.w * cell, piece.h * cell),
      painter: _PiecePainter(piece, kColors[piece.color % kColors.length], cell),
    );
  }
}

class _PiecePainter extends CustomPainter {
  final BridgePiece piece;
  final Color color;
  final double cell;
  _PiecePainter(this.piece, this.color, this.cell);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (final (x, y) in piece.relativeTiles) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x * cell + 1, y * cell + 1, cell - 2, cell - 2),
          Radius.circular(cell * 0.18),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PiecePainter old) =>
      old.piece.relativeTiles != piece.relativeTiles || old.color != color || old.cell != cell;
}

class BoardPainter extends CustomPainter {
  final Level lv;
  final double t;
  final Map<int, int> filled;
  final ValueNotifier<double> distNotifier;
  final Offset Function(double) posForDist;
  final (int, int, BridgePiece)? ghost;
  final bool ghostOk;
  final bool isWarmingUp;
  final bool isLight;
  final double speedMultiplier;

  BoardPainter({
    required this.lv,
    required this.t,
    required this.filled,
    required this.distNotifier,
    required this.posForDist,
    required this.ghost,
    required this.ghostOk,
    required this.isWarmingUp,
    required this.isLight,
    this.speedMultiplier = 1.0,
  }) : super(repaint: distNotifier);

  @override
  void paint(Canvas canvas, Size size) {
    final nCols = lv.nCols;
    final nRows = lv.nRows;

    final wallCol = isLight ? const Color(0xFFD5DCEB) : const Color(0xFF2B3047);
    final pitCol = isLight ? const Color(0xFF1E2235) : const Color(0xFF05060A);
    final routeCol = isLight ? const Color(0xFFB5E8DC) : const Color(0xFF1D5C52);
    final floorCol = isLight ? const Color(0xFFEDF1F8) : const Color(0xFF181B26);

    for (var y = 0; y < nRows; y++) {
      for (var x = 0; x < nCols; x++) {
        final i = y * nCols + x;
        final rr = RRect.fromRectAndRadius(
          Rect.fromLTWH(x * t + 0.5, y * t + 0.5, t - 1, t - 1),
          Radius.circular(t * 0.15),
        );
        final isGap = lv.gapTiles.contains(i);
        final isFilled = filled.containsKey(i);
        final gate = lv.gateByTile[i];

        Color c;
        if (!lv.floor[i]) {
          c = wallCol;
        } else if (isFilled) {
          c = kColors[filled[i]! % kColors.length];
        } else if (isGap) {
          c = pitCol;
        } else if (gate != null && !gate.unlocked) {
          c = const Color(0xFF00B4D8).withValues(alpha: 0.72);
        } else if (lv.onRoute.contains(i)) {
          c = routeCol;
        } else {
          c = floorCol;
        }
        canvas.drawRRect(rr, Paint()..color = c);
        if (isGap && !isFilled) {
          canvas.drawRRect(
            rr,
            Paint()
              ..color = const Color(0xFFEF5B5B)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1,
          );
        } else if (gate != null && !gate.unlocked) {
          canvas.drawRRect(
            rr,
            Paint()
              ..color = const Color(0xFFFFD166)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.4,
          );
        }
      }
    }

    // Glowing center line along the whole route
    final line = Path();
    for (var k = 0; k < lv.path.length; k++) {
      final (x, y) = lv.path[k];
      final o = Offset((3 * x + 2) * t, (3 * y + 2) * t);
      if (k == 0) {
        line.moveTo(o.dx, o.dy);
      } else {
        line.lineTo(o.dx, o.dy);
      }
    }
    canvas.drawPath(
      line,
      Paint()
        ..color = (isLight ? const Color(0xFF00A896) : const Color(0xFF5CF2D6)).withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = t * 0.45
        ..strokeJoin = StrokeJoin.round,
    );

    // Gems along the route
    for (final gIdx in lv.gemTiles) {
      if (lv.collectedGems.contains(gIdx)) continue;
      final gx = (gIdx % nCols + 0.5) * t;
      final gy = (gIdx ~/ nCols + 0.5) * t;
      canvas.drawCircle(Offset(gx, gy), t * 0.35, Paint()..color = const Color(0xFFFFD166));
    }

    // Exit marker
    final (ex, ey) = lv.path.last;
    canvas.drawCircle(
      Offset((3 * ex + 2) * t, (3 * ey + 2) * t),
      t * 0.9,
      Paint()..color = const Color(0xFF4CC38A).withValues(alpha: 0.72),
    );

    // Highlight gap perimeters
    for (final g in lv.gaps) {
      if (!g.done) {
        final strokePaint = Paint()
          ..color = g.isBigPit ? const Color(0xFFFFD166) : const Color(0xFFEF5B5B)
          ..style = PaintingStyle.stroke
          ..strokeWidth = g.isBigPit ? 2.0 : 1.2;

        for (final tileIdx in g.tiles) {
          if (!g.filledTiles.contains(tileIdx)) {
            final tx = tileIdx % nCols;
            final ty = tileIdx ~/ nCols;
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTWH(tx * t + 0.5, ty * t + 0.5, t - 1, t - 1),
                Radius.circular(t * 0.15),
              ),
              strokePaint,
            );
          }
        }
      }
    }

    // Embedded In-Route 3x3 Sushi Clear-All Grids
    for (final gate in lv.sushiGates) {
      final chamberRect = Rect.fromLTWH(
        gate.topLeftX * t,
        gate.topLeftY * t,
        6 * t,
        6 * t,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(chamberRect, Radius.circular(t * 0.35)),
        Paint()
          ..color = (gate.unlocked ? const Color(0xFF06D6A0) : const Color(0xFF00B4D8))
              .withValues(alpha: gate.unlocked ? 0.14 : 0.18),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(chamberRect, Radius.circular(t * 0.35)),
        Paint()
          ..color = gate.unlocked ? const Color(0xFF06D6A0) : const Color(0xFF00B4D8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );

      for (int cellR = 0; cellR < kMiniSushiGrid; cellR++) {
        for (int cellC = 0; cellC < kMiniSushiGrid; cellC++) {
          final tile = gate.puzzleBoard[cellR * kMiniSushiGrid + cellC];
          final cellRect = Rect.fromLTWH(
            (gate.topLeftX + cellC * 2) * t + 2,
            (gate.topLeftY + cellR * 2) * t + 2,
            2 * t - 4,
            2 * t - 4,
          );
          final cellRR = RRect.fromRectAndRadius(cellRect, Radius.circular(t * 0.28));
          if (tile == null) {
            canvas.drawRRect(
              cellRR,
              Paint()..color = const Color(0xFF06D6A0).withValues(alpha: 0.18),
            );
            continue;
          }

          final baseCol = kMiniSushiPalette[tile.color % kMiniSushiPalette.length];
          canvas.drawRRect(cellRR, Paint()..color = baseCol);
          canvas.drawRRect(
            cellRR,
            Paint()
              ..color = Colors.white.withValues(alpha: 0.72)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2,
          );

          // Draw rail orientation stripe (══ horizontal or ║║ vertical)
          final railRect = tile.isHorizontal
              ? Rect.fromLTWH(
                  cellRect.left + 2,
                  cellRect.center.dy - cellRect.height * 0.18,
                  cellRect.width - 4,
                  cellRect.height * 0.36,
                )
              : Rect.fromLTWH(
                  cellRect.center.dx - cellRect.width * 0.18,
                  cellRect.top + 2,
                  cellRect.width * 0.36,
                  cellRect.height - 4,
                );
          canvas.drawRect(railRect, Paint()..color = Colors.black.withValues(alpha: 0.30));
          canvas.drawRect(
            railRect,
            Paint()
              ..color = Colors.white.withValues(alpha: 0.78)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.0,
          );

          final emoji = kMiniSushiEmojis[tile.color % kMiniSushiEmojis.length];
          final tp = TextPainter(
            text: TextSpan(text: emoji, style: TextStyle(fontSize: t * 0.72)),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(
            canvas,
            Offset(
              cellRect.center.dx - tp.width / 2,
              cellRect.center.dy - tp.height / 2,
            ),
          );
        }
      }
    }

    // Ghost of polyomino piece being dragged
    final gh = ghost;
    if (gh != null) {
      final (c, r, gp) = gh;
      final paint = Paint()
        ..color = (ghostOk ? const Color(0xFF5CF2D6) : const Color(0xFFEF5B5B)).withValues(alpha: 0.55);
      for (final (px, py) in gp.relativeTiles) {
        final cx = c + px, cy = r + py;
        if (cx < 0 || cy < 0 || cx >= nCols || cy >= nRows) continue;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(cx * t + 1, cy * t + 1, t - 2, t - 2),
            Radius.circular(t * 0.15),
          ),
          paint,
        );
      }
    }

    // Runner with glowing aura
    final runner = posForDist(distNotifier.value);
    final runnerPos = Offset(runner.dx * t, runner.dy * t);
    if (speedMultiplier > 1.0) {
      canvas.drawCircle(
        runnerPos,
        t * (0.8 + speedMultiplier * 0.08),
        Paint()..color = const Color(0xFFFFD166).withValues(alpha: 0.35),
      );
    }
    if (isWarmingUp) {
      canvas.drawCircle(
        runnerPos,
        t * 1.1,
        Paint()..color = kRunner.withValues(alpha: 0.35),
      );
    }
    canvas.drawCircle(runnerPos, t * 0.72, Paint()..color = kRunner);
  }

  @override
  bool shouldRepaint(covariant BoardPainter old) => true;
}
