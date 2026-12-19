import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import '../services/audio_manager.dart';
import '../services/haptics_manager.dart';
import '../services/storage_manager.dart';
import '../services/ad_service.dart';
import '../models/quadrant_blackout.dart';
import '../models/spelling_bee_words.dart';
import '../services/leaderboard_service.dart';
import '../widgets/challenge_share_dialog.dart';
import '../widgets/global_scoreboard_dialog.dart';
import '../widgets/sushi_gate_dialog.dart';
import 'settings_screen.dart';
import '../main.dart';

const int kGrid = 8;

/// Calculates the top coordinate of a dragged block based on finger Y:
/// - If height <= 2 (e.g. 1x2): bottom of block is at the fingertip so player doesn't have to look under finger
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

// Palette harmonizing candy perfectionism with dark lacquer bento board
const kColors = <Color>[
  Color(0xFFEF5B5B), // Strawberry Coral
  Color(0xFFF2A93B), // Warm Honey Orange
  Color(0xFF4CC38A), // Matcha Green
  Color(0xFF4DA3FF), // Berry Blue
  Color(0xFFB07CFF), // Lavender Purple
  Color(0xFFFF7EB6), // Sweet Macaron Pink
];

enum BentoMode { endless, daily, quest }
enum WaveType { phantom, wasabi, sameColor, frozenGlaze, chiliBomb }

const kColorNames = <String>[
  'Strawberry Red', // Red
  'Warm Honey',     // Honey Orange
  'Matcha Green',   // Green
  'Berry Blue',     // Blue
  'Lavender Purple',// Purple
  'Sweet Pink',     // Pink
];

/// Color Alchemy: Blends two color indices into a resulting target color.
/// Special mixing rules:
/// - Red (0) + Blue (3) -> Purple (4) (Prompt example!)
/// - Red (0) + Honey (1) -> Pink (5)
/// - Blue (3) + Honey (1) -> Matcha (2)
/// - Red (0) + Matcha (2) -> Warm Honey (1)
/// - Matcha (2) + Blue (3) -> Purple (4)
/// - Blue (3) + Pink (5) -> Purple (4)
/// - Red (0) + Purple (4) -> Pink (5)
int mixColors(int c1, int c2) {
  if (c1 == c2) return c1;
  final pair = {c1, c2};
  if (pair.contains(0) && pair.contains(3)) return 4; // Red + Blue = Purple
  if (pair.contains(0) && pair.contains(1)) return 5; // Red + Honey = Pink
  if (pair.contains(3) && pair.contains(1)) return 2; // Blue + Honey = Green
  if (pair.contains(0) && pair.contains(2)) return 1; // Red + Matcha = Honey
  if (pair.contains(2) && pair.contains(3)) return 4; // Matcha + Blue = Purple
  if (pair.contains(3) && pair.contains(5)) return 4; // Blue + Pink = Purple
  if (pair.contains(0) && pair.contains(4)) return 5; // Red + Purple = Pink
  return (c1 + c2 + 1) % kColors.length;
}

enum FusionCheckResult {
  valid,
  areaMismatch,
  alreadyMaxedBlast,
  sameVisibleColor,
  duplicateIngredientColor,
}

/// Validates that two pieces share the same area, neither is already a 4/4 Blast
/// bomb, and merging them introduces at least one genuinely new ingredient color.
FusionCheckResult evaluatePieceFusion(Piece source, Piece target) {
  if (source.area != target.area) return FusionCheckResult.areaMismatch;
  if (source.isBlast || target.isBlast) return FusionCheckResult.alreadyMaxedBlast;
  if (source.fusedColors.length == 1 &&
      target.fusedColors.length == 1 &&
      source.color == target.color) {
    return FusionCheckResult.sameVisibleColor;
  }
  final merged = {...target.fusedColors, ...source.fusedColors};
  if (merged.length <= target.fusedColors.length) {
    return FusionCheckResult.duplicateIngredientColor;
  }
  return FusionCheckResult.valid;
}

/// Returns color indices (0..5) that can still be fused into [target].
List<int> allowedFusionColorsFor(Piece target) {
  if (target.isBlast) return const <int>[];
  return [
    for (var c = 0; c < kColors.length; c++)
      if (!target.fusedColors.contains(c)) c,
  ];
}

/// Blends two distinct-color pieces into a single upgraded piece.
Piece fusePieces(Piece source, Piece target) {
  final mergedColors = {...target.fusedColors, ...source.fusedColors};
  final isBlast = mergedColors.length >= 4;
  final mixedColor = mixColors(source.color, target.color);
  return target.copyWith(
    color: mixedColor,
    isGold: source.isGold || target.isGold,
    fusedColors: mergedColors,
    isBlast: isBlast,
  );
}

enum _DragTargetKind { none, board, holdSlot, traySlot }

class _DragTargetResolution {
  final _DragTargetKind kind;
  final int boardCol;
  final int boardRow;
  final bool canPlaceOnBoard;
  final int? trayIndex;
  final bool boxDropValid;

  const _DragTargetResolution({
    required this.kind,
    this.boardCol = -99,
    this.boardRow = -99,
    this.canPlaceOnBoard = false,
    this.trayIndex,
    this.boxDropValid = false,
  });
}

class UndoState {
  final List<int> cells;
  final Set<int> obstacles;
  final Set<int> gems;
  final Set<int> phantoms;
  final Set<int> goldCells;
  final Set<int> glazedCells;
  final Map<int, int> chiliBombs;
  final int? steamedTraySlot;
  final List<Piece?> tray;
  final Piece? heldPiece;
  final int selected;
  final int score;
  final int combo;
  final int movesRemaining;
  final double flavorCharge;
  final WaveType nextWave;
  final int movesUntilWave;
  final bool isPhantomActive;
  final int phantomStealCountdown;
  final int sameColorTurnsRemaining;
  final int? waveColor;
  final String rivalSpeech;
  final String? announcementText;
  final int gridSize;
  final QuadrantBlackoutState? blackoutState;
  final int? wordRow;
  final int wordStartCol;
  final String? targetWord;
  final Set<int> claimedWordOffsets;
  final int? sushiKeystoneOffset;
  final int? standaloneSushiCell;

  UndoState({
    required this.cells,
    required this.obstacles,
    required this.gems,
    required this.phantoms,
    required this.goldCells,
    required this.glazedCells,
    required this.chiliBombs,
    this.steamedTraySlot,
    required this.tray,
    this.heldPiece,
    required this.selected,
    required this.score,
    required this.combo,
    required this.movesRemaining,
    required this.flavorCharge,
    required this.nextWave,
    required this.movesUntilWave,
    required this.isPhantomActive,
    required this.phantomStealCountdown,
    required this.sameColorTurnsRemaining,
    required this.waveColor,
    required this.rivalSpeech,
    required this.announcementText,
    this.gridSize = 8,
    this.blackoutState,
    this.wordRow,
    this.wordStartCol = 0,
    this.targetWord,
    this.claimedWordOffsets = const {},
    this.sushiKeystoneOffset,
    this.standaloneSushiCell,
  });
}

/// Rectangle dimensions representing a factor of a piece's fixed area
class Dims {
  final int w, h;
  const Dims(this.w, this.h);

  @override
  bool operator ==(Object other) => other is Dims && other.w == w && other.h == h;

  @override
  int get hashCode => Object.hash(w, h);
}

/// Area-preserving, shape-shifting block piece
class Piece {
  final int area;
  final int color;
  final List<Dims> forms; // all (w,h) with w*h == area, sorted by w ascending
  int index;
  final bool isLocked; // Locked-form: rigid aspect ratio, cannot stretch, can only rotate
  final bool isGold;   // 2x point bonus
  final Set<int> fusedColors; // Set of unique color indices fused into this piece
  final bool isBlast;  // Awakened Alchemy Cross-Blast piece (4 different colors mixed)
  String? badgeLetter; // Single glowing Spelling Bee letter on 1 cell of this piece
  int badgeCellOffset; // Row-major cell index (0 .. area - 1) carrying badgeLetter

  Piece._(
    this.area,
    this.color,
    this.forms,
    this.index, {
    this.isLocked = false,
    this.isGold = false,
    Set<int>? fusedColors,
    bool? isBlast,
    this.badgeLetter,
    this.badgeCellOffset = 0,
  })  : fusedColors = fusedColors ?? {color},
        isBlast = isBlast ?? ((fusedColors != null && fusedColors.length >= 4));

  factory Piece.custom({
    required int area,
    required int color,
    required List<Dims> forms,
    required int index,
    bool isLocked = false,
    bool isGold = false,
    Set<int>? fusedColors,
    bool? isBlast,
    String? badgeLetter,
    int badgeCellOffset = 0,
  }) => Piece._(
    area,
    color,
    forms,
    index,
    isLocked: isLocked,
    isGold: isGold,
    fusedColors: fusedColors,
    isBlast: isBlast,
    badgeLetter: badgeLetter,
    badgeCellOffset: badgeCellOffset,
  );

  static List<int> _areaPoolForOccupancy(double occupancy) {
    if (occupancy >= 0.72) {
      return const [1, 1, 1, 2, 2, 3, 3, 4, 6];
    }
    if (occupancy >= 0.55) {
      return const [1, 1, 2, 2, 3, 3, 4, 4, 6, 8];
    }
    if (occupancy >= 0.35) {
      return const [1, 2, 2, 3, 3, 4, 4, 6, 6, 8, 9];
    }
    return const [1, 2, 3, 4, 4, 6, 6, 8, 9, 12];
  }

  factory Piece.forArea(
    int area,
    Random r, {
    bool allowLocked = true,
    int? forcedColor,
    int maxGrid = 8,
    String? badgeLetter,
    int badgeCellOffset = 0,
  }) {
    final forms = <Dims>[];
    if (area == 1) {
      forms.add(const Dims(1, 1));
    } else {
      for (var w = 1; w <= maxGrid; w++) {
        if (area % w == 0 && area ~/ w <= maxGrid) forms.add(Dims(w, area ~/ w));
      }
    }
    if (forms.isEmpty) {
      forms.add(const Dims(1, 1));
    }
    final actualArea = forms.first.w * forms.first.h;
    final halfGrid = max(2, maxGrid ~/ 2);
    // Prefer compact starting forms (<= halfGrid x halfGrid) so pieces fit inside lighted half-boards
    final compactIndices = <int>[];
    for (int i = 0; i < forms.length; i++) {
      if (forms[i].w <= halfGrid && forms[i].h <= halfGrid) {
        compactIndices.add(i);
      }
    }
    final chosenIndex = compactIndices.isNotEmpty
        ? compactIndices[r.nextInt(compactIndices.length)]
        : r.nextInt(forms.length);
    final chosenDims = forms[chosenIndex];
    final isCompact = chosenDims.w <= halfGrid && chosenDims.h <= halfGrid;
    final locked = allowLocked && isCompact && actualArea > 1 && r.nextDouble() < 0.20 && forms.length > 1;
    final gold = r.nextDouble() < 0.14;
    final c = forcedColor ?? r.nextInt(kColors.length);
    return Piece._(
      actualArea,
      c,
      forms,
      chosenIndex,
      isLocked: locked,
      isGold: gold,
      fusedColors: {c},
      isBlast: false,
      badgeLetter: badgeLetter,
      badgeCellOffset: badgeCellOffset.clamp(0, max(0, actualArea - 1)),
    );
  }

  factory Piece.random(
    Random r, {
    bool allowLocked = true,
    int? forcedColor,
    int maxGrid = 8,
    double occupancy = 0.0,
    String? badgeLetter,
    int badgeCellOffset = 0,
  }) {
    final areas = _areaPoolForOccupancy(occupancy);
    final area = areas[r.nextInt(areas.length)];
    return Piece.forArea(
      area,
      r,
      allowLocked: allowLocked,
      forcedColor: forcedColor,
      maxGrid: maxGrid,
      badgeLetter: badgeLetter,
      badgeCellOffset: badgeCellOffset,
    );
  }

  Piece copyWith({
    int? color,
    bool? isGold,
    int? index,
    Set<int>? fusedColors,
    bool? isBlast,
    bool? isLocked,
    String? badgeLetter,
    int? badgeCellOffset,
  }) {
    final nextColors = fusedColors ?? this.fusedColors;
    return Piece._(
      area,
      color ?? this.color,
      forms,
      index ?? this.index,
      isLocked: isLocked ?? this.isLocked,
      isGold: isGold ?? this.isGold,
      fusedColors: nextColors,
      isBlast: isBlast ?? (nextColors.length >= 4),
      badgeLetter: badgeLetter ?? this.badgeLetter,
      badgeCellOffset: badgeCellOffset ?? this.badgeCellOffset,
    );
  }

  Dims get dims => forms[index];

  /// The dimensions this piece can legally assume based on whether it is locked or stretchable.
  List<Dims> get availableForms {
    if (!isLocked) return forms;
    final res = <Dims>[dims];
    if (dims.w != dims.h) {
      final rot = Dims(dims.h, dims.w);
      if (forms.contains(rot)) {
        res.add(rot);
      }
    }
    return res;
  }

  void wider() {
    if (!isLocked && index < forms.length - 1) {
      index++;
      badgeCellOffset = SpellingBeeWords.remapCellIndexForForm(badgeCellOffset, area);
    }
  }

  void taller() {
    if (!isLocked && index > 0) {
      index--;
      badgeCellOffset = SpellingBeeWords.remapCellIndexForForm(badgeCellOffset, area);
    }
  }

  void rotate() {
    final d = dims;
    final i = forms.indexOf(Dims(d.h, d.w));
    if (i >= 0) {
      index = i;
      if (badgeLetter != null) {
        badgeCellOffset = SpellingBeeWords.rotateCellIndex90CW(badgeCellOffset, d.w, d.h);
      }
    } else if (isLocked && forms.length > 1) {
      index = (index + 1) % forms.length;
    }
  }

  Map<String, dynamic> toJson() => {
        'area': area,
        'color': color,
        'forms': forms.map((f) => [f.w, f.h]).toList(),
        'index': index,
        'isLocked': isLocked,
        'isGold': isGold,
        'fusedColors': fusedColors.toList(),
        'isBlast': isBlast,
        if (badgeLetter != null) 'badgeLetter': badgeLetter,
        if (badgeLetter != null) 'badgeCellOffset': badgeCellOffset,
      };

  static Piece? fromJson(Map<String, dynamic>? json, {int maxGrid = 8}) {
    if (json == null) return null;
    final rawArea = json['area'];
    final rawColor = json['color'];
    final rawForms = json['forms'];
    final rawIndex = json['index'];
    if (rawArea is! int || rawColor is! int || rawForms is! List || rawIndex is! int) {
      return null;
    }
    if (rawArea < 1 || rawArea > maxGrid * maxGrid) return null;
    if (rawColor < 0 || rawColor >= kColors.length) return null;

    final parsedForms = <Dims>[];
    for (final entry in rawForms) {
      if (entry is List && entry.length == 2 && entry[0] is int && entry[1] is int) {
        final w = entry[0] as int;
        final h = entry[1] as int;
        if (w >= 1 && h >= 1 && w <= maxGrid && h <= maxGrid) {
          parsedForms.add(Dims(w, h));
        }
      }
    }
    if (parsedForms.isEmpty) return null;
    final safeIndex = rawIndex.clamp(0, parsedForms.length - 1);

    final rawFused = json['fusedColors'];
    final parsedFused = <int>{};
    if (rawFused is List) {
      for (final c in rawFused) {
        if (c is int && c >= 0 && c < kColors.length) {
          parsedFused.add(c);
        }
      }
    }
    if (parsedFused.isEmpty) {
      parsedFused.add(rawColor);
    }

    final rawBadge = json['badgeLetter'];
    final parsedBadge = (rawBadge is String && SpellingBeeWords.isValidLetter(rawBadge)) ? rawBadge : null;
    final rawOffset = json['badgeCellOffset'];
    final parsedOffset = (rawOffset is int && rawOffset >= 0 && rawOffset < rawArea) ? rawOffset : 0;

    return Piece._(
      rawArea,
      rawColor,
      parsedForms,
      safeIndex,
      isLocked: json['isLocked'] == true,
      isGold: json['isGold'] == true,
      fusedColors: parsedFused,
      isBlast: json['isBlast'] == true || parsedFused.length >= 4,
      badgeLetter: parsedBadge,
      badgeCellOffset: parsedOffset,
    );
  }
}

class LineClearResult {
  final int lines;
  final int monochromeLines;
  final int gemsCollected;
  final int obstaclesDestroyed;
  final int phantomsPurged;
  final int glazeCracked;
  final int chiliDefused;
  final int wordRowsCleared;
  final int cachesCollected;
  const LineClearResult({
    this.lines = 0,
    this.monochromeLines = 0,
    this.gemsCollected = 0,
    this.obstaclesDestroyed = 0,
    this.phantomsPurged = 0,
    this.glazeCracked = 0,
    this.chiliDefused = 0,
    this.wordRowsCleared = 0,
    this.cachesCollected = 0,
  });
}

/// Dynamic Bento Board state (8x8 or 10x10) with Obstacles, Phantoms, Gold and Cross Blasts
class Board {
  final int gridSize;
  late final List<int> cells; // -1 empty, else color index
  final Set<int> obstacles = {}; // Destructible Wasabi blocks
  final Set<int> gems = {};      // Gem objective cells
  final Set<int> phantoms = {};  // Phantom Rival corrupted cells
  final Set<int> goldCells = {}; // Placed cells with 2X gold bonus
  final Set<int> glazedCells = {}; // 2-Hit Frozen Soy Glaze armor
  final Map<int, int> chiliBombs = {}; // Cell index -> 5-move countdown

  // New Obstacles: Rotating Half-Board Blackout, Center Word Stamp-On-Top, Sushi Keystone
  final Set<int> darkQuadrants = {};
  final Map<int, bool> spotlightCaches = {}; // cellIdx -> isSushiCache
  int? wordRow;
  int wordStartCol = 0;
  String? targetWord;
  final Set<int> claimedWordOffsets = {}; // 0 .. targetWord.length - 1
  int? sushiKeystoneOffset;
  int? standaloneSushiCell;

  Board({this.gridSize = 8}) {
    cells = List.filled(gridSize * gridSize, -1);
  }

  /// Returns the targetWord letter offset (0..len-1) if placing [d] at (c, r) stamps its
  /// single [badgeLetter] onto an unclaimed matching Center Word slot; otherwise null.
  int? matchingWordStampOffset(
    Dims d,
    int c,
    int r, {
    String? badgeLetter,
    int badgeCellOffset = 0,
  }) {
    if (wordRow == null || targetWord == null || badgeLetter == null) return null;
    final int safeOff = badgeCellOffset.clamp(0, max(0, d.w * d.h - 1)).toInt();
    final bx = safeOff % d.w;
    final by = safeOff ~/ d.w;
    final rr = r + by;
    final cc = c + bx;
    if (rr != wordRow) return null;
    final k = cc - wordStartCol;
    if (k < 0 || k >= targetWord!.length) return null;
    if (claimedWordOffsets.contains(k)) return null;
    if (!SpellingBeeWords.matchesGhostSlot(badgeLetter, targetWord![k])) return null;
    return k;
  }

  bool canPlace(
    Dims d,
    int c,
    int r, {
    String? badgeLetter,
    int badgeCellOffset = 0,
    bool ignoreBlackout = false,
    bool strictEmptyOnly = false,
  }) {
    if (c < 0 || r < 0 || c + d.w > gridSize || r + d.h > gridSize) return false;
    final hasBlackout = !ignoreBlackout && darkQuadrants.isNotEmpty;
    final isStamp = !strictEmptyOnly &&
        matchingWordStampOffset(
              d,
              c,
              r,
              badgeLetter: badgeLetter,
              badgeCellOffset: badgeCellOffset,
            ) !=
            null;

    for (var y = 0; y < d.h; y++) {
      for (var x = 0; x < d.w; x++) {
        final rr = r + y;
        final cc = c + x;
        final idx = rr * gridSize + cc;
        if (hasBlackout &&
            darkQuadrants.contains(QuadrantBlackoutState.quadrantOf(rr, cc, gridSize))) {
          return false;
        }
        if (chiliBombs.containsKey(idx) || obstacles.contains(idx) || phantoms.contains(idx)) {
          return false;
        }
        if (!isStamp && cells[idx] != -1) {
          return false;
        }
      }
    }
    return true;
  }

  ({int? claimedOffset, bool hitSushiKeystone, bool hitStandaloneSushi}) place(
    Dims d,
    int color,
    int c,
    int r, {
    bool isGold = false,
    String? badgeLetter,
    int badgeCellOffset = 0,
  }) {
    final claimedOffset = matchingWordStampOffset(
      d,
      c,
      r,
      badgeLetter: badgeLetter,
      badgeCellOffset: badgeCellOffset,
    );
    bool hitKeystone = false;
    bool hitStandalone = false;

    for (var y = 0; y < d.h; y++) {
      for (var x = 0; x < d.w; x++) {
        final idx = (r + y) * gridSize + c + x;
        cells[idx] = color;
        obstacles.remove(idx);
        phantoms.remove(idx);
        if (isGold) {
          goldCells.add(idx);
        } else {
          goldCells.remove(idx);
        }
        if (standaloneSushiCell != null && idx == standaloneSushiCell) {
          hitStandalone = true;
          standaloneSushiCell = null;
        }
      }
    }

    if (claimedOffset != null && wordRow != null) {
      claimedWordOffsets.add(claimedOffset);
      final wordCellIdx = wordRow! * gridSize + wordStartCol + claimedOffset;
      goldCells.add(wordCellIdx); // Upgrade stamped letter slot to 2x Gold!
      if (sushiKeystoneOffset != null && claimedOffset == sushiKeystoneOffset) {
        hitKeystone = true;
        sushiKeystoneOffset = null;
      }
    }

    return (
      claimedOffset: claimedOffset,
      hitSushiKeystone: hitKeystone,
      hitStandaloneSushi: hitStandalone,
    );
  }

  /// Purges up to [count] Wasabi obstacles or Phantoms (rewarded by Sushi Swap).
  int purgeHazards(int count, Random rng) {
    final targets = <int>[...obstacles, ...phantoms];
    if (targets.isEmpty) return 0;
    targets.shuffle(rng);
    int removed = 0;
    for (final idx in targets.take(count)) {
      if (obstacles.remove(idx) || phantoms.remove(idx)) {
        removed++;
      }
    }
    return removed;
  }

  /// Center Word Completion Blast: clears wordRow + 2-wide center columns & crushes hazards.
  LineClearResult executeWordCenterBlast() {
    final blastIdx = <int>{};
    if (wordRow != null) {
      for (int c = 0; c < gridSize; c++) {
        blastIdx.add(wordRow! * gridSize + c);
      }
    }
    final midL = max(0, gridSize ~/ 2 - 1);
    final midR = min(gridSize - 1, gridSize ~/ 2);
    for (int r = 0; r < gridSize; r++) {
      blastIdx.add(r * gridSize + midL);
      blastIdx.add(r * gridSize + midR);
    }

    int clearedCells = 0;
    int gemsGot = 0;
    int obsGot = 0;
    int phantomsGot = 0;
    int glazeGot = 0;
    int chiliGot = 0;
    int cachesGot = 0;

    for (final i in blastIdx) {
      if (glazedCells.remove(i)) glazeGot++;
      if (cells[i] != -1) clearedCells++;
      cells[i] = -1;
      goldCells.remove(i);
      if (spotlightCaches.remove(i) != null) cachesGot++;
      if (chiliBombs.remove(i) != null) chiliGot++;
      if (gems.remove(i)) gemsGot++;
      if (obstacles.remove(i)) obsGot++;
      if (phantoms.remove(i)) phantomsGot++;
    }

    return LineClearResult(
      lines: clearedCells > 0 ? 1 : 0,
      gemsCollected: gemsGot,
      obstaclesDestroyed: obsGot,
      phantomsPurged: phantomsGot,
      glazeCracked: glazeGot,
      chiliDefused: chiliGot,
      wordRowsCleared: 1,
      cachesCollected: cachesGot,
    );
  }

  /// Collects any lit-zone Bento/Sushi caches overlapped by placing a piece at (c, r).
  int collectLitCachesInFootprint(Dims d, int c, int r) {
    int count = 0;
    for (var y = 0; y < d.h; y++) {
      for (var x = 0; x < d.w; x++) {
        final idx = (r + y) * gridSize + c + x;
        if (spotlightCaches.remove(idx) != null) {
          count++;
        }
      }
    }
    return count;
  }

  /// Removes up to [count] placed blocks (Idle Placement Timer penalty)
  int removeRandomPlacedBlocks(int count, Random rng) {
    final placed = <int>[];
    for (var i = 0; i < gridSize * gridSize; i++) {
      if (cells[i] != -1 &&
          !obstacles.contains(i) &&
          !phantoms.contains(i) &&
          !chiliBombs.containsKey(i)) {
        placed.add(i);
      }
    }
    if (placed.isEmpty) return 0;
    placed.shuffle(rng);
    final toRemove = placed.take(count).toList();
      for (final i in toRemove) {
      cells[i] = -1;
      goldCells.remove(i);
      glazedCells.remove(i);
    }
    return toRemove.length;
  }

  /// Calculates the cross blast zone for an Alchemy Blast piece of shape (w, h) placed at (c, r).
  Set<int> getBlastCells(Dims d, int c, int r) {
    final blastIdx = <int>{};

    // Bomb epicenter
    for (var y = r; y < r + d.h; y++) {
      if (y >= 0 && y < gridSize) {
        for (var x = c; x < c + d.w; x++) {
          if (x >= 0 && x < gridSize) {
            blastIdx.add(y * gridSize + x);
          }
        }
      }
    }

    // Vertical blast: h cells above
    for (var y = r - d.h; y < r; y++) {
      if (y >= 0 && y < gridSize) {
        for (var x = c; x < c + d.w; x++) {
          if (x >= 0 && x < gridSize) {
            blastIdx.add(y * gridSize + x);
          }
        }
      }
    }

    // Vertical blast: h cells below
    for (var y = r + d.h; y < r + 2 * d.h; y++) {
      if (y >= 0 && y < gridSize) {
        for (var x = c; x < c + d.w; x++) {
          if (x >= 0 && x < gridSize) {
            blastIdx.add(y * gridSize + x);
          }
        }
      }
    }

    // Horizontal blast: w cells to the left
    for (var x = c - d.w; x < c; x++) {
      if (x >= 0 && x < gridSize) {
        for (var y = r; y < r + d.h; y++) {
          if (y >= 0 && y < gridSize) {
            blastIdx.add(y * gridSize + x);
          }
        }
      }
    }

    // Horizontal blast: w cells to the right
    for (var x = c + d.w; x < c + 2 * d.w; x++) {
      if (x >= 0 && x < gridSize) {
        for (var y = r; y < r + d.h; y++) {
          if (y >= 0 && y < gridSize) {
            blastIdx.add(y * gridSize + x);
          }
        }
      }
    }

    return blastIdx;
  }

  /// Executes an Alchemy Cross Blast clearing blocks, obstacles, and phantoms in the blast path.
  LineClearResult executeCrossBlast(Dims d, int c, int r) {
    final blastIdx = getBlastCells(d, c, r);
    var clearedCells = 0;
    var collectedGems = 0;
    var destroyedObs = 0;
    var purgedPhantoms = 0;
    var crackedGlaze = 0;
    var defusedChilis = 0;

    for (final i in blastIdx) {
      if (glazedCells.contains(i)) {
        glazedCells.remove(i);
        crackedGlaze++;
      } else {
        if (cells[i] != -1) clearedCells++;
        cells[i] = -1;
        goldCells.remove(i);
      }
      spotlightCaches.remove(i);
      if (chiliBombs.remove(i) != null) defusedChilis++;
      if (gems.remove(i)) collectedGems++;
      if (obstacles.remove(i)) destroyedObs++;
      if (phantoms.remove(i)) purgedPhantoms++;
    }

    return LineClearResult(
      lines: clearedCells,
      gemsCollected: collectedGems,
      obstaclesDestroyed: destroyedObs,
      phantomsPurged: purgedPhantoms,
      glazeCracked: crackedGlaze,
      chiliDefused: defusedChilis,
    );
  }

  /// Clears any completed full rows/columns FIRST (while the placed Blast piece
  /// is still on the board), then executes the Cross-Blast over the blast zone.
  ({LineClearResult lineRes, LineClearResult blastRes}) clearLinesAndCrossBlast(
    Dims d,
    int c,
    int r,
  ) {
    final lineRes = clearLines();
    final blastRes = executeCrossBlast(d, c, r);
    return (lineRes: lineRes, blastRes: blastRes);
  }

  (Set<int>, int, int, Set<int>, Set<int>) _fullLines(
    List<int> cs, {
    Set<int> skipRowIndices = const {},
    Set<int> skipColIndices = const {},
  }) {
    final idx = <int>{};
    var lines = 0;
    var monoLines = 0;
    final fullRows = <int>{};
    final fullCols = <int>{};

    for (var y = 0; y < gridSize; y++) {
      if (skipRowIndices.contains(y)) continue;
      final row = List.generate(gridSize, (x) => y * gridSize + x);
      final allFilled = row.every((i) =>
          cs[i] != -1 ||
          obstacles.contains(i) ||
          phantoms.contains(i) ||
          chiliBombs.containsKey(i));
      if (allFilled) {
        lines++;
        fullRows.add(y);
        final colors = row
            .where((i) =>
                !obstacles.contains(i) &&
                !phantoms.contains(i) &&
                !chiliBombs.containsKey(i))
            .map((i) => cs[i])
            .toList();
        if (colors.isNotEmpty && colors.every((c) => c == colors.first)) {
          monoLines++;
        }
        for (final i in row) {
          idx.add(i);
        }
      }
    }

    for (var x = 0; x < gridSize; x++) {
      if (skipColIndices.contains(x)) continue;
      final col = List.generate(gridSize, (y) => y * gridSize + x);
      final allFilled = col.every((i) =>
          cs[i] != -1 ||
          obstacles.contains(i) ||
          phantoms.contains(i) ||
          chiliBombs.containsKey(i));
      if (allFilled) {
        lines++;
        fullCols.add(x);
        final colors = col
            .where((i) =>
                !obstacles.contains(i) &&
                !phantoms.contains(i) &&
                !chiliBombs.containsKey(i))
            .map((i) => cs[i])
            .toList();
        if (colors.isNotEmpty && colors.every((c) => c == colors.first)) {
          monoLines++;
        }
        for (final i in col) {
          idx.add(i);
        }
      }
    }

    return (idx, lines, monoLines, fullRows, fullCols);
  }

  /// Non-mutating check of all currently completed rows and columns.
  ({Set<int> fullRows, Set<int> fullCols, int totalLines, bool wordRowCompleted}) detectFullLines() {
    final (_, lines, _, _, _) = _fullLines(cells);
    return (
      fullRows: <int>{},
      fullCols: <int>{},
      totalLines: lines,
      wordRowCompleted: false,
    );
  }

  LineClearResult clearLines({
    Set<int> skipRowIndices = const {},
    Set<int> skipColIndices = const {},
  }) {
    final (idx, lines, mono, _, _) = _fullLines(
      cells,
      skipRowIndices: skipRowIndices,
      skipColIndices: skipColIndices,
    );
    var collected = 0;
    var obsDestroyed = 0;
    var phantomsPurged = 0;
    var crackedGlaze = 0;
    var defusedChilis = 0;
    var caches = 0;

    for (final i in idx) {
      if (glazedCells.contains(i)) {
        glazedCells.remove(i);
        crackedGlaze++;
      } else {
        cells[i] = -1;
        goldCells.remove(i);
      }
      if (spotlightCaches.remove(i) != null) caches++;
      if (chiliBombs.remove(i) != null) defusedChilis++;
      if (gems.remove(i)) collected++;
      if (obstacles.remove(i)) obsDestroyed++;
      if (phantoms.remove(i)) phantomsPurged++;
    }

    return LineClearResult(
      lines: lines,
      monochromeLines: mono,
      gemsCollected: collected,
      obstaclesDestroyed: obsDestroyed,
      phantomsPurged: phantomsPurged,
      glazeCracked: crackedGlaze,
      chiliDefused: defusedChilis,
      cachesCollected: caches,
    );
  }

  Set<int> previewClears(Dims d, int c, int r, {bool isBlast = false}) {
    final tmp = List<int>.from(cells);
    for (var y = 0; y < d.h; y++) {
      for (var x = 0; x < d.w; x++) {
        final idx = (r + y) * gridSize + c + x;
        if (idx >= 0 && idx < tmp.length) {
          tmp[idx] = 0;
        }
      }
    }
    final clears = _fullLines(tmp).$1;
    if (isBlast) {
      clears.addAll(getBlastCells(d, c, r));
    }
    return clears;
  }

  /// Finds the first valid (c, r) cell for [p] in its current form (or any available form).
  /// Strictly requires empty, unobstructed cells so placement hints never highlight placed blocks.
  ({int c, int r, Dims dims, int formIndex})? findFirstValidSpot(
    Piece p, {
    bool ignoreBlackout = false,
  }) {
    // Check current form first
    final cur = p.dims;
    for (var r = 0; r <= gridSize - cur.h; r++) {
      for (var c = 0; c <= gridSize - cur.w; c++) {
        if (canPlace(
          cur,
          c,
          r,
          badgeLetter: p.badgeLetter,
          badgeCellOffset: p.badgeCellOffset,
          ignoreBlackout: ignoreBlackout,
          strictEmptyOnly: true,
        )) {
          return (c: c, r: r, dims: cur, formIndex: p.index);
        }
      }
    }
    // Check other available forms
    for (var fi = 0; fi < p.forms.length; fi++) {
      final d = p.forms[fi];
      if (p.isLocked && d != cur && !(d.w == cur.h && d.h == cur.w)) continue;
      for (var r = 0; r <= gridSize - d.h; r++) {
        for (var c = 0; c <= gridSize - d.w; c++) {
          if (canPlace(
            d,
            c,
            r,
            badgeLetter: p.badgeLetter,
            badgeCellOffset: p.badgeCellOffset,
            ignoreBlackout: ignoreBlackout,
            strictEmptyOnly: true,
          )) {
            return (c: c, r: r, dims: d, formIndex: fi);
          }
        }
      }
    }
    return null;
  }

  bool fitsAnywhere(Piece p, {bool ignoreBlackout = false, bool currentFormOnly = false}) {
    final formsToCheck = currentFormOnly ? [p.dims] : p.availableForms;
    for (final d in formsToCheck) {
      for (var r = 0; r <= gridSize - d.h; r++) {
        for (var c = 0; c <= gridSize - d.w; c++) {
          if (canPlace(
            d,
            c,
            r,
            badgeLetter: p.badgeLetter,
            badgeCellOffset: p.badgeCellOffset,
            ignoreBlackout: ignoreBlackout,
          )) {
            return true;
          }
        }
      }
    }
    return false;
  }

  int get emptyCount =>
      cells.where((v) => v == -1).length -
      obstacles.length -
      phantoms.length -
      chiliBombs.length;

  double get occupancy {
    final total = gridSize * gridSize;
    if (total <= 0) return 0.0;
    return (1.0 - (emptyCount / total)).clamp(0.0, 1.0);
  }
}

/// Bento Stretch Screen: The addictive shape-shifting area-preserving block puzzle
class BentoStretchScreen extends StatefulWidget {
  final BentoMode initialMode;
  const BentoStretchScreen({super.key, this.initialMode = BentoMode.endless});

  @override
  State<BentoStretchScreen> createState() => _BentoStretchScreenState();
}

class _BentoStretchScreenState extends State<BentoStretchScreen> {
  final _audio = AudioManager();
  final _haptics = HapticsManager();
  final _storage = StorageManager();
  late Random _rng;

  final _stackKey = GlobalKey();
  final _boardKey = GlobalKey();
  final _holdKey = GlobalKey();
  final _slotKeys = List.generate(3, (_) => GlobalKey());

  late BentoMode currentMode;
  late Board board;
  late List<Piece?> tray;
  int selected = 0;
  int score = 0;
  int best = 0;
  int combo = 0;
  int? dragSlot;
  Offset? dragPos;
  bool gameOver = false;

  // Hold / Permanent Reserve State (100 pts)
  Piece? heldPiece;
  bool isHoldSelected = false;

  // Longevity Features State
  int movesRemaining = 0;
  int gemsCollected = 0;
  int gemGoal = 0;
  int scoreGoal = 0;
  bool objectiveCompleted = false;

  // Grid Size Selection (8x8 Standard, 10x10 Bento Feast)
  int currentGridSize = 8;

  // Challenge Wave Cycle State
  WaveType nextWave = WaveType.phantom;
  int movesUntilWave = 5;
  bool isPhantomActive = false;
  int phantomStealCountdown = 4;
  int sameColorTurnsRemaining = 0;
  int? waveColor;
  String rivalSpeech = "Phantom strikes in 5 moves! 👻";

  // Flavor Ability Meter (Matcha Cleanse)
  double flavorCharge = 0.0;
  String? announcementText;
  Timer? _announcementTimer;

  // New Obstacles State
  int? steamedTraySlot;
  Timer? _placementTimer;
  final ValueNotifier<double> _placementSecondsNotifier = ValueNotifier<double>(8.0);
  int _consecutiveTimeouts = 0;
  QuadrantBlackoutState blackoutState = QuadrantBlackoutState();
  Timer? _blackoutTimer;
  final ValueNotifier<double> _blackoutSecondsNotifier =
      ValueNotifier<double>(QuadrantBlackoutState.kDefaultSweepSeconds);
  bool isSushiGateOpen = false;
    ({int c, int r, Dims dims})? _hintSpot;
  Timer? _hintSpotTimer;

  void _clearHintSpot() {
    _hintSpotTimer?.cancel();
    _hintSpotTimer = null;
    _hintSpot = null;
  }

  int get _effectiveTimerSeconds =>
      _storage.placementTimerSeconds + (_storage.enabledObstacleCount >= 6 ? 4 : 0);

  int get _maxBoardHazards => currentGridSize >= 10 ? 9 : 6;

  double get _arcadeMultiplier => 1.0 + (_storage.enabledObstacleCount * 0.05);

  int get _surgeMultiplier =>
      (_storage.enableQuadrantBlackout && blackoutState.isFullLightSurge) ? 2 : 1;

  int _scaledPoints(int base) => (base * _arcadeMultiplier * _surgeMultiplier).round();

  // Undo History Stack (Restored via rewarded ad)
  final List<UndoState> _undoStack = [];

  // Pause & Guide State
  bool isPaused = false;
  bool isGuideOpen = false;

  Piece? get currentSelectedPiece =>
      isHoldSelected ? heldPiece : (selected >= 0 && selected < tray.length ? tray[selected] : null);

  @override
  void initState() {
    super.initState();
    currentMode = widget.initialMode;
    best = _storage.getStretchBlocksHighScore();
    if (!_tryRestoreSession()) {
      _initMode(currentMode);
    }
    _startPlacementTimer();
    _startBlackoutTimer();
  }

  @override
  void dispose() {
    _announcementTimer?.cancel();
    _placementTimer?.cancel();
    _blackoutTimer?.cancel();
    _hintSpotTimer?.cancel();
    _placementSecondsNotifier.dispose();
    _blackoutSecondsNotifier.dispose();
    super.dispose();
  }

  void _saveSession() {
    if (gameOver || objectiveCompleted) {
      unawaited(_storage.clearActiveStretchGame());
      return;
    }
    try {
      final payload = {
        'v': 2,
        'mode': currentMode.index,
        'gridSize': board.gridSize,
        'cells': board.cells,
        'obstacles': board.obstacles.toList(),
        'gems': board.gems.toList(),
        'phantoms': board.phantoms.toList(),
        'goldCells': board.goldCells.toList(),
        'glazedCells': board.glazedCells.toList(),
        'chiliBombs': board.chiliBombs.map((k, v) => MapEntry(k.toString(), v)),
        'tray': tray.map((p) => p?.toJson()).toList(),
        'heldPiece': heldPiece?.toJson(),
        'selected': selected,
        'isHoldSelected': isHoldSelected,
        'score': score,
        'combo': combo,
        'movesRemaining': movesRemaining,
        'gemsCollected': gemsCollected,
        'gemGoal': gemGoal,
        'scoreGoal': scoreGoal,
        'flavorCharge': flavorCharge,
        'nextWave': nextWave.index,
        'movesUntilWave': movesUntilWave,
        'isPhantomActive': isPhantomActive,
        'phantomStealCountdown': phantomStealCountdown,
        'sameColorTurnsRemaining': sameColorTurnsRemaining,
        'waveColor': waveColor,
        'steamedTraySlot': steamedTraySlot,
        'rivalSpeech': rivalSpeech,
        if (_storage.enableQuadrantBlackout) 'blackout': blackoutState.toJson(),
        'wordRow': board.wordRow,
        'wordStartCol': board.wordStartCol,
        'targetWord': board.targetWord,
        'claimedWordOffsets': board.claimedWordOffsets.toList(),
        'sushiKeystoneOffset': board.sushiKeystoneOffset,
        'standaloneSushiCell': board.standaloneSushiCell,
      };
      unawaited(_storage.saveActiveStretchGame(jsonEncode(payload)));
    } catch (_) {
      // Non-fatal if serialization fails
    }
  }

  bool _tryRestoreSession() {
    final raw = _storage.getActiveStretchGame();
    if (raw == null || raw.isEmpty) return false;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return false;
      if (decoded['v'] != 2) return false;

      final modeIdx = decoded['mode'];
      final gridSize = decoded['gridSize'];
      if (modeIdx is! int || modeIdx < 0 || modeIdx >= BentoMode.values.length) return false;
      if (BentoMode.values[modeIdx] != widget.initialMode) return false;
      if (gridSize != 8 && gridSize != 10) return false;

      final rawCells = decoded['cells'];
      final total = (gridSize as int) * gridSize;
      if (rawCells is! List || rawCells.length != total) return false;

      final parsedCells = <int>[];
      for (final c in rawCells) {
        if (c is! int || c < -1 || c >= kColors.length) return false;
        parsedCells.add(c);
      }

      Set<int> parseIdxSet(dynamic list) {
        final out = <int>{};
        if (list is List) {
          for (final item in list) {
            if (item is int && item >= 0 && item < total) {
              out.add(item);
            }
          }
        }
        return out;
      }

      final rawTray = decoded['tray'];
      if (rawTray is! List || rawTray.length != 3) return false;
      final parsedTray = <Piece?>[];
      for (final item in rawTray) {
        if (item == null) {
          parsedTray.add(null);
        } else if (item is Map<String, dynamic>) {
          final p = Piece.fromJson(item, maxGrid: gridSize);
          if (p == null) return false;
          parsedTray.add(p);
        } else {
          return false;
        }
      }
      if (parsedTray.every((p) => p == null)) return false;

      final rawScore = decoded['score'];
      if (rawScore is! int || rawScore < 0) return false;

      currentGridSize = gridSize;
      currentMode = BentoMode.values[modeIdx];
      _rng = Random();
      board = Board(gridSize: gridSize);
      for (var i = 0; i < total; i++) {
        board.cells[i] = parsedCells[i];
      }
      board.obstacles.addAll(parseIdxSet(decoded['obstacles']));
      board.gems.addAll(parseIdxSet(decoded['gems']));
      board.phantoms.addAll(parseIdxSet(decoded['phantoms']));
      board.goldCells.addAll(parseIdxSet(decoded['goldCells']));
      board.glazedCells.addAll(parseIdxSet(decoded['glazedCells']));

      final rawChili = decoded['chiliBombs'];
      if (rawChili is Map) {
        rawChili.forEach((k, v) {
          final idx = int.tryParse(k.toString());
          if (idx != null && idx >= 0 && idx < total && v is int && v > 0 && v <= 10) {
            board.chiliBombs[idx] = v;
          }
        });
      }

      tray = parsedTray;
      final rawHeld = decoded['heldPiece'];
      heldPiece = rawHeld is Map<String, dynamic> ? Piece.fromJson(rawHeld, maxGrid: gridSize) : null;
      final rawSel = decoded['selected'];
      selected = (rawSel is int && rawSel >= 0 && rawSel < 3 && tray[rawSel] != null)
          ? rawSel
          : max(0, tray.indexWhere((e) => e != null));
      isHoldSelected = decoded['isHoldSelected'] == true && heldPiece != null;

      score = rawScore;
      combo = (decoded['combo'] is int && (decoded['combo'] as int) >= 0) ? decoded['combo'] as int : 0;
      movesRemaining = decoded['movesRemaining'] is int ? decoded['movesRemaining'] as int : 999;
      gemsCollected = decoded['gemsCollected'] is int ? decoded['gemsCollected'] as int : 0;
      gemGoal = decoded['gemGoal'] is int ? decoded['gemGoal'] as int : 0;
      scoreGoal = decoded['scoreGoal'] is int ? decoded['scoreGoal'] as int : 0;
      flavorCharge = (decoded['flavorCharge'] is num) ? (decoded['flavorCharge'] as num).toDouble().clamp(0.0, 1.0) : 0.0;

      final nw = decoded['nextWave'];
      nextWave = (nw is int && nw >= 0 && nw < WaveType.values.length) ? WaveType.values[nw] : WaveType.phantom;
      movesUntilWave = decoded['movesUntilWave'] is int ? decoded['movesUntilWave'] as int : 5;
      isPhantomActive = decoded['isPhantomActive'] == true;
      phantomStealCountdown = decoded['phantomStealCountdown'] is int ? decoded['phantomStealCountdown'] as int : 4;
      sameColorTurnsRemaining = decoded['sameColorTurnsRemaining'] is int ? decoded['sameColorTurnsRemaining'] as int : 0;
      final wc = decoded['waveColor'];
      waveColor = (wc is int && wc >= 0 && wc < kColors.length) ? wc : null;
      final st = decoded['steamedTraySlot'];
      steamedTraySlot = (st is int && st >= 0 && st < 3) ? st : null;
      rivalSpeech = decoded['rivalSpeech'] is String ? decoded['rivalSpeech'] as String : "Welcome back! Ready to pack!";

      if (_storage.enableQuadrantBlackout) {
        final parsedBlackout = QuadrantBlackoutState.fromJson(
          decoded['blackout'] is Map<String, dynamic> ? decoded['blackout'] as Map<String, dynamic> : null,
          gridSize: gridSize,
        );
        if (parsedBlackout != null) {
          blackoutState = parsedBlackout;
          _syncBlackoutToBoard();
        } else {
          blackoutState.reset(_rng, gridSize, blockedCells: _blockedBoardCells());
          _syncBlackoutToBoard();
        }
      } else {
        board.darkQuadrants.clear();
        board.spotlightCaches.clear();
      }

      final wr = decoded['wordRow'];
      final wsc = decoded['wordStartCol'];
      final tw = decoded['targetWord'];
      if (_storage.enableSpellingBeeRow &&
          wr is int &&
          wr >= 0 &&
          wr < gridSize &&
          tw is String &&
          tw.length >= 3 &&
          tw.length <= gridSize) {
        board.wordRow = wr;
        board.wordStartCol = (wsc is int && wsc >= 0 && wsc + tw.length <= gridSize)
            ? wsc
            : SpellingBeeWords.startColFor(tw, gridSize);
        board.targetWord = tw;
        final rawClaimed = decoded['claimedWordOffsets'];
        if (rawClaimed is List) {
          for (final off in rawClaimed) {
            if (off is int && off >= 0 && off < tw.length) {
              board.claimedWordOffsets.add(off);
            }
          }
        }
        final sko = decoded['sushiKeystoneOffset'];
        board.sushiKeystoneOffset = (sko is int && sko >= 0 && sko < tw.length) ? sko : null;
      }
      final ssc = decoded['standaloneSushiCell'];
      if (_storage.enableSushiSwapRow && !_storage.enableSpellingBeeRow && ssc is int && ssc >= 0 && ssc < total) {
        board.standaloneSushiCell = ssc;
      }

      objectiveCompleted = false;
      gameOver = false;
      isPaused = true; // Start paused on resume so player can orient before timer ticks
      _ensurePlayableOrRescue(silent: true);
      return true;
    } catch (_) {
      unawaited(_storage.clearActiveStretchGame());
      return false;
    }
  }

  void _togglePause() {
    _audio.playClick();
    _haptics.tickNudge();
    setState(() {
      isPaused = !isPaused;
    });
    if (isPaused) {
      _saveSession();
    }
  }

  void _startPlacementTimer() {
    _placementTimer?.cancel();
    _placementSecondsNotifier.value = _effectiveTimerSeconds.toDouble();

    final bool isTest = WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (isTest) return; // Do not run background periodic timer in widget tests to prevent hanging

    _placementTimer = Timer.periodic(const Duration(milliseconds: 100), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (!_storage.enablePlacementTimer ||
          isPaused ||
          isGuideOpen ||
          isSushiGateOpen ||
          gameOver ||
          objectiveCompleted ||
          dragSlot != null) {
        return;
      }

      final nextSec = _placementSecondsNotifier.value - 0.1;
      if (nextSec > 0.05) {
        _placementSecondsNotifier.value = nextSec;
        return;
      }

      setState(() {
        _placementSecondsNotifier.value = _effectiveTimerSeconds.toDouble();
        _consecutiveTimeouts++;
        score = max(0, score - 40);
        combo = 0;
        flavorCharge = max(0.0, flavorCharge - 0.25);

        var removed = 0;
        if (_consecutiveTimeouts == 1) {
          removed = board.removeRandomPlacedBlocks(2, _rng);
        }

        var spawnedWasabi = false;
        final totalHazards = board.obstacles.length + board.phantoms.length + board.chiliBombs.length;
        if (_storage.enableWasabi && totalHazards < _maxBoardHazards) {
          final empty = <int>[];
          for (var i = 0; i < board.gridSize * board.gridSize; i++) {
            if (board.cells[i] == -1 &&
                !board.obstacles.contains(i) &&
                !board.phantoms.contains(i) &&
                !board.chiliBombs.containsKey(i) &&
                !blackoutState.isIndexDark(i, board.gridSize)) {
              empty.add(i);
            }
          }
          if (empty.isNotEmpty) {
            board.obstacles.add(empty[_rng.nextInt(empty.length)]);
            spawnedWasabi = true;
          }
        }

        if (removed > 0 || spawnedWasabi) {
          _setAnnouncement(
            _consecutiveTimeouts >= 2
                ? "⏱️ IDLE PENALTY! -40 PTS & 🪨 Wasabi spawned!"
                : "⏱️ TIME'S UP! -40 PTS, $removed blocks lost & 🪨 Wasabi!",
          );
          _audio.playRejectionWobble();
          _haptics.deviationWarning();
        }

        if (!_ensurePlayableOrRescue()) {
          gameOver = true;
          AdService().maybeShowGameOverInterstitial(context);
          unawaited(_storage.clearActiveStretchGame());
        } else {
          _saveSession();
        }
      });
    });
  }

  void _resetPlacementTimer() {
    _placementSecondsNotifier.value = _effectiveTimerSeconds.toDouble();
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
          isPaused ||
          isGuideOpen ||
          isSushiGateOpen ||
          gameOver ||
          objectiveCompleted ||
          dragSlot != null) {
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
    if (!_storage.enableQuadrantBlackout) return;
    bool enteredSurge = false;
    setState(() {
      _hintSpot = null;
      enteredSurge = blackoutState.advanceTimerPhase(
        _rng,
        currentGridSize,
        blockedCells: _blockedBoardCells(),
      );
      _syncBlackoutToBoard();
      _blackoutSecondsNotifier.value = blackoutState.activePhaseDurationSeconds;
      if (!_ensurePlayableOrRescue(silent: true)) {
        gameOver = true;
      } else if (enteredSurge) {
        _setAnnouncement("🌟 ALL LIGHTS ON (8s)! Full Board Open + 2× POINTS!");
      } else {
        _setAnnouncement("🔦 Spotlight: ${blackoutState.currentLitLabel} (Play in ☀️ Bright Zone!)");
      }
    });
    if (enteredSurge) {
      _audio.playLock();
      _haptics.levelMasteredRhythm();
    }
  }

  void _rotateSpotlightClockwise({bool fromTimer = false}) {
    if (!_storage.enableQuadrantBlackout) return;
    if (blackoutState.isFullLightSurge) {
      _setAnnouncement("🌟 All 4 Quadrants are already LIT (2× PTS)!");
      return;
    }
    setState(() {
      _hintSpot = null;
      blackoutState.rotateClockwise(
        _rng,
        currentGridSize,
        blockedCells: _blockedBoardCells(),
      );
      _syncBlackoutToBoard();
      _blackoutSecondsNotifier.value = blackoutState.activePhaseDurationSeconds;
      if (!fromTimer) {
        _audio.playClick();
        _haptics.tickNudge();
      }
      final ok = _ensurePlayableOrRescue(silent: true);
      if (!ok) {
        gameOver = true;
      } else {
        _setAnnouncement("🔦 Spotlight: ${blackoutState.currentLitLabel} (Play in ☀️ Bright Zone!)");
      }
    });
  }

  void _openSettings() {
    _placementTimer?.cancel();
    _blackoutTimer?.cancel();
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const SettingsScreen(isStandalone: true)),
    ).then((_) {
      _startPlacementTimer();
      _startBlackoutTimer();
      setState(() {});
    });
  }

  void _setAnnouncement(String text) {
    _announcementTimer?.cancel();
    setState(() {
      announcementText = text;
    });
    _announcementTimer = Timer(const Duration(milliseconds: 3200), () {
      if (mounted && announcementText == text) {
        setState(() {
          announcementText = null;
        });
      }
    });
  }

  void _initMode(BentoMode mode) {
    currentMode = mode;
    final now = DateTime.now();

    if (mode == BentoMode.daily) {
      final seed = now.year * 10000 + now.month * 100 + now.day;
      _rng = Random(seed);
      movesRemaining = 16;
      gemGoal = 3;
      scoreGoal = 500;
    } else if (mode == BentoMode.quest) {
      final stage = _storage.getQuestStageUnlocked();
      _rng = Random(stage * 7919);
      movesRemaining = 20;
      gemGoal = min(2 + stage, 6);
      scoreGoal = stage * 300;
    } else {
      _rng = Random();
      movesRemaining = 999;
      gemGoal = 0;
      scoreGoal = 0;
    }

    _reset();
  }

  void _reset() {
    board = Board(gridSize: currentGridSize);
    score = 0;
    combo = 0;
    gemsCollected = 0;
    objectiveCompleted = false;
    gameOver = false;
    isPaused = false;
    dragSlot = null;
    dragPos = null;
    _clearHintSpot();
    flavorCharge = 0.0;
    announcementText = null;
    _announcementTimer?.cancel();
    heldPiece = null;
    isHoldSelected = false;
    _undoStack.clear();

    nextWave = WaveType.phantom;
    movesUntilWave = 5;
    isPhantomActive = false;
    phantomStealCountdown = 4;
    sameColorTurnsRemaining = 0;
    waveColor = null;

    board.glazedCells.clear();
    board.chiliBombs.clear();
    board.claimedWordOffsets.clear();
    board.sushiKeystoneOffset = null;
    board.standaloneSushiCell = null;
    steamedTraySlot = null;
    isSushiGateOpen = false;
    _consecutiveTimeouts = 0;
    _resetPlacementTimer();
    _blackoutSecondsNotifier.value = QuadrantBlackoutState.kDefaultSweepSeconds;

    final totalCells = board.gridSize * board.gridSize;
    if (_storage.enableSpellingBeeRow) {
      _assignCenterWord();
    } else {
      board.wordRow = null;
      board.targetWord = null;
      if (_storage.enableSushiSwapRow) {
        _spawnStandaloneSushiToken();
      }
    }

    final wordCells = _centerWordCellIndices();
    int shiftOffWordCells(int idx) {
      var candidate = idx % totalCells;
      for (int step = 0; step < totalCells; step++) {
        if (!wordCells.contains(candidate)) return candidate;
        candidate = (candidate + 1) % totalCells;
      }
      return idx % totalCells;
    }

    if (_storage.enableWasabi) {
      if (currentMode == BentoMode.daily) {
        board.obstacles.addAll([
          shiftOffWordCells((totalCells * 0.28).toInt()),
          shiftOffWordCells((totalCells * 0.70).toInt()),
        ]);
      } else if (currentMode == BentoMode.quest) {
        final stage = _storage.getQuestStageUnlocked();
        if (stage >= 2) board.obstacles.add(shiftOffWordCells((totalCells * 0.42).toInt()));
        if (stage >= 3) board.obstacles.add(shiftOffWordCells((totalCells * 0.55).toInt()));
        if (stage >= 4) board.obstacles.add(shiftOffWordCells((totalCells * 0.31).toInt()));
      }
    }

    if (currentMode == BentoMode.daily) {
      board.gems.addAll([
        shiftOffWordCells((totalCells * 0.14).toInt()),
        shiftOffWordCells((totalCells * 0.56).toInt()),
        shiftOffWordCells((totalCells * 0.84).toInt()),
      ]);
      rivalSpeech = "Beat the Daily Recipe!";
    } else if (currentMode == BentoMode.quest) {
      final stage = _storage.getQuestStageUnlocked();
      for (var i = 0; i < gemGoal; i++) {
        board.gems.add(shiftOffWordCells((14 + i * 9) % totalCells));
      }
      rivalSpeech = "Stage $stage: Pack the gems!";
    } else {
      rivalSpeech = _storage.enabledObstacleCount == 0
          ? "🌿 Zen Mode active! Enjoy relaxing block packing."
          : "🔥 Arcade ${_arcadeMultiplier.toStringAsFixed(2)}×! Tap 🔦 Spin ↻ anytime!";
    }

    if (_storage.enableQuadrantBlackout) {
      blackoutState.reset(_rng, currentGridSize, blockedCells: _blockedBoardCells());
      _syncBlackoutToBoard();
    } else {
      board.darkQuadrants.clear();
      board.spotlightCaches.clear();
    }

    if (!_storage.enableSpellingBeeRow && _storage.enableSushiSwapRow && board.standaloneSushiCell == null) {
      _spawnStandaloneSushiToken();
    }

    _refill();
    unawaited(_storage.clearActiveStretchGame());
  }

  Set<int> _centerWordCellIndices() {
    final wr = board.wordRow;
    final tw = board.targetWord;
    if (!_storage.enableSpellingBeeRow || wr == null || tw == null) {
      return const <int>{};
    }
    return <int>{
      for (int k = 0; k < tw.length; k++) wr * currentGridSize + board.wordStartCol + k,
    };
  }

  Set<int> _blockedBoardCells() {
    final blocked = <int>{
      ...board.obstacles,
      ...board.phantoms,
      ...board.chiliBombs.keys,
      ...board.gems,
      ..._centerWordCellIndices(),
    };
    for (int i = 0; i < board.cells.length; i++) {
      if (board.cells[i] != -1) blocked.add(i);
    }
    return blocked;
  }

  void _syncBlackoutToBoard() {
    board.darkQuadrants
      ..clear()
      ..addAll(blackoutState.darkQuadrants);
    board.spotlightCaches
      ..clear()
      ..addAll(blackoutState.litCaches);
  }

  void _assignCenterWord({String? previousWord}) {
    final word = SpellingBeeWords.pickNextWord(_rng, gridSize: currentGridSize, previous: previousWord);
    final startCol = SpellingBeeWords.startColFor(word, currentGridSize);
    // Center row (row 3 on 8x8 -> inside Top Half {0,1} right at start!)
    board.wordRow = currentGridSize ~/ 2 - 1;
    board.wordStartCol = startCol;
    board.targetWord = word;
    board.claimedWordOffsets.clear();
    board.sushiKeystoneOffset = _storage.enableSushiSwapRow ? 0 : null;
  }

  void _spawnStandaloneSushiToken() {
    if (!_storage.enableSushiSwapRow || _storage.enableSpellingBeeRow) {
      board.standaloneSushiCell = null;
      return;
    }
    final candidates = <int>[];
    for (int r = 1; r < currentGridSize - 1; r++) {
      for (int c = 1; c < currentGridSize - 1; c++) {
        final idx = r * currentGridSize + c;
        if (!blackoutState.isIndexDark(idx, currentGridSize) &&
            !board.obstacles.contains(idx) &&
            !board.phantoms.contains(idx) &&
            !board.chiliBombs.containsKey(idx)) {
          candidates.add(idx);
        }
      }
    }
    if (candidates.isNotEmpty) {
      board.standaloneSushiCell = candidates[_rng.nextInt(candidates.length)];
    }
  }

  List<String> _neededWordLetters() {
    final wr = board.wordRow;
    final tw = board.targetWord;
    if (!_storage.enableSpellingBeeRow || wr == null || tw == null) return const [];
    final needed = <String>[];
    // Prioritize Sushi Keystone offset first so players can trigger Sushi Swap early!
    if (board.sushiKeystoneOffset != null &&
        !board.claimedWordOffsets.contains(board.sushiKeystoneOffset)) {
      needed.add(tw[board.sushiKeystoneOffset!]);
    }
    for (int k = 0; k < tw.length; k++) {
      if (!board.claimedWordOffsets.contains(k) && k != board.sushiKeystoneOffset) {
        needed.add(tw[k]);
      }
    }
    return needed;
  }

  /// Guarantees that at least one remaining tray/held piece is playable in its
  /// current visible form inside the active lighted area.
  /// - Auto-reshapes (and auto-unlocks a rigid piece if it is the last hope) when
  ///   the piece only fits in another aspect ratio.
  /// - Skips 100%-full spotlight halves when another clockwise half has space.
  /// - Restores original blackout step cleanly and returns false if 0 moves exist.
  bool _ensurePlayableOrRescue({bool silent = false}) {
    bool hasImmediateFit() =>
        tray.any((e) => e != null && board.fitsAnywhere(e, currentFormOnly: true)) ||
        (heldPiece != null && board.fitsAnywhere(heldPiece!, currentFormOnly: true));

    bool tryAutoReshapeInCurrentLight() {
      bool reshaped = false;
      for (int i = 0; i < tray.length; i++) {
        final p = tray[i];
        if (p == null) continue;
        if (board.fitsAnywhere(p, currentFormOnly: true)) continue;
        final spot = board.findFirstValidSpot(p);
        if (spot != null) {
          tray[i] = p.copyWith(index: spot.formIndex);
          reshaped = true;
        }
      }
      if (!reshaped && heldPiece != null && !board.fitsAnywhere(heldPiece!, currentFormOnly: true)) {
        final spot = board.findFirstValidSpot(heldPiece!);
        if (spot != null) {
          heldPiece = heldPiece!.copyWith(index: spot.formIndex);
          reshaped = true;
        }
      }
      if (reshaped) return true;

      // Last-hope rescue: if a rigid (locked) piece is blocking the only valid fit, unlock it!
      for (int i = 0; i < tray.length; i++) {
        final p = tray[i];
        if (p != null && p.isLocked) {
          final unlocked = p.copyWith(isLocked: false);
          final spot = board.findFirstValidSpot(unlocked);
          if (spot != null) {
            tray[i] = unlocked.copyWith(index: spot.formIndex);
            return true;
          }
        }
      }
      return false;
    }

    if (hasImmediateFit()) return true;
    if (tryAutoReshapeInCurrentLight()) {
      if (!silent) _setAnnouncement("✨ Auto-reshaped piece to fit open space!");
      return true;
    }

    if (!_storage.enableQuadrantBlackout) {
      return false;
    }

    // Probe all 4 clockwise steps, preserving originalStep if all 4 fail
    final originalStep = blackoutState.rotationStep;
    for (int offset = 1; offset <= 4; offset++) {
      final step = (originalStep + offset) & 3;
      board.darkQuadrants
        ..clear()
        ..addAll(QuadrantBlackoutState.clockwiseDarkSteps[step]);
      if (hasImmediateFit() || tryAutoReshapeInCurrentLight()) {
        blackoutState.rotateClockwise(
          _rng,
          currentGridSize,
          blockedCells: _blockedBoardCells(),
          forcedStep: step,
        );
        _syncBlackoutToBoard();
        _blackoutSecondsNotifier.value = QuadrantBlackoutState.kDefaultSweepSeconds;
        if (!silent) _setAnnouncement("🔦 Spotlight shifted to open ${blackoutState.currentLitLabel}!");
        return true;
      }
    }

    // Restore original blackout state cleanly before declaring Game Over
    board.darkQuadrants
      ..clear()
      ..addAll(QuadrantBlackoutState.clockwiseDarkSteps[originalStep]);
    return false;
  }

  @visibleForTesting
  bool ensurePlayableOrRescueForTest() => _ensurePlayableOrRescue(silent: true);

  void _changeGridSize(int newSize) {
    if (currentGridSize == newSize) return;
    _audio.playClick();
    _haptics.tickNudge();
    setState(() {
      currentGridSize = newSize;
      _reset();
      _setAnnouncement("Switched to $newSize×$newSize Grid!");
    });
  }

  Piece? _findFittingPiece({int? forcedColor, String? badgeLetter}) {
    const smallAreas = [1, 2, 3, 4];
    for (var i = 0; i < 8; i++) {
      final area = smallAreas[_rng.nextInt(smallAreas.length)];
      final candidate = Piece.forArea(
        area,
        _rng,
        allowLocked: false,
        forcedColor: forcedColor,
        maxGrid: currentGridSize,
        badgeLetter: badgeLetter,
        badgeCellOffset: 0,
      );
      if (board.fitsAnywhere(candidate, currentFormOnly: true)) return candidate;
    }
    for (final area in const [4, 3, 2, 1]) {
      final candidate = Piece.forArea(
        area,
        _rng,
        allowLocked: false,
        forcedColor: forcedColor,
        maxGrid: currentGridSize,
        badgeLetter: badgeLetter,
        badgeCellOffset: 0,
      );
      if (board.fitsAnywhere(candidate, currentFormOnly: true)) return candidate;
    }
    return null;
  }

  void _refill() {
    final occ = board.occupancy;
    final allowLocked = _storage.enableLockedPieces &&
        board.emptyCount >= 25 &&
        occ < 0.55 &&
        board.obstacles.length + board.phantoms.length <= 3;

    final useLetters = _storage.enableSpellingBeeRow;
    final needed = useLetters ? _neededWordLetters() : const <String>[];
    final letterSlot = useLetters && needed.isNotEmpty ? _rng.nextInt(3) : -1;
    final nextLetter = needed.isNotEmpty
        ? (occ >= 0.70 && _rng.nextDouble() < 0.35 ? SpellingBeeWords.kWildcardLetter : needed.first)
        : null;

    Piece makePiece(int slotIndex, {int? forcedColor}) {
      final p = Piece.random(
        _rng,
        allowLocked: allowLocked,
        forcedColor: forcedColor,
        maxGrid: currentGridSize,
        occupancy: occ,
      );
      if (slotIndex == letterSlot && nextLetter != null) {
        // Keep letter pieces compact (area <= 2) with offset 0 so aiming onto Center Word is effortless
        final compactArea = p.area <= 2 ? p.area : (1 + _rng.nextInt(2));
        return Piece.forArea(
          compactArea,
          _rng,
          allowLocked: false,
          forcedColor: forcedColor,
          maxGrid: currentGridSize,
          badgeLetter: nextLetter,
          badgeCellOffset: 0,
        );
      }
      return p;
    }

    final activeColor = (sameColorTurnsRemaining > 0 && waveColor != null) ? waveColor : null;
    if (activeColor != null) {
      tray = List.generate(3, (i) => makePiece(i, forcedColor: activeColor));
      sameColorTurnsRemaining--;
      if (sameColorTurnsRemaining <= 0) {
        waveColor = null;
      }
    } else {
      tray = List.generate(3, (i) => makePiece(i));
      waveColor = null;
    }

    // Late-game catalyst: if HOLD holds an unfinished piece (1/4..3/4), give 1 tray slot
    // a 45% chance to spawn a matching-area piece in one of the missing colors.
    if (activeColor == null &&
        heldPiece != null &&
        !heldPiece!.isBlast &&
        letterSlot != 2 &&
        _rng.nextDouble() < 0.45) {
      final missingColors = allowedFusionColorsFor(heldPiece!);
      if (missingColors.isNotEmpty) {
        final catalystColor = missingColors[_rng.nextInt(missingColors.length)];
        final catalyst = Piece.forArea(
          heldPiece!.area,
          _rng,
          allowLocked: allowLocked,
          forcedColor: catalystColor,
          maxGrid: currentGridSize,
        );
        // Only place catalyst if the other 2 slots still have at least 1 immediate fit
        // or the catalyst itself fits on the board.
        final otherFits = (tray[0] != null && board.fitsAnywhere(tray[0]!, currentFormOnly: true)) ||
            (tray[1] != null && board.fitsAnywhere(tray[1]!, currentFormOnly: true));
        if (otherFits || board.fitsAnywhere(catalyst, currentFormOnly: true)) {
          tray[2] = catalyst;
        }
      }
    }

    // Guarantee at least 2 tray pieces fit immediately in their starting shape inside the lighted area!
    int immediateFits = 0;
    for (int i = 0; i < tray.length; i++) {
      final p = tray[i];
      if (p != null && board.fitsAnywhere(p, currentFormOnly: true)) {
        immediateFits++;
      } else if (p != null && !p.isLocked) {
        // Rotate/stretch to an immediately fitting form if one exists
        for (int fi = 0; fi < p.forms.length; fi++) {
          final testP = p.copyWith(index: fi);
          if (board.fitsAnywhere(testP, currentFormOnly: true)) {
            tray[i] = testP;
            immediateFits++;
            break;
          }
        }
      }
    }
    if (immediateFits < 2) {
      for (int i = 0; i < tray.length && immediateFits < 2; i++) {
        final p = tray[i];
        if (p == null || !board.fitsAnywhere(p, currentFormOnly: true)) {
          final rescue = _findFittingPiece(
            forcedColor: activeColor,
            badgeLetter: i == letterSlot ? nextLetter : null,
          );
          if (rescue != null) {
            tray[i] = rescue;
            immediateFits++;
          }
        }
      }
    }
    selected = 0;

    // Mystery Steam: shrouds one piece if enabled and odds met (never shroud the letter piece)
    if (_storage.enableMysterySteam && _rng.nextDouble() < 0.35) {
      steamedTraySlot = letterSlot == 2 ? 1 : 2;
    } else {
      steamedTraySlot = null;
    }
  }

  void _recordUndoState() {
    _undoStack.add(UndoState(
      cells: List<int>.from(board.cells),
      obstacles: Set<int>.from(board.obstacles),
      gems: Set<int>.from(board.gems),
      phantoms: Set<int>.from(board.phantoms),
      goldCells: Set<int>.from(board.goldCells),
      glazedCells: Set<int>.from(board.glazedCells),
      chiliBombs: Map<int, int>.from(board.chiliBombs),
      steamedTraySlot: steamedTraySlot,
      tray: List<Piece?>.from(tray),
      heldPiece: heldPiece,
      selected: selected,
      score: score,
      combo: combo,
      movesRemaining: movesRemaining,
      flavorCharge: flavorCharge,
      nextWave: nextWave,
      movesUntilWave: movesUntilWave,
      isPhantomActive: isPhantomActive,
      phantomStealCountdown: phantomStealCountdown,
      sameColorTurnsRemaining: sameColorTurnsRemaining,
      waveColor: waveColor,
      rivalSpeech: rivalSpeech,
      announcementText: announcementText,
      gridSize: board.gridSize,
      blackoutState: _storage.enableQuadrantBlackout ? blackoutState.copy() : null,
      wordRow: board.wordRow,
      wordStartCol: board.wordStartCol,
      targetWord: board.targetWord,
      claimedWordOffsets: Set<int>.from(board.claimedWordOffsets),
      sushiKeystoneOffset: board.sushiKeystoneOffset,
      standaloneSushiCell: board.standaloneSushiCell,
    ));
    if (_undoStack.length > 8) {
      _undoStack.removeAt(0);
    }
  }

  void _unlockPiece(Piece p) {
    if (!p.isLocked) return;
    _recordUndoState();
    setState(() {
      final unlocked = p.copyWith(isLocked: false);
      if (isHoldSelected && heldPiece == p) {
        heldPiece = unlocked;
      } else {
        final idx = tray.indexOf(p);
        if (idx != -1) {
          tray[idx] = unlocked;
        }
      }
      _setAnnouncement("🔓 PIECE UNLOCKED! Full stretch abilities restored!");
    });
    _audio.playLock();
    _haptics.gridSnapTick();
  }

  void _showUndoDialog() {
    if (_undoStack.isEmpty) {
      final isLight = _storage.isLightTheme;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text("No moves to undo!"),
          duration: const Duration(seconds: 1),
          backgroundColor: isLight ? const Color(0xFFE5EBF5) : const Color(0xFF1E2130),
        ),
      );
      return;
    }

    AdService().showRewardedAd(
      context,
      onRewardEarned: _performUndo,
    );
  }

  void _performUndo() {
    if (_undoStack.isEmpty) return;
    final lastState = _undoStack.removeLast();
    setState(() {
      _clearHintSpot();
      if (board.gridSize != lastState.gridSize) {
        currentGridSize = lastState.gridSize;
        board = Board(gridSize: lastState.gridSize);
      }
      board.cells.setAll(0, lastState.cells);
      board.obstacles.clear();
      board.obstacles.addAll(lastState.obstacles);
      board.gems.clear();
      board.gems.addAll(lastState.gems);
      board.phantoms.clear();
      board.phantoms.addAll(lastState.phantoms);
      board.goldCells.clear();
      board.goldCells.addAll(lastState.goldCells);
      board.glazedCells.clear();
      board.glazedCells.addAll(lastState.glazedCells);
      board.chiliBombs.clear();
      board.chiliBombs.addAll(lastState.chiliBombs);
      steamedTraySlot = lastState.steamedTraySlot;
      if (lastState.blackoutState != null && _storage.enableQuadrantBlackout) {
        blackoutState = lastState.blackoutState!.copy();
        _syncBlackoutToBoard();
      } else {
        board.darkQuadrants.clear();
        board.spotlightCaches.clear();
      }
      board.wordRow = lastState.wordRow;
      board.wordStartCol = lastState.wordStartCol;
      board.targetWord = lastState.targetWord;
      board.claimedWordOffsets
        ..clear()
        ..addAll(lastState.claimedWordOffsets);
      board.sushiKeystoneOffset = lastState.sushiKeystoneOffset;
      board.standaloneSushiCell = lastState.standaloneSushiCell;

      tray = List.from(lastState.tray);
      heldPiece = lastState.heldPiece;
      isHoldSelected = false;
      selected = lastState.selected;
      score = lastState.score;
      combo = lastState.combo;
      movesRemaining = lastState.movesRemaining;
      flavorCharge = lastState.flavorCharge;
      nextWave = lastState.nextWave;
      movesUntilWave = lastState.movesUntilWave;
      isPhantomActive = lastState.isPhantomActive;
      phantomStealCountdown = lastState.phantomStealCountdown;
      sameColorTurnsRemaining = lastState.sameColorTurnsRemaining;
      waveColor = lastState.waveColor;
      rivalSpeech = lastState.rivalSpeech;
      announcementText = "↩️ Move Undone!";
      gameOver = false;
      _resetPlacementTimer();
    });
    _audio.playSnap();
    _haptics.levelMasteredRhythm();
  }

  Offset _toStack(Offset global) {
    final box = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    return box == null ? global : box.globalToLocal(global);
  }

  /// Top-left board cell for the dragged piece (dynamic finger anchor matching floating piece)
  (int, int) _targetCell(double cell, Dims d, [Offset? pos]) {
    final box = _boardKey.currentContext?.findRenderObject() as RenderBox?;
    final p = pos ?? dragPos;
    if (box == null || p == null) return (-99, -99);
    final blockW = d.w * cell;
    final topGlobal = calculateTopAnchor(p.dy, d.h, cell);
    final leftGlobal = p.dx - blockW / 2;
    final localTopLeft = box.globalToLocal(Offset(leftGlobal, topGlobal));
    return ((localTopLeft.dx / cell).round(), (localTopLeft.dy / cell).round());
  }

  /// Uses 100 points to permanently reserve a piece into the Hold slot
  /// or swap the held piece with the currently selected tray piece.
  void _holdPiece() {
    final p = currentSelectedPiece;
    if (p == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Select a piece to reserve!"),
          duration: Duration(seconds: 1),
          backgroundColor: Color(0xFF1E2130),
        ),
      );
      return;
    }

    if (score < 100 && heldPiece == null) {
      _setAnnouncement("⚠️ Need 100 pts to reserve a piece! (Score: $score)");
      _audio.playRejectionWobble();
      _haptics.deviationWarning();
      return;
    }

    _recordUndoState();

    setState(() {
      if (isHoldSelected) {
        // Unselect hold slot
        isHoldSelected = false;
        final nextIdx = tray.indexWhere((e) => e != null);
        if (nextIdx != -1) selected = nextIdx;
        _setAnnouncement("Hold slot unselected.");
        return;
      }

      final cur = tray[selected];
      if (cur == null) return;

      if (heldPiece == null) {
        score -= 100;
        heldPiece = cur;
        tray[selected] = null;
        if (tray.every((e) => e == null)) {
          _refill();
        } else {
          selected = tray.indexWhere((e) => e != null);
        }
        _setAnnouncement("📥 Reserved Area ${heldPiece!.area} piece for 100 pts!");
      } else {
        final fusionCheck = evaluatePieceFusion(cur, heldPiece!);
        if (fusionCheck == FusionCheckResult.valid) {
          final fused = fusePieces(cur, heldPiece!);
          heldPiece = fused;
          tray[selected] = null;
          if (fused.isBlast) {
            score += 300;
            _setAnnouncement(
              "💥 ALCHEMY CROSS BLAST FORGED! 4 colors mixed! Place to blast ${fused.dims.w}×${fused.dims.h} cross laser! +300 PTS",
            );
            _audio.playSuccess();
          } else {
            score += 100;
            _setAnnouncement(
              "🧪 ALCHEMY FUSION! Mixed ${fused.fusedColors.length}/4 colors (${kColorNames[fused.color]} Area ${cur.area})! +100 PTS",
            );
            _audio.playLock();
          }
          if (tray.every((e) => e == null)) {
            _refill();
          } else {
            selected = tray.indexWhere((e) => e != null);
          }
          _haptics.levelMasteredRhythm();
          return;
        } else if (fusionCheck != FusionCheckResult.areaMismatch) {
          _setAnnouncement(_fusionRejectionMessage(fusionCheck));
          _audio.playRejectionWobble();
          _haptics.deviationWarning();
          return;
        } else if (heldPiece!.fusedColors.length > 1 || heldPiece!.isBlast) {
          _setAnnouncement(
            "🛡️ Merged piece in HOLD is protected! Match Area ${heldPiece!.area} to fuse or place it.",
          );
          _audio.playRejectionWobble();
          _haptics.deviationWarning();
          return;
        } else {
          // Swap requires 100 pts when areas differ
          if (score < 100) {
            _setAnnouncement("⚠️ Need 100 pts to swap held piece! (Score: $score)");
            _audio.playRejectionWobble();
            _haptics.deviationWarning();
            return;
          }
          score -= 100;
          final temp = heldPiece;
          heldPiece = cur;
          tray[selected] = temp;
          _setAnnouncement("🔄 Swapped held piece for 100 pts! (Areas ${cur.area} vs ${temp!.area})");
        }
      }
    });

    _audio.playSnap();
    _haptics.gridSnapTick();
  }

  String _fusionRejectionMessage(FusionCheckResult res) {
    switch (res) {
      case FusionCheckResult.sameVisibleColor:
        return "⚠️ Mix DIFFERENT colors to fuse! Same-color pieces cannot merge.";
      case FusionCheckResult.duplicateIngredientColor:
        return "⚠️ That color is already mixed in! Use a new color.";
      case FusionCheckResult.alreadyMaxedBlast:
        return "💥 Already a 4/4 Blast Bomb! Place it on the board.";
      case FusionCheckResult.areaMismatch:
        return "⚠️ Matching Area required to fuse pieces.";
      case FusionCheckResult.valid:
        return "";
    }
  }

  bool _isStrictDropOnSlot(GlobalKey key, Offset dropPos) {
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return false;
    final strictBounds = box.paintBounds.deflate(3.0);
    return strictBounds.contains(box.globalToLocal(dropPos));
  }

  _DragTargetResolution _resolveDragTarget(
    double cell,
    int slot,
    Piece p,
    Offset dropPos,
  ) {
    final boardBox = _boardKey.currentContext?.findRenderObject() as RenderBox?;
    final bool inTrayBand = boardBox != null &&
        boardBox.hasSize &&
        dropPos.dy > boardBox.localToGlobal(Offset(0, boardBox.size.height)).dy + 5.0;

    if (inTrayBand) {
      if (slot != -1 && _isStrictDropOnSlot(_holdKey, dropPos)) {
        final valid = heldPiece == null
            ? score >= 100
            : (evaluatePieceFusion(p, heldPiece!) == FusionCheckResult.valid ||
                (p.area != heldPiece!.area &&
                    heldPiece!.fusedColors.length == 1 &&
                    !heldPiece!.isBlast &&
                    score >= 100));
        return _DragTargetResolution(
          kind: _DragTargetKind.holdSlot,
          boxDropValid: valid,
        );
      }

      for (var ti = 0; ti < 3; ti++) {
        if (ti == slot) continue;
        if (steamedTraySlot == ti) continue;
        final targetPiece = tray[ti];
        if (targetPiece != null && _isStrictDropOnSlot(_slotKeys[ti], dropPos)) {
          final valid = evaluatePieceFusion(p, targetPiece) == FusionCheckResult.valid;
          return _DragTargetResolution(
            kind: _DragTargetKind.traySlot,
            trayIndex: ti,
            boxDropValid: valid,
          );
        }
      }

      return const _DragTargetResolution(kind: _DragTargetKind.none);
    }

    final t = _targetCell(cell, p.dims, dropPos);
    final canPlaceBoard = board.canPlace(
      p.dims,
      t.$1,
      t.$2,
      badgeLetter: p.badgeLetter,
      badgeCellOffset: p.badgeCellOffset,
    );
    return _DragTargetResolution(
      kind: _DragTargetKind.board,
      boardCol: t.$1,
      boardRow: t.$2,
      canPlaceOnBoard: canPlaceBoard,
    );
  }

  void _endDrag(double cell) {
    final slot = dragSlot;
    if (slot == null) return;
    final p = slot == -1 ? heldPiece : tray[slot];
    final dropPos = dragPos;

    setState(() {
      dragSlot = null;
      dragPos = null;
    });

    if (p == null) return;

    final resolution = dropPos == null
        ? const _DragTargetResolution(kind: _DragTargetKind.none)
        : _resolveDragTarget(cell, slot, p, dropPos);

    // 1. Hold Slot Drop (Reserve, Distinct-Color Fusion, or Different-Area Swap)
    if (resolution.kind == _DragTargetKind.holdSlot && slot != -1) {
      if (heldPiece == null) {
        if (score < 100) {
          _setAnnouncement("⚠️ Need 100 pts to reserve a piece in Hold!");
          _audio.playRejectionWobble();
          _haptics.deviationWarning();
          return;
        }
        _recordUndoState();
        setState(() {
          _clearHintSpot();
          score -= 100;
          heldPiece = p;
          tray[slot] = null;
          if (tray.every((e) => e == null)) {
            _refill();
          } else {
            selected = tray.indexWhere((e) => e != null);
          }
          _setAnnouncement("📥 Reserved Area ${p.area} piece in Hold (-100 PTS)!");
        });
        _audio.playSnap();
        _haptics.gridSnapTick();
        return;
      }

      final fusionCheck = evaluatePieceFusion(p, heldPiece!);
      if (fusionCheck == FusionCheckResult.valid) {
        _recordUndoState();
        final fused = fusePieces(p, heldPiece!);
        setState(() {
          heldPiece = fused;
          tray[slot] = null;
          if (fused.isBlast) {
            score += 300;
            _setAnnouncement(
              "💥 ALCHEMY CROSS BLAST FORGED! 4 colors mixed into ${fused.dims.w}×${fused.dims.h}! Place to blast cross laser! +300 PTS",
            );
          } else {
            score += 100;
            _setAnnouncement(
              "🧪 ALCHEMY FUSION! Mixed ${fused.fusedColors.length}/4 colors (${kColorNames[fused.color]} Area ${p.area})! +100 PTS",
            );
          }
          if (tray.every((e) => e == null)) {
            _refill();
          } else {
            selected = tray.indexWhere((e) => e != null);
          }
        });
        if (fused.isBlast) {
          _audio.playSuccess();
        } else {
          _audio.playLock();
        }
        _haptics.levelMasteredRhythm();
        return;
      }

      if (fusionCheck != FusionCheckResult.areaMismatch) {
        _setAnnouncement(_fusionRejectionMessage(fusionCheck));
        _audio.playRejectionWobble();
        _haptics.deviationWarning();
        return;
      }

      if (heldPiece!.fusedColors.length > 1 || heldPiece!.isBlast) {
        _setAnnouncement(
          "🛡️ Merged piece in HOLD is protected! Match Area ${heldPiece!.area} to fuse or place it.",
        );
        _audio.playRejectionWobble();
        _haptics.deviationWarning();
        return;
      }

      // Different areas -> Swap only if HOLD holds an unmerged 1/4 piece and player has 100 pts
      if (score >= 100) {
        _recordUndoState();
        setState(() {
          score -= 100;
          final temp = heldPiece;
          heldPiece = p;
          tray[slot] = temp;
          _setAnnouncement("🔄 Swapped held piece for 100 pts! (Areas ${p.area} vs ${temp!.area})");
        });
        _audio.playSnap();
        _haptics.gridSnapTick();
      } else {
        _setAnnouncement("⚠️ Matching Area required to Fuse (${p.area} vs ${heldPiece!.area})! Or 100 pts to Swap.");
        _audio.playRejectionWobble();
        _haptics.deviationWarning();
      }
      return;
    }

    // 2. Tray Slot Drop (Distinct-Color Fusion only; reject same-color / duplicate-color)
    if (resolution.kind == _DragTargetKind.traySlot && resolution.trayIndex != null) {
      final ti = resolution.trayIndex!;
      final targetPiece = tray[ti];
      if (targetPiece != null) {
        final fusionCheck = evaluatePieceFusion(p, targetPiece);
        if (fusionCheck == FusionCheckResult.valid) {
          _recordUndoState();
          final fused = fusePieces(p, targetPiece);
          setState(() {
            if (slot == -1) {
              // Keep upgraded cauldron piece safely inside HOLD!
              heldPiece = fused;
              isHoldSelected = false;
              tray[ti] = null;
              if (tray.every((e) => e == null)) {
                _refill();
              } else {
                selected = tray.indexWhere((e) => e != null);
              }
            } else {
              tray[ti] = fused;
              tray[slot] = null;
              if (tray.every((e) => e == null)) {
                _refill();
              } else {
                selected = ti;
              }
            }
            if (fused.isBlast) {
              score += 300;
              _setAnnouncement(
                "💥 ALCHEMY CROSS BLAST FORGED! 4 colors mixed into ${fused.dims.w}×${fused.dims.h}! Place to blast cross laser! +300 PTS",
              );
            } else {
              score += 100;
              _setAnnouncement(
                "🧪 ALCHEMY FUSION! Mixed ${fused.fusedColors.length}/4 colors into ${kColorNames[fused.color]} Area ${p.area}! +100 PTS",
              );
            }
          });
          if (fused.isBlast) {
            _audio.playSuccess();
          } else {
            _audio.playLock();
          }
          _haptics.levelMasteredRhythm();
          return;
        } else {
          _setAnnouncement(_fusionRejectionMessage(fusionCheck));
          _audio.playRejectionWobble();
          _haptics.deviationWarning();
          return;
        }
      }
    }

    // 3. Otherwise attempt board placement
    final t = _targetCell(cell, p.dims, dropPos);
    final ok = board.canPlace(
      p.dims,
      t.$1,
      t.$2,
      badgeLetter: p.badgeLetter,
      badgeCellOffset: p.badgeCellOffset,
    );

    if (ok) {
      _clearHintSpot();
      if (slot == -1) {
        _commitHeldPiece(t.$1, t.$2);
      } else {
        _commit(slot, t.$1, t.$2);
      }
    } else {
      _audio.playClick();
      _haptics.deviationWarning();
      // Explain clearly why the drop failed & highlight a valid spot if one exists
      bool droppedInDark = false;
      if (_storage.enableQuadrantBlackout && board.darkQuadrants.isNotEmpty) {
        for (int dy = 0; dy < p.dims.h && !droppedInDark; dy++) {
          for (int dx = 0; dx < p.dims.w; dx++) {
            final rr = t.$2 + dy;
            final cc = t.$1 + dx;
            if (rr >= 0 &&
                rr < board.gridSize &&
                cc >= 0 &&
                cc < board.gridSize &&
                board.darkQuadrants.contains(QuadrantBlackoutState.quadrantOf(rr, cc, board.gridSize))) {
              droppedInDark = true;
              break;
            }
          }
        }
      }
      if (droppedInDark) {
        _setAnnouncement("🔒 Blackout Zone! Place in the ☀️ PLAY HERE half (or tap 🔦 Spin ↻)!");
      } else {
        final spot = board.findFirstValidSpot(p);
        if (spot != null) {
          _hintSpotTimer?.cancel();
          setState(() {
            _hintSpot = (c: spot.c, r: spot.r, dims: spot.dims);
          });
          _setAnnouncement(
            spot.formIndex != p.index
                ? "💡 Stretch ↔/↕ to ${spot.dims.w}×${spot.dims.h} for the highlighted spot!"
                : "💡 Try the highlighted spot in the ☀️ PLAY HERE zone!",
          );
          _hintSpotTimer = Timer(const Duration(milliseconds: 2200), () {
            if (mounted) setState(() => _hintSpot = null);
          });
        }
      }
    }
  }

  void _playClearFeedback({
    required bool cleared,
    required bool isMono,
    int chiliDefused = 0,
    int phantomsPurged = 0,
    int obstaclesDestroyed = 0,
    int glazeCracked = 0,
  }) {
    if (chiliDefused > 0) {
      _audio.playChiliDefuseChime();
      _haptics.levelMasteredRhythm();
    } else if (phantomsPurged > 0) {
      _audio.playPhantomClearChime();
      _haptics.levelMasteredRhythm();
    } else if (obstaclesDestroyed > 0) {
      _audio.playWasabiClearChime();
      _haptics.levelMasteredRhythm();
    } else if (glazeCracked > 0) {
      _audio.playGlazeClearChime();
      _haptics.levelMasteredRhythm();
    } else if (isMono || cleared) {
      _audio.playSuccess();
      _haptics.levelMasteredRhythm();
    } else {
      _audio.playSnap();
      _haptics.gridSnapTick();
    }
  }

  Future<void> _openSushiKeystoneGate({required String title}) async {
    setState(() => isSushiGateOpen = true);
    final puzzle = MiniSushiEngine.generatePuzzle(
      _rng,
      enableMirror: _storage.enableMirrorRotation,
      enableGroup: _storage.enableGroupRotation,
    );
    final solved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SushiGateDialog(
        initialBoard: puzzle,
        gateName: title,
        enableMirror: _storage.enableMirrorRotation,
        enableGroup: _storage.enableGroupRotation,
        targetPiecesToClear: 3,
        rewardLabel: '⚡ SUSHI SWAP SOLVED! +${_scaledPoints(250)} PTS & Stones Purged!',
      ),
    );
    if (!mounted) return;
    setState(() => isSushiGateOpen = false);

    if (solved == true) {
      setState(() {
        final bonus = _scaledPoints(250);
        score += bonus;
        flavorCharge = min(1.0, flavorCharge + 0.25);
        final purged = board.purgeHazards(2, _rng);
        _setAnnouncement(
          purged > 0
              ? "🍣 SUSHI SWAP! +$bonus PTS & Purged $purged Hazard(s)!"
              : "🍣 SUSHI SWAP SOLVED! +$bonus PTS & +25% Matcha!",
        );
        if (score > best) {
          best = score;
          _storage.saveStretchBlocksHighScore(best);
        }
        _saveSession();
      });
      _audio.playSuccess();
      _haptics.levelMasteredRhythm();
    } else {
      setState(() {
        score += _scaledPoints(50);
        _setAnnouncement("🍣 Keystone claimed (+${_scaledPoints(50)} PTS)!");
        _saveSession();
      });
    }
  }

  void _applyLineClearRewards(
    LineClearResult res, {
    bool isBlast = false,
    int blastScore = 0,
  }) {
    if (res.lines <= 0) return;
    combo++;
    var lineScore = _scaledPoints(res.lines * res.lines * board.gridSize * combo);

    if (res.monochromeLines > 0) {
      lineScore *= 5;
      final monoBonus = _scaledPoints(res.monochromeLines * 1000);
      score += monoBonus;
      _setAnnouncement("🌟 PURE FLAVOR 10×100 BONUS! +$monoBonus PTS! 🌟");
    } else if (res.wordRowsCleared > 0) {
      final oldWord = board.targetWord ?? 'MISO';
      final wordPts = _scaledPoints(400);
      score += wordPts;
      _setAnnouncement("🐝 WORD BLAST '$oldWord'! +$wordPts PTS! 💥");
      if (_storage.enableSpellingBeeRow) {
        _assignCenterWord(previousWord: oldWord);
      }
    } else if (isBlast) {
      _setAnnouncement("💥 CROSS BLAST & LINE CLEAR! +${blastScore + lineScore} PTS!");
    } else {
      _setAnnouncement("✨ LINE CLEAR! +$lineScore PTS (Combo x$combo)");
    }
    score += lineScore;

    if (res.gemsCollected > 0) {
      gemsCollected += res.gemsCollected;
      score += _scaledPoints(res.gemsCollected * 100);
    }

    if (res.cachesCollected > 0) {
      final cPts = _scaledPoints(res.cachesCollected * 120);
      score += cPts;
      flavorCharge = min(1.0, flavorCharge + res.cachesCollected * 0.20);
      _setAnnouncement("🔦 LIT-ZONE CACHE CLEARED! +$cPts PTS!");
    }

    if (res.glazeCracked > 0) {
      _setAnnouncement("🧊 CRACKED ${res.glazeCracked} Ice Glaze(s)! 1 more clear to shatter!");
    }

    if (res.chiliDefused > 0) {
      final chPts = _scaledPoints(res.chiliDefused * 200);
      score += chPts;
      _setAnnouncement("🌶️ DEFUSED ${res.chiliDefused} Chili Bomb(s)! +$chPts PTS! 🎉");
    }

    if (res.obstaclesDestroyed > 0) {
      final obsBonus = _scaledPoints(res.monochromeLines > 0 ? 300 : 150);
      score += res.obstaclesDestroyed * obsBonus;
      _setAnnouncement(res.monochromeLines > 0
          ? "💥 PURE FLAVOR OVERLOAD! Wasabi obliterated! +${res.obstaclesDestroyed * obsBonus}!"
          : "💥 CRUSHED ${res.obstaclesDestroyed} Wasabi Rock(s)! +${res.obstaclesDestroyed * obsBonus}!");
    }

    if (res.phantomsPurged > 0) {
      if (res.monochromeLines > 0) {
        final phPts = _scaledPoints(res.phantomsPurged * 250);
        score += phPts;
        flavorCharge = 1.0;
        _setAnnouncement("💥 CRITICAL PURIFICATION! +$phPts & CLEANSE FULL!");
      } else {
        final phPts = _scaledPoints(res.phantomsPurged * 120);
        score += phPts;
        _setAnnouncement("✨ PURGED ${res.phantomsPurged} Phantom Block(s)! +$phPts!");
      }
      if (board.phantoms.isEmpty && isPhantomActive) {
        isPhantomActive = false;
        score += _scaledPoints(150);
        rivalSpeech = "No! My phantom was banished! 👻💥";
      }
    }

    flavorCharge = min(1.0, flavorCharge + res.lines * 0.35);
  }

  Future<void> _executePlacement({required int slot, required int c, required int r}) async {
    final p = slot == -1 ? heldPiece : tray[slot];
    if (p == null) return;

    var cleared = false;
    var isMono = false;
    var totalChiliDefused = 0;
    var totalPhantomsPurged = 0;
    var totalObstaclesDestroyed = 0;
    var totalGlazeCracked = 0;
    var blastScore = 0;
    var blastedCells = 0;
    late ({int? claimedOffset, bool hitSushiKeystone, bool hitStandaloneSushi}) placeRes;

    _recordUndoState();

    setState(() {
      _consecutiveTimeouts = 0;
      placeRes = board.place(
        p.dims,
        p.color,
        c,
        r,
        isGold: p.isGold,
        badgeLetter: p.badgeLetter,
        badgeCellOffset: p.badgeCellOffset,
      );
      final pointMultiplier = p.isGold ? 2 : 1;
      final addedPoints = _scaledPoints(p.area * pointMultiplier);
      score += addedPoints;

      if (placeRes.claimedOffset != null && board.targetWord != null) {
        final ch = board.targetWord![placeRes.claimedOffset!];
        final stampPts = _scaledPoints(100);
        score += stampPts;
        _setAnnouncement("🐝 STAMPED '$ch'! +$stampPts PTS & 2× Gold!");
      }

      final footCaches = board.collectLitCachesInFootprint(p.dims, c, r);
      if (footCaches > 0) {
        blackoutState.litCaches.clear();
        blackoutState.litCaches.addAll(board.spotlightCaches);
        final cachePts = _scaledPoints(footCaches * 120);
        score += cachePts;
        flavorCharge = min(1.0, flavorCharge + footCaches * 0.20);
        _setAnnouncement("🔦 LIT-ZONE CACHE FOUND! +$cachePts PTS!");
      }

      if (steamedTraySlot != null) {
        steamedTraySlot = null;
        _setAnnouncement("🌫️ Mystery Steam dispersed! Tray piece revealed.");
      }

      if (p.isGold && placeRes.claimedOffset == null) {
        _setAnnouncement("⭐ 2X GOLD BONUS! +$addedPoints PTS!");
      }

      if (currentMode != BentoMode.endless) {
        movesRemaining--;
      }

      if (slot == -1) {
        heldPiece = null;
        isHoldSelected = false;
      } else {
        tray[slot] = null;
      }
    });

    // 1. Trigger Sushi Swap Keystone or Standalone Token if hit
    if (_storage.enableSushiSwapRow && (placeRes.hitSushiKeystone || placeRes.hitStandaloneSushi)) {
      await _openSushiKeystoneGate(
        title: placeRes.hitSushiKeystone
            ? '🍣 Keystone Sushi Swap (3 pcs)'
            : '🍣 Lit-Zone Sushi Swap (3 pcs)',
      );
      if (!mounted) return;
      if (placeRes.hitStandaloneSushi && !_storage.enableSpellingBeeRow) {
        setState(() => _spawnStandaloneSushiToken());
      }
    }

    // 2. Trigger Center Word Blast if all letters of targetWord are claimed!
    if (_storage.enableSpellingBeeRow &&
        board.targetWord != null &&
        board.claimedWordOffsets.length >= board.targetWord!.length) {
      final wordBlastRes = board.executeWordCenterBlast();
      totalChiliDefused += wordBlastRes.chiliDefused;
      totalPhantomsPurged += wordBlastRes.phantomsPurged;
      totalObstaclesDestroyed += wordBlastRes.obstaclesDestroyed;
      totalGlazeCracked += wordBlastRes.glazeCracked;
      cleared = true;
      setState(() => _applyLineClearRewards(wordBlastRes));
    }

    // 3. Normal line clears + Alchemy Cross Blast (detect full lines BEFORE blast erases epicenter!)
    if (p.isBlast) {
      final combined = board.clearLinesAndCrossBlast(p.dims, c, r);
      final res = combined.lineRes;
      final blastRes = combined.blastRes;

      blastedCells = blastRes.lines;
      totalChiliDefused += res.chiliDefused + blastRes.chiliDefused;
      totalPhantomsPurged += res.phantomsPurged + blastRes.phantomsPurged;
      totalObstaclesDestroyed += res.obstaclesDestroyed + blastRes.obstaclesDestroyed;
      totalGlazeCracked += res.glazeCracked + blastRes.glazeCracked;
      isMono = res.monochromeLines > 0;
      cleared = true;

      blastScore = _scaledPoints(
        blastRes.lines * 75 +
            blastRes.obstaclesDestroyed * 200 +
            blastRes.phantomsPurged * 250,
      );

      setState(() {
        score += blastScore;
        flavorCharge = min(1.0, flavorCharge + 0.40);
        if (res.lines > 0) {
          _applyLineClearRewards(res, isBlast: true, blastScore: blastScore);
        } else if (blastedCells > 0) {
          _setAnnouncement(
            "💥 CROSS BLAST (${p.dims.w}×${p.dims.h})! Cleared $blastedCells cells (+$blastScore PTS)! 🚀",
          );
        } else {
          _setAnnouncement("💥 CROSS BLAST (${p.dims.w}×${p.dims.h}) EXECUTED!");
        }
      });
    } else {
      final res = board.clearLines();
      if (res.lines > 0) {
        totalChiliDefused += res.chiliDefused;
        totalPhantomsPurged += res.phantomsPurged;
        totalObstaclesDestroyed += res.obstaclesDestroyed;
        totalGlazeCracked += res.glazeCracked;
        isMono = res.monochromeLines > 0;
        cleared = true;
        setState(() {
          _applyLineClearRewards(res);
        });
      } else if (!cleared) {
        setState(() => combo = 0);
      }
    }

    setState(() {
      _progressChiliBombs();

      if (slot != -1 && currentMode == BentoMode.endless) {
        if (isPhantomActive) {
          phantomStealCountdown--;
          if (phantomStealCountdown <= 0) {
            final stolen = min(score, 120);
            score = max(0, score - stolen);
            announcementText = "😱 Phantom stole $stolen points!";
            rivalSpeech = "Muahaha! Siphoned $stolen points! 👻";
            _audio.playRejectionWobble();
            _haptics.deviationWarning();
            isPhantomActive = false;
            board.phantoms.clear();
            _updateNextWaveIndicator();
            movesUntilWave = 5;
          } else {
            rivalSpeech = "👻 Phantom stealing in $phantomStealCountdown moves!";
          }
        } else {
          movesUntilWave--;
          if (movesUntilWave <= 0) {
            _triggerWave();
          } else {
            _updateNextWaveIndicator();
          }
        }
      }

      if (currentMode == BentoMode.daily) {
        if ((gemsCollected >= gemGoal || score >= scoreGoal) && !objectiveCompleted) {
          _completeDailyChallenge();
        } else if (movesRemaining <= 0 && !objectiveCompleted) {
          gameOver = true;
        }
      } else if (currentMode == BentoMode.quest) {
        if (gemsCollected >= gemGoal && score >= scoreGoal && !objectiveCompleted) {
          _completeQuestStage();
        } else if (movesRemaining <= 0 && !objectiveCompleted) {
          gameOver = true;
        }
      }

      if (tray.every((e) => e == null)) {
        _refill();
      } else if (tray[selected] == null) {
        selected = tray.indexWhere((e) => e != null);
      }

      _resetPlacementTimer();

      if (score > best) {
        best = score;
        _storage.saveStretchBlocksHighScore(best);
      }

      if (!_ensurePlayableOrRescue()) {
        gameOver = true;
      }
    });

    _playClearFeedback(
      cleared: cleared,
      isMono: isMono,
      chiliDefused: totalChiliDefused,
      phantomsPurged: totalPhantomsPurged,
      obstaclesDestroyed: totalObstaclesDestroyed,
      glazeCracked: totalGlazeCracked,
    );

    if (gameOver && !objectiveCompleted) {
      AdService().maybeShowGameOverInterstitial(context);
      _audio.playRejectionWobble();
      _haptics.deviationWarning();
      unawaited(_storage.clearActiveStretchGame());
    } else {
      _saveSession();
    }
  }

  void _commitHeldPiece(int c, int r) {
    unawaited(_executePlacement(slot: -1, c: c, r: r));
  }

  void _commit(int slot, int c, int r) {
    unawaited(_executePlacement(slot: slot, c: c, r: r));
  }

  void _progressChiliBombs() {
    final explodedChilis = <int>[];
    board.chiliBombs.forEach((idx, fuse) {
      final nextFuse = fuse - 1;
      board.chiliBombs[idx] = nextFuse;
      if (nextFuse <= 0) {
        explodedChilis.add(idx);
      }
    });

    for (final cIdx in explodedChilis) {
      board.chiliBombs.remove(cIdx);
      final cx = cIdx % board.gridSize;
      final cy = cIdx ~/ board.gridSize;
      final neighbors = <int>[];
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          if (dx == 0 && dy == 0) continue;
          final nx = cx + dx;
          final ny = cy + dy;
          if (nx >= 0 && nx < board.gridSize && ny >= 0 && ny < board.gridSize) {
            final nIdx = ny * board.gridSize + nx;
            if (board.cells[nIdx] != -1 &&
                !board.obstacles.contains(nIdx) &&
                !board.phantoms.contains(nIdx)) {
              neighbors.add(nIdx);
            }
          }
        }
      }
      neighbors.shuffle(_rng);
      final vaporized = neighbors.take(3).toList();
      for (final v in vaporized) {
        board.cells[v] = -1;
        board.goldCells.remove(v);
        board.glazedCells.remove(v);
      }
      _setAnnouncement("💥 CHILI EXPLODED! Vaporized ${vaporized.length} nearby blocks!");
      _audio.playRejectionWobble();
      _haptics.deviationWarning();
    }
  }

  void _updateNextWaveIndicator() {
    if (_storage.enabledObstacleCount == 0) {
      rivalSpeech = "🌿 Pure Zen Mode active! Enjoy peaceful play.";
      return;
    }
    switch (nextWave) {
      case WaveType.phantom:
        rivalSpeech = "👻 Phantom strikes in $movesUntilWave moves!";
        break;
      case WaveType.wasabi:
        rivalSpeech = "🪨 Wasabi drops in $movesUntilWave moves!";
        break;
      case WaveType.frozenGlaze:
        rivalSpeech = "🧊 Frozen Glaze in $movesUntilWave moves!";
        break;
      case WaveType.chiliBomb:
        rivalSpeech = "🌶️ Chili Bomb in $movesUntilWave moves!";
        break;
      case WaveType.sameColor:
        rivalSpeech = "🌈 Pure Flavor in $movesUntilWave moves!";
        break;
    }
  }

  void _triggerWave() {
    final available = <WaveType>[];
    if (_storage.enablePhantom) available.add(WaveType.phantom);
    if (_storage.enableWasabi) available.add(WaveType.wasabi);
    if (_storage.enableFrozenGlaze) available.add(WaveType.frozenGlaze);
    if (_storage.enableChiliBomb) available.add(WaveType.chiliBomb);
    // Always provide the rewarding same-color surge
    available.add(WaveType.sameColor);

    WaveType toTrigger = nextWave;
    if (!available.contains(toTrigger)) {
      toTrigger = available.first;
    }

    switch (toTrigger) {
      case WaveType.phantom:
        _spawnPhantomAttack();
        break;
      case WaveType.wasabi:
        _spawnWasabiDrop();
        break;
      case WaveType.frozenGlaze:
        _spawnFrozenGlaze();
        break;
      case WaveType.chiliBomb:
        _spawnChiliBomb();
        break;
      case WaveType.sameColor:
        _startSameColorSurge();
        break;
    }

    final nextIdx = (available.indexOf(toTrigger) + 1) % available.length;
    nextWave = available[nextIdx];
    movesUntilWave = 6;
  }

  void _spawnFrozenGlaze() {
    final placed = <int>[];
    for (var i = 0; i < board.gridSize * board.gridSize; i++) {
      if (board.cells[i] != -1 &&
          !board.glazedCells.contains(i) &&
          !board.chiliBombs.containsKey(i)) {
        placed.add(i);
      }
    }
    if (placed.isEmpty) {
      _startSameColorSurge();
      return;
    }
    placed.shuffle(_rng);
    final count = min(2, placed.length);
    for (var i = 0; i < count; i++) {
      board.glazedCells.add(placed[i]);
    }
    rivalSpeech = "🧊 Frozen Soy Glaze! 2 line clears needed to break!";
    _setAnnouncement("🧊 FROZEN SOY GLAZE! Blocks coated in ice (requires 2 line clears)");
    _audio.playSnap();
    _haptics.deviationWarning();
  }

  void _spawnChiliBomb() {
    final totalHazards = board.obstacles.length + board.phantoms.length + board.chiliBombs.length;
    if (totalHazards >= _maxBoardHazards) {
      _startSameColorSurge();
      return;
    }
    final wordCells = _centerWordCellIndices();
    final empty = <int>[];
    for (var i = 0; i < board.gridSize * board.gridSize; i++) {
      if (board.cells[i] == -1 &&
          !board.obstacles.contains(i) &&
          !board.phantoms.contains(i) &&
          !board.chiliBombs.containsKey(i) &&
          !wordCells.contains(i) &&
          !blackoutState.isIndexDark(i, board.gridSize)) {
        empty.add(i);
      }
    }
    if (empty.isEmpty) {
      _startSameColorSurge();
      return;
    }
    empty.shuffle(_rng);
    final idx = empty.first;
    board.chiliBombs[idx] = 5;
    rivalSpeech = "🌶️ Spicy Chili Bomb dropped! Clear line to defuse in 5 moves!";
    _setAnnouncement("🌶️ SPICY CHILI BOMB! 5-move countdown! Clear row/col to defuse (+200 PTS)");
    _audio.playRejectionWobble();
    _haptics.deviationWarning();
  }

  void _spawnPhantomAttack() {
    final totalHazards = board.obstacles.length + board.phantoms.length + board.chiliBombs.length;
    if (totalHazards >= _maxBoardHazards) {
      _startSameColorSurge();
      return;
    }
    isPhantomActive = true;
    phantomStealCountdown = 4;
    final wordCells = _centerWordCellIndices();
    final emptyIndices = <int>[];
    for (var i = 0; i < board.gridSize * board.gridSize; i++) {
      if (board.cells[i] == -1 &&
          !board.obstacles.contains(i) &&
          !board.phantoms.contains(i) &&
          !board.chiliBombs.containsKey(i) &&
          !wordCells.contains(i) &&
          !blackoutState.isIndexDark(i, board.gridSize)) {
        emptyIndices.add(i);
      }
    }
    emptyIndices.shuffle(_rng);
    final count = min(2, min(_maxBoardHazards - totalHazards, emptyIndices.length));
    for (var i = 0; i < count; i++) {
      board.phantoms.add(emptyIndices[i]);
    }
    waveColor = null;
    sameColorTurnsRemaining = 0;
    rivalSpeech = "👻 Phantom strikes! Clear lines to banish!";
    _setAnnouncement("⚠️ PHANTOM ATTACK! Clear lines to banish (Pure Flavor = Critical Hit!)");
    _audio.playRejectionWobble();
    _haptics.deviationWarning();
  }

  void _spawnWasabiDrop() {
    final totalHazards = board.obstacles.length + board.phantoms.length + board.chiliBombs.length;
    if (totalHazards >= _maxBoardHazards) {
      _startSameColorSurge();
      return;
    }
    final wordCells = _centerWordCellIndices();
    final emptyIndices = <int>[];
    for (var i = 0; i < board.gridSize * board.gridSize; i++) {
      if (board.cells[i] == -1 &&
          !board.obstacles.contains(i) &&
          !board.phantoms.contains(i) &&
          !board.chiliBombs.containsKey(i) &&
          !wordCells.contains(i) &&
          !blackoutState.isIndexDark(i, board.gridSize)) {
        emptyIndices.add(i);
      }
    }
    emptyIndices.shuffle(_rng);
    final count = min(2, min(_maxBoardHazards - totalHazards, emptyIndices.length));
    for (var i = 0; i < count; i++) {
      board.obstacles.add(emptyIndices[i]);
    }
    rivalSpeech = "🪨 Wasabi dropped! Complete lines to crush!";
    _setAnnouncement("⚠️ Wasabi rocks placed! Clear row/col to destroy!");
    _audio.playRejectionWobble();
    _haptics.deviationWarning();
  }

  void _startSameColorSurge() {
    final prevColor = waveColor;
    var nextC = _rng.nextInt(kColors.length);
    if (prevColor != null && kColors.length > 1) {
      while (nextC == prevColor) {
        nextC = _rng.nextInt(kColors.length);
      }
    }
    waveColor = nextC;
    sameColorTurnsRemaining = 1; // Pure flavor surge lasts for 1 exciting tray!
    rivalSpeech = "🌈 Pure ${kColorNames[waveColor!]} Surge! Go for 5X Pure Flavor!";
    _setAnnouncement("🌟 ${kColorNames[waveColor!].toUpperCase()} SURGE! 10×100 Pure Color Bonus!");
    _audio.playLock();
    _haptics.levelMasteredRhythm();
  }

  void _activateMatchaCleanse() {
    if (flavorCharge < 1.0) return;
    var purgedPhantom = false;
    var crushedWasabi = false;
    setState(() {
      flavorCharge = 0.0;
      if (board.phantoms.isNotEmpty || isPhantomActive) {
        board.phantoms.clear();
        isPhantomActive = false;
        purgedPhantom = true;
        score += 250;
        _setAnnouncement("🍵 MATCHA BANISHED PHANTOM! +250 PTS!");
        rivalSpeech = "Gah! Cleanse dissolved my phantom! 👻💥";
      } else if (board.obstacles.isNotEmpty) {
        board.obstacles.remove(board.obstacles.first);
        crushedWasabi = true;
        score += 150;
        _setAnnouncement("🍵 Matcha vaporized a Wasabi rock! +150 PTS!");
        rivalSpeech = "My wasabi was melted away! 🍵";
      } else {
        final filled = <int>[];
        for (var i = 0; i < board.gridSize * board.gridSize; i++) {
          if (board.cells[i] != -1) filled.add(i);
        }
        if (filled.isNotEmpty) {
          final toClear = filled.take(3).toList();
          for (final idx in toClear) {
            board.cells[idx] = -1;
            board.goldCells.remove(idx);
          }
          score += 100;
          _setAnnouncement("🍵 Matcha purified board space! +100 PTS!");
        }
      }
    });
    if (purgedPhantom) {
      _audio.playPhantomClearChime();
    } else if (crushedWasabi) {
      _audio.playWasabiClearChime();
    } else {
      _audio.playLock();
    }
    _haptics.levelMasteredRhythm();
  }

  void _completeDailyChallenge() {
    objectiveCompleted = true;
    final now = DateTime.now();
    final todayStr = "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";
    _storage.recordDailyCompleted(todayStr);

    final streak = _storage.getDailyStreak();
    _audio.playSuccess();
    _haptics.levelMasteredRhythm();

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final isLight = _storage.isLightTheme;
        final bg = isLight ? Colors.white : const Color(0xFF1E2130);
        final subColor = isLight ? const Color(0xFF4A4E69) : Colors.white70;
        return Dialog(
          backgroundColor: Colors.transparent,
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: const Color(0xFFFFD166), width: 2),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  "🔥 DAILY MASTERED! 🔥",
                  style: TextStyle(
                    color: isLight ? const Color(0xFFB45309) : const Color(0xFFFFD166),
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  "Streak: $streak Days! 🔥",
                  style: const TextStyle(color: Color(0xFFFF0055), fontSize: 24, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 10),
                Text(
                  "Score: $score pts • Gems: $gemsCollected/$gemGoal\nCome back tomorrow to keep the flame alive!",
                  textAlign: TextAlign.center,
                  style: TextStyle(color: subColor, fontSize: 13, height: 1.4),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: isLight ? const Color(0xFF1E2130) : Colors.white,
                          side: BorderSide(color: isLight ? const Color(0xFFCCD5E6) : const Color(0xFF333954)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: const Icon(Icons.home_rounded, size: 18),
                        label: const Text("Main Menu", style: TextStyle(fontWeight: FontWeight.w800)),
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          Navigator.of(context).pop();
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFFFD166),
                          foregroundColor: const Color(0xFF13151F),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: const Text("Awesome!", style: TextStyle(fontWeight: FontWeight.w900)),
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

  void _completeQuestStage() {
    objectiveCompleted = true;
    final stage = _storage.getQuestStageUnlocked();
    _storage.saveQuestStageUnlocked(stage + 1);

    _audio.playSuccess();
    _haptics.levelMasteredRhythm();

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final isLight = _storage.isLightTheme;
        final bg = isLight ? Colors.white : const Color(0xFF1E2130);
        final titleColor = isLight ? const Color(0xFF1E2130) : Colors.white;
        final subColor = isLight ? const Color(0xFF4A4E69) : Colors.white70;
        return Dialog(
          backgroundColor: Colors.transparent,
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: const Color(0xFF06D6A0), width: 2),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  "🏆 STAGE CLEARED! 🏆",
                  style: TextStyle(
                    color: isLight ? const Color(0xFF059669) : const Color(0xFF06D6A0),
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  "Stage $stage Mastered!",
                  style: TextStyle(color: titleColor, fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                Text(
                  "All $gemGoal Gems collected!\nStage ${stage + 1} Unlocked!",
                  textAlign: TextAlign.center,
                  style: TextStyle(color: subColor, fontSize: 13),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: titleColor,
                          side: BorderSide(color: isLight ? const Color(0xFFCCD5E6) : const Color(0xFF333954)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: const Icon(Icons.home_rounded, size: 18),
                        label: const Text("Main Menu", style: TextStyle(fontWeight: FontWeight.w800)),
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          Navigator.of(context).pop();
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF06D6A0),
                          foregroundColor: const Color(0xFF13151F),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          setState(() => _initMode(BentoMode.quest));
                        },
                        child: const Text("Next Stage ➔", style: TextStyle(fontWeight: FontWeight.w900)),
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

  void _modify(void Function(Piece) fn) {
    final p = currentSelectedPiece;
    if (p == null) return;
    setState(() {
      _clearHintSpot();
      fn(p);
    });
    _audio.playClick();
    _haptics.tickNudge();
  }

  Future<void> _showBeginnerGuide() async {
    _audio.playClick();
    setState(() => isGuideOpen = true);
    final isLight = _storage.isLightTheme;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final bg = isLight ? Colors.white : const Color(0xFF1A1D2B);
        final cardBg = isLight ? const Color(0xFFF1F5FB) : const Color(0xFF23273A);
        final titleColor = isLight ? const Color(0xFF1E2130) : Colors.white;
        final bodyColor = isLight ? const Color(0xFF4A4E69) : Colors.white70;
        final borderColor = isLight ? const Color(0xFFD5DDF0) : const Color(0xFF333954);

        Widget sectionTitle(String title, Color accent) => Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 6),
              child: Text(
                title,
                style: TextStyle(
                  color: accent,
                  fontSize: 13,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.4,
                ),
              ),
            );

        Widget guideCard(String emoji, String heading, String desc) => Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderColor),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(emoji, style: const TextStyle(fontSize: 16)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          heading,
                          style: TextStyle(
                            color: titleColor,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          desc,
                          style: TextStyle(
                            color: bodyColor,
                            fontSize: 11,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );

        return Dialog(
          backgroundColor: bg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: borderColor, width: 1.5),
          ),
          insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440, maxHeight: 580),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 10, 8),
                  child: Row(
                    children: [
                      const Text("📖", style: TextStyle(fontSize: 20)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          "Beginner's Guide",
                          style: TextStyle(
                            color: titleColor,
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.close_rounded, color: bodyColor),
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: borderColor),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        sectionTitle("1. SHAPE-SHIFTING CONTROLS", const Color(0xFF4DA3FF)),
                        guideCard(
                          "↕️",
                          "Taller ↕",
                          "Stretches the selected block taller and narrower while keeping the exact same tile Area (e.g. 6×1 → 3×2 → 2×3 → 1×6).",
                        ),
                        guideCard(
                          "↔️",
                          "Wider ↔",
                          "Stretches the selected block wider and flatter while preserving its Area (e.g. 1×6 → 2×3 → 3×2 → 6×1).",
                        ),
                        guideCard(
                          "↻",
                          "Rotate ↻",
                          "Swaps width and height (e.g. 2×3 ↔ 3×2). Works even on Locked pieces!",
                        ),
                        sectionTitle("2. HOW TO SCORE BIG", const Color(0xFFFFD166)),
                        guideCard(
                          "🧱",
                          "Placement & ⭐ 2X Gold",
                          "Every placed block scores +Area points. Gold pieces double placement points!",
                        ),
                        guideCard(
                          "✨",
                          "Line Clears & Combos",
                          "Fill any full row or column to clear it. Multi-line clears and consecutive-turn Combos multiply your points.",
                        ),
                        guideCard(
                          "🌈",
                          "Pure Flavor (Single-Color Line)",
                          "Clear a full row or column made of ONE color for 5× Line Score + 1,000 bonus points!",
                        ),
                        guideCard(
                          "🧪",
                          "Hold & Alchemy Fusion (Cross Blast 💥)",
                          "Tap/drag a piece to Hold (-100 pts) to save it. Drop a matching-Area piece onto Hold or another tray piece to fuse colors (+100 pts). Mix 4 colors to forge a 💥 Cross Blast bomb (+300 pts) that clears its entire row & column!",
                        ),
                        guideCard(
                          "🍵",
                          "Matcha Cleanse",
                          "Line clears charge the Cleanse meter. At 100%, tap CLEANSE! to banish Phantoms, melt a Wasabi rock, or clear 3 tiles.",
                        ),
                        sectionTitle("3. OBSTACLES FOR BEGINNERS", const Color(0xFFFF4D6D)),
                        guideCard(
                          "🪨",
                          "Wasabi Rocks",
                          "Unplaceable stones on the board. Complete a row or column through them to crush them (+150 pts).",
                        ),
                        guideCard(
                          "👻",
                          "Phantom Rival",
                          "Corrupts up to 3 empty cells and steals up to 120 pts after 4 moves. Clear lines through them or use Matcha Cleanse to banish!",
                        ),
                        guideCard(
                          "🧊",
                          "Frozen Soy Glaze",
                          "Ice armor over placed blocks. Requires 2 line clears to shatter.",
                        ),
                        guideCard(
                          "🌶️",
                          "Spicy Chili Bomb",
                          "5-move countdown tile. Clear its row or column to defuse (+200 pts) before it explodes and vaporizes 3 nearby blocks!",
                        ),
                        guideCard(
                          "🔒",
                          "Locked Pieces & 🌫️ Mystery Steam",
                          "Locked pieces cannot use Taller/Wider until you tap 🔒 UNLOCK. Mystery Steam hides the 3rd tray piece until your next move. Toggle any obstacle in ⚙️ Settings!",
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                  child: SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFFF0055),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: const Text("Got It, Let's Play!", style: TextStyle(fontWeight: FontWeight.w900)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (mounted) {
      setState(() => isGuideOpen = false);
    }
  }

  Future<void> _showGlobalScoreboard() async {
    _audio.playClick();
    setState(() => isGuideOpen = true);
    await showGlobalScoreboardDialog(
      context,
      currentScore: score,
      gridSize: currentGridSize,
    );
    if (mounted) {
      setState(() => isGuideOpen = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLight = _storage.isLightTheme;
    return Scaffold(
      backgroundColor: isLight ? const Color(0xFFF4F6FB) : const Color(0xFF14161F),
      bottomNavigationBar: const AdMobBannerWidget(),
      appBar: AppBar(
        toolbarHeight: 44,
        backgroundColor: isLight ? Colors.white : const Color(0xFF14161F),
        elevation: isLight ? 1 : 0,
        leadingWidth: 36,
        titleSpacing: 0,
        leading: IconButton(
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          icon: Icon(Icons.arrow_back_ios_new, color: isLight ? const Color(0xFF1E2130) : Colors.white, size: 17),
          onPressed: () {
            _audio.playClick();
            _saveSession();
            Navigator.of(context).pop();
          },
        ),
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                "BENTOFLEX ARCADE",
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.4,
                  color: isLight ? const Color(0xFFFF0055) : const Color(0xFFFF4D6D),
                ),
              ),
              Text(
                currentMode == BentoMode.daily
                    ? "Daily (🔥 ${_storage.getDailyStreak()}d)"
                    : currentMode == BentoMode.quest
                        ? "Quest Stage ${_storage.getQuestStageUnlocked()}"
                        : "Endless Mode",
                style: TextStyle(
                  fontSize: 9.5,
                  color: isLight ? const Color(0xFF757C97) : Colors.white60,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        centerTitle: false,
        actions: [
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: Icon(
              isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
              color: isLight ? const Color(0xFF1E2130) : const Color(0xFF06D6A0),
              size: 19,
            ),
            tooltip: isPaused ? "Resume Game" : "Pause Game",
            onPressed: _togglePause,
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: Icon(
              Icons.emoji_events_rounded,
              color: isLight ? const Color(0xFFD97706) : const Color(0xFFFFD166),
              size: 19,
            ),
            tooltip: "Global Scoreboard",
            onPressed: _showGlobalScoreboard,
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: Icon(
              Icons.help_outline_rounded,
              color: isLight ? const Color(0xFF4A4E69) : Colors.white70,
              size: 18,
            ),
            tooltip: "How to Play & Obstacles",
            onPressed: _showBeginnerGuide,
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: Icon(
              Icons.tune_rounded,
              color: isLight ? const Color(0xFF4A4E69) : const Color(0xFF4DA3FF),
              size: 18,
            ),
            tooltip: "Obstacles & Settings",
            onPressed: _openSettings,
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: Icon(
              isLight ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
              color: isLight ? const Color(0xFF4A4E69) : const Color(0xFFFFD166),
              size: 18,
            ),
            tooltip: isLight ? "Switch to Dark Mode" : "Switch to Light Mode",
            onPressed: () {
              final n = !_storage.isLightTheme;
              _storage.setLightTheme(n);
              appThemeNotifier.value = n;
              setState(() {});
            },
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: Icon(Icons.refresh_rounded, color: isLight ? const Color(0xFF4A4E69) : Colors.white70, size: 18),
            tooltip: "Restart Game",
            onPressed: () {
              _audio.playClick();
              setState(_reset);
            },
          ),
          const SizedBox(width: 2),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(builder: (context, c) {
          final slotH = (c.maxHeight * 0.105).clamp(56.0, 72.0);
          final hasObstacleStrip = _storage.enableQuadrantBlackout ||
              _storage.enableSpellingBeeRow ||
              _storage.enabledObstacleCount > 0;
          final reservedHeight = (_storage.enablePlacementTimer ? 160.0 : 136.0) +
              (hasObstacleStrip ? 48.0 : 0.0) +
              slotH;
          final contentWidth = min(c.maxWidth - 12, 500.0);
          final side = min(contentWidth, max(160.0, c.maxHeight - reservedHeight));
          final cell = side / board.gridSize;

          // Live ghost & drop-target resolution while dragging (single source of truth)
          Dims? gd;
          var gc = 0, gr = 0;
          var valid = false;
          var ghostIsStamp = false;
          Set<int> clears = {};
          _DragTargetResolution dragResolution = const _DragTargetResolution(kind: _DragTargetKind.none);
          if (dragSlot != null && dragPos != null) {
            final p = dragSlot == -1 ? heldPiece : tray[dragSlot!];
            if (p != null) {
              gd = p.dims;
              dragResolution = _resolveDragTarget(cell, dragSlot!, p, dragPos!);
              if (dragResolution.kind == _DragTargetKind.board) {
                gc = dragResolution.boardCol;
                gr = dragResolution.boardRow;
                valid = dragResolution.canPlaceOnBoard;
                if (valid) {
                  ghostIsStamp = board.matchingWordStampOffset(
                        gd,
                        gc,
                        gr,
                        badgeLetter: p.badgeLetter,
                        badgeCellOffset: p.badgeCellOffset,
                      ) !=
                      null;
                  clears = board.previewClears(gd, gc, gr, isBlast: p.isBlast);
                }
              }
            }
          }

          // Dynamic floating piece overlay: centered on finger inside Tray band,
          // upward-anchored on Board so thumb never covers placement cells.
          Widget? floating;
          if (dragSlot != null && dragPos != null) {
            final p = dragSlot == -1 ? heldPiece : tray[dragSlot!];
            if (p != null) {
              final d = p.dims;
              final local = _toStack(dragPos!);
              final blockW = d.w * cell;
              final boardBox = _boardKey.currentContext?.findRenderObject() as RenderBox?;
              final bool inTrayBand = boardBox != null &&
                  boardBox.hasSize &&
                  dragPos!.dy > boardBox.localToGlobal(Offset(0, boardBox.size.height)).dy + 5.0;
              final topLocal = inTrayBand
                  ? local.dy - (d.h * cell) / 2
                  : calculateTopAnchor(local.dy, d.h, cell);
              final leftLocal = local.dx - blockW / 2;
              floating = Positioned(
                left: leftLocal,
                top: topLocal,
                child: IgnorePointer(
                  child: Opacity(opacity: 0.90, child: PieceView(piece: p, cell: cell)),
                ),
              );
            }
          }

          final slotW = (contentWidth - 16) / 4;

          return Stack(
            key: _stackKey,
            children: [
              Center(
                child: SizedBox(
                  width: contentWidth,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // Mode switcher tabs and Grid Size toggle (8x8 vs 10x10)
                      Row(
                        children: [
                          Expanded(child: _buildModeTabs(isLight)),
                          const SizedBox(width: 8),
                          _buildGridSizeToggle(isLight),
                        ],
                      ),

                      const SizedBox(height: 3),

                      // Compact Visual HUD Row (Score, Wave/Goal Pill, Cleanse Ring, Undo Icon, Best)
                      Row(
                        children: [
                          // Score + Combo
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                '$score',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                  color: isLight ? const Color(0xFF1E2130) : Colors.white,
                                ),
                              ),
                              if (combo > 1) ...[
                                const SizedBox(width: 4),
                                Text(
                                  '$combo×',
                                  style: const TextStyle(fontSize: 12, color: Color(0xFFF2A93B), fontWeight: FontWeight.w900),
                                ),
                              ],
                            ],
                          ),
                          const Spacer(),
                          // Visual Wave / Quest Goal Pill
                          if (currentMode != BentoMode.endless)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: isLight ? const Color(0xFFE5EBF5) : const Color(0xFF1F2233),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                "🎯 $movesRemaining  💎 $gemsCollected/$gemGoal",
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isLight ? const Color(0xFF00966D) : const Color(0xFF06D6A0),
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            )
                          else if (_storage.enabledObstacleCount > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: isPhantomActive
                                    ? const Color(0xFF8E24AA).withValues(alpha: 0.25)
                                    : (isLight ? const Color(0xFFE5EBF5) : const Color(0xFF1F2233)),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isPhantomActive
                                      ? const Color(0xFFE040FB)
                                      : (isLight ? const Color(0xFFCCD5E6) : const Color(0xFF333852)),
                                ),
                              ),
                              child: Text(
                                isPhantomActive
                                    ? "👻 $phantomStealCountdown"
                                    : sameColorTurnsRemaining > 0
                                        ? "🌈 $sameColorTurnsRemaining"
                                        : "${nextWave == WaveType.phantom ? '👻' : nextWave == WaveType.wasabi ? '🪨' : nextWave == WaveType.frozenGlaze ? '🧊' : nextWave == WaveType.chiliBomb ? '🌶️' : '🌈'} $movesUntilWave",
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w900,
                                  color: isPhantomActive
                                      ? const Color(0xFFE040FB)
                                      : (isLight ? const Color(0xFF2C324B) : Colors.white70),
                                ),
                              ),
                            ),
                          const SizedBox(width: 6),
                          // Matcha Cleanse Visual Meter Icon
                          GestureDetector(
                            onTap: flavorCharge >= 1.0 ? _activateMatchaCleanse : null,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: flavorCharge >= 1.0
                                    ? const Color(0xFF4CC38A).withValues(alpha: 0.35)
                                    : (isLight ? const Color(0xFFE5EBF5) : const Color(0xFF1E2130)),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: flavorCharge >= 1.0
                                      ? const Color(0xFF4CC38A)
                                      : (isLight ? const Color(0xFFCCD5E6) : Colors.white12),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text("🍵", style: TextStyle(fontSize: 12)),
                                  const SizedBox(width: 3),
                                  Text(
                                    flavorCharge >= 1.0 ? "READY" : "${(flavorCharge * 100).toInt()}%",
                                    style: TextStyle(
                                      color: flavorCharge >= 1.0
                                          ? const Color(0xFF06D6A0)
                                          : (isLight ? const Color(0xFF6B728E) : Colors.white54),
                                      fontSize: 10,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 5),
                          // Compact Icon-Only Undo Button
                          GestureDetector(
                            onTap: _showUndoDialog,
                            child: Container(
                              padding: const EdgeInsets.all(5),
                              decoration: BoxDecoration(
                                color: isLight ? const Color(0xFFE5EBF5) : const Color(0xFF1E2130),
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(color: isLight ? const Color(0xFFCCD5E6) : const Color(0xFF2C324B)),
                              ),
                              child: Icon(Icons.undo_rounded, size: 15, color: isLight ? const Color(0xFFD97706) : const Color(0xFFFFD166)),
                            ),
                          ),
                          const Spacer(),
                          // Best Score
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text("🏆 ", style: TextStyle(fontSize: 11)),
                              Text(
                                '$best',
                                style: TextStyle(
                                  fontSize: 15,
                                  color: isLight ? const Color(0xFFD97706) : const Color(0xFFFFD166),
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),

                      const SizedBox(height: 4),

                      if (_storage.enableQuadrantBlackout ||
                          _storage.enableSpellingBeeRow ||
                          _storage.enabledObstacleCount > 0) ...[
                        _buildObstacleHudStrip(isLight),
                        const SizedBox(height: 4),
                      ],

                      // Live Placement Timer Countdown Bar (if enabled)
                      if (_storage.enablePlacementTimer) ...[
                        _buildPlacementTimerBar(isLight),
                        const SizedBox(height: 4),
                      ],

                      // The Bento Board with Floating Non-Blocking Visual Toast
                      SizedBox(
                        key: _boardKey,
                        width: side,
                        height: side,
                        child: Stack(
                          children: [
                            RepaintBoundary(
                              child: CustomPaint(
                                size: Size(side, side),
                                painter: BoardPainter(
                                  isLight: isLight,
                                  gridSize: board.gridSize,
                                  cells: board.cells,
                                  obstacles: board.obstacles,
                                  gems: board.gems,
                                  phantoms: board.phantoms,
                                  isPhantomActive: isPhantomActive,
                                  phantomStealCountdown: phantomStealCountdown,
                                  goldCells: board.goldCells,
                                  glazedCells: board.glazedCells,
                                  chiliBombs: board.chiliBombs,
                                  darkQuadrants: board.darkQuadrants,
                                  isFullLightSurge: _storage.enableQuadrantBlackout && blackoutState.isFullLightSurge,
                                  spotlightCaches: board.spotlightCaches,
                                  wordRow: _storage.enableSpellingBeeRow ? board.wordRow : null,
                                  wordStartCol: board.wordStartCol,
                                  targetWord: _storage.enableSpellingBeeRow ? board.targetWord : null,
                                  claimedWordOffsets: board.claimedWordOffsets,
                                  sushiKeystoneOffset: _storage.enableSushiSwapRow ? board.sushiKeystoneOffset : null,
                                  standaloneSushiCell: _storage.enableSushiSwapRow ? board.standaloneSushiCell : null,
                                  cell: cell,
                                  ghost: gd,
                                  gc: gc,
                                  gr: gr,
                                  ghostValid: valid,
                                  ghostIsStamp: ghostIsStamp,
                                  hintSpot: _hintSpot,
                                  willClear: clears,
                                ),
                              ),
                            ),
                            if (announcementText != null)
                              Positioned(
                                top: 8,
                                left: 16,
                                right: 16,
                                child: IgnorePointer(
                                  child: Center(
                                    child: Container(
                                      key: const ValueKey('non_blocking_announcement'),
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: (isLight ? Colors.white : const Color(0xFF1A1D2B)).withValues(alpha: 0.92),
                                        borderRadius: BorderRadius.circular(20),
                                        border: Border.all(
                                          color: (announcementText!.contains('💥') || announcementText!.contains('🌟'))
                                              ? const Color(0xFFFF4D6D)
                                              : const Color(0xFF4DA3FF),
                                          width: 1.2,
                                        ),
                                        boxShadow: [
                                          BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 8),
                                        ],
                                      ),
                                      child: Text(
                                        announcementText!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w900,
                                          color: isLight ? const Color(0xFF1E2130) : Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 10),

                      // Piece Tray & Hold Slot Row (1 Reserve + 3 Regular slots)
                      Row(
                        children: [
                          _buildHoldSlot(
                            cell,
                            slotW,
                            slotH,
                            isLight: isLight,
                            isDropTarget: dragResolution.kind == _DragTargetKind.holdSlot,
                            dropTargetValid: dragResolution.boxDropValid,
                          ),
                          for (var i = 0; i < 3; i++)
                            Expanded(
                              child: _buildTraySlot(
                                i,
                                cell,
                                slotW,
                                slotH,
                                isLight: isLight,
                                isDropTarget: dragResolution.kind == _DragTargetKind.traySlot &&
                                    dragResolution.trayIndex == i,
                                dropTargetValid: dragResolution.boxDropValid,
                              ),
                            ),
                        ],
                      ),

                      const SizedBox(height: 4),

                      // Tactile Action Row 1: Shape Modifiers (Taller, Rotate, Wider)
                      Builder(builder: (context) {
                        final piece = currentSelectedPiece;
                        final canT = _canTaller(piece);
                        final canR = _canRotate(piece);
                        final canW = _canWider(piece);

                        return Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            _buildActionButton(
                              label: 'Taller ↕',
                              icon: Icons.swap_vert,
                              active: canT,
                              activeAccentColor: const Color(0xFF4DA3FF),
                              onPressed: () => _modify((p) => p.taller()),
                              isLight: isLight,
                            ),
                            _buildActionButton(
                              label: 'Rotate ↻',
                              icon: Icons.rotate_right,
                              active: canR,
                              activeAccentColor: isLight ? const Color(0xFFD97706) : const Color(0xFFFFD166),
                              onPressed: () => _modify((p) => p.rotate()),
                              isLight: isLight,
                            ),
                            _buildActionButton(
                              label: 'Wider ↔',
                              icon: Icons.swap_horiz,
                              active: canW,
                              activeAccentColor: const Color(0xFF06D6A0),
                              onPressed: () => _modify((p) => p.wider()),
                              isLight: isLight,
                            ),
                          ],
                        );
                      }),
                    ],
                  ),
                ),
              ),

              ?floating,

              if (isPaused && !gameOver && !objectiveCompleted)
                Positioned.fill(
                  child: Container(
                    color: (isLight ? const Color(0xFFF4F6FB) : const Color(0xFF0D0F17)).withValues(alpha: 0.92),
                    child: Center(
                      child: Container(
                        width: min(contentWidth - 16, 340.0),
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: isLight ? Colors.white : const Color(0xFF1A1D2B),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: isLight ? const Color(0xFFCCD5E6) : const Color(0xFF333954),
                            width: 1.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: isLight ? 0.12 : 0.45),
                              blurRadius: 20,
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.pause_circle_filled_rounded, size: 42, color: Color(0xFF06D6A0)),
                            const SizedBox(height: 8),
                            Text(
                              'Game Paused',
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                                color: isLight ? const Color(0xFF1E2130) : Colors.white,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Score: $score  •  Best: $best  •  ${board.gridSize}×${board.gridSize}',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: isLight ? const Color(0xFF4A4E69) : Colors.white70,
                              ),
                            ),
                            const SizedBox(height: 16),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF06D6A0),
                                  foregroundColor: Colors.black,
                                  padding: const EdgeInsets.symmetric(vertical: 12),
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
                                  foregroundColor: isLight ? const Color(0xFFB45309) : const Color(0xFFFFD166),
                                  side: const BorderSide(color: Color(0xFFFFD166)),
                                  padding: const EdgeInsets.symmetric(vertical: 10),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                icon: const Icon(Icons.emoji_events_rounded, size: 18),
                                label: const Text("Global Scoreboard", style: TextStyle(fontWeight: FontWeight.w800)),
                                onPressed: _showGlobalScoreboard,
                              ),
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: isLight ? const Color(0xFF1E2130) : Colors.white,
                                  side: BorderSide(color: isLight ? const Color(0xFFCCD5E6) : const Color(0xFF333954)),
                                  padding: const EdgeInsets.symmetric(vertical: 10),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                icon: const Icon(Icons.help_outline_rounded, size: 18),
                                label: const Text("Beginner's Guide & Obstacles", style: TextStyle(fontWeight: FontWeight.w700)),
                                onPressed: _showBeginnerGuide,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: isLight ? const Color(0xFF4A4E69) : Colors.white70,
                                      side: BorderSide(color: isLight ? const Color(0xFFCCD5E6) : const Color(0xFF333954)),
                                      padding: const EdgeInsets.symmetric(vertical: 10),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    ),
                                    onPressed: () {
                                      _audio.playClick();
                                      setState(_reset);
                                    },
                                    child: const Text('Restart', style: TextStyle(fontWeight: FontWeight.w700)),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: const Color(0xFFFF4D6D),
                                      side: const BorderSide(color: Color(0xFFFF4D6D)),
                                      padding: const EdgeInsets.symmetric(vertical: 10),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    ),
                                    onPressed: () {
                                      _audio.playClick();
                                      _saveSession();
                                      Navigator.of(context).pop();
                                    },
                                    child: const Text('Save & Exit', style: TextStyle(fontWeight: FontWeight.w700)),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

              if (gameOver && !objectiveCompleted)
                Positioned.fill(
                  child: Container(
                    color: (isLight ? const Color(0xFFF4F6FB) : const Color(0xFF0D0F17)).withValues(alpha: 0.90),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Center(
                      child: Container(
                        width: min(contentWidth - 16, 340.0),
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: isLight ? Colors.white : const Color(0xFF1A1D2B),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: isLight ? const Color(0xFFCCD5E6) : const Color(0xFF333954),
                            width: 1.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: isLight ? 0.12 : 0.45),
                              blurRadius: 20,
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.grid_off_rounded, size: 38, color: Color(0xFFFF0055)),
                            const SizedBox(height: 8),
                            Text(
                              'No More Moves',
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w900,
                                color: isLight ? const Color(0xFF1E2130) : Colors.white,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Score: $score  •  Best: $best',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: isLight ? const Color(0xFF4A4E69) : Colors.white70,
                              ),
                            ),
                            const SizedBox(height: 18),
                            if (_undoStack.isNotEmpty) ...[
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF06D6A0),
                                    foregroundColor: Colors.black,
                                    padding: const EdgeInsets.symmetric(vertical: 12),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                  icon: const Icon(Icons.undo_rounded, size: 18),
                                  label: const Text('Undo Move', style: TextStyle(fontWeight: FontWeight.w900)),
                                  onPressed: _performUndo,
                                ),
                              ),
                              const SizedBox(height: 8),
                            ],
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFFF0055),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                icon: const Icon(Icons.replay_rounded, size: 18),
                                label: const Text('Play Again', style: TextStyle(fontWeight: FontWeight.w900)),
                                onPressed: () => setState(_reset),
                              ),
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: isLight ? const Color(0xFF047857) : const Color(0xFF06D6A0),
                                  side: const BorderSide(color: Color(0xFF06D6A0)),
                                  padding: const EdgeInsets.symmetric(vertical: 10),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                icon: const Icon(Icons.share_rounded, size: 17),
                                label: const Text(
                                  'Jio Friend to Beat This Score',
                                  style: TextStyle(fontWeight: FontWeight.w800),
                                ),
                                onPressed: () => showChallengeShareDialog(
                                  context,
                                  gameId: LeaderboardService.gameClassicBento,
                                  gameLabel: widget.initialMode == BentoMode.daily
                                      ? 'Daily Bento'
                                      : 'Classic Bento',
                                  score: score,
                                  isDaily: widget.initialMode == BentoMode.daily,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: isLight ? const Color(0xFFB45309) : const Color(0xFFFFD166),
                                      side: const BorderSide(color: Color(0xFFFFD166)),
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    ),
                                    icon: const Icon(Icons.emoji_events_rounded, size: 17),
                                    label: const FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text('Scoreboard', style: TextStyle(fontWeight: FontWeight.w800)),
                                    ),
                                    onPressed: _showGlobalScoreboard,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: isLight ? const Color(0xFF1E2130) : Colors.white,
                                      side: BorderSide(color: isLight ? const Color(0xFFCCD5E6) : const Color(0xFF333954)),
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    ),
                                    icon: const Icon(Icons.home_rounded, size: 17),
                                    label: const FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text('Main Menu', style: TextStyle(fontWeight: FontWeight.w800)),
                                    ),
                                    onPressed: () {
                                      _audio.playClick();
                                      _storage.clearActiveStretchGame();
                                      Navigator.of(context).pop();
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        }),
      ),
    );
  }

  bool _canTaller(Piece? p) {
    if (p == null || p.isLocked) return false;
    return p.index > 0;
  }

  bool _canWider(Piece? p) {
    if (p == null || p.isLocked) return false;
    return p.index < p.forms.length - 1;
  }

  bool _canRotate(Piece? p) {
    if (p == null) return false;
    final d = p.dims;
    if (d.w == d.h) return false; // Squares cannot rotate into a different shape
    final i = p.forms.indexOf(Dims(d.h, d.w));
    if (i >= 0) return true;
    if (p.isLocked && p.forms.length > 1) return true;
    return false;
  }

  Widget _buildActionButton({
    required String label,
    required IconData icon,
    required bool active,
    required VoidCallback? onPressed,
    required Color activeAccentColor,
    bool isLight = false,
  }) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            elevation: active ? 2 : 0,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            minimumSize: const Size(0, 36),
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            backgroundColor: active
                ? (isLight ? const Color(0xFFD6E2F5) : const Color(0xFF2C324B))
                : (isLight ? const Color(0xFFE5EBF5) : const Color(0xFF191C2A)),
            foregroundColor: active
                ? (isLight ? const Color(0xFF1E2130) : Colors.white)
                : (isLight ? const Color(0xFF9EA6BA) : Colors.white24),
            disabledBackgroundColor: isLight ? const Color(0xFFEAEFF8) : const Color(0xFF191C2A),
            disabledForegroundColor: isLight ? const Color(0xFF9EA6BA) : Colors.white24,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                color: active ? activeAccentColor.withValues(alpha: 0.6) : Colors.transparent,
                width: 1.5,
              ),
            ),
          ),
          onPressed: active ? onPressed : null,
          icon: Icon(
            icon,
            size: 17,
            color: active ? activeAccentColor : (isLight ? const Color(0xFF9EA6BA) : Colors.white24),
          ),
          label: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 12,
                color: active ? (isLight ? const Color(0xFF1E2130) : Colors.white) : (isLight ? const Color(0xFF9EA6BA) : Colors.white24),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGridSizeToggle([bool isLight = false]) {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: isLight ? const Color(0xFFE5EBF5) : const Color(0xFF1E2230),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: isLight ? const Color(0xFFCCD5E6) : const Color(0xFF2C324B)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildGridSizeBtn(8, "8×8", isLight),
          _buildGridSizeBtn(10, "10×10", isLight),
        ],
      ),
    );
  }

  Widget _buildGridSizeBtn(int size, String label, [bool isLight = false]) {
    final active = currentGridSize == size;
    return GestureDetector(
      onTap: () => _changeGridSize(size),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF4DA3FF) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? Colors.black : (isLight ? const Color(0xFF4A4E69) : Colors.white60),
            fontSize: 11,
            fontWeight: active ? FontWeight.w900 : FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _buildModeTabs([bool isLight = false]) {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: isLight ? const Color(0xFFE5EBF5) : const Color(0xFF1E2230),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          _buildTabButton("⚡ Endless", BentoMode.endless, isLight),
          _buildTabButton("📅 Daily 🔥", BentoMode.daily, isLight),
          _buildTabButton("🏆 Quest", BentoMode.quest, isLight),
        ],
      ),
    );
  }

  Widget _buildTabButton(String label, BentoMode mode, [bool isLight = false]) {
    final active = currentMode == mode;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          if (currentMode != mode) {
            _audio.playClick();
            _haptics.tickNudge();
            setState(() => _initMode(mode));
          }
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 4),
          decoration: BoxDecoration(
            color: active ? const Color(0xFFFF0055) : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: active ? Colors.white : (isLight ? const Color(0xFF4A4E69) : Colors.white60),
                fontSize: 11,
                fontWeight: active ? FontWeight.w900 : FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAllowedColorDots(Piece piece, bool isLight) {
    final missing = allowedFusionColorsFor(piece);
    if (missing.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        color: isLight
            ? Colors.white.withValues(alpha: 0.90)
            : Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: isLight ? const Color(0xFFCCD5E6) : Colors.white12,
          width: 0.8,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            "+",
            style: TextStyle(
              fontSize: 7.5,
              fontWeight: FontWeight.w900,
              color: isLight ? const Color(0xFF4A4E69) : Colors.white70,
            ),
          ),
          const SizedBox(width: 2),
          for (final c in missing)
            Container(
              width: 5.5,
              height: 5.5,
              margin: const EdgeInsets.symmetric(horizontal: 1),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: kColors[c],
                border: Border.all(
                  color: isLight ? Colors.black26 : Colors.white38,
                  width: 0.6,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHoldSlot(
    double boardCell,
    double slotW,
    double slotH, {
    bool isLight = false,
    bool isDropTarget = false,
    bool dropTargetValid = false,
  }) {
    final p = heldPiece;
    final isSel = isHoldSelected && p != null;
    final highlightColor = isDropTarget
        ? (dropTargetValid ? const Color(0xFF06D6A0) : Colors.redAccent)
        : null;
    return SizedBox(
      key: _holdKey,
      width: slotW,
      height: slotH,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: p == null
            ? _holdPiece
            : () {
                setState(() {
                  _clearHintSpot();
                  isHoldSelected = !isHoldSelected;
                });
                _haptics.tickNudge();
              },
        onPanStart: p == null
            ? null
            : (d) => setState(() {
                  _clearHintSpot();
                  isHoldSelected = true;
                  dragSlot = -1; // -1 represents dragging the held piece
                  dragPos = d.globalPosition;
                  _haptics.tickNudge();
                }),
        onPanUpdate: p == null ? null : (d) => setState(() => dragPos = d.globalPosition),
        onPanEnd: p == null ? null : (_) => _endDrag(boardCell),
        onPanCancel: () => setState(() {
          dragSlot = null;
          dragPos = null;
        }),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            color: isDropTarget
                ? (dropTargetValid ? const Color(0xFF06D6A0) : Colors.redAccent)
                    .withValues(alpha: isLight ? 0.16 : 0.22)
                : (isLight ? const Color(0xFFEBF0FA) : const Color(0xFF191D2B)),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: highlightColor ??
                  (isSel
                      ? const Color(0xFFFFD166)
                      : p != null
                          ? (p.isBlast ? const Color(0xFFFF0055) : const Color(0xFFB07CFF))
                          : (isLight ? const Color(0xFFCCD5E6) : const Color(0xFF2C324B))),
              width: isDropTarget ? 2.2 : (isSel ? 2 : (p?.isBlast == true ? 1.8 : 1)),
            ),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (p == null)
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.bookmark_add_outlined, size: 20, color: isLight ? const Color(0xFFD97706) : const Color(0xFFFFD166)),
                    const SizedBox(height: 3),
                    Text(
                      "HOLD",
                      style: TextStyle(color: isLight ? const Color(0xFF2C324B) : Colors.white70, fontSize: 10, fontWeight: FontWeight.w900),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: (isLight ? const Color(0xFFD97706) : const Color(0xFFFFD166)).withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        "100 PTS",
                        style: TextStyle(color: isLight ? const Color(0xFFD97706) : const Color(0xFFFFD166), fontSize: 8.5, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                )
              else ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
                  child: Column(
                    children: [
                      Expanded(
                        child: Center(
                          child: dragSlot == -1
                              ? const SizedBox()
                              : FittedBox(
                                  fit: BoxFit.contain,
                                  child: Padding(
                                    padding: const EdgeInsets.all(2.0),
                                    child: PieceView(piece: p, cell: 20.0),
                                  ),
                                ),
                        ),
                      ),
                      Container(
                        margin: const EdgeInsets.only(bottom: 2),
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: isLight ? Colors.white : const Color(0xFF131622),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: isLight ? const Color(0xFFCCD5E6) : Colors.white12),
                        ),
                        child: Text(
                          "${p.dims.w}×${p.dims.h}",
                          style: TextStyle(
                            color: isSel ? const Color(0xFFFFD166) : (isLight ? const Color(0xFF1E2130) : Colors.white),
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  top: 3,
                  left: 3,
                  right: 3,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              color: p.isBlast
                                  ? const Color(0xFFFF0055)
                                  : const Color(0xFFB07CFF),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              p.isBlast
                                  ? "💥 BLAST"
                                  : "📌 ${p.fusedColors.length}/4",
                              style: TextStyle(
                                color: p.isBlast ? Colors.white : Colors.black,
                                fontSize: 7.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          if (p.badgeLetter != null) ...[
                            const SizedBox(width: 3),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                              decoration: BoxDecoration(
                                color: p.badgeLetter == SpellingBeeWords.kWildcardLetter
                                    ? const Color(0xFF18181B)
                                    : const Color(0xFFFFFBEB),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(color: const Color(0xFFF59E0B), width: 1),
                              ),
                              child: Text(
                                p.badgeLetter == SpellingBeeWords.kWildcardLetter
                                    ? "★ WILD"
                                    : p.badgeLetter!,
                                style: TextStyle(
                                  color: p.badgeLetter == SpellingBeeWords.kWildcardLetter
                                      ? const Color(0xFFFFD166)
                                      : const Color(0xFF111827),
                                  fontSize: 7.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ],
                          if (p.isLocked) ...[
                            const SizedBox(width: 3),
                            GestureDetector(
                              onTap: () => _unlockPiece(p),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFF0055).withValues(alpha: 0.25),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(color: const Color(0xFFFF70A6), width: 1),
                                ),
                                child: const Text(
                                  "🔒",
                                  style: TextStyle(
                                    color: Color(0xFFFF70A6),
                                    fontSize: 7.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                if (!p.isBlast)
                  Positioned(
                    bottom: 3,
                    left: 3,
                    right: 3,
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: _buildAllowedColorDots(p, isLight),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTraySlot(
    int i,
    double boardCell,
    double slotW,
    double slotH, {
    bool isLight = false,
    bool isDropTarget = false,
    bool dropTargetValid = false,
  }) {
    final p = tray[i];
    final isSel = !isHoldSelected && selected == i && p != null;
    final canFuseWithHold = p != null &&
        heldPiece != null &&
        steamedTraySlot != i &&
        evaluatePieceFusion(p, heldPiece!) == FusionCheckResult.valid;
    final highlightColor = isDropTarget
        ? (dropTargetValid ? const Color(0xFF06D6A0) : Colors.redAccent)
        : (canFuseWithHold ? const Color(0xFF06D6A0) : null);
    return GestureDetector(
      key: _slotKeys[i],
      behavior: HitTestBehavior.opaque,
      onTap: p == null
          ? null
          : () {
              if (isSel) {
                if (_canRotate(p)) {
                  _modify((piece) => piece.rotate());
                } else if (_canWider(p)) {
                  _modify((piece) => piece.wider());
                } else if (_canTaller(p)) {
                  _modify((piece) => piece.taller());
                }
              } else {
                setState(() {
                  _clearHintSpot();
                  isHoldSelected = false;
                  selected = i;
                });
                _haptics.tickNudge();
              }
            },
      onPanStart: p == null
          ? null
          : (d) => setState(() {
                _clearHintSpot();
                isHoldSelected = false;
                selected = i;
                dragSlot = i;
                dragPos = d.globalPosition;
                _haptics.tickNudge();
              }),
      onPanUpdate: p == null ? null : (d) => setState(() => dragPos = d.globalPosition),
      onPanEnd: p == null ? null : (_) => _endDrag(boardCell),
      onPanCancel: () => setState(() {
        dragSlot = null;
        dragPos = null;
      }),
      child: Container(
        height: slotH,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: isDropTarget
              ? (dropTargetValid ? const Color(0xFF06D6A0) : Colors.redAccent)
                  .withValues(alpha: isLight ? 0.16 : 0.22)
              : canFuseWithHold
                  ? const Color(0xFF06D6A0).withValues(alpha: isLight ? 0.08 : 0.12)
                  : (isLight ? const Color(0xFFEBF0FA) : const Color(0xFF1E2230)),
          borderRadius: BorderRadius.circular(14),
          boxShadow: canFuseWithHold
              ? [
                  BoxShadow(
                    color: const Color(0xFF06D6A0).withValues(alpha: isLight ? 0.28 : 0.36),
                    blurRadius: 8,
                    spreadRadius: 0.5,
                  ),
                ]
              : null,
          border: Border.all(
            color: highlightColor ??
                (isSel
                    ? const Color(0xFFFF0055)
                    : (p?.isBlast == true
                        ? const Color(0xFFFF9E00)
                        : (isLight ? const Color(0xFFCCD5E6) : const Color(0xFF2E334D)))),
            width: isDropTarget ? 2.2 : (canFuseWithHold ? 1.8 : (isSel ? 2 : (p?.isBlast == true ? 1.5 : 1))),
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (p != null) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
                child: Column(
                  children: [
                    Expanded(
                      child: Center(
                        child: dragSlot == i
                            ? const SizedBox()
                            : FittedBox(
                                fit: BoxFit.contain,
                                child: Padding(
                                  padding: const EdgeInsets.all(2.0),
                                  child: PieceView(piece: p, cell: 20.0),
                                ),
                              ),
                      ),
                    ),
                    Container(
                      margin: const EdgeInsets.only(bottom: 2),
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: isLight ? Colors.white : const Color(0xFF131622),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: isSel ? const Color(0xFFFF0055).withValues(alpha: 0.5) : (isLight ? const Color(0xFFCCD5E6) : Colors.white12),
                        ),
                      ),
                      child: Text(
                        "${p.dims.w}×${p.dims.h}",
                        style: TextStyle(
                          color: isSel ? (isLight ? const Color(0xFFFF0055) : Colors.white) : (isLight ? const Color(0xFF1E2130) : Colors.white70),
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (p.isLocked)
                Positioned(
                  top: 5,
                  right: 5,
                  child: GestureDetector(
                    onTap: () => _unlockPiece(p),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFF0055).withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: const Color(0xFFFF70A6), width: 1),
                      ),
                      child: const Text("🔒 Unlock", style: TextStyle(fontSize: 8.5, color: Color(0xFFFF70A6), fontWeight: FontWeight.bold)),
                    ),
                  ),
                )
              else if (isSel)
                Positioned(
                  top: 5,
                  right: 5,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_canTaller(p))
                        const Padding(
                          padding: EdgeInsets.only(left: 2),
                          child: Text("↕", style: TextStyle(fontSize: 10, color: Color(0xFF4DA3FF), fontWeight: FontWeight.bold)),
                        ),
                      if (_canRotate(p))
                        Padding(
                          padding: const EdgeInsets.only(left: 2),
                          child: Text("↻", style: TextStyle(fontSize: 10, color: isLight ? const Color(0xFFD97706) : const Color(0xFFFFD166), fontWeight: FontWeight.bold)),
                        ),
                      if (_canWider(p))
                        const Padding(
                          padding: EdgeInsets.only(left: 2),
                          child: Text("↔", style: TextStyle(fontSize: 10, color: Color(0xFF06D6A0), fontWeight: FontWeight.bold)),
                        ),
                    ],
                  ),
                ),
              if (p.isBlast)
                Positioned(
                  bottom: 4,
                  left: 4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [Color(0xFFFF0055), Color(0xFFFF9E00)]),
                      borderRadius: BorderRadius.circular(4),
                      boxShadow: [
                        BoxShadow(color: const Color(0xFFFF0055).withValues(alpha: 0.5), blurRadius: 4),
                      ],
                    ),
                    child: const Text("💥 BLAST", style: TextStyle(color: Colors.white, fontSize: 7.5, fontWeight: FontWeight.w900)),
                  ),
                )
              else if (p.fusedColors.length > 1)
                Positioned(
                  bottom: 4,
                  left: 4,
                  child: _buildAllowedColorDots(p, isLight),
                ),
              if (canFuseWithHold)
                Positioned(
                  bottom: 4,
                  right: 4,
                  child: GestureDetector(
                    onTap: () {
                      setState(() {
                        isHoldSelected = false;
                        selected = i;
                      });
                      _holdPiece();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFF06D6A0),
                        borderRadius: BorderRadius.circular(6),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF06D6A0).withValues(alpha: 0.4),
                            blurRadius: 4,
                          ),
                        ],
                      ),
                      child: const Text(
                        "🧪 +FUSE",
                        style: TextStyle(
                          color: Colors.black,
                          fontSize: 7.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                ),
              if (p.isGold || p.badgeLetter != null)
                Positioned(
                  top: 4,
                  left: 4,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (p.isGold)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFD166),
                            borderRadius: BorderRadius.circular(4),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFFFFD166).withValues(alpha: 0.45),
                                blurRadius: 4,
                              ),
                            ],
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text("⭐", style: TextStyle(fontSize: 8)),
                              SizedBox(width: 2),
                              Text(
                                "2X PTS",
                                style: TextStyle(
                                  fontSize: 7.5,
                                  color: Colors.black,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (p.isGold && p.badgeLetter != null) const SizedBox(width: 3),
                      if (p.badgeLetter != null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: p.badgeLetter == SpellingBeeWords.kWildcardLetter
                                ? const Color(0xFF18181B)
                                : const Color(0xFFFFFBEB),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: const Color(0xFFF59E0B), width: 1.1),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                                blurRadius: 4,
                              ),
                            ],
                          ),
                          child: Text(
                            p.badgeLetter == SpellingBeeWords.kWildcardLetter
                                ? "★ WILD"
                                : p.badgeLetter!,
                            style: TextStyle(
                              fontSize: 8,
                              color: p.badgeLetter == SpellingBeeWords.kWildcardLetter
                                  ? const Color(0xFFFFD166)
                                  : const Color(0xFF111827),
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              if (steamedTraySlot == i)
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      color: (isLight ? Colors.white : const Color(0xFF161926)).withValues(alpha: 0.94),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFB07CFF), width: 1.5),
                    ),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Text("🌫️", style: TextStyle(fontSize: 14)),
                              const SizedBox(height: 1),
                              Text(
                                "MYSTERY STEAM",
                                style: TextStyle(
                                  color: isLight ? const Color(0xFF6B21A8) : const Color(0xFFE9D5FF),
                                  fontSize: 8,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              Text(
                                "Place 1 piece to clear",
                                style: TextStyle(color: isLight ? Colors.black54 : Colors.white60, fontSize: 7),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildObstacleHudStrip(bool isLight) {
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (_storage.enableQuadrantBlackout)
          RepaintBoundary(
            child: ValueListenableBuilder<double>(
              valueListenable: _blackoutSecondsNotifier,
              builder: (context, secsLeft, _) {
                final isSurge = blackoutState.isFullLightSurge;
                final pillColor = isSurge ? const Color(0xFFFFB703) : const Color(0xFF3A86FF);
                final textCol = isSurge
                    ? (isLight ? const Color(0xFFB45309) : const Color(0xFFFFD166))
                    : (isLight ? const Color(0xFF1D4ED8) : const Color(0xFF93C5FD));
                final label = isSurge
                    ? "🌟 ALL LIT 2× • ${secsLeft.ceil()}s"
                    : "🔦 Spin ↻ ${secsLeft.ceil()}s (${blackoutState.sweepsUntilFullLight}→🌟)";
                return GestureDetector(
                  onTap: () => _rotateSpotlightClockwise(fromTimer: false),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: pillColor.withValues(alpha: isLight ? 0.16 : 0.24),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: pillColor.withValues(alpha: 0.75)),
                    ),
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w900,
                        color: textCol,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        if (_storage.enableSpellingBeeRow && board.targetWord != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
            decoration: BoxDecoration(
              color: const Color(0xFFFFB703).withValues(alpha: isLight ? 0.14 : 0.18),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFFFB703).withValues(alpha: 0.70)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text("🐝", style: TextStyle(fontSize: 10.5)),
                const SizedBox(width: 4),
                for (int k = 0; k < board.targetWord!.length; k++) ...[
                  Builder(
                    builder: (context) {
                      final isClaimed = board.claimedWordOffsets.contains(k);
                      final isSushiKey = !isClaimed && board.sushiKeystoneOffset == k;
                      final tileBg = isClaimed
                          ? const Color(0xFF06D6A0)
                          : (isLight ? const Color(0xFFFFFBEB) : const Color(0xFF1A1E2E));
                      final tileBorder = isClaimed
                          ? const Color(0xFF06D6A0)
                          : isSushiKey
                              ? const Color(0xFF00B4D8)
                              : const Color(0xFFF59E0B);
                      final letterCol = isClaimed
                          ? const Color(0xFF052E24)
                          : (isLight ? const Color(0xFF92400E) : const Color(0xFFFFE066));
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 4.5, vertical: 1),
                        decoration: BoxDecoration(
                          color: tileBg,
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(color: tileBorder, width: 1.1),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              board.targetWord![k],
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                                height: 1.1,
                                color: letterCol,
                              ),
                            ),
                            if (isSushiKey) ...[
                              const SizedBox(width: 2),
                              const Text("🍣", style: TextStyle(fontSize: 8.5, height: 1.0)),
                            ] else if (isClaimed) ...[
                              const SizedBox(width: 1.5),
                              const Text(
                                "✓",
                                style: TextStyle(
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFF052E24),
                                  height: 1.0,
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                  if (k < board.targetWord!.length - 1) const SizedBox(width: 4),
                ],
              ],
            ),
          ),
        if (_storage.enabledObstacleCount > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFFFF0055).withValues(alpha: isLight ? 0.12 : 0.20),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFFF0055).withValues(alpha: 0.6)),
            ),
            child: Text(
              "🔥 ${_arcadeMultiplier.toStringAsFixed(2)}× PTS",
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w900,
                color: isLight ? const Color(0xFFBE123C) : const Color(0xFFFF70A6),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildPlacementTimerBar(bool isLight) {
    final maxSec = _effectiveTimerSeconds.toDouble();
    return RepaintBoundary(
      child: ValueListenableBuilder<double>(
        valueListenable: _placementSecondsNotifier,
        builder: (context, secondsLeft, _) {
          final progress = (secondsLeft / maxSec).clamp(0.0, 1.0);
          final isUrgent = secondsLeft <= 2.5;

          final barColor = progress > 0.5
              ? const Color(0xFF06D6A0)
              : progress > 0.25
                  ? const Color(0xFFFF9E00)
                  : const Color(0xFFFF0055);

          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: isLight ? const Color(0xFFE5EBF5) : const Color(0xFF1E2130),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isUrgent ? const Color(0xFFFF0055) : (isLight ? const Color(0xFFCCD5E6) : Colors.white12),
                width: isUrgent ? 1.5 : 1.0,
              ),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          const Text("⏱️ ", style: TextStyle(fontSize: 10)),
                          Flexible(
                            child: Text(
                              "Timer: ${secondsLeft.toStringAsFixed(1)}s",
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: isUrgent ? const Color(0xFFFF0055) : (isLight ? const Color(0xFF1E2130) : Colors.white),
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      "-2 blocks on timeout",
                      style: TextStyle(
                        color: isUrgent ? const Color(0xFFFF0055) : (isLight ? const Color(0xFF6B728E) : Colors.white54),
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: progress,
                    backgroundColor: isLight ? const Color(0xFFD6DDEC) : const Color(0xFF2B3045),
                    valueColor: AlwaysStoppedAnimation<Color>(barColor),
                    minHeight: 4,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------- painting

class PieceView extends StatelessWidget {
  final Piece piece;
  final double cell;
  final double? cellW;
  final double? cellH;
  const PieceView({super.key, required this.piece, required this.cell, this.cellW, this.cellH});

  @override
  Widget build(BuildContext context) {
    final d = piece.dims;
    final cw = cellW ?? cell;
    final ch = cellH ?? cell;
    return CustomPaint(
      size: Size(d.w * cw, d.h * ch),
      painter: _PiecePainter(
        d,
        kColors[piece.color],
        cw,
        ch,
        isGold: piece.isGold,
        isBlast: piece.isBlast,
        badgeLetter: piece.badgeLetter,
        badgeCellOffset: piece.badgeCellOffset,
      ),
    );
  }
}

class _PiecePainter extends CustomPainter {
  final Dims d;
  final Color color;
  final double cw;
  final double ch;
  final bool isGold;
  final bool isBlast;
  final String? badgeLetter;
  final int badgeCellOffset;
  _PiecePainter(
    this.d,
    this.color,
    this.cw,
    this.ch, {
    this.isGold = false,
    this.isBlast = false,
    this.badgeLetter,
    this.badgeCellOffset = 0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final r = min(cw, ch) * 0.20;
    final int safeOff = badgeCellOffset.clamp(0, max(0, d.w * d.h - 1)).toInt();
    for (var y = 0; y < d.h; y++) {
      for (var x = 0; x < d.w; x++) {
        final rect = Rect.fromLTWH(x * cw + 1, y * ch + 1, cw - 2, ch - 2);
        canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(r)), paint);
        if (isBlast) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, Radius.circular(r)),
            Paint()
              ..color = const Color(0xFFFF3366)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.0,
          );
        } else if (isGold) {
          canvas.save();
          canvas.clipRRect(RRect.fromRectAndRadius(rect, Radius.circular(r)));
          canvas.drawLine(
            Offset(rect.left - rect.height * 0.3, rect.bottom),
            Offset(rect.right + rect.height * 0.3, rect.top),
            Paint()
              ..color = const Color(0xFFFFF3B0).withValues(alpha: 0.32)
              ..strokeWidth = min(cw, ch) * 0.24,
          );
          canvas.restore();
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, Radius.circular(r)),
            Paint()
              ..color = const Color(0xFFFFD166)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.1,
          );
        }
        if (badgeLetter != null && (y * d.w + x) == safeOff) {
          final isWild = badgeLetter == SpellingBeeWords.kWildcardLetter;
          final inset = min(cw, ch) * 0.12;
          final pillR = RRect.fromRectAndRadius(
            Rect.fromLTWH(x * cw + inset, y * ch + inset, cw - inset * 2, ch - inset * 2),
            Radius.circular(r * 0.85),
          );
          canvas.drawRRect(
            pillR.shift(const Offset(0, 1)),
            Paint()..color = Colors.black.withValues(alpha: 0.32),
          );
          canvas.drawRRect(
            pillR,
            Paint()..color = isWild ? const Color(0xFF18181B) : const Color(0xFFFFFBEB),
          );
          canvas.drawRRect(
            pillR,
            Paint()
              ..color = const Color(0xFFF59E0B)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.8,
          );
          final fontSize = (min(cw, ch) * 0.54).clamp(10.0, 20.0);
          final tp = TextPainter(
            text: TextSpan(
              text: badgeLetter,
              style: TextStyle(
                color: isWild ? const Color(0xFFFFD166) : const Color(0xFF111827),
                fontSize: fontSize,
                fontWeight: FontWeight.w900,
                height: 1.0,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(
            canvas,
            Offset(x * cw + (cw - tp.width) / 2, y * ch + (ch - tp.height) / 2),
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PiecePainter old) => true;
}

class BoardPainter extends CustomPainter {
  final bool isLight;
  final int gridSize;
  final List<int> cells;
  final Set<int> obstacles;
  final Set<int> gems;
  final Set<int> phantoms;
  final bool isPhantomActive;
  final int phantomStealCountdown;
  final Set<int> goldCells;
  final Set<int> glazedCells;
  final Map<int, int> chiliBombs;
  final Set<int> darkQuadrants;
  final bool isFullLightSurge;
  final Map<int, bool> spotlightCaches;
  final int? wordRow;
  final int wordStartCol;
  final String? targetWord;
  final Set<int> claimedWordOffsets;
  final int? sushiKeystoneOffset;
  final int? standaloneSushiCell;
  final double cell;
  final Dims? ghost;
  final int gc, gr;
  final bool ghostValid;
  final bool ghostIsStamp;
  final ({int c, int r, Dims dims})? hintSpot;
  final Set<int> willClear;

  BoardPainter({
    this.isLight = false,
    this.gridSize = 8,
    required this.cells,
    required this.obstacles,
    required this.gems,
    required this.phantoms,
    this.isPhantomActive = false,
    this.phantomStealCountdown = 0,
    required this.goldCells,
    required this.glazedCells,
    required this.chiliBombs,
    this.darkQuadrants = const {},
    this.isFullLightSurge = false,
    this.spotlightCaches = const {},
    this.wordRow,
    this.wordStartCol = 0,
    this.targetWord,
    this.claimedWordOffsets = const {},
    this.sushiKeystoneOffset,
    this.standaloneSushiCell,
    required this.cell,
    required this.ghost,
    required this.gc,
    required this.gr,
    required this.ghostValid,
    this.ghostIsStamp = false,
    this.hintSpot,
    required this.willClear,
  });

  void _drawHazardStripes(Canvas canvas, RRect rr, Color stripeColor) {
    canvas.save();
    canvas.clipRRect(rr);
    final rect = rr.outerRect;
    final p = Paint()
      ..color = stripeColor
      ..strokeWidth = max(2.2, cell * 0.09);
    final step = max(6.0, cell * 0.28);
    for (double d = -rect.height; d < rect.width + rect.height; d += step) {
      canvas.drawLine(
        Offset(rect.left + d, rect.top),
        Offset(rect.left + d - rect.height, rect.bottom),
        p,
      );
    }
    canvas.restore();
  }

  void _drawRewardPad(Canvas canvas, int x, int y, Color accent) {
    final center = Offset((x + 0.5) * cell, (y + 0.5) * cell);
    final radius = cell * 0.36;
    canvas.drawCircle(
      center,
      radius,
      Paint()..color = accent.withValues(alpha: isLight ? 0.22 : 0.24),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = accent.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    final plusTp = TextPainter(
      text: TextSpan(
        text: '+',
        style: TextStyle(
          color: isLight ? const Color(0xFF111827) : Colors.white,
          fontSize: (cell * 0.24).clamp(7.0, 10.0),
          fontWeight: FontWeight.w900,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final badgeCenter = Offset((x + 1) * cell - 6.5, y * cell + 6.5);
    canvas.drawCircle(badgeCenter, 4.8, Paint()..color = accent);
    plusTp.paint(
      canvas,
      Offset(badgeCenter.dx - plusTp.width / 2, badgeCenter.dy - plusTp.height / 2),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    // Lacquer board background
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(16)),
      Paint()..color = isLight ? const Color(0xFFE5EBF5) : const Color(0xFF1E2230),
    );
    final radius = Radius.circular(cell * 0.18);

    for (var i = 0; i < gridSize * gridSize; i++) {
      final x = i % gridSize, y = i ~/ gridSize;
      final rr = RRect.fromRectAndRadius(
        Rect.fromLTWH(x * cell + 1.5, y * cell + 1.5, cell - 3, cell - 3),
        radius,
      );

      final isObstacle = obstacles.contains(i);
      final isPhantom = phantoms.contains(i);
      final isGold = goldCells.contains(i);
      final isGlazed = glazedCells.contains(i);
      final hasChili = chiliBombs.containsKey(i);
      final hasGem = gems.contains(i);
      final v = cells[i];

      if (isObstacle) {
        // Wasabi Rock: dark slate core + lime caution stripes + blocked badge
        canvas.drawRRect(rr, Paint()..color = const Color(0xFF1B2418));
        _drawHazardStripes(canvas, rr, const Color(0xFF84CC16).withValues(alpha: 0.24));
        canvas.drawRRect(
          rr,
          Paint()
            ..color = const Color(0xFFA3E635)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0,
        );
        final textPainter = TextPainter(
          text: TextSpan(
            text: "🪨",
            style: TextStyle(fontSize: (cell * 0.46).clamp(12.0, 20.0)),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        textPainter.paint(
          canvas,
          Offset(x * cell + (cell - textPainter.width) / 2, y * cell + (cell - textPainter.height) / 2),
        );
        final blockBadge = RRect.fromRectAndRadius(
          Rect.fromLTWH((x + 1) * cell - 13, y * cell + 2.5, 10.5, 10.5),
          const Radius.circular(3.5),
        );
        canvas.drawRRect(blockBadge, Paint()..color = const Color(0xFFEF4444));
        final xTp = TextPainter(
          text: const TextSpan(
            text: '✕',
            style: TextStyle(color: Colors.white, fontSize: 7.5, fontWeight: FontWeight.w900, height: 1.0),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        xTp.paint(
          canvas,
          Offset(blockBadge.left + (blockBadge.width - xTp.width) / 2, blockBadge.top + (blockBadge.height - xTp.height) / 2),
        );
      } else if (isPhantom) {
        // Phantom Rival: abyssal purple core + magenta warning stripes + countdown pill
        canvas.drawRRect(rr, Paint()..color = const Color(0xFF28072E));
        _drawHazardStripes(canvas, rr, const Color(0xFFFF2E93).withValues(alpha: 0.26));
        canvas.drawRRect(
          rr,
          Paint()
            ..color = const Color(0xFFFF2E93)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.1,
        );
        final textPainter = TextPainter(
          text: TextSpan(
            text: "👻",
            style: TextStyle(fontSize: (cell * 0.46).clamp(12.0, 20.0)),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        textPainter.paint(
          canvas,
          Offset(x * cell + (cell - textPainter.width) / 2, y * cell + (cell - textPainter.height) / 2),
        );
        if (isPhantomActive && phantomStealCountdown > 0) {
          final cdTp = TextPainter(
            text: TextSpan(
              text: '$phantomStealCountdown',
              style: const TextStyle(color: Colors.white, fontSize: 8.5, fontWeight: FontWeight.w900, height: 1.0),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          final cdRect = RRect.fromRectAndRadius(
            Rect.fromLTWH((x + 1) * cell - cdTp.width - 8, y * cell + 2.5, cdTp.width + 5.5, 11.5),
            const Radius.circular(4),
          );
          canvas.drawRRect(cdRect, Paint()..color = const Color(0xFFFF0055));
          cdTp.paint(canvas, Offset(cdRect.left + 2.75, cdRect.top + 1.5));
        }
      } else if (hasChili) {
        // Draw Spicy Chili Bomb tile with ticking fuse countdown
        canvas.drawRRect(rr, Paint()..color = const Color(0xFF4A081B));
        _drawHazardStripes(canvas, rr, const Color(0xFFFF8500).withValues(alpha: 0.22));
        canvas.drawRRect(
          rr,
          Paint()
            ..color = const Color(0xFFFF8500)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0,
        );
        final countdown = chiliBombs[i] ?? 5;
        final textPainter = TextPainter(
          text: TextSpan(
            text: "🌶️$countdown",
            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: Colors.white),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        textPainter.paint(
          canvas,
          Offset(x * cell + (cell - textPainter.width) / 2, y * cell + (cell - textPainter.height) / 2),
        );
      } else if (v != -1) {
        canvas.drawRRect(rr, Paint()..color = kColors[v]);
        if (isGlazed) {
          // Frozen Soy Glaze: frost overlay and ice badge
          canvas.drawRRect(
            rr,
            Paint()
              ..color = const Color(0xFF4DA3FF).withValues(alpha: 0.45)
              ..style = PaintingStyle.fill,
          );
          canvas.drawRRect(
            rr,
            Paint()
              ..color = const Color(0xFFBAE6FD)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.8,
          );
          final textPainter = TextPainter(
            text: const TextSpan(text: "🧊", style: TextStyle(fontSize: 11)),
            textDirection: TextDirection.ltr,
          )..layout();
          textPainter.paint(
            canvas,
            Offset(x * cell + (cell - textPainter.width) / 2, y * cell + (cell - textPainter.height) / 2),
          );
        } else if (isGold) {
          canvas.save();
          canvas.clipRRect(rr);
          canvas.drawLine(
            Offset(rr.left - rr.height * 0.3, rr.bottom),
            Offset(rr.right + rr.height * 0.3, rr.top),
            Paint()
              ..color = const Color(0xFFFFF3B0).withValues(alpha: 0.30)
              ..strokeWidth = cell * 0.22,
          );
          canvas.restore();
          canvas.drawRRect(
            rr,
            Paint()
              ..color = const Color(0xFFFFD166)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.2,
          );
          final goldTp = TextPainter(
            text: const TextSpan(
              text: '2×',
              style: TextStyle(color: Colors.black, fontSize: 7.5, fontWeight: FontWeight.w900, height: 1.0),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          final goldPill = RRect.fromRectAndRadius(
            Rect.fromLTWH(x * cell + 3, y * cell + 3, goldTp.width + 5, 10.5),
            const Radius.circular(3.5),
          );
          canvas.drawRRect(goldPill, Paint()..color = const Color(0xFFFFD166));
          goldTp.paint(canvas, Offset(goldPill.left + 2.5, goldPill.top + 1.5));
        }
      } else {
        final isCellLit = isFullLightSurge ||
            (darkQuadrants.isNotEmpty &&
                !darkQuadrants.contains(QuadrantBlackoutState.quadrantOf(y, x, gridSize)));
        final emptyColor = isCellLit
            ? (isLight ? Colors.white : const Color(0xFF3E4B73))
            : (isLight ? const Color(0xFFD6DDEC) : const Color(0xFF2A2F42));
        canvas.drawRRect(rr, Paint()..color = emptyColor);
      }

      // Center Word Overlay:
      // - Skip if cell holds a hazard (defensive guard against overlap)
      // - Draw each letter as a crisp, separated keycap medallion so adjacent letters
      //   never mash together and remain readable on both empty & occupied cells.
      if (wordRow != null &&
          targetWord != null &&
          y == wordRow &&
          !isObstacle &&
          !isPhantom &&
          !hasChili) {
        final k = x - wordStartCol;
        if (k >= 0 && k < targetWord!.length) {
          final isClaimed = claimedWordOffsets.contains(k);
          final isSushiKey = !isClaimed && sushiKeystoneOffset == k;
          final accentCol = isClaimed
              ? const Color(0xFF06D6A0)
              : isSushiKey
                  ? const Color(0xFF00B4D8)
                  : const Color(0xFFF59E0B);

          if (v == -1) {
            // Subtle outer corner brackets on empty slot
            final bInset = cell * 0.08;
            final bLen = cell * 0.16;
            final left = x * cell + bInset;
            final top = y * cell + bInset;
            final right = (x + 1) * cell - bInset;
            final bottom = (y + 1) * cell - bInset;
            final bPaint = Paint()
              ..color = accentCol.withValues(alpha: 0.78)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5
              ..strokeCap = StrokeCap.round;

            canvas.drawLine(Offset(left, top + bLen), Offset(left, top), bPaint);
            canvas.drawLine(Offset(left, top), Offset(left + bLen, top), bPaint);
            canvas.drawLine(Offset(right - bLen, top), Offset(right, top), bPaint);
            canvas.drawLine(Offset(right, top), Offset(right, top + bLen), bPaint);
            canvas.drawLine(Offset(left, bottom - bLen), Offset(left, bottom), bPaint);
            canvas.drawLine(Offset(left, bottom), Offset(left + bLen, bottom), bPaint);
            canvas.drawLine(Offset(right - bLen, bottom), Offset(right, bottom), bPaint);
            canvas.drawLine(Offset(right, bottom), Offset(right, bottom - bLen), bPaint);

            // Separated inner keycap tile
            final capInset = cell * 0.17;
            final capRect = RRect.fromRectAndRadius(
              Rect.fromLTWH(
                x * cell + capInset,
                y * cell + capInset,
                cell - capInset * 2,
                cell - capInset * 2,
              ),
              Radius.circular(cell * 0.16),
            );
            final capFill = isClaimed
                ? const Color(0xFF06D6A0).withValues(alpha: 0.24)
                : (isLight ? const Color(0xFFFFFBEB) : const Color(0xFF141726));
            canvas.drawRRect(capRect, Paint()..color = capFill);
            canvas.drawRRect(
              capRect,
              Paint()
                ..color = accentCol
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.6,
            );

            final letterCol = isClaimed
                ? const Color(0xFF06D6A0)
                : isSushiKey
                    ? (isLight ? const Color(0xFF0369A1) : const Color(0xFF38BDF8))
                    : (isLight ? const Color(0xFF92400E) : const Color(0xFFFFE066));
            final gp = TextPainter(
              text: TextSpan(
                text: targetWord![k],
                style: TextStyle(
                  color: letterCol,
                  fontSize: (cell * 0.44).clamp(10.0, 17.0),
                  fontWeight: FontWeight.w900,
                  height: 1.0,
                ),
              ),
              textDirection: TextDirection.ltr,
            )..layout();
            gp.paint(
              canvas,
              Offset(x * cell + (cell - gp.width) / 2, y * cell + (cell - gp.height) / 2),
            );

            if (isSushiKey) {
              final sp = TextPainter(
                text: TextSpan(text: '🍣', style: TextStyle(fontSize: (cell * 0.24).clamp(7.0, 10.0))),
                textDirection: TextDirection.ltr,
              )..layout();
              sp.paint(canvas, Offset((x + 1) * cell - sp.width - 2.5, y * cell + 2));
            }
          } else if (isClaimed) {
            // Claimed occupied cell: compact emerald check badge in top-right
            final bp = TextPainter(
              text: TextSpan(
                text: '${targetWord![k]}✓',
                style: TextStyle(
                  color: const Color(0xFF052E24),
                  fontSize: (cell * 0.24).clamp(7.5, 10.0),
                  fontWeight: FontWeight.w900,
                  height: 1.0,
                ),
              ),
              textDirection: TextDirection.ltr,
            )..layout();
            final pillRect = RRect.fromRectAndRadius(
              Rect.fromLTWH((x + 1) * cell - bp.width - 7, y * cell + 3, bp.width + 4.5, bp.height + 3),
              const Radius.circular(4),
            );
            canvas.drawRRect(pillRect, Paint()..color = const Color(0xFF06D6A0));
            bp.paint(canvas, Offset(pillRect.left + 2.25, pillRect.top + 1.5));
          } else {
            // Unclaimed occupied cell: crisp centered keycap medallion leaving block color visible around it
            final capInset = cell * 0.20;
            final capRect = RRect.fromRectAndRadius(
              Rect.fromLTWH(
                x * cell + capInset,
                y * cell + capInset,
                cell - capInset * 2,
                cell - capInset * 2,
              ),
              Radius.circular(cell * 0.14),
            );
            canvas.drawRRect(
              capRect,
              Paint()..color = isLight ? const Color(0xFFFFFBEB) : const Color(0xFF141726),
            );
            canvas.drawRRect(
              capRect,
              Paint()
                ..color = accentCol
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.6,
            );
            final lp = TextPainter(
              text: TextSpan(
                text: targetWord![k],
                style: TextStyle(
                  color: isSushiKey
                      ? (isLight ? const Color(0xFF0369A1) : const Color(0xFF38BDF8))
                      : (isLight ? const Color(0xFF92400E) : const Color(0xFFFFE066)),
                  fontSize: (cell * 0.40).clamp(9.5, 15.5),
                  fontWeight: FontWeight.w900,
                  height: 1.0,
                ),
              ),
              textDirection: TextDirection.ltr,
            )..layout();
            lp.paint(
              canvas,
              Offset(x * cell + (cell - lp.width) / 2, y * cell + (cell - lp.height) / 2),
            );
            if (isSushiKey) {
              final sp = TextPainter(
                text: TextSpan(text: '🍣', style: TextStyle(fontSize: (cell * 0.23).clamp(7.0, 9.5))),
                textDirection: TextDirection.ltr,
              )..layout();
              sp.paint(canvas, Offset((x + 1) * cell - sp.width - 2.5, y * cell + 2));
            }
          }
        }
      }

      if (standaloneSushiCell == i) {
        _drawRewardPad(canvas, x, y, const Color(0xFF00B4D8));
        final sp = TextPainter(
          text: TextSpan(text: '🍣', style: TextStyle(fontSize: (cell * 0.46).clamp(11.0, 18.0))),
          textDirection: TextDirection.ltr,
        )..layout();
        sp.paint(
          canvas,
          Offset(x * cell + (cell - sp.width) / 2, y * cell + (cell - sp.height) / 2),
        );
      }

      if (spotlightCaches.containsKey(i)) {
        final isSushi = spotlightCaches[i] == true;
        _drawRewardPad(canvas, x, y, isSushi ? const Color(0xFF00B4D8) : const Color(0xFFFFD166));
        final cp = TextPainter(
          text: TextSpan(text: isSushi ? '🍣' : '🍱', style: TextStyle(fontSize: (cell * 0.42).clamp(10.0, 16.0))),
          textDirection: TextDirection.ltr,
        )..layout();
        cp.paint(
          canvas,
          Offset(x * cell + (cell - cp.width) / 2, y * cell + (cell - cp.height) / 2),
        );
      }

      if (hasGem) {
        _drawRewardPad(canvas, x, y, const Color(0xFF06D6A0));
        final textPainter = TextPainter(
          text: TextSpan(text: "💎", style: TextStyle(fontSize: (cell * 0.42).clamp(10.0, 16.0))),
          textDirection: TextDirection.ltr,
        )..layout();
        textPainter.paint(
          canvas,
          Offset(x * cell + (cell - textPainter.width) / 2, y * cell + (cell - textPainter.height) / 2),
        );
      }

      // Live clearance highlight glow
      if (willClear.contains(i)) {
        canvas.drawRRect(rr, Paint()..color = Colors.white.withValues(alpha: 0.45));
      }
    }

    // 4-Section Spotlight vs. Shuttered Blackout Overlay (or Full-Board Surge Frame!)
    if (isFullLightSurge) {
      final fullRRect = RRect.fromRectAndRadius((Offset.zero & size).deflate(1.5), const Radius.circular(14));
      canvas.drawRRect(
        fullRRect,
        Paint()
          ..color = const Color(0xFFFFD166).withValues(alpha: isLight ? 0.12 : 0.06)
          ..style = PaintingStyle.fill,
      );
      canvas.drawRRect(
        fullRRect,
        Paint()
          ..color = const Color(0xFFFFD166)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.8,
      );
      final surgeTp = TextPainter(
        text: const TextSpan(
          text: '🌟 ALL LIT • 2× PTS',
          style: TextStyle(color: Colors.black, fontSize: 9, fontWeight: FontWeight.w900),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final tagRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(size.width - surgeTp.width - 16, 4, surgeTp.width + 10, 16),
        const Radius.circular(6),
      );
      canvas.drawRRect(tagRect, Paint()..color = const Color(0xFFFFD166));
      surgeTp.paint(canvas, Offset(tagRect.left + 5, tagRect.top + 2));
    } else if (darkQuadrants.isNotEmpty) {
      final mid = (gridSize ~/ 2) * cell;
      final quadRects = [
        Rect.fromLTWH(0, 0, mid, mid),
        Rect.fromLTWH(mid, 0, size.width - mid, mid),
        Rect.fromLTWH(0, mid, mid, size.height - mid),
        Rect.fromLTWH(mid, mid, size.width - mid, size.height - mid),
      ];

      // Compute bounding rect of the 2 lighted quadrants & 2 dark quadrants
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
            ..color = const Color(0xFFFFD166).withValues(alpha: isLight ? 0.16 : 0.08)
            ..style = PaintingStyle.fill,
        );
        canvas.drawRRect(
          litRRect,
          Paint()
            ..color = const Color(0xFFFFD166).withValues(alpha: 0.92)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4,
        );
        // '☀️ PLAY HERE' tag in top-right of lighted zone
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
                .withValues(alpha: isLight ? 0.86 : 0.90),
        );

        // Diagonal shutter hatch lines clipped to dark half-board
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
            style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 0.6),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final pillW = lockTp.width + 16;
        final pillH = 22.0;
        final pillRect = RRect.fromRectAndRadius(
          Rect.fromCenter(center: darkBounds.center, width: pillW, height: pillH),
          const Radius.circular(8),
        );
        canvas.drawRRect(pillRect, Paint()..color = const Color(0xFF1A1D2B).withValues(alpha: 0.92));
        canvas.drawRRect(
          pillRect,
          Paint()
            ..color = const Color(0xFFFF4D6D).withValues(alpha: 0.7)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );
        lockTp.paint(canvas, Offset(darkBounds.center.dx - lockTp.width / 2, darkBounds.center.dy - lockTp.height / 2));
      }
    }

    // Valid-spot hint pulse after a failed drop (never paint over occupied/hazard cells)
    final hs = hintSpot;
    if (hs != null) {
      bool allCellsFree = hs.c >= 0 &&
          hs.r >= 0 &&
          hs.c + hs.dims.w <= gridSize &&
          hs.r + hs.dims.h <= gridSize;
      if (allCellsFree) {
        for (int dy = 0; dy < hs.dims.h && allCellsFree; dy++) {
          for (int dx = 0; dx < hs.dims.w; dx++) {
            final idx = (hs.r + dy) * gridSize + (hs.c + dx);
            if (cells[idx] != -1 ||
                obstacles.contains(idx) ||
                phantoms.contains(idx) ||
                chiliBombs.containsKey(idx)) {
              allCellsFree = false;
              break;
            }
          }
        }
      }
      if (allCellsFree) {
        final hr = RRect.fromRectAndRadius(
          Rect.fromLTWH(hs.c * cell + 2, hs.r * cell + 2, hs.dims.w * cell - 4, hs.dims.h * cell - 4),
          radius,
        );
        canvas.drawRRect(hr, Paint()..color = const Color(0xFF06D6A0).withValues(alpha: 0.25));
        canvas.drawRRect(
          hr,
          Paint()
            ..color = const Color(0xFF06D6A0)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.6,
        );
      }
    }

    // Ghost preview overlay (shimmering gold when stamping on top of a Center Word letter!)
    final g = ghost;
    if (g != null) {
      final paint = Paint()
        ..color = (ghostIsStamp
                ? const Color(0xFFFFD166)
                : (ghostValid ? Colors.white : Colors.red))
            .withValues(alpha: ghostIsStamp ? 0.58 : 0.4);
      for (var y = 0; y < g.h; y++) {
        for (var x = 0; x < g.w; x++) {
          final cx = gc + x, cy = gr + y;
          if (cx < 0 || cy < 0 || cx >= gridSize || cy >= gridSize) continue;
          final rr = RRect.fromRectAndRadius(
            Rect.fromLTWH(cx * cell + 1.5, cy * cell + 1.5, cell - 3, cell - 3),
            radius,
          );
          canvas.drawRRect(rr, paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant BoardPainter old) => true;
}
