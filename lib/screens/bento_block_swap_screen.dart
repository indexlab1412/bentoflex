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

const int kMacroGrid = 8;

const List<Color> kMacroPalette = <Color>[
  Color(0xFFEF5B5B), // 0: Strawberry
  Color(0xFFF2A93B), // 1: Honey
  Color(0xFF4CC38A), // 2: Matcha
  Color(0xFF4DA3FF), // 3: Berry Blue
  Color(0xFFB07CFF), // 4: Lavender
];

const List<String> kMacroEmojis = <String>['🍓', '🍯', '🍵', '🫐', '🍇'];

enum MacroPhysicsMode { endlessGravity, fixedLayout }

class MacroDims {
  final int w;
  final int h;
  const MacroDims(this.w, this.h);

  @override
  bool operator ==(Object other) => other is MacroDims && other.w == w && other.h == h;

  @override
  int get hashCode => Object.hash(w, h);
}

class MacroBlock {
  final int id;
  int r;
  int c;
  int w;
  int h;
  int color;
  bool isBonus;
  bool isFrozen;
  int? bombFuse;
  bool isPopping;
  bool isShockwaved;
  bool isFusing;
  bool hasSingleRotated;
  bool isMirrorLinked;
  bool isGroupRotor;

  MacroBlock({
    required this.id,
    required this.r,
    required this.c,
    required this.w,
    required this.h,
    required this.color,
    this.isBonus = false,
    this.isFrozen = false,
    this.bombFuse,
    this.isPopping = false,
    this.isShockwaved = false,
    this.isFusing = false,
    this.hasSingleRotated = false,
    this.isMirrorLinked = false,
    this.isGroupRotor = false,
  });

  int get area => w * h;

  bool get isSquare2x2 => w == 2 && h == 2;
  bool get isBar4 => (w == 4 && h == 1) || (w == 1 && h == 4);
  bool get isDuo2 => (w == 2 && h == 1) || (w == 1 && h == 2);
  bool get isUnit1 => w == 1 && h == 1;

  String get shapeLabel => '$w×$h';

  MacroBlock copy() => MacroBlock(
        id: id,
        r: r,
        c: c,
        w: w,
        h: h,
        color: color,
        isBonus: isBonus,
        isFrozen: isFrozen,
        bombFuse: bombFuse,
        isPopping: isPopping,
        isShockwaved: isShockwaved,
        isFusing: isFusing,
        hasSingleRotated: hasSingleRotated,
        isMirrorLinked: isMirrorLinked,
        isGroupRotor: isGroupRotor,
      );
}

class _MacroSnapshot {
  final List<MacroBlock> blocks;
  final int score;
  final int cascades;
  final int nextId;
  final QuadrantBlackoutState? blackoutState;

  _MacroSnapshot({
    required this.blocks,
    required this.score,
    required this.cascades,
    required this.nextId,
    this.blackoutState,
  });
}

/// Pure, O(N) bounds-checked deterministic engine for Full-Grid Bento Block Swap.
/// Every cell (64/64) is occupied by single-color 1x1, 2x1/1x2, 4x1/1x4, or 2x2 blocks.
class MacroBentoEngine {
  static int idx(int r, int c) => r * kMacroGrid + c;

  static bool inBounds(int r, int c) =>
      r >= 0 && r < kMacroGrid && c >= 0 && c < kMacroGrid;

  static List<int?> buildOccupancy(List<MacroBlock> blocks, {Set<int> ignoreIds = const {}}) {
    final grid = List<int?>.filled(kMacroGrid * kMacroGrid, null);
    for (final b in blocks) {
      if (ignoreIds.contains(b.id)) continue;
      for (int dr = 0; dr < b.h; dr++) {
        for (int dc = 0; dc < b.w; dc++) {
          final rr = b.r + dr;
          final cc = b.c + dc;
          if (inBounds(rr, cc)) {
            grid[idx(rr, cc)] = b.id;
          }
        }
      }
    }
    return grid;
  }

  static bool canFit(List<int?> grid, int r, int c, int w, int h) {
    if (r < 0 || c < 0 || r + h > kMacroGrid || c + w > kMacroGrid) return false;
    for (int dr = 0; dr < h; dr++) {
      for (int dc = 0; dc < w; dc++) {
        if (grid[idx(r + dr, c + dc)] != null) return false;
      }
    }
    return true;
  }

  static Set<int> _footprintCells(int r, int c, int w, int h) {
    final cells = <int>{};
    for (int dr = 0; dr < h; dr++) {
      for (int dc = 0; dc < w; dc++) {
        if (inBounds(r + dr, c + dc)) {
          cells.add(idx(r + dr, c + dc));
        }
      }
    }
    return cells;
  }

  /// Replaces a block's footprint on the board with a new footprint (targetR, targetC, targetW, targetH).
  /// Any cells newly covered are cleanly displaced into the exact cells vacated by the block,
  /// preserving 100% full-grid occupancy (64/64) and slicing partially-overlapped neighbors into 1x1s.
  static int _applyLocalCellExchange(
    List<MacroBlock> blocks,
    MacroBlock target,
    int targetR,
    int targetC,
    int targetW,
    int targetH,
    int nextId,
  ) {
    final oldCells = _footprintCells(target.r, target.c, target.w, target.h);
    final newCells = _footprintCells(targetR, targetC, targetW, targetH);

    final vacated = oldCells.difference(newCells).toList()..sort();
    final displaced = newCells.difference(oldCells).toList()..sort();

    // Map every cell currently on the board to its color and owning block
    final ownerGrid = List<MacroBlock?>.filled(kMacroGrid * kMacroGrid, null);
    for (final b in blocks) {
      for (int dr = 0; dr < b.h; dr++) {
        for (int dc = 0; dc < b.w; dc++) {
          final rr = b.r + dr;
          final cc = b.c + dc;
          if (inBounds(rr, cc)) {
            ownerGrid[idx(rr, cc)] = b;
          }
        }
      }
    }

    // Collect colors of displaced cells & identify partially-overlapped neighbor blocks
    final displacedColors = <int>[];
    final affectedNeighbors = <MacroBlock>{};
    for (final cell in displaced) {
      final owner = ownerGrid[cell];
      displacedColors.add(owner?.color ?? 0);
      if (owner != null && owner.id != target.id) {
        affectedNeighbors.add(owner);
      }
    }

    // Remove affected multi-cell neighbors and re-emit their non-overlapped cells as 1x1s
    // (or 2x1 if a 2x2 lost 2 cells cleanly) so no cells are lost or overlapping.
    for (final nb in affectedNeighbors) {
      blocks.removeWhere((b) => b.id == nb.id);
      for (int dr = 0; dr < nb.h; dr++) {
        for (int dc = 0; dc < nb.w; dc++) {
          final cell = idx(nb.r + dr, nb.c + dc);
          if (!newCells.contains(cell)) {
            blocks.add(
              MacroBlock(
                id: nextId++,
                r: nb.r + dr,
                c: nb.c + dc,
                w: 1,
                h: 1,
                color: nb.color,
              ),
            );
          }
        }
      }
    }

    // Update target block to its exact new footprint
    target.r = targetR;
    target.c = targetC;
    target.w = targetW;
    target.h = targetH;

    // Place the exact displaced colors into the exact vacated cells (1-to-1 exchange)
    for (int i = 0; i < vacated.length && i < displacedColors.length; i++) {
      final cell = vacated[i];
      blocks.add(
        MacroBlock(
          id: nextId++,
          r: cell ~/ kMacroGrid,
          c: cell % kMacroGrid,
          w: 1,
          h: 1,
          color: displacedColors[i],
        ),
      );
    }

    return nextId;
  }

  /// Moves a block exactly 1 cell in direction (dr, dc). Returns updated nextId, or null if out-of-bounds.
  static int? tryMoveDirection(
    List<MacroBlock> blocks,
    int blockId,
    int dr,
    int dc,
    int nextId,
  ) {
    final idxBlock = blocks.indexWhere((b) => b.id == blockId);
    if (idxBlock < 0) return null;
    final b = blocks[idxBlock];
    final nr = b.r + dr;
    final nc = b.c + dc;
    if (nr < 0 || nc < 0 || nr + b.h > kMacroGrid || nc + b.w > kMacroGrid) {
      return null;
    }
    return _applyLocalCellExchange(blocks, b, nr, nc, b.w, b.h, nextId);
  }

  /// Computes the exact target footprint (r, c, w, h) for rotating a block 90° CW.
  static (int r, int c, int w, int h)? previewRotateFootprint(MacroBlock b) {
    if (b.isDuo2) {
      final newW = b.h;
      final newH = b.w;
      final nr = b.r.clamp(0, kMacroGrid - newH);
      final nc = b.c.clamp(0, kMacroGrid - newW);
      return (nr, nc, newW, newH);
    }
    if (b.isBar4) {
      final newW = b.h;
      final newH = b.w;
      // Pivot around center of the bar, clamped cleanly inside 8x8
      final centerR = b.r + (b.h - 1) / 2.0;
      final centerC = b.c + (b.w - 1) / 2.0;
      final nr = (centerR - (newH - 1) / 2.0).round().clamp(0, kMacroGrid - newH);
      final nc = (centerC - (newW - 1) / 2.0).round().clamp(0, kMacroGrid - newW);
      return (nr, nc, newW, newH);
    }
    return (b.r, b.c, b.w, b.h);
  }

  /// Rotates a block deterministically:
  /// - 2x1 <-> 1x2 pivots in place
  /// - 4x1 <-> 1x4 pivots around its center
  /// - 2x2 Gear-Spins the perimeter ring of cells around it 1 step clockwise!
  /// - 1x1 Gear-Spins its 4 orthogonal neighbors clockwise!
  static int? tryRotate(
    List<MacroBlock> blocks,
    int blockId,
    int nextId, {
    bool enforceSingleRotation = false,
    bool enableMirror = false,
    bool enableGroup = false,
  }) {
    final idxBlock = blocks.indexWhere((b) => b.id == blockId);
    if (idxBlock < 0) return null;
    final b = blocks[idxBlock];
    if (enforceSingleRotation && (b.hasSingleRotated || b.isFrozen)) return null;

    final wasMirror = b.isMirrorLinked;
    final wasGroup = b.isGroupRotor;
    final oldCenterR = b.r + b.h ~/ 2;
    final oldCenterC = b.c + b.w ~/ 2;

    int? updatedId;
    if (b.isDuo2 || b.isBar4) {
      final preview = previewRotateFootprint(b);
      if (preview == null) return null;
      updatedId = _applyLocalCellExchange(
        blocks,
        b,
        preview.$1,
        preview.$2,
        preview.$3,
        preview.$4,
        nextId,
      );
      if (enforceSingleRotation) b.hasSingleRotated = true;
    } else {
      updatedId = _rotateRingAroundBlock(blocks, b, nextId);
      if (updatedId == null) return null;
      if (enforceSingleRotation) b.hasSingleRotated = true;
    }

    // Apply Mirror-Link Rotation: rotates the symmetric opposite block on the 8x8 board
    if (enableMirror && wasMirror) {
      final mirrorR = kMacroGrid - 1 - oldCenterR;
      final mirrorC = kMacroGrid - 1 - oldCenterC;
      final grid = buildOccupancy(blocks);
      final mId = inBounds(mirrorR, mirrorC) ? grid[idx(mirrorR, mirrorC)] : null;
      if (mId != null && mId != b.id) {
        final mbIdx = blocks.indexWhere((x) => x.id == mId);
        if (mbIdx >= 0) {
          final mb = blocks[mbIdx];
          if (mb.isDuo2 || mb.isBar4) {
            final mp = previewRotateFootprint(mb);
            if (mp != null) {
              updatedId = _applyLocalCellExchange(blocks, mb, mp.$1, mp.$2, mp.$3, mp.$4, updatedId);
            }
          }
          mb.isShockwaved = true;
        }
      }
    }

    // Apply Group Rotation: rotates orthogonal neighboring multi-cell blocks
    if (enableGroup && wasGroup) {
      final grid = buildOccupancy(blocks);
      final neighborIds = <int>{};
      const dirs = [[-1, 0], [1, 0], [0, -1], [0, 1]];
      for (int dr = 0; dr < b.h; dr++) {
        for (int dc = 0; dc < b.w; dc++) {
          for (final d in dirs) {
            final nr = b.r + dr + d[0];
            final nc = b.c + dc + d[1];
            if (!inBounds(nr, nc)) continue;
            final nId = grid[idx(nr, nc)];
            if (nId != null && nId != b.id) neighborIds.add(nId);
          }
        }
      }
      for (final nId in neighborIds) {
        final nbIdx = blocks.indexWhere((x) => x.id == nId);
        if (nbIdx < 0) continue;
        final nb = blocks[nbIdx];
        if (nb.isDuo2 || nb.isBar4) {
          final np = previewRotateFootprint(nb);
          if (np != null) {
            updatedId = _applyLocalCellExchange(blocks, nb, np.$1, np.$2, np.$3, np.$4, updatedId!);
          }
        }
        nb.isShockwaved = true;
      }
    }

    return updatedId;
  }

  static int? _rotateRingAroundBlock(List<MacroBlock> blocks, MacroBlock b, int nextId) {

    // 2x2 or 1x1 Gear Spin: rotates surrounding perimeter cells 1 step clockwise!
    final ringCoords = <(int, int)>[];
    if (b.isSquare2x2) {
      // Top edge (left -> right)
      for (int c = b.c; c < b.c + 2; c++) {
        if (inBounds(b.r - 1, c)) ringCoords.add((b.r - 1, c));
      }
      // Right edge (top -> bottom)
      for (int r = b.r; r < b.r + 2; r++) {
        if (inBounds(r, b.c + 2)) ringCoords.add((r, b.c + 2));
      }
      // Bottom edge (right -> left)
      for (int c = b.c + 1; c >= b.c; c--) {
        if (inBounds(b.r + 2, c)) ringCoords.add((b.r + 2, c));
      }
      // Left edge (bottom -> top)
      for (int r = b.r + 1; r >= b.r; r--) {
        if (inBounds(r, b.c - 1)) ringCoords.add((r, b.c - 1));
      }
    } else {
      // 1x1: 4 orthogonal neighbors clockwise (Up, Right, Down, Left)
      const dirs = [
        [-1, 0],
        [0, 1],
        [1, 0],
        [0, -1],
      ];
      for (final d in dirs) {
        final rr = b.r + d[0];
        final cc = b.c + d[1];
        if (inBounds(rr, cc)) ringCoords.add((rr, cc));
      }
    }

    if (ringCoords.length < 2) return null;

    final ownerGrid = List<MacroBlock?>.filled(kMacroGrid * kMacroGrid, null);
    for (final blk in blocks) {
      for (int dr = 0; dr < blk.h; dr++) {
        for (int dc = 0; dc < blk.w; dc++) {
          final rr = blk.r + dr;
          final cc = blk.c + dc;
          if (inBounds(rr, cc)) {
            ownerGrid[idx(rr, cc)] = blk;
          }
        }
      }
    }

    final ringSet = {for (final p in ringCoords) idx(p.$1, p.$2)};
    final oldColors = <int>[
      for (final p in ringCoords) ownerGrid[idx(p.$1, p.$2)]?.color ?? 0,
    ];

    // Slice any multi-cell block touching the ring so every ring cell rotates cleanly 1 step CW
    final affected = <MacroBlock>{};
    for (final p in ringCoords) {
      final owner = ownerGrid[idx(p.$1, p.$2)];
      if (owner != null && owner.id != b.id) {
        affected.add(owner);
      }
    }

    for (final nb in affected) {
      blocks.removeWhere((x) => x.id == nb.id);
      for (int dr = 0; dr < nb.h; dr++) {
        for (int dc = 0; dc < nb.w; dc++) {
          final rr = nb.r + dr;
          final cc = nb.c + dc;
          if (!ringSet.contains(idx(rr, cc))) {
            blocks.add(MacroBlock(id: nextId++, r: rr, c: cc, w: 1, h: 1, color: nb.color));
          }
        }
      }
    }

    // Emit rotated ring cells shifted +1 CW
    for (int i = 0; i < ringCoords.length; i++) {
      final dest = ringCoords[(i + 1) % ringCoords.length];
      blocks.add(
        MacroBlock(
          id: nextId++,
          r: dest.$1,
          c: dest.$2,
          w: 1,
          h: 1,
          color: oldColors[i],
          isShockwaved: true,
        ),
      );
    }

    return nextId;
  }

  /// Computes the exact target footprint (r, c, w, h) for Morphing a block:
  /// - 4x1 / 1x4 <-> 2x2
  /// - 2x1 / 1x2 -> splits into two 1x1s (keeps same footprint)
  static (int r, int c, int w, int h)? previewMorphFootprint(MacroBlock b) {
    if (b.isBar4) {
      final nr = b.r.clamp(0, kMacroGrid - 2);
      final nc = b.c.clamp(0, kMacroGrid - 2);
      return (nr, nc, 2, 2);
    }
    if (b.isSquare2x2) {
      // Stretch to 4x1 horizontally (or 1x4 if near right wall and fits vertically)
      final nc = b.c.clamp(0, kMacroGrid - 4);
      return (b.r, nc, 4, 1);
    }
    return (b.r, b.c, b.w, b.h);
  }

  /// Morphs a block and affects pieces around it:
  /// - 4x1 <-> 2x2: Reshapes footprint deterministically AND converts 1 adjacent non-matching 1x1
  ///   neighbor to the morphed block's color + shockwaves orthogonal neighbors!
  /// - 2x1 / 1x2: Splits into two 1x1s and shockwaves neighbors.
  /// - 1x1: Copies the color of its top/left/right/bottom neighbor (or cycles +1) to help bridge matches!
  static int? tryMorph(List<MacroBlock> blocks, int blockId, int nextId) {
    final idxBlock = blocks.indexWhere((b) => b.id == blockId);
    if (idxBlock < 0) return null;
    final b = blocks[idxBlock];

    if (b.isBar4 || b.isSquare2x2) {
      final preview = previewMorphFootprint(b)!;
      nextId = _applyLocalCellExchange(
        blocks,
        b,
        preview.$1,
        preview.$2,
        preview.$3,
        preview.$4,
        nextId,
      );

      // Neighbor Ripple: shockwave orthogonal neighbors & align 1 adjacent 1x1 to help form a match!
      final grid = buildOccupancy(blocks);
      final targetCells = _footprintCells(b.r, b.c, b.w, b.h);
      const dirs = [
        [-1, 0],
        [1, 0],
        [0, -1],
        [0, 1],
      ];
      final neighborIds = <int>{};
      for (final cell in targetCells) {
        final cr = cell ~/ kMacroGrid;
        final cc = cell % kMacroGrid;
        for (final d in dirs) {
          final nr = cr + d[0];
          final nc = cc + d[1];
          if (!inBounds(nr, nc)) continue;
          final nId = grid[idx(nr, nc)];
          if (nId != null && nId != b.id) {
            neighborIds.add(nId);
          }
        }
      }

      bool convertedOne = false;
      for (final nb in blocks) {
        if (neighborIds.contains(nb.id)) {
          nb.isShockwaved = true;
          if (!convertedOne && nb.isUnit1 && nb.color != b.color) {
            nb.color = b.color;
            convertedOne = true;
          }
        }
      }
      return nextId;
    }

    if (b.isDuo2) {
      // Split 2x1 / 1x2 into two 1x1 blocks
      blocks.removeWhere((x) => x.id == b.id);
      for (int dr = 0; dr < b.h; dr++) {
        for (int dc = 0; dc < b.w; dc++) {
          blocks.add(
            MacroBlock(
              id: nextId++,
              r: b.r + dr,
              c: b.c + dc,
              w: 1,
              h: 1,
              color: b.color,
              isShockwaved: true,
            ),
          );
        }
      }
      return nextId;
    }

    // 1x1 Morph: shifts color +1 mod palette and shockwaves orthogonal 1x1s
    b.color = (b.color + 1) % kMacroPalette.length;
    b.isShockwaved = true;
    return nextId;
  }

  /// Checks if any two touching 1x1 blocks share the same color (would auto-fuse).
  static bool hasTouchingSameColorUnits(List<MacroBlock> blocks) {
    final grid = buildOccupancy(blocks);
    final byId = {for (final b in blocks) b.id: b};
    for (final b in blocks) {
      if (!b.isUnit1) continue;
      if (inBounds(b.r, b.c + 1)) {
        final rId = grid[idx(b.r, b.c + 1)];
        final rb = rId != null ? byId[rId] : null;
        if (rb != null && rb.id != b.id && rb.isUnit1 && rb.color == b.color) {
          return true;
        }
      }
      if (inBounds(b.r + 1, b.c)) {
        final dId = grid[idx(b.r + 1, b.c)];
        final db = dId != null ? byId[dId] : null;
        if (db != null && db.id != b.id && db.isUnit1 && db.color == b.color) {
          return true;
        }
      }
    }
    return false;
  }

  /// Auto-fuses touching pairs of same-color 1x1 blocks into 2x1 / 1x2 blocks.
  /// Returns number of fusions performed.
  static int fuseTouchingUnits(List<MacroBlock> blocks, int Function() allocId) {
    int fusions = 0;
    bool changed = true;
    while (changed) {
      changed = false;
      final grid = buildOccupancy(blocks);
      final byId = {for (final b in blocks) b.id: b};

      for (final b in List<MacroBlock>.from(blocks)) {
        if (!b.isUnit1 || !byId.containsKey(b.id)) continue;

        // Check right (1x1 + 1x1 -> 2x1) then down (1x1 + 1x1 -> 1x2)
        MacroBlock? partner;
        int nw = 1, nh = 1;
        if (inBounds(b.r, b.c + 1)) {
          final rId = grid[idx(b.r, b.c + 1)];
          final rb = rId != null ? byId[rId] : null;
          if (rb != null && rb.isUnit1 && rb.color == b.color) {
            partner = rb;
            nw = 2;
            nh = 1;
          }
        }
        if (partner == null && inBounds(b.r + 1, b.c)) {
          final dId = grid[idx(b.r + 1, b.c)];
          final db = dId != null ? byId[dId] : null;
          if (db != null && db.isUnit1 && db.color == b.color) {
            partner = db;
            nw = 1;
            nh = 2;
          }
        }

        if (partner != null) {
          blocks.removeWhere((x) => x.id == b.id || x.id == partner!.id);
          blocks.add(
            MacroBlock(
              id: allocId(),
              r: b.r,
              c: b.c,
              w: nw,
              h: nh,
              color: b.color,
              isFusing: true,
            ),
          );
          fusions++;
          changed = true;
          break;
        }
      }
    }
    return fusions;
  }

  /// Finds all connected same-color groups across >= 2 distinct blocks with combined area >= 4.
  static Set<int> findColorMatchIds(List<MacroBlock> blocks) {
    final grid = buildOccupancy(blocks);
    final byId = {for (final b in blocks) b.id: b};
    final adj = <int, Set<int>>{for (final b in blocks) b.id: <int>{}};

    for (int r = 0; r < kMacroGrid; r++) {
      for (int c = 0; c < kMacroGrid; c++) {
        final id = grid[idx(r, c)];
        if (id == null) continue;
        final color = byId[id]!.color;
        if (c + 1 < kMacroGrid) {
          final rightId = grid[idx(r, c + 1)];
          if (rightId != null && rightId != id && byId[rightId]!.color == color) {
            adj[id]!.add(rightId);
            adj[rightId]!.add(id);
          }
        }
        if (r + 1 < kMacroGrid) {
          final downId = grid[idx(r + 1, c)];
          if (downId != null && downId != id && byId[downId]!.color == color) {
            adj[id]!.add(downId);
            adj[downId]!.add(id);
          }
        }
      }
    }

    final visited = <int>{};
    final matched = <int>{};

    for (final b in blocks) {
      if (visited.contains(b.id)) continue;
      final component = <int>[];
      final queue = <int>[b.id];
      visited.add(b.id);
      int totalArea = 0;

      while (queue.isNotEmpty) {
        final cur = queue.removeLast();
        component.add(cur);
        totalArea += byId[cur]!.area;
        for (final nb in adj[cur]!) {
          if (visited.add(nb)) {
            queue.add(nb);
          }
        }
      }

      if (component.length >= 2 && totalArea >= 4) {
        matched.addAll(component);
      }
    }
    return matched;
  }

  /// Settles remaining blocks downward without overlapping.
  static void applyGravityPack(List<MacroBlock> blocks) {
    blocks.sort((a, b) => (b.r + b.h).compareTo(a.r + a.h));
    bool moved = true;
    while (moved) {
      moved = false;
      for (final b in blocks) {
        final grid = buildOccupancy(blocks, ignoreIds: {b.id});
        while (canFit(grid, b.r + 1, b.c, b.w, b.h)) {
          b.r += 1;
          moved = true;
        }
      }
    }
  }

  /// Packs every remaining empty cell on the 8x8 board with canonical 2x2, 4x1/1x4, 2x1/1x2, and 1x1 blocks
  /// so occupancy is 100% (64/64 cells) and new spawns avoid immediate auto-matches.
  static int fillFullGrid(
    List<MacroBlock> blocks,
    Random rng,
    int nextId, {
    bool guardMatches = true,
  }) {
    final grid = buildOccupancy(blocks);
    final shapes = <MacroDims>[
      const MacroDims(2, 2),
      const MacroDims(4, 1),
      const MacroDims(1, 4),
      const MacroDims(2, 1),
      const MacroDims(1, 2),
    ];

    // Place larger canonical shapes into available gaps first
    for (int r = 0; r < kMacroGrid; r++) {
      for (int c = 0; c < kMacroGrid; c++) {
        if (grid[idx(r, c)] != null) continue;
        final candidates = List<MacroDims>.from(shapes)..shuffle(rng);
        for (final sh in candidates) {
          // Bias toward 1x1/2x1 when board is mostly full so variety stays rich
          if (sh.w * sh.h == 4 && rng.nextDouble() < 0.45) continue;
          if (canFit(grid, r, c, sh.w, sh.h)) {
            final color = _pickSafeColor(blocks, grid, r, c, sh.w, sh.h, rng, guardMatches);
            final blk = MacroBlock(
              id: nextId++,
              r: r,
              c: c,
              w: sh.w,
              h: sh.h,
              color: color,
            );
            blocks.add(blk);
            for (int dr = 0; dr < sh.h; dr++) {
              for (int dc = 0; dc < sh.w; dc++) {
                grid[idx(r + dr, c + dc)] = blk.id;
              }
            }
            break;
          }
        }
      }
    }

    // Guarantee 100% occupancy: fill every single remaining empty cell with 1x1 blocks
    for (int r = 0; r < kMacroGrid; r++) {
      for (int c = 0; c < kMacroGrid; c++) {
        if (grid[idx(r, c)] != null) continue;
        final color = _pickSafeColor(blocks, grid, r, c, 1, 1, rng, guardMatches);
        final blk = MacroBlock(
          id: nextId++,
          r: r,
          c: c,
          w: 1,
          h: 1,
          color: color,
        );
        blocks.add(blk);
        grid[idx(r, c)] = blk.id;
      }
    }

    return nextId;
  }

  static int _pickSafeColor(
    List<MacroBlock> blocks,
    List<int?> grid,
    int r,
    int c,
    int w,
    int h,
    Random rng,
    bool guardMatches,
  ) {
    final start = rng.nextInt(kMacroPalette.length);
    if (!guardMatches) return start;

    final forbidden = <int>{};
    final byId = {for (final b in blocks) b.id: b};
    for (int dr = 0; dr < h; dr++) {
      for (int dc = 0; dc < w; dc++) {
        final rr = r + dr;
        final cc = c + dc;
        const dirs = [
          [-1, 0],
          [1, 0],
          [0, -1],
          [0, 1],
        ];
        for (final d in dirs) {
          final nr = rr + d[0];
          final nc = cc + d[1];
          if (!inBounds(nr, nc)) continue;
          final nId = grid[idx(nr, nc)];
          if (nId != null && byId.containsKey(nId)) {
            forbidden.add(byId[nId]!.color);
          }
        }
      }
    }

    for (int offset = 0; offset < kMacroPalette.length; offset++) {
      final cand = (start + offset) % kMacroPalette.length;
      if (!forbidden.contains(cand)) return cand;
    }
    return start;
  }
}

class BentoBlockSwapScreen extends StatefulWidget {
  final MacroPhysicsMode initialMode;

  const BentoBlockSwapScreen({
    super.key,
    this.initialMode = MacroPhysicsMode.endlessGravity,
  });

  @override
  State<BentoBlockSwapScreen> createState() => _BentoBlockSwapScreenState();
}

class _BentoBlockSwapScreenState extends State<BentoBlockSwapScreen> {
  final StorageManager _storage = StorageManager();
  final AudioManager _audio = AudioManager();
  final HapticsManager _haptics = HapticsManager();
  final Random _rng = Random();

  late MacroPhysicsMode _mode;
  List<MacroBlock> _blocks = [];
  int _nextId = 1;

  int _score = 0;
  int _bestScore = 0;
  int _cascades = 0;
  int? _selectedId;
  bool _isResolving = false;
  bool _isPaused = false;

  Offset? _panStartLocal;
  int? _panBlockId;

  String _toastText = 'Swipe Block ↑↓←→ • Tap Twice to Rotate ↻ • Morph ❖ Shifts Neighbors!';
  Color _toastColor = const Color(0xFF06D6A0);
  Timer? _toastTimer;
  final List<_MacroSnapshot> _undoStack = [];
  final QuadrantBlackoutState _blackout = QuadrantBlackoutState();
  Timer? _blackoutTimer;
  final ValueNotifier<double> _blackoutSecondsNotifier =
      ValueNotifier<double>(QuadrantBlackoutState.kDefaultSweepSeconds);

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _bestScore = _storage.getMacroSwapHighScore();
    _initBoard();
    _startBlackoutTimer();
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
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
      if (!_storage.enableQuadrantBlackout || _isPaused || _isResolving) return;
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
      enteredSurge = _blackout.advanceTimerPhase(_rng, kMacroGrid);
      _blackoutSecondsNotifier.value = _blackout.activePhaseDurationSeconds;
    });
    if (enteredSurge) {
      _audio.playLock();
      _haptics.levelMasteredRhythm();
      _showToast(
        '🌟 ALL LIGHTS ON (8s)! Full Board Open + 2× POINTS!',
        const Color(0xFFFFB703),
        ms: 2200,
      );
    } else {
      _showToast(
        '🔦 Spotlight Rotated: ${_blackout.currentLitLabel}!',
        const Color(0xFF3A86FF),
        ms: 1200,
      );
    }
  }

  void _rotateSpotlightClockwise({bool fromTimer = false}) {
    if (!_storage.enableQuadrantBlackout || _isResolving) return;
    if (_blackout.isFullLightSurge) {
      _showToast('🌟 All 4 Quadrants are already LIT (2× PTS)!', const Color(0xFFFFB703), ms: 1200);
      return;
    }
    setState(() {
      _blackout.rotateClockwise(_rng, kMacroGrid);
      _blackoutSecondsNotifier.value = _blackout.activePhaseDurationSeconds;
      if (!fromTimer) {
        _audio.playClick();
        _haptics.tickNudge();
      }
    });
    _showToast(
      '🔦 Spotlight Rotated: ${_blackout.currentLitLabel}!',
      const Color(0xFF3A86FF),
      ms: 1200,
    );
  }

  void _showToast(String text, Color color, {int ms = 1800}) {
    _toastTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _toastText = text;
      _toastColor = color;
    });
    _toastTimer = Timer(Duration(milliseconds: ms), () {
      if (!mounted) return;
      setState(() {
        _toastText = 'Touch Same Color (Area ≥ 4) to Clear • 1×1 + 1×1 Auto-Fuses to 2×1!';
        _toastColor = const Color(0xFF06D6A0);
      });
    });
  }

  void _initBoard() {
    _undoStack.clear();
    _blocks.clear();
    _selectedId = null;
    _score = 0;
    _cascades = 0;
    _isResolving = false;
    _isPaused = false;
    _nextId = 1;

    if (_mode == MacroPhysicsMode.endlessGravity) {
      _nextId = MacroBentoEngine.fillFullGrid(_blocks, _rng, _nextId, guardMatches: true);
    } else {
      _populateFixedFullGridPuzzle();
    }
    _applyInitialFeatureModifiers();
    if (_storage.enableQuadrantBlackout) {
      _blackout.reset(_rng, kMacroGrid);
    } else {
      _blackout.darkQuadrants.clear();
      _blackout.litCaches.clear();
    }
  }

  void _applyInitialFeatureModifiers() {
    for (final b in _blocks) {
      if (_storage.enableBonusTiles && _rng.nextDouble() < 0.12) {
        b.isBonus = true;
      } else if (_storage.enableFrozenGlaze && !b.isBonus && _rng.nextDouble() < 0.08) {
        b.isFrozen = true;
      } else if (_storage.enableMirrorRotation && !b.isBonus && !b.isFrozen && _rng.nextDouble() < 0.08) {
        b.isMirrorLinked = true;
      } else if (_storage.enableGroupRotation && !b.isBonus && !b.isFrozen && !b.isMirrorLinked && _rng.nextDouble() < 0.08) {
        b.isGroupRotor = true;
      }
    }
    if (_storage.enableChiliBomb && _blocks.isNotEmpty) {
      final candidates = _blocks.where((b) => !b.isBonus && !b.isFrozen).toList();
      if (candidates.isNotEmpty) {
        candidates[_rng.nextInt(candidates.length)].bombFuse = 5;
      }
    }
  }

  void _decorateNewlySpawnedBlocks(Set<int> existingIds) {
    final activeBombs = _blocks.where((b) => b.bombFuse != null).length;
    bool spawnedBomb = false;
    for (final b in _blocks) {
      if (existingIds.contains(b.id)) continue;
      if (_storage.enableBonusTiles && _rng.nextDouble() < 0.12) {
        b.isBonus = true;
      } else if (_storage.enableFrozenGlaze && !b.isBonus && _rng.nextDouble() < 0.08) {
        b.isFrozen = true;
      } else if (_storage.enableMirrorRotation && !b.isBonus && !b.isFrozen && _rng.nextDouble() < 0.08) {
        b.isMirrorLinked = true;
      } else if (_storage.enableGroupRotation && !b.isBonus && !b.isFrozen && !b.isMirrorLinked && _rng.nextDouble() < 0.08) {
        b.isGroupRotor = true;
      } else if (_storage.enableChiliBomb &&
          !spawnedBomb &&
          activeBombs < 2 &&
          !b.isBonus &&
          !b.isFrozen &&
          _rng.nextDouble() < 0.10) {
        b.bombFuse = 5;
        spawnedBomb = true;
      }
    }
  }

  void _populateFixedFullGridPuzzle() {
    // 100% populated 8x8 preset tray using 2x2, 4x1, 1x4, 2x1, 1x2, and 1x1 blocks
    final preset = [
      (0, 0, 2, 2, 0),
      (0, 2, 4, 1, 1),
      (0, 6, 2, 2, 2),
      (1, 2, 2, 1, 3),
      (1, 4, 2, 1, 4),
      (2, 0, 1, 4, 2),
      (2, 1, 2, 2, 1),
      (2, 3, 1, 2, 0),
      (2, 4, 2, 2, 3),
      (2, 6, 1, 4, 4),
      (2, 7, 1, 2, 0),
      (4, 1, 2, 1, 4),
      (4, 3, 2, 1, 2),
      (4, 5, 1, 1, 1),
      (4, 7, 1, 2, 3),
      (5, 1, 2, 2, 0),
      (5, 3, 2, 2, 1),
      (5, 5, 1, 2, 2),
      (6, 0, 1, 2, 3),
      (6, 6, 2, 2, 1),
      (7, 1, 4, 1, 4),
      (7, 5, 1, 1, 0),
    ];
    for (final p in preset) {
      _blocks.add(
        MacroBlock(id: _nextId++, r: p.$1, c: p.$2, w: p.$3, h: p.$4, color: p.$5),
      );
    }
    _nextId = MacroBentoEngine.fillFullGrid(_blocks, _rng, _nextId, guardMatches: true);
  }

  MacroBlock? get _selectedBlock {
    if (_selectedId == null) return null;
    final idx = _blocks.indexWhere((b) => b.id == _selectedId);
    return idx >= 0 ? _blocks[idx] : null;
  }

  void _pushUndo() {
    if (_undoStack.length >= 12) _undoStack.removeAt(0);
    _undoStack.add(
      _MacroSnapshot(
        blocks: _blocks.map((b) => b.copy()).toList(),
        score: _score,
        cascades: _cascades,
        nextId: _nextId,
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
      _blocks = snap.blocks;
      _score = snap.score;
      _cascades = snap.cascades;
      _nextId = snap.nextId;
      if (snap.blackoutState != null && _storage.enableQuadrantBlackout) {
        _blackout.darkQuadrants
          ..clear()
          ..addAll(snap.blackoutState!.darkQuadrants);
        _blackout.rotationStep = snap.blackoutState!.rotationStep;
        _blackout.litCaches
          ..clear()
          ..addAll(snap.blackoutState!.litCaches);
      }
      _selectedId = null;
    });
    _showToast('↩️ Undone', const Color(0xFF4DA3FF), ms: 1200);
  }

  bool _isBlockInDarkQuadrant(MacroBlock b) {
    if (!_storage.enableQuadrantBlackout || _blackout.darkQuadrants.isEmpty) return false;
    for (int dr = 0; dr < b.h; dr++) {
      for (int dc = 0; dc < b.w; dc++) {
        if (_blackout.isCellDark(b.r + dr, b.c + dc, kMacroGrid)) {
          return true;
        }
      }
    }
    return false;
  }

  Future<void> _moveBlock(int blockId, int dr, int dc) async {
    if (_isResolving || _isPaused) return;
    final blkIdx = _blocks.indexWhere((b) => b.id == blockId);
    if (blkIdx >= 0 && _isBlockInDarkQuadrant(_blocks[blkIdx])) {
      _haptics.rejectionWobble();
      _audio.playRejectionWobble();
      _showToast(
        '🌑 In Blackout! Play in ${_blackout.currentLitLabel} or tap 🔦 Spin ↻',
        const Color(0xFF3A86FF),
        ms: 1400,
      );
      return;
    }
    _pushUndo();
    final updatedId = MacroBentoEngine.tryMoveDirection(_blocks, blockId, dr, dc, _nextId);
    if (updatedId == null) {
      _undoStack.removeLast();
      _haptics.rejectionWobble();
      _showToast('Edge of Tray!', const Color(0xFFFFD166), ms: 900);
      return;
    }
    _nextId = updatedId;

    // In Endless Full-Grid mode, require directional moves to form a match or 1x1 fusion
    if (_mode == MacroPhysicsMode.endlessGravity) {
      final hasMatch = MacroBentoEngine.findColorMatchIds(_blocks).isNotEmpty;
      final hasFusion = MacroBentoEngine.hasTouchingSameColorUnits(_blocks);
      if (!hasMatch && !hasFusion) {
        final snap = _undoStack.removeLast();
        _haptics.rejectionWobble();
        _audio.playRejectionWobble();
        setState(() {
          _blocks = snap.blocks;
          _score = snap.score;
          _cascades = snap.cascades;
          _nextId = snap.nextId;
          _selectedId = blockId;
        });
        _showToast(
          'No Match or 1×1 Fusion! Align ≥4 Cells or Use Rotate ↻ / Morph ❖',
          const Color(0xFFFF7EB6),
          ms: 1500,
        );
        return;
      }
    }

    _audio.playSnap();
    _haptics.gridSnapTick();
    setState(() => _selectedId = blockId);
    await _resolveMacroCascades();
  }

  Future<void> _rotateSelectedBlock() async {
    final sel = _selectedBlock;
    if (_isResolving || _isPaused || sel == null) return;
    if (_isBlockInDarkQuadrant(sel)) {
      _haptics.rejectionWobble();
      _audio.playRejectionWobble();
      _showToast('🌑 Block in Blackout! Play in the 2 🔦 Lighted Quadrants.', const Color(0xFF3A86FF), ms: 1300);
      return;
    }
    if (sel.hasSingleRotated) {
      _haptics.rejectionWobble();
      _audio.playRejectionWobble();
      _showToast('🔒 1× Single Rotation already used on this block!', const Color(0xFFFF7EB6), ms: 1400);
      return;
    }
    _pushUndo();
    final updatedId = MacroBentoEngine.tryRotate(
      _blocks,
      sel.id,
      _nextId,
      enforceSingleRotation: true,
      enableMirror: _storage.enableMirrorRotation,
      enableGroup: _storage.enableGroupRotation,
    );
    if (updatedId == null) {
      _undoStack.removeLast();
      _haptics.rejectionWobble();
      return;
    }
    _nextId = updatedId;
    _audio.playSnap();
    _haptics.tickNudge();
    setState(() {});
    _showToast(
      sel.isMirrorLinked
          ? '🪞 Mirror Link: Twin Block Rotated!'
          : sel.isGroupRotor
              ? '⚙️ Group Gear: Cluster Rotated!'
              : sel.isSquare2x2
                  ? '⚙️ Gear Spin: Neighbors Rotated CW!'
                  : '↻ 1× Single Rotation used on ${sel.shapeLabel}!',
      const Color(0xFF00F5D4),
      ms: 1200,
    );
    await _resolveMacroCascades();
  }

  Future<void> _morphSelectedBlock() async {
    final sel = _selectedBlock;
    if (_isResolving || _isPaused || sel == null) return;
    if (_isBlockInDarkQuadrant(sel)) {
      _haptics.rejectionWobble();
      _audio.playRejectionWobble();
      _showToast('🌑 Block in Blackout! Play in the 2 🔦 Lighted Quadrants.', const Color(0xFF3A86FF), ms: 1300);
      return;
    }
    _pushUndo();
    final updatedId = MacroBentoEngine.tryMorph(_blocks, sel.id, _nextId);
    if (updatedId == null) {
      _undoStack.removeLast();
      _haptics.rejectionWobble();
      return;
    }
    _nextId = updatedId;
    _audio.playComboSnap(2);
    _haptics.itemPerfectionSnap();
    setState(() {});
    _showToast('❖ Morphed & Rippled Neighbor Pieces!', const Color(0xFFB07CFF), ms: 1400);
    await _resolveMacroCascades();
  }

  Future<void> _onBlockTap(MacroBlock block) async {
    if (_isResolving || _isPaused) return;
    if (_isBlockInDarkQuadrant(block)) {
      _haptics.rejectionWobble();
      _audio.playRejectionWobble();
      _showToast(
        '🌑 In Blackout! Play in ${_blackout.currentLitLabel} or tap 🔦 Spin ↻',
        const Color(0xFF3A86FF),
        ms: 1400,
      );
      return;
    }
    if (_selectedId == block.id) {
      await _rotateSelectedBlock();
      return;
    }
    _haptics.tickNudge();
    setState(() => _selectedId = block.id);
    _showToast(
      'Selected ${block.shapeLabel} • Swipe ↑↓←→, Tap Again to Rotate ↻, or Morph ❖',
      const Color(0xFFFFD166),
      ms: 1600,
    );
  }

  Future<void> _resolveMacroCascades() async {
    _isResolving = true;
    int combo = 0;

    while (true) {
      // Clear transient visual flags
      for (final b in _blocks) {
        b.isShockwaved = false;
        b.isFusing = false;
      }

      // Step 1: Auto-fuse any touching 1x1 + 1x1 same-color pairs into 2x1 / 1x2
      final fusions = MacroBentoEngine.fuseTouchingUnits(_blocks, () => _nextId++);
      if (fusions > 0) {
        setState(() {
          _score += fusions * 20;
          if (_score > _bestScore && _mode == MacroPhysicsMode.endlessGravity) {
            _bestScore = _score;
            _storage.saveMacroSwapHighScore(_bestScore);
          }
        });
        _audio.playSnap();
        _showToast('🔗 Fused $fusions× into 2×1 Bento!', const Color(0xFF4DA3FF), ms: 1100);
        await Future.delayed(const Duration(milliseconds: 180));
        if (!mounted) return;
      }

      // Step 2: Match & Clear any connected same-color cluster (>= 2 blocks, area >= 4)
      final matchedIds = MacroBentoEngine.findColorMatchIds(_blocks);
      if (matchedIds.isEmpty) break;
      combo++;

      int clearedArea = 0;
      int bonusBlocks = 0;
      int defusedBombs = 0;
      int cachesCollected = 0;
      final crackedIds = <int>{};
      final poppingIds = <int>{};

      setState(() {
        _cascades++;
        for (final b in _blocks) {
          if (matchedIds.contains(b.id)) {
            if (b.isFrozen) {
              b.isFrozen = false;
              b.isShockwaved = true;
              crackedIds.add(b.id);
            } else {
              b.isPopping = true;
              poppingIds.add(b.id);
              clearedArea += b.area;
              if (b.isBonus) bonusBlocks++;
              if (b.bombFuse != null) defusedBombs++;
              if (_storage.enableQuadrantBlackout && _blackout.litCaches.isNotEmpty) {
                for (int dr = 0; dr < b.h; dr++) {
                  for (int dc = 0; dc < b.w; dc++) {
                    final cellIdx = MacroBentoEngine.idx(b.r + dr, b.c + dc);
                    if (_blackout.litCaches.remove(cellIdx) != null) {
                      cachesCollected++;
                    }
                  }
                }
              }
            }
          }
        }
        final bonusMult = bonusBlocks > 0 ? 2 : 1;
        final surgeMult = (_storage.enableQuadrantBlackout && _blackout.isFullLightSurge) ? 2 : 1;
        final gained = (clearedArea * 30 * combo * bonusMult +
                crackedIds.length * 15 +
                defusedBombs * 200 +
                cachesCollected * 150) *
            surgeMult;
        _score += gained;
        if (_score > _bestScore && _mode == MacroPhysicsMode.endlessGravity) {
          _bestScore = _score;
          _storage.saveMacroSwapHighScore(_bestScore);
        }
      });

      if (defusedBombs > 0) {
        _audio.playChiliDefuseChime();
        _haptics.itemPerfectionSnap();
        _showToast('🌶️ CHILI BOMB DEFUSED! +${defusedBombs * 200} PTS!', const Color(0xFFFF8500));
      } else if (bonusBlocks > 0) {
        _audio.playComboSnap(combo + 1);
        _haptics.itemPerfectionSnap();
        _showToast('⭐ 2× GOLD BENTO BONUS!', const Color(0xFFFFD166));
      } else if (crackedIds.isNotEmpty && poppingIds.isEmpty) {
        _audio.playGlazeClearChime();
        _haptics.tickNudge();
        _showToast('🧊 Ice Cracked! Match again to clear!', const Color(0xFF4DA3FF));
      } else if (combo >= 2) {
        _audio.playComboSnap(combo);
        _haptics.itemPerfectionSnap();
        _showToast('⚡ $combo× BENTO CASCADE! +${clearedArea * 30 * combo}', const Color(0xFFFF0055));
      } else {
        _audio.playLock();
        _haptics.tickNudge();
        _showToast('💥 $clearedArea-CELL COLOR MATCH! +${clearedArea * 30}', const Color(0xFFFFD166));
      }

      await Future.delayed(const Duration(milliseconds: 220));
      if (!mounted) return;

      setState(() {
        _blocks.removeWhere((b) => poppingIds.contains(b.id));
        if (_selectedId != null && poppingIds.contains(_selectedId)) {
          _selectedId = null;
        }
        MacroBentoEngine.applyGravityPack(_blocks);
        if (_mode == MacroPhysicsMode.endlessGravity) {
          final existingIds = _blocks.map((b) => b.id).toSet();
          _nextId = MacroBentoEngine.fillFullGrid(_blocks, _rng, _nextId, guardMatches: true);
          _decorateNewlySpawnedBlocks(existingIds);
        }
      });

      await Future.delayed(const Duration(milliseconds: 210));
      if (!mounted) return;
      if (poppingIds.isEmpty) break;
    }

    // Tick Chili Bombs after the player's move settles
    if (_storage.enableChiliBomb) {
      final detonated = <MacroBlock>[];
      for (final b in _blocks) {
        if (b.bombFuse != null) {
          b.bombFuse = b.bombFuse! - 1;
          if (b.bombFuse! <= 0) detonated.add(b);
        }
      }
      if (detonated.isNotEmpty) {
        _audio.playRejectionWobble();
        _haptics.rejectionWobble();
        setState(() {
          for (final d in detonated) {
            _blocks.removeWhere((b) => b.id == d.id);
          }
          _score = max(0, _score - 150 * detonated.length);
          MacroBentoEngine.applyGravityPack(_blocks);
          if (_mode == MacroPhysicsMode.endlessGravity) {
            final existingIds = _blocks.map((b) => b.id).toSet();
            _nextId = MacroBentoEngine.fillFullGrid(_blocks, _rng, _nextId, guardMatches: true);
            _decorateNewlySpawnedBlocks(existingIds);
          }
        });
        _showToast('💥 Chili Bomb Detonated! -${150 * detonated.length} PTS!', const Color(0xFFFF0055));
      }
    }

    if (mounted) {
      setState(() => _isResolving = false);
      if (_mode == MacroPhysicsMode.fixedLayout && _blocks.isEmpty) {
        _audio.playSuccess();
        _haptics.levelMasteredRhythm();
        _showToast('🏆 FIXED TRAY CLEARED!', const Color(0xFF06D6A0), ms: 3000);
      }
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
                    _buildTopBar(isLight, textColor, subTextColor),
                    _buildModeSwitcher(isLight, cardBg, borderCol, subTextColor),
                    _buildHudRow(isLight, cardBg, borderCol, subTextColor),
                    _buildToastPill(isLight),
                    Expanded(
                      child: Center(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final maxSide = min(constraints.maxWidth - 18, constraints.maxHeight - 8);
                            final boardSize = max(210.0, maxSide);
                            return _buildBoard(boardSize, isLight, cardBg, borderCol);
                          },
                        ),
                      ),
                    ),
                    _buildBottomControls(isLight, cardBg, borderCol, textColor),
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

  Widget _buildTopBar(bool isLight, Color textColor, Color subTextColor) {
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
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'BENTO BLOCK SWAP',
                  style: TextStyle(
                    color: textColor,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.5,
                  ),
                ),
                Text(
                  '1×1 • 2×1 • 4×1 • 2×2 Deterministic Grid',
                  style: TextStyle(color: subTextColor, fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () {
              _audio.playClick();
              showGlobalScoreboardDialog(
                context,
                currentScore: _score,
                gridSize: kMacroGrid,
                initialGameId: LeaderboardService.gameMacroSwap,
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
              setState(() => _isPaused = !_isPaused);
            },
            icon: Icon(
              _isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
              color: textColor,
              size: 22,
            ),
            tooltip: 'Pause',
          ),
          IconButton(
            onPressed: () {
              _audio.playClick();
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SettingsScreen(isStandalone: true)),
              ).then((_) => setState(() {}));
            },
            icon: Icon(Icons.settings_rounded, color: textColor, size: 20),
            tooltip: 'Settings',
          ),
          IconButton(
            onPressed: () {
              _haptics.tickNudge();
              final next = !_storage.isLightTheme;
              _storage.setLightTheme(next);
              appThemeNotifier.value = next;
            },
            icon: Icon(
              isLight ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
              color: isLight ? const Color(0xFF4A4E69) : const Color(0xFFFFD166),
              size: 20,
            ),
          ),
        ],
      ),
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
        color: Colors.black.withValues(alpha: 0.68),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 340),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: borderCol, width: 1.5),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.pause_circle_filled_rounded, size: 48, color: Color(0xFF7B2CBF)),
              const SizedBox(height: 10),
              Text(
                'GAME PAUSED',
                style: TextStyle(color: textColor, fontSize: 20, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 6),
              Text(
                '• Move ↑↓←→ swaps with exact neighbor cells\n• 1×1 + 1×1 auto-fuses into 2×1\n• Touch 2+ same-color blocks (Area ≥ 4) to Clear!',
                textAlign: TextAlign.center,
                style: TextStyle(color: subTextColor, fontSize: 12, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    _audio.playClick();
                    setState(() => _isPaused = false);
                  },
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Resume Game', style: TextStyle(fontWeight: FontWeight.w900)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF06D6A0),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    _audio.playClick();
                    setState(_initBoard);
                  },
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Restart Board', style: TextStyle(fontWeight: FontWeight.w800)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: textColor,
                    side: BorderSide(color: borderCol),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    _audio.playClick();
                    Navigator.of(context).pop();
                  },
                  icon: const Icon(Icons.exit_to_app_rounded),
                  label: const Text('Exit to Menu', style: TextStyle(fontWeight: FontWeight.w800)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFEF5B5B),
                    side: const BorderSide(color: Color(0xFFEF5B5B)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildModeSwitcher(
    bool isLight,
    Color cardBg,
    Color borderCol,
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
              label: '🌊 Endless Full-Grid',
              selected: _mode == MacroPhysicsMode.endlessGravity,
              onTap: () {
                if (_mode == MacroPhysicsMode.endlessGravity || _isResolving) return;
                _audio.playClick();
                setState(() {
                  _mode = MacroPhysicsMode.endlessGravity;
                  _initBoard();
                });
              },
              subTextColor: subTextColor,
            ),
            _modeTab(
              label: '⚙️ Fixed Tray Puzzle',
              selected: _mode == MacroPhysicsMode.fixedLayout,
              onTap: () {
                if (_mode == MacroPhysicsMode.fixedLayout || _isResolving) return;
                _audio.playClick();
                setState(() {
                  _mode = MacroPhysicsMode.fixedLayout;
                  _initBoard();
                });
              },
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
                ? const LinearGradient(colors: [Color(0xFF7B2CBF), Color(0xFFFF0055)])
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

  Widget _buildHudRow(bool isLight, Color cardBg, Color borderCol, Color subTextColor) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderCol),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _hudCell('SCORE', '$_score', const Color(0xFF06D6A0), subTextColor),
            _hudCell('BEST', '$_bestScore', const Color(0xFFFFD166), subTextColor),
            _hudCell('BLOCKS', '${_blocks.length}', const Color(0xFFFF0055), subTextColor),
            _hudCell('CASCADES', '$_cascades⚡', const Color(0xFF4DA3FF), subTextColor),
            if (_storage.enableQuadrantBlackout)
              RepaintBoundary(
                child: ValueListenableBuilder<double>(
                  valueListenable: _blackoutSecondsNotifier,
                  builder: (context, secsLeft, _) {
                    final isSurge = _blackout.isFullLightSurge;
                    return GestureDetector(
                      onTap: () => _rotateSpotlightClockwise(fromTimer: false),
                      child: _hudCell(
                        isSurge ? 'ALL LIT' : 'SPIN ↻',
                        isSurge ? '🌟2× ${secsLeft.ceil()}s' : '🔦${secsLeft.ceil()}s',
                        isSurge ? const Color(0xFFFFB703) : const Color(0xFF3A86FF),
                        subTextColor,
                      ),
                    );
                  },
                ),
              ),
          ],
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
          style: TextStyle(color: subTextColor, fontSize: 9, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 2),
        Text(
          val,
          style: TextStyle(color: accent, fontSize: 15, fontWeight: FontWeight.w900),
        ),
      ],
    );
  }

  Widget _buildToastPill(bool isLight) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: _toastColor.withValues(alpha: isLight ? 0.14 : 0.2),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _toastColor.withValues(alpha: 0.55)),
        ),
        child: Text(
          _toastText,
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

  Widget _buildBoard(double boardSize, bool isLight, Color cardBg, Color borderCol) {
    const pad = 8.0;
    final inner = boardSize - pad * 2;
    final cell = inner / kMacroGrid;
    final sel = _selectedBlock;
    final rotPreview = sel != null ? MacroBentoEngine.previewRotateFootprint(sel) : null;

    return RepaintBoundary(
      child: Container(
        width: boardSize,
        height: boardSize,
        padding: const EdgeInsets.all(pad),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: borderCol, width: 1.5),
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (details) {
            if (_isResolving || _isPaused) return;
            final c = (details.localPosition.dx / cell).floor();
            final r = (details.localPosition.dy / cell).floor();
            if (!MacroBentoEngine.inBounds(r, c)) return;
            final grid = MacroBentoEngine.buildOccupancy(_blocks);
            _panBlockId = grid[MacroBentoEngine.idx(r, c)];
            _panStartLocal = details.localPosition;
          },
          onPanUpdate: (details) {
            if (_panBlockId == null || _panStartLocal == null || _isResolving || _isPaused) {
              return;
            }
            final delta = details.localPosition - _panStartLocal!;
            if (delta.distance < cell * 0.42) return;
            final id = _panBlockId!;
            _panBlockId = null;
            _panStartLocal = null;
            if (delta.dx.abs() >= delta.dy.abs()) {
              _moveBlock(id, 0, delta.dx > 0 ? 1 : -1);
            } else {
              _moveBlock(id, delta.dy > 0 ? 1 : -1, 0);
            }
          },
          onPanEnd: (_) {
            _panBlockId = null;
            _panStartLocal = null;
          },
          child: Stack(
            children: [
              // 8x8 Tray Grid (static RepaintBoundary + CustomPaint)
              Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _MacroGridPainter(
                      cellColor: isLight ? const Color(0xFFEDF1F8) : const Color(0xFF141724),
                    ),
                  ),
                ),
              ),

              // Canonical Single-Color Blocks (1x1, 2x1, 4x1, 2x2)
              for (final b in _blocks) _buildMacroBlockWidget(b, cell, isLight),

              if (_storage.enableQuadrantBlackout) ...[
                for (final entry in _blackout.litCaches.entries)
                  Positioned(
                    left: (entry.key % kMacroGrid) * cell + 3,
                    top: (entry.key ~/ kMacroGrid) * cell + 3,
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
                      painter: _MacroBlackoutOverlayPainter(
                        darkQuadrants: _blackout.darkQuadrants,
                        isFullLightSurge: _blackout.isFullLightSurge,
                        isLight: isLight,
                      ),
                    ),
                  ),
                ),
              ],

              // Live Rotate Preview Outline
              if (sel != null && rotPreview != null && (rotPreview.$3 != sel.w || rotPreview.$4 != sel.h))
                Positioned(
                  left: rotPreview.$2 * cell + 2.0,
                  top: rotPreview.$1 * cell + 2.0,
                  width: rotPreview.$3 * cell - 4.0,
                  height: rotPreview.$4 * cell - 4.0,
                  child: IgnorePointer(
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: const Color(0xFF00F5D4).withValues(alpha: 0.85),
                          width: 2.0,
                        ),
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

  Widget _buildMacroBlockWidget(MacroBlock b, double cell, bool isLight) {
    final isSel = _selectedId == b.id;
    final baseColor = kMacroPalette[b.color % kMacroPalette.length];

    return AnimatedPositioned(
      key: ValueKey<int>(b.id),
      duration: const Duration(milliseconds: 190),
      curve: Curves.easeOutCubic,
      left: b.c * cell + 2.0,
      top: b.r * cell + 2.0,
      width: b.w * cell - 4.0,
      height: b.h * cell - 4.0,
      child: GestureDetector(
        onTap: () => _onBlockTap(b),
        child: AnimatedScale(
          duration: const Duration(milliseconds: 150),
          scale: b.isPopping
              ? 0.12
              : (isSel ? 1.04 : (b.isFusing ? 1.06 : 1.0)),
          child: Container(
            decoration: BoxDecoration(
              color: baseColor,
              borderRadius: BorderRadius.circular(b.isUnit1 ? 8 : 11),
              boxShadow: b.isBonus
                  ? [
                      BoxShadow(
                        color: const Color(0xFFFFD166).withValues(alpha: 0.55),
                        blurRadius: 6,
                        spreadRadius: 0.5,
                      ),
                    ]
                  : null,
              border: Border.all(
                color: b.isFrozen
                    ? const Color(0xFF90E0EF)
                    : b.bombFuse != null
                        ? const Color(0xFFFF0055)
                        : b.isBonus
                            ? const Color(0xFFFFD166)
                            : b.isShockwaved
                                ? const Color(0xFF00F5D4)
                                : isSel
                                    ? Colors.white
                                    : Colors.white.withValues(alpha: 0.45),
                width: (isSel || b.isShockwaved || b.isFrozen || b.bombFuse != null || b.isBonus)
                    ? 2.8
                    : 1.3,
              ),
            ),
            child: Stack(
              children: [
                if (b.isBonus)
                  Positioned.fill(
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(b.isUnit1 ? 6 : 9),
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
                if (b.bombFuse != null)
                  Positioned.fill(
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF3B0712).withValues(alpha: 0.40),
                        borderRadius: BorderRadius.circular(b.isUnit1 ? 6 : 9),
                      ),
                    ),
                  ),
                if (b.isFrozen)
                  Positioned.fill(
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF90E0EF).withValues(alpha: 0.34),
                        borderRadius: BorderRadius.circular(b.isUnit1 ? 6 : 9),
                      ),
                    ),
                  ),
                // Subtle glossy top highlight
                Positioned(
                  top: 3,
                  left: 4,
                  right: 4,
                  height: 4,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.28),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
                if (b.isMirrorLinked)
                  const Positioned(
                    bottom: 2,
                    left: 3,
                    child: Text('🪞', style: TextStyle(fontSize: 9.0)),
                  ),
                if (b.isGroupRotor)
                  const Positioned(
                    bottom: 2,
                    left: 3,
                    child: Text('⚙️', style: TextStyle(fontSize: 9.0)),
                  ),
                if (b.hasSingleRotated && !b.isFrozen)
                  const Positioned(
                    top: 2,
                    right: 3,
                    child: Text('🔒', style: TextStyle(fontSize: 8.0)),
                  ),
                // Shape tag on multi-cell blocks (2x1, 4x1, 2x2)
                if (!b.isUnit1)
                  Positioned(
                    top: 3,
                    left: 4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.38),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        b.shapeLabel,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 8.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                Center(
                  child: Text(
                    kMacroEmojis[b.color % kMacroEmojis.length],
                    style: TextStyle(
                      fontSize: (cell * (b.isUnit1 ? 0.42 : 0.48)).clamp(12.0, 24.0),
                    ),
                  ),
                ),
                if (b.isBonus)
                  Positioned(
                    top: 2,
                    right: 3,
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
                if (b.isFrozen)
                  const Positioned(
                    bottom: 2,
                    right: 3,
                    child: Text('🧊', style: TextStyle(fontSize: 10)),
                  ),
                if (b.bombFuse != null)
                  Positioned(
                    bottom: 2,
                    left: 3,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 0.5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFF0055),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        '🌶️${b.bombFuse}',
                        style: const TextStyle(color: Colors.white, fontSize: 7.5, fontWeight: FontWeight.w900),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomControls(
    bool isLight,
    Color cardBg,
    Color borderCol,
    Color textColor,
  ) {
    final sel = _selectedBlock;
    final hasSel = sel != null && !_isResolving && !_isPaused;

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Directional Nudge Row (1-Step Known Movement)
          Row(
            children: [
              _dirBtn(Icons.arrow_back_rounded, hasSel, () => _moveBlock(sel!.id, 0, -1), cardBg, borderCol, textColor),
              const SizedBox(width: 6),
              _dirBtn(Icons.arrow_upward_rounded, hasSel, () => _moveBlock(sel!.id, -1, 0), cardBg, borderCol, textColor),
              const SizedBox(width: 6),
              _dirBtn(Icons.arrow_downward_rounded, hasSel, () => _moveBlock(sel!.id, 1, 0), cardBg, borderCol, textColor),
              const SizedBox(width: 6),
              _dirBtn(Icons.arrow_forward_rounded, hasSel, () => _moveBlock(sel!.id, 0, 1), cardBg, borderCol, textColor),
            ],
          ),
          const SizedBox(height: 6),
          // Action Row: Undo, Rotate, Morph, Reset
          Row(
            children: [
              _ctrlBtn(
                icon: Icons.undo_rounded,
                label: 'Undo',
                enabled: _undoStack.isNotEmpty && !_isResolving && !_isPaused,
                onTap: _performUndo,
                cardBg: cardBg,
                borderCol: borderCol,
                textColor: textColor,
              ),
              const SizedBox(width: 6),
              _ctrlBtn(
                icon: Icons.rotate_right_rounded,
                label: 'Rotate ↻',
                enabled: hasSel,
                onTap: _rotateSelectedBlock,
                cardBg: cardBg,
                borderCol: borderCol,
                textColor: textColor,
              ),
              const SizedBox(width: 6),
              _ctrlBtn(
                icon: Icons.auto_awesome_rounded,
                label: 'Morph ❖',
                enabled: hasSel,
                onTap: _morphSelectedBlock,
                cardBg: cardBg,
                borderCol: borderCol,
                textColor: textColor,
              ),
              const SizedBox(width: 6),
              _ctrlBtn(
                icon: Icons.refresh_rounded,
                label: 'Reset',
                enabled: !_isResolving && !_isPaused,
                onTap: () {
                  _audio.playClick();
                  setState(_initBoard);
                },
                cardBg: cardBg,
                borderCol: borderCol,
                textColor: textColor,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _dirBtn(
    IconData icon,
    bool enabled,
    VoidCallback onTap,
    Color cardBg,
    Color borderCol,
    Color textColor,
  ) {
    return Expanded(
      child: Opacity(
        opacity: enabled ? 1.0 : 0.42,
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: borderCol),
            ),
            child: Icon(icon, size: 18, color: textColor),
          ),
        ),
      ),
    );
  }

  Widget _ctrlBtn({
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
        opacity: enabled ? 1.0 : 0.42,
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 9),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: borderCol),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 15, color: textColor),
                const SizedBox(width: 3),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: textColor, fontSize: 11, fontWeight: FontWeight.w800),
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

class _MacroGridPainter extends CustomPainter {
  final Color cellColor;
  const _MacroGridPainter({required this.cellColor});

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / kMacroGrid;
    final paint = Paint()..color = cellColor;
    const radius = Radius.circular(7);
    for (int r = 0; r < kMacroGrid; r++) {
      for (int c = 0; c < kMacroGrid; c++) {
        final rect = Rect.fromLTWH(c * cell + 1.5, r * cell + 1.5, cell - 3, cell - 3);
        canvas.drawRRect(RRect.fromRectAndRadius(rect, radius), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_MacroGridPainter oldDelegate) => oldDelegate.cellColor != cellColor;
}

class _MacroBlackoutOverlayPainter extends CustomPainter {
  final Set<int> darkQuadrants;
  final bool isFullLightSurge;
  final bool isLight;
  const _MacroBlackoutOverlayPainter({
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
    final cell = size.width / kMacroGrid;
    final mid = (kMacroGrid ~/ 2) * cell;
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
  bool shouldRepaint(_MacroBlackoutOverlayPainter oldDelegate) => true;
}
