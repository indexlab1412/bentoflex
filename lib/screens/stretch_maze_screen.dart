// Stretch Maze - Turn-Based Topological Puzzle
// Squeeze an area-preserving jelly blob through narrow corridors and reach the exit.

import 'dart:collection';
import 'dart:math';
import 'package:flutter/material.dart';
import '../services/audio_manager.dart';
import '../services/haptics_manager.dart';
import '../services/storage_manager.dart';

const kBlob = Color(0xFFF2A93B);

typedef S = (int, int, int); // blob state: (col, row, formIndex) of the top-left corner

class MazeLevel {
  final String name, hint;
  final List<String> rows; // '#' wall, '.' floor, 'E' exit
  final int sc, sr, sw, sh; // start col/row and start width/height (area = sw*sh)
  MazeLevel(this.name, this.hint, this.rows, this.sc, this.sr, this.sw, this.sh);

  int get w => rows[0].length;
  int get h => rows.length;

  // All (width, height) pairs with the same area, sorted by width ascending
  late final List<(int, int)> forms = [
    for (var x = 1; x <= w; x++)
      if ((sw * sh) % x == 0 && (sw * sh) ~/ x <= h) (x, (sw * sh) ~/ x)
  ];
  late final S start = (sc, sr, forms.indexOf((sw, sh)));
  late final int? par = _solve();

  bool wall(int x, int y) => x < 0 || y < 0 || x >= w || y >= h || rows[y][x] == '#';

  bool fits(int c, int r, (int, int) d) {
    for (var y = 0; y < d.$2; y++) {
      for (var x = 0; x < d.$1; x++) {
        if (wall(c + x, r + y)) return false;
      }
    }
    return true;
  }

  bool atExit(S s) {
    final d = forms[s.$3];
    for (var y = 0; y < d.$2; y++) {
      for (var x = 0; x < d.$1; x++) {
        if (rows[s.$2 + y][s.$1 + x] == 'E') return true;
      }
    }
    return false;
  }

  S? move(S s, int dx, int dy) =>
      fits(s.$1 + dx, s.$2 + dy, forms[s.$3]) ? (s.$1 + dx, s.$2 + dy, s.$3) : null;

  /// kind: -1 = taller (narrower), 0 = rotate, 1 = wider (shorter).
  /// Steps to the neighbouring form only. The new rectangle is placed centred on the old
  /// one if it fits, otherwise anchored to a corner (top-left, top-right, bottom-left,
  /// bottom-right, in that order). If nothing fits, the reshape is refused.
  S? reshape(S s, int kind) {
    final (c, r, f) = s;
    final (w0, h0) = forms[f];
    final nf = kind == 0 ? forms.indexOf((h0, w0)) : f + kind;
    if (nf < 0 || nf >= forms.length || nf == f) return null;
    final (w1, h1) = forms[nf];
    final cands = <(int, int)>[
      ((2 * c + w0 - w1 + 1) >> 1, (2 * r + h0 - h1 + 1) >> 1),
      (c, r),
      (c + w0 - w1, r),
      (c, r + h0 - h1),
      (c + w0 - w1, r + h0 - h1),
    ];
    for (final (cc, rr) in cands) {
      if (fits(cc, rr, (w1, h1))) return (cc, rr, nf);
    }
    return null;
  }

  /// Breadth-first search over (position, form) = fewest actions to reach exit.
  int? _solve() {
    final dist = <S, int>{start: 0};
    final q = Queue<S>()..add(start);
    while (q.isNotEmpty) {
      final u = q.removeFirst();
      if (atExit(u)) return dist[u];
      final next = <S?>[
        move(u, 1, 0), move(u, -1, 0), move(u, 0, 1), move(u, 0, -1),
        reshape(u, -1), reshape(u, 0), reshape(u, 1),
      ];
      for (final v in next) {
        if (v != null && !dist.containsKey(v)) {
          dist[v] = dist[u]! + 1;
          q.add(v);
        }
      }
    }
    return null;
  }
}

final mazeLevels = <MazeLevel>[
  MazeLevel(
    'Squeeze',
    'Swipe or use D-pad to move. Stretch to fit the 1-cell gap. Area is preserved!',
    [
      '##########',
      '#....#...#',
      '#....#..E#',
      '#........#',
      '#....#...#',
      '#....#...#',
      '##########',
    ],
    1, 1, 2, 2,
  ),
  MazeLevel(
    'Two Gates',
    'Two gates need different forms. Reshaping requires room, so find open corners.',
    [
      '###########',
      '#.........#',
      '#.........#',
      '#.....#...#',
      '#.....##.##',
      '#.....#...#',
      '#.....#..E#',
      '#.....#...#',
      '###########',
    ],
    1, 5, 2, 3,
  ),
  MazeLevel(
    'The Long Way Down',
    'Long shapes cannot turn in tight corridors. Unfold the blob where there is headroom.',
    [
      '############',
      '#..........#',
      '#..........#',
      '#....####..#',
      '#....####..#',
      '#########..#',
      '#########..#',
      '#######....#',
      '#E.........#',
      '############',
    ],
    1, 1, 2, 4,
  ),
  MazeLevel(
    'Zig-Zag Squeeze',
    'Alternate between tall and wide shapes to snake through interlocking chambers.',
    [
      '#############',
      '#....#......#',
      '#....#..##..#',
      '#.......##..#',
      '###.###.##..#',
      '#...#...##.E#',
      '#...#.......#',
      '#############',
    ],
    1, 1, 2, 2,
  ),
];

class StretchMazeScreen extends StatefulWidget {
  const StretchMazeScreen({super.key});

  @override
  State<StretchMazeScreen> createState() => _StretchMazeScreenState();
}

class _StretchMazeScreenState extends State<StretchMazeScreen> {
  final _audio = AudioManager();
  final _haptics = HapticsManager();
  final _storage = StorageManager();

  int li = 0;
  late List<S> history; // history.last is current state; undo pops it
  String? msg;
  bool won = false;
  Offset acc = Offset.zero;

  MazeLevel get lv => mazeLevels[li];
  S get cur => history.last;
  int get moves => history.length - 1;

  @override
  void initState() {
    super.initState();
    _load(0);
  }

  void _load(int i) {
    setState(() {
      li = i;
      history = [mazeLevels[i].start];
      msg = null;
      won = false;
    });
  }

  void _apply(S? next, {String? fail}) {
    if (next == null) {
      if (fail != null) {
        setState(() => msg = fail);
        _audio.playClick();
        _haptics.deviationWarning();
      }
      return;
    }
    setState(() {
      history.add(next);
      msg = null;
      if (lv.atExit(next)) {
        won = true;
        final par = lv.par ?? moves;
        final stars = moves <= par ? 3 : (moves <= par + 4 ? 2 : 1);
        _storage.saveMazeStars(li, stars);
      }
    });

    if (won) {
      _audio.playSuccess();
      _haptics.levelMasteredRhythm();
    } else {
      _audio.playSnap();
      _haptics.gridSnapTick();
    }
  }

  void _step(int dx, int dy) {
    if (!won) _apply(lv.move(cur, dx, dy));
  }

  void _reshape(int k) {
    if (!won) _apply(lv.reshape(cur, k), fail: "Can't reshape that way here");
  }

  void _undo() {
    if (history.length > 1) {
      setState(() {
        history.removeLast();
        won = false;
        msg = null;
      });
      _audio.playClick();
      _haptics.tickNudge();
    }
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
            _haptics.tickNudge();
            Navigator.of(context).pop();
          },
        ),
        title: const Column(
          children: [
            Text(
              "STRETCH MAZE",
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.2,
                color: Color(0xFFF2A93B),
              ),
            ),
            Text(
              "Topological Squeeze & Escape",
              style: TextStyle(fontSize: 10, color: Colors.white60, fontWeight: FontWeight.w500),
            ),
          ],
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Colors.white70),
            tooltip: "Reset Maze",
            onPressed: () {
              _audio.playClick();
              _haptics.tickNudge();
              _load(li);
            },
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(builder: (context, box) {
          final cell = max(16.0, min((box.maxWidth - 32) / lv.w, (box.maxHeight - 290) / lv.h));
          final bw = cell * lv.w, bh = cell * lv.h;
          final (fw, fh) = lv.forms[cur.$3];
          final par = lv.par ?? 0;
          final stars = moves <= par ? 3 : (moves <= par + 4 ? 2 : 1);
          final panelW = max(bw, min(360.0, box.maxWidth - 24));
          final bestStars = _storage.getMazeStars(li);

          return Stack(
            children: [
              Center(
                child: SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Header Bar
                        SizedBox(
                          width: panelW,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            'Chamber ${li + 1}/${mazeLevels.length}: ${lv.name}',
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w800,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                        if (bestStars > 0) ...[
                                          const SizedBox(width: 6),
                                          Text(
                                            '★' * bestStars,
                                            style: const TextStyle(color: kBlob, fontSize: 13),
                                          ),
                                        ],
                                      ],
                                    ),
                                    Text(
                                      'Moves: $moves  •  Par: $par',
                                      style: const TextStyle(fontSize: 12, color: Colors.white70),
                                    ),
                                  ],
                                ),
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(Icons.arrow_back_ios, size: 16, color: Colors.white70),
                                    onPressed: li > 0 ? () => _load(li - 1) : null,
                                    tooltip: "Previous Chamber",
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.arrow_forward_ios, size: 16, color: Colors.white70),
                                    onPressed: li < mazeLevels.length - 1 ? () => _load(li + 1) : null,
                                    tooltip: "Next Chamber",
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 4),

                        // Hint
                        SizedBox(
                          width: panelW,
                          child: Text(
                            lv.hint,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 12, color: Colors.white60, height: 1.25),
                          ),
                        ),
                        const SizedBox(height: 12),

                        // Maze Canvas & Swipe Detector
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onPanStart: (_) => acc = Offset.zero,
                          onPanUpdate: (d) {
                            acc += d.delta;
                            final step = cell * 0.7;
                            if (acc.dx.abs() >= step || acc.dy.abs() >= step) {
                              if (acc.dx.abs() > acc.dy.abs()) {
                                _step(acc.dx > 0 ? 1 : -1, 0);
                              } else {
                                _step(0, acc.dy > 0 ? 1 : -1);
                              }
                              acc = Offset.zero;
                            }
                          },
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.4),
                                  blurRadius: 16,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: SizedBox(
                                width: bw,
                                height: bh,
                                child: Stack(
                                  children: [
                                    CustomPaint(size: Size(bw, bh), painter: MazePainter(lv, cell)),
                                    AnimatedPositioned(
                                      duration: const Duration(milliseconds: 110),
                                      curve: Curves.easeOut,
                                      left: cur.$1 * cell + 2,
                                      top: cur.$2 * cell + 2,
                                      width: fw * cell - 4,
                                      height: fh * cell - 4,
                                      child: Container(
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: kBlob,
                                          borderRadius: BorderRadius.circular(cell * 0.22),
                                          boxShadow: [
                                            BoxShadow(
                                              color: kBlob.withValues(alpha: 0.45),
                                              blurRadius: 8,
                                            ),
                                          ],
                                          border: Border.all(color: Colors.white54, width: 1.2),
                                        ),
                                        child: FittedBox(
                                          child: Padding(
                                            padding: const EdgeInsets.all(2),
                                            child: Text(
                                              '$fw×$fh',
                                              style: const TextStyle(
                                                color: Colors.black87,
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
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

                        // Error / Status Message
                        SizedBox(
                          height: 26,
                          child: Center(
                            child: Text(
                              msg ?? '',
                              style: const TextStyle(
                                color: Color(0xFFEF5B5B),
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),

                        // Reshape Buttons: Taller, Rotate, Wider
                        SizedBox(
                          width: panelW,
                          child: Row(
                            children: [
                              Expanded(
                                child: _buildActionButton(
                                  icon: Icons.swap_vert_rounded,
                                  label: "Taller",
                                  tooltip: "Make blob taller & narrower",
                                  onPressed: () => _reshape(-1),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: _buildActionButton(
                                  icon: Icons.rotate_right_rounded,
                                  label: "Rotate",
                                  tooltip: "Rotate blob 90°",
                                  onPressed: () => _reshape(0),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: _buildActionButton(
                                  icon: Icons.swap_horiz_rounded,
                                  label: "Wider",
                                  tooltip: "Make blob wider & shorter",
                                  onPressed: () => _reshape(1),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),

                        // Directional D-Pad controls & Undo
                        SizedBox(
                          width: panelW,
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            runSpacing: 8,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton.filledTonal(
                                    style: IconButton.styleFrom(
                                      backgroundColor: const Color(0xFF1D2232),
                                      foregroundColor: Colors.white70,
                                      padding: const EdgeInsets.all(6),
                                      minimumSize: const Size(36, 36),
                                    ),
                                    icon: const Icon(Icons.arrow_back, size: 16),
                                    onPressed: won ? null : () => _step(-1, 0),
                                  ),
                                  const SizedBox(width: 4),
                                  Column(
                                    children: [
                                      IconButton.filledTonal(
                                        style: IconButton.styleFrom(
                                          backgroundColor: const Color(0xFF1D2232),
                                          foregroundColor: Colors.white70,
                                          padding: const EdgeInsets.all(6),
                                          minimumSize: const Size(36, 36),
                                        ),
                                        icon: const Icon(Icons.arrow_upward, size: 16),
                                        onPressed: won ? null : () => _step(0, -1),
                                      ),
                                      const SizedBox(height: 4),
                                      IconButton.filledTonal(
                                        style: IconButton.styleFrom(
                                          backgroundColor: const Color(0xFF1D2232),
                                          foregroundColor: Colors.white70,
                                          padding: const EdgeInsets.all(6),
                                          minimumSize: const Size(36, 36),
                                        ),
                                        icon: const Icon(Icons.arrow_downward, size: 16),
                                        onPressed: won ? null : () => _step(0, 1),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(width: 4),
                                  IconButton.filledTonal(
                                    style: IconButton.styleFrom(
                                      backgroundColor: const Color(0xFF1D2232),
                                      foregroundColor: Colors.white70,
                                      padding: const EdgeInsets.all(6),
                                      minimumSize: const Size(36, 36),
                                    ),
                                    icon: const Icon(Icons.arrow_forward, size: 16),
                                    onPressed: won ? null : () => _step(1, 0),
                                  ),
                                ],
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      minimumSize: Size.zero,
                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    onPressed: history.length > 1 ? _undo : null,
                                    icon: const Icon(Icons.undo, size: 16),
                                    label: const Text('Undo', style: TextStyle(fontSize: 12)),
                                  ),
                                  const SizedBox(width: 6),
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      minimumSize: Size.zero,
                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    onPressed: () => _load(li),
                                    icon: const Icon(Icons.refresh, size: 16),
                                    label: const Text('Reset', style: TextStyle(fontSize: 12)),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // Escape Victory Overlay
              if (won)
                Positioned.fill(
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.8),
                    child: Center(
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 32),
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E2233),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: const Color(0xFF4CC38A).withValues(alpha: 0.5)),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.5),
                              blurRadius: 20,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text(
                              "🎉 ESCAPED!",
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w900,
                                color: Color(0xFF4CC38A),
                                letterSpacing: 1,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '★' * stars + '☆' * (3 - stars),
                              style: const TextStyle(fontSize: 36, color: kBlob, letterSpacing: 2),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '$moves moves  •  Par: $par',
                              style: const TextStyle(fontSize: 15, color: Colors.white70, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 20),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    side: const BorderSide(color: Colors.white30),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                                  ),
                                  onPressed: () => _load(li),
                                  child: const Text('Replay'),
                                ),
                                const SizedBox(width: 12),
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFF4CC38A),
                                    foregroundColor: Colors.black,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                                  ),
                                  onPressed: () => _load(li + 1 < mazeLevels.length ? li + 1 : 0),
                                  child: Text(
                                    li + 1 < mazeLevels.length ? 'Next Chamber' : 'Start Over',
                                    style: const TextStyle(fontWeight: FontWeight.w900),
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

  Widget _buildActionButton({
    required IconData icon,
    required String label,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return Tooltip(
      message: tooltip,
      child: FilledButton.tonalIcon(
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFF1E2232),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        onPressed: onPressed,
        icon: Icon(icon, size: 17, color: kBlob),
        label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
      ),
    );
  }
}

class MazePainter extends CustomPainter {
  final MazeLevel lv;
  final double cell;
  MazePainter(this.lv, this.cell);

  @override
  void paint(Canvas canvas, Size size) {
    for (var y = 0; y < lv.h; y++) {
      for (var x = 0; x < lv.w; x++) {
        final rect = Rect.fromLTWH(x * cell, y * cell, cell, cell);
        final ch = lv.rows[y][x];
        if (ch == '#') {
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect.deflate(0.8), Radius.circular(cell * 0.18)),
            Paint()..color = const Color(0xFF2A2E44),
          );
        } else {
          canvas.drawRect(
            rect,
            Paint()
              ..color = (x + y) % 2 == 0 ? const Color(0xFF171A26) : const Color(0xFF131520),
          );
          if (ch == 'E') {
            canvas.drawRRect(
              RRect.fromRectAndRadius(rect.deflate(2), Radius.circular(cell * 0.15)),
              Paint()..color = const Color(0xFF4CC38A).withValues(alpha: 0.55),
            );
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant MazePainter old) => old.lv != lv || old.cell != cell;
}
