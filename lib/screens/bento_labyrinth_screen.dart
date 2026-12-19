// Bento Labyrinth: Shape-Shifting Path Puzzle
// Pave an unbroken conduit through intricate, deceptive corridors to the Center Vault.
// Stretch and rotate limited Bento blocks to bridge the entrance to the exit!

import 'dart:collection';
import 'dart:math';
import 'package:flutter/material.dart';
import '../services/audio_manager.dart';
import '../services/haptics_manager.dart';
import '../services/storage_manager.dart';

// Vibrant neon-lacquer palette
const kLabyrinthColors = <Color>[
  Color(0xFFFF0055), // Strawberry Coral
  Color(0xFFF2A93B), // Warm Honey Orange
  Color(0xFF06D6A0), // Matcha Green
  Color(0xFF4DA3FF), // Berry Blue
  Color(0xFFB07CFF), // Lavender Purple
  Color(0xFFFF7EB6), // Sweet Macaron Pink
];

/// A shape-shifting piece with fixed area used to pave paths in the labyrinth
class LabyrinthPiece {
  final int id;
  final int area;
  final int colorIndex;
  final List<(int, int)> forms; // (width, height)
  int formIndex;
  bool isPlaced;
  int? placedCol;
  int? placedRow;

  LabyrinthPiece({
    required this.id,
    required this.area,
    required this.colorIndex,
    required this.forms,
    this.formIndex = 0,
    this.isPlaced = false,
    this.placedCol,
    this.placedRow,
  });

  factory LabyrinthPiece.create(int id, int area, int colorIndex) {
    final validForms = <(int, int)>[];
    for (var w = 1; w <= 12; w++) {
      if (area % w == 0) {
        final h = area ~/ w;
        if (h <= 12) validForms.add((w, h));
      }
    }
    return LabyrinthPiece(
      id: id,
      area: area,
      colorIndex: colorIndex,
      forms: validForms,
      formIndex: validForms.length ~/ 2,
    );
  }

  (int, int) get dims => forms[formIndex];
  int get w => forms[formIndex].$1;
  int get h => forms[formIndex].$2;

  void wider() {
    if (formIndex < forms.length - 1) formIndex++;
  }

  void taller() {
    if (formIndex > 0) formIndex--;
  }

  void rotate() {
    final cur = dims;
    final rev = (cur.$2, cur.$1);
    final idx = forms.indexOf(rev);
    if (idx >= 0) {
      formIndex = idx;
    } else {
      wider();
    }
  }
}

/// Labyrinth Level Definition
class LabyrinthLevel {
  final String title;
  final String subtitle;
  final String hint;
  final List<String> grid; // '#' wall, '.' path, 'S' start, 'E' center exit, '*' bonus gem
  final List<int> pieceAreas; // Fixed inventory piece areas
  final int parPieces;

  LabyrinthLevel({
    required this.title,
    required this.subtitle,
    required this.hint,
    required this.grid,
    required this.pieceAreas,
    required this.parPieces,
  });

  int get cols => grid[0].length;
  int get rows => grid.length;

  (int, int) get startPos {
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        if (grid[r][c] == 'S') return (c, r);
      }
    }
    return (0, 0);
  }

  (int, int) get exitPos {
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        if (grid[r][c] == 'E') return (c, r);
      }
    }
    return (cols ~/ 2, rows ~/ 2);
  }
}

/// Curated handcrafted labyrinth levels featuring deceptive routing and spatial puzzles
class LabyrinthRepository {
  static final List<LabyrinthLevel> levels = [
    // Level 1: Twin Conduits
    LabyrinthLevel(
      title: "1. The Twin Gateways",
      subtitle: "Deceptive North vs Direct South",
      hint: "The wide top hall is a dead-end trap. Shape a narrow 1×4 beam down south!",
      grid: [
        "#########",
        "S...#...#",
        "###.#.#.#",
        "#...#.#.#",
        "#.###.#.#",
        "#.....E.#",
        "#.#######",
        "#.......#",
        "#########",
      ],
      pieceAreas: [3, 3, 3, 3, 2, 2],
      parPieces: 4,
    ),

    // Level 2: The Coiled Spiral
    LabyrinthLevel(
      title: "2. The Spiral Illusion",
      subtitle: "Outer Route vs Inner Chokepoint",
      hint: "Rotate narrow 3-block and 2-block beams to turn around the spiral corners into the inner core!",
      grid: [
        "###########",
        "S.........#",
        "#########.#",
        "#.......#.#",
        "#.#####.#.#",
        "#.#.E.#.#.#",
        "#.#.#.#.#.#",
        "#.#.###.#.#",
        "#.#.....#.#",
        "#.#######.#",
        "#.........#",
        "###########",
      ],
      pieceAreas: [3, 3, 4, 3, 3, 2],
      parPieces: 4,
    ),

    // Level 3: Crossroads Vault
    LabyrinthLevel(
      title: "3. Crossroads Vault",
      subtitle: "The Gem Alcove Dilemma",
      hint: "Stretch narrow strips through the trench to bridge straight to the vault, or take the detour for the 💎!",
      grid: [
        "#############",
        "####.....####",
        "####.###.####",
        "S....#*#....#",
        "####.###.####",
        "#.....E.....#",
        "####.###.####",
        "#....###....#",
        "####.....####",
        "#############",
      ],
      pieceAreas: [3, 3, 4, 3, 4],
      parPieces: 4,
    ),

    // Level 4: Emerald Sanctuary
    LabyrinthLevel(
      title: "4. Emerald Sanctum",
      subtitle: "Multi-branch Network",
      hint: "Budget your conduit beams carefully to bridge the winding turns from start to exit!",
      grid: [
        "#############",
        "S...#.......#",
        "###.#.#####.#",
        "#...#.#...#.#",
        "#.###.#.E.#.#",
        "#.....#.#.#.#",
        "#.#####.#.#.#",
        "#...*...#.#.#",
        "#######.#.#.#",
        "#.......#...#",
        "#############",
      ],
      pieceAreas: [3, 4, 3, 4, 3, 2],
      parPieces: 5,
    ),

    // Level 5: The Minotaur's Core
    LabyrinthLevel(
      title: "5. The Minotaur's Core",
      subtitle: "Master Labyrinth",
      hint: "Rotate pieces to navigate tight turns. Connect the full conduit from outer gate into the sacred inner core!",
      grid: [
        "###############",
        "S.....#.......#",
        "#####.#.#####.#",
        "#...#...#...#.#",
        "#.#####.#.#.#.#",
        "#.#...#.#.#.#.#",
        "#.#.#.#.E.#.#.#",
        "#.#.#.###.#.#.#",
        "#.#.#.....#.#.#",
        "#.#.#######.#.#",
        "#.#....*....#.#",
        "#.###########.#",
        "#.............#",
        "###############",
      ],
      pieceAreas: [3, 3, 4, 4, 3, 3, 2],
      parPieces: 5,
    ),
  ];
}

class BentoLabyrinthScreen extends StatefulWidget {
  final int initialLevelIndex;
  const BentoLabyrinthScreen({super.key, this.initialLevelIndex = 0});

  @override
  State<BentoLabyrinthScreen> createState() => _BentoLabyrinthScreenState();
}

class _BentoLabyrinthScreenState extends State<BentoLabyrinthScreen> {
  final AudioManager _audio = AudioManager();
  final HapticsManager _haptics = HapticsManager();
  final StorageManager _storage = StorageManager();

  late int currentLevelIndex;
  late LabyrinthLevel level;
  late List<LabyrinthPiece> inventory;
  int? selectedPieceIndex;

  // Dragging state
  int? dragPieceIndex;
  Offset? dragGlobalPos;
  final GlobalKey _mazeKey = GlobalKey();

  // Grid occupation map: (r, c) -> pieceId
  final Map<(int, int), int> placedGrid = {};

  // Energized conduit cells
  Set<(int, int)> energizedCells = {};
  bool isCompleted = false;
  int collectedGems = 0;

  @override
  void initState() {
    super.initState();
    currentLevelIndex = widget.initialLevelIndex;
    _loadLevel(currentLevelIndex);
  }

  void _loadLevel(int index) {
    level = LabyrinthRepository.levels[index];
    inventory = [
      for (var i = 0; i < level.pieceAreas.length; i++)
        LabyrinthPiece.create(i + 1, level.pieceAreas[i], i % kLabyrinthColors.length)
    ];
    selectedPieceIndex = inventory.isNotEmpty ? 0 : null;
    placedGrid.clear();
    isCompleted = false;
    collectedGems = 0;
    _recomputeConduit();
  }

  bool _isWall(int c, int r) {
    if (c < 0 || r < 0 || c >= level.cols || r >= level.rows) return true;
    return level.grid[r][c] == '#';
  }

  bool _canPlacePiece(LabyrinthPiece p, int startC, int startR) {
    final (w, h) = p.dims;
    if (startC < 0 || startR < 0 || startC + w > level.cols || startR + h > level.rows) {
      return false;
    }
    for (var dy = 0; dy < h; dy++) {
      for (var dx = 0; dx < w; dx++) {
        final c = startC + dx;
        final r = startR + dy;
        // Cannot place over walls
        if (_isWall(c, r)) return false;
        // Cannot overlap other placed pieces
        if (placedGrid.containsKey((r, c))) return false;
      }
    }
    return true;
  }

  void _placePiece(LabyrinthPiece p, int c, int r) {
    p.isPlaced = true;
    p.placedCol = c;
    p.placedRow = r;
    for (var dy = 0; dy < p.h; dy++) {
      for (var dx = 0; dx < p.w; dx++) {
        placedGrid[(r + dy, c + dx)] = p.id;
      }
    }
    _recomputeConduit();
  }

  void _unplacePiece(LabyrinthPiece p) {
    p.isPlaced = false;
    p.placedCol = null;
    p.placedRow = null;
    placedGrid.removeWhere((_, id) => id == p.id);
    _recomputeConduit();
  }

  /// Evaluates electrical conduit flow from Start 'S' through placed pieces
  void _recomputeConduit() {
    energizedCells.clear();
    collectedGems = 0;

    final start = level.startPos;
    final exit = level.exitPos;

    // Start portal is always energized
    energizedCells.add((start.$2, start.$1));

    // Breadth-first search along adjacent placed blocks
    final queue = Queue<(int, int)>();
    queue.add((start.$2, start.$1));

    final visited = <(int, int)>{(start.$2, start.$1)};

    while (queue.isNotEmpty) {
      final (r, c) = queue.removeFirst();

      const deltas = [(0, 1), (0, -1), (1, 0), (-1, 0)];
      for (final (dr, dc) in deltas) {
        final nr = r + dr;
        final nc = c + dc;
        final neighbor = (nr, nc);

        if (visited.contains(neighbor)) continue;
        if (nc < 0 || nr < 0 || nc >= level.cols || nr >= level.rows) continue;

        // Path can flow through placed piece or into exit
        final hasPiece = placedGrid.containsKey(neighbor);
        final isExit = (nc == exit.$1 && nr == exit.$2);

        if (hasPiece || isExit) {
          visited.add(neighbor);
          energizedCells.add(neighbor);
          queue.add(neighbor);

          // Check if energized cell covers gem
          if (level.grid[nr][nc] == '*') {
            collectedGems++;
          }
        }
      }
    }

    // Check if exit reached!
    final exitReached = energizedCells.contains((exit.$2, exit.$1));
    if (exitReached && !isCompleted) {
      _triggerVictory();
    }
  }

  void _triggerVictory() {
    isCompleted = true;
    final piecesUsed = inventory.where((p) => p.isPlaced).length;

    // Calculate stars: 3 stars if par or less & collected gem, 2 stars if <= par, 1 star if passed
    var stars = 1;
    if (piecesUsed <= level.parPieces) {
      stars = (collectedGems > 0) ? 3 : 2;
    }

    _storage.saveLabyrinthStars(currentLevelIndex, stars);
    _audio.playSuccess();
    _haptics.levelMasteredRhythm();

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _buildVictoryDialog(ctx, stars, piecesUsed),
    );
  }

  Widget _buildVictoryDialog(BuildContext ctx, int stars, int piecesUsed) {
    return Dialog(
      backgroundColor: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: const Color(0xFF1E2130),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: const Color(0xFF06D6A0), width: 2),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF06D6A0).withValues(alpha: 0.3),
              blurRadius: 20,
              spreadRadius: 4,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text("⚡ CONDUIT COMPLETE! ⚡",
                style: TextStyle(
                    color: Color(0xFF06D6A0),
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.2)),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(3, (i) {
                return Icon(
                  i < stars ? Icons.star_rounded : Icons.star_outline_rounded,
                  color: const Color(0xFFFFD166),
                  size: 40,
                );
              }),
            ),
            const SizedBox(height: 14),
            Text(
              "Center Vault Reached!\nPieces Used: $piecesUsed / Par: ${level.parPieces}\nBonus Gems: $collectedGems",
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.4),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white12,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      setState(() => _loadLevel(currentLevelIndex));
                    },
                    child: const Text("Replay", style: TextStyle(color: Colors.white70)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF06D6A0),
                      foregroundColor: const Color(0xFF13151F),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      if (currentLevelIndex < LabyrinthRepository.levels.length - 1) {
                        setState(() {
                          currentLevelIndex++;
                          _loadLevel(currentLevelIndex);
                        });
                      } else {
                        Navigator.of(context).pop(); // Back to hub
                      }
                    },
                    child: Text(
                      currentLevelIndex < LabyrinthRepository.levels.length - 1
                          ? "Next Chamber"
                          : "Finish",
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
              ],
            )
          ],
        ),
      ),
    );
  }

  (int, int) _targetGridCell(double cellSize, (int, int) dims) {
    final box = _mazeKey.currentContext?.findRenderObject() as RenderBox?;
    final pos = dragGlobalPos;
    if (box == null || pos == null) return (-99, -99);
    final local = box.globalToLocal(pos - const Offset(0, 70));
    final c = (local.dx / cellSize - dims.$1 / 2).round();
    final r = (local.dy / cellSize - dims.$2 / 2).round();
    return (c, r);
  }

  void _onPieceAction(void Function(LabyrinthPiece) fn) {
    if (selectedPieceIndex == null) return;
    final piece = inventory[selectedPieceIndex!];
    if (piece.isPlaced) return;
    setState(() => fn(piece));
    _audio.playClick();
    _haptics.tickNudge();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF13151F),
      appBar: AppBar(
        backgroundColor: const Color(0xFF13151F),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white, size: 20),
          onPressed: () {
            _audio.playClick();
            Navigator.of(context).pop();
          },
        ),
        title: Column(
          children: [
            Text(
              level.title.toUpperCase(),
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w900,
                color: Color(0xFF06D6A0),
                letterSpacing: 1.1,
              ),
            ),
            Text(
              level.subtitle,
              style: const TextStyle(fontSize: 10, color: Colors.white60),
            ),
          ],
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.restart_alt_rounded, color: Colors.white70),
            tooltip: "Reset Maze",
            onPressed: () {
              _audio.playClick();
              _haptics.tickNudge();
              setState(() => _loadLevel(currentLevelIndex));
            },
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(builder: (context, constraints) {
          final maxSide = min(constraints.maxWidth - 24, constraints.maxHeight - 270);
          final cellSize = max(24.0, maxSide / max(level.cols, level.rows));

          // Drag target preview
          var previewC = -99;
          var previewR = -99;
          var previewValid = false;
          if (dragPieceIndex != null && dragGlobalPos != null) {
            final p = inventory[dragPieceIndex!];
            final t = _targetGridCell(cellSize, p.dims);
            previewC = t.$1;
            previewR = t.$2;
            previewValid = _canPlacePiece(p, previewC, previewR);
          }

          return Column(
            children: [
              // Strategy Hint Banner
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFF1A1D2D),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF2C324B)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.lightbulb_outline_rounded,
                        color: Color(0xFFFFD166), size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        level.hint,
                        style: const TextStyle(color: Colors.white70, fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ),

              // The Labyrinth Grid Board
              Expanded(
                child: Center(
                  child: Container(
                    key: _mazeKey,
                    width: cellSize * level.cols,
                    height: cellSize * level.rows,
                    decoration: BoxDecoration(
                      color: const Color(0xFF181A26),
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.5),
                          blurRadius: 16,
                          offset: const Offset(0, 4),
                        )
                      ],
                    ),
                    child: Stack(
                      children: [
                        // Render grid cells with Tap-to-Place support
                        for (var r = 0; r < level.rows; r++)
                          for (var c = 0; c < level.cols; c++)
                            Positioned(
                              left: c * cellSize,
                              top: r * cellSize,
                              width: cellSize,
                              height: cellSize,
                              child: GestureDetector(
                                onTap: () {
                                  if (selectedPieceIndex != null && selectedPieceIndex! < inventory.length) {
                                    final p = inventory[selectedPieceIndex!];
                                    if (!p.isPlaced && _canPlacePiece(p, c, r)) {
                                      _audio.playSnap();
                                      _haptics.gridSnapTick();
                                      setState(() {
                                        _placePiece(p, c, r);
                                      });
                                    } else if (!p.isPlaced) {
                                      _audio.playClick();
                                      _haptics.deviationWarning();
                                    }
                                  }
                                },
                                child: _buildGridCell(c, r, cellSize),
                              ),
                            ),

                        // Render placed pieces overlay
                        for (final p in inventory.where((p) => p.isPlaced))
                          Positioned(
                            left: p.placedCol! * cellSize,
                            top: p.placedRow! * cellSize,
                            width: p.w * cellSize,
                            height: p.h * cellSize,
                            child: GestureDetector(
                              onTap: () {
                                // Tap placed piece to return it to tray
                                _audio.playSnap();
                                _haptics.tickNudge();
                                setState(() {
                                  _unplacePiece(p);
                                  selectedPieceIndex = inventory.indexOf(p);
                                });
                              },
                              child: _buildPlacedPieceWidget(p, cellSize),
                            ),
                          ),

                        // Ghost drag preview
                        if (dragPieceIndex != null && previewC >= 0 && previewR >= 0) ...[
                          Positioned(
                            left: previewC * cellSize,
                            top: previewR * cellSize,
                            width: inventory[dragPieceIndex!].w * cellSize,
                            height: inventory[dragPieceIndex!].h * cellSize,
                            child: IgnorePointer(
                              child: Container(
                                decoration: BoxDecoration(
                                  color: previewValid
                                      ? const Color(0xFF06D6A0).withValues(alpha: 0.35)
                                      : const Color(0xFFFF0055).withValues(alpha: 0.35),
                                  border: Border.all(
                                    color: previewValid
                                        ? const Color(0xFF06D6A0)
                                        : const Color(0xFFFF0055),
                                    width: 2,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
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

              // Tactical Controls: Stretch & Rotate Bar
              _buildTacticalControlBar(),

              // Piece Inventory Tray
              _buildInventoryTray(cellSize),
            ],
          );
        }),
      ),
    );
  }

  Widget _buildGridCell(int c, int r, double cellSize) {
    final type = level.grid[r][c];
    final isEnergized = energizedCells.contains((r, c));

    if (type == '#') {
      // Obsidian Wall
      return Container(
        margin: const EdgeInsets.all(0.5),
        decoration: BoxDecoration(
          color: const Color(0xFF0D0F17),
          borderRadius: BorderRadius.circular(2),
          border: Border.all(color: const Color(0xFF222538), width: 0.5),
        ),
      );
    }

    if (type == 'S') {
      // Start Portal
      return Container(
        margin: const EdgeInsets.all(1),
        decoration: BoxDecoration(
          color: const Color(0xFF06D6A0).withValues(alpha: 0.2),
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFF06D6A0), width: 2),
        ),
        child: const Center(
          child: Text("S",
              style: TextStyle(
                  color: Color(0xFF06D6A0), fontWeight: FontWeight.w900, fontSize: 13)),
        ),
      );
    }

    if (type == 'E') {
      // Exit Vault
      return Container(
        margin: const EdgeInsets.all(1),
        decoration: BoxDecoration(
          color: isEnergized
              ? const Color(0xFFFFD166).withValues(alpha: 0.3)
              : const Color(0xFFFF0055).withValues(alpha: 0.2),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isEnergized ? const Color(0xFFFFD166) : const Color(0xFFFF0055),
            width: 2,
          ),
        ),
        child: Center(
          child: Icon(
            isEnergized ? Icons.lock_open_rounded : Icons.lock_rounded,
            color: isEnergized ? const Color(0xFFFFD166) : const Color(0xFFFF0055),
            size: cellSize * 0.6,
          ),
        ),
      );
    }

    // Path corridor (floor)
    return Container(
      margin: const EdgeInsets.all(0.5),
      decoration: BoxDecoration(
        color: isEnergized
            ? const Color(0xFF06D6A0).withValues(alpha: 0.12)
            : const Color(0xFF1E2130),
        borderRadius: BorderRadius.circular(2),
      ),
      child: type == '*'
          ? Center(
              child: Text("💎", style: TextStyle(fontSize: cellSize * 0.5)),
            )
          : null,
    );
  }

  Widget _buildPlacedPieceWidget(LabyrinthPiece p, double cellSize) {
    final color = kLabyrinthColors[p.colorIndex];
    // Check if any of this piece's cells are energized
    var isPieceEnergized = false;
    for (var dy = 0; dy < p.h; dy++) {
      for (var dx = 0; dx < p.w; dx++) {
        if (energizedCells.contains((p.placedRow! + dy, p.placedCol! + dx))) {
          isPieceEnergized = true;
          break;
        }
      }
    }

    return Container(
      margin: const EdgeInsets.all(1.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isPieceEnergized ? 0.95 : 0.65),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: isPieceEnergized ? Colors.white : Colors.white54,
          width: isPieceEnergized ? 2 : 1,
        ),
        boxShadow: isPieceEnergized
            ? [
                BoxShadow(
                  color: color.withValues(alpha: 0.6),
                  blurRadius: 10,
                  spreadRadius: 2,
                )
              ]
            : null,
      ),
      child: Center(
        child: Icon(
          isPieceEnergized ? Icons.bolt_rounded : Icons.crop_square_rounded,
          color: isPieceEnergized ? Colors.white : Colors.white60,
          size: max(14.0, cellSize * 0.45),
        ),
      ),
    );
  }

  Widget _buildTacticalControlBar() {
    final selectedPiece =
        (selectedPieceIndex != null && selectedPieceIndex! < inventory.length)
            ? inventory[selectedPieceIndex!]
            : null;
    final isPlaced = selectedPiece?.isPlaced ?? false;

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1D2D),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF2C324B)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          // Wider button
          _buildActionButton(
            label: "Wider ↔",
            icon: Icons.unfold_more,
            rotateIcon: 90,
            enabled: selectedPiece != null && !isPlaced,
            onPressed: () => _onPieceAction((p) => p.wider()),
          ),
          // Taller button
          _buildActionButton(
            label: "Taller ↕",
            icon: Icons.unfold_more,
            enabled: selectedPiece != null && !isPlaced,
            onPressed: () => _onPieceAction((p) => p.taller()),
          ),
          // Rotate button
          _buildActionButton(
            label: "Rotate ↻",
            icon: Icons.rotate_right_rounded,
            enabled: selectedPiece != null && !isPlaced,
            onPressed: () => _onPieceAction((p) => p.rotate()),
          ),
        ],
      ),
    );
  }

  Widget _buildActionButton({
    required String label,
    required IconData icon,
    double rotateIcon = 0,
    required bool enabled,
    required VoidCallback onPressed,
  }) {
    return InkWell(
      onTap: enabled ? onPressed : null,
      borderRadius: BorderRadius.circular(10),
      child: Opacity(
        opacity: enabled ? 1.0 : 0.4,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            children: [
              Transform.rotate(
                angle: rotateIcon * pi / 180,
                child: Icon(icon, color: const Color(0xFF06D6A0), size: 18),
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInventoryTray(double cellSize) {
    return Container(
      height: 108,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF161824),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF25293E)),
      ),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: inventory.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final piece = inventory[index];
          final isSel = selectedPieceIndex == index;

          if (piece.isPlaced) {
            return Container(
              width: 80,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white12),
              ),
              child: const Center(
                child: Text(
                  "PLACED\n(On Board)",
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white30, fontSize: 10),
                ),
              ),
            );
          }

          return GestureDetector(
            onTap: () {
              setState(() => selectedPieceIndex = index);
              _haptics.tickNudge();
            },
            onPanStart: (details) {
              setState(() {
                selectedPieceIndex = index;
                dragPieceIndex = index;
                dragGlobalPos = details.globalPosition;
              });
              _haptics.tickNudge();
            },
            onPanUpdate: (details) {
              setState(() {
                dragGlobalPos = details.globalPosition;
              });
            },
            onPanEnd: (_) {
              if (dragPieceIndex != null && dragGlobalPos != null) {
                final t = _targetGridCell(cellSize, piece.dims);
                if (_canPlacePiece(piece, t.$1, t.$2)) {
                  _audio.playSnap();
                  _haptics.gridSnapTick();
                  setState(() {
                    _placePiece(piece, t.$1, t.$2);
                  });
                } else {
                  _audio.playClick();
                  _haptics.deviationWarning();
                }
              }
              setState(() {
                dragPieceIndex = null;
                dragGlobalPos = null;
              });
            },
            child: Container(
              width: 86,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              decoration: BoxDecoration(
                color: isSel
                    ? kLabyrinthColors[piece.colorIndex].withValues(alpha: 0.25)
                    : const Color(0xFF1F2233),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isSel ? kLabyrinthColors[piece.colorIndex] : const Color(0xFF333852),
                  width: isSel ? 2 : 1,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    "${piece.w}×${piece.h} (${piece.area})",
                    style: TextStyle(
                      color: kLabyrinthColors[piece.colorIndex],
                      fontWeight: FontWeight.w900,
                      fontSize: 10,
                    ),
                  ),
                  const SizedBox(height: 2),
                  // Visual preview mini-blocks
                  Container(
                    width: piece.w * 7.0,
                    height: piece.h * 7.0,
                    decoration: BoxDecoration(
                      color: kLabyrinthColors[piece.colorIndex],
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    isSel ? "Tap Board / Drag" : "Tap to Select",
                    style: TextStyle(
                      color: isSel ? const Color(0xFF06D6A0) : Colors.white38,
                      fontSize: 8.5,
                      fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
