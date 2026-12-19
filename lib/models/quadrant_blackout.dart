import 'dart:math';

/// Pure, O(1) deterministic helper for 4-section Clockwise Rotating Half-Board Blackout,
/// periodic Full-Board "All Lights On" Surge windows, and Lit-Zone Bento/Sushi Caches.
/// Divides any N x N grid into 4 quadrants:
/// 0 = Top-Left, 1 = Top-Right, 2 = Bottom-Left, 3 = Bottom-Right.
class QuadrantBlackoutState {
  static const double kDefaultSweepSeconds = 7.0;
  static const double kFullLightSurgeSeconds = 8.0;
  static const int kSweepsPerFullLight = 4;

  static const List<Set<int>> clockwiseDarkSteps = <Set<int>>[
    {2, 3}, // Step 0: Top Half {0, 1} Lit, Bottom Half Dark
    {0, 2}, // Step 1: Right Half {1, 3} Lit, Left Half Dark
    {0, 1}, // Step 2: Bottom Half {2, 3} Lit, Top Half Dark
    {1, 3}, // Step 3: Left Half {0, 2} Lit, Right Half Dark
  ];

  static const List<String> stepLabels = <String>[
    'Top Lit',
    'Right Lit',
    'Bottom Lit',
    'Left Lit',
  ];

  final Set<int> darkQuadrants;
  int rotationStep;
  bool isFullLightSurge;
  int sweepsUntilFullLight;
  final Map<int, bool> litCaches; // cellIndex -> isSushiCache (false = Bento, true = Sushi)

  QuadrantBlackoutState({
    Set<int>? darkQuadrants,
    this.rotationStep = 0,
    this.isFullLightSurge = false,
    this.sweepsUntilFullLight = kSweepsPerFullLight,
    Map<int, bool>? litCaches,
  })  : darkQuadrants = darkQuadrants ??
            (isFullLightSurge ? <int>{} : Set<int>.from(clockwiseDarkSteps[rotationStep & 3])),
        litCaches = litCaches ?? <int, bool>{};

  String get currentLitLabel =>
      isFullLightSurge ? '🌟 ALL LIT (2× PTS!)' : stepLabels[rotationStep & 3];

  double get activePhaseDurationSeconds =>
      isFullLightSurge ? kFullLightSurgeSeconds : kDefaultSweepSeconds;

  /// O(1) quadrant index (0..3) for cell (r, c) on a [gridSize] x [gridSize] board.
  static int quadrantOf(int r, int c, int gridSize) {
    final mid = gridSize ~/ 2;
    final bottom = r >= mid ? 2 : 0;
    final right = c >= mid ? 1 : 0;
    return bottom + right;
  }

  /// O(1) quadrant index (0..3) for flat [cellIdx].
  static int quadrantOfIndex(int cellIdx, int gridSize) {
    if (gridSize <= 0) return 0;
    return quadrantOf(cellIdx ~/ gridSize, cellIdx % gridSize, gridSize);
  }

  bool isCellDark(int r, int c, int gridSize) {
    if (isFullLightSurge || darkQuadrants.isEmpty) return false;
    return darkQuadrants.contains(quadrantOf(r, c, gridSize));
  }

  bool isIndexDark(int cellIdx, int gridSize) {
    if (isFullLightSurge || darkQuadrants.isEmpty || gridSize <= 0) return false;
    return darkQuadrants.contains(quadrantOfIndex(cellIdx, gridSize));
  }

  QuadrantBlackoutState copy() => QuadrantBlackoutState(
        darkQuadrants: Set<int>.from(darkQuadrants),
        rotationStep: rotationStep,
        isFullLightSurge: isFullLightSurge,
        sweepsUntilFullLight: sweepsUntilFullLight,
        litCaches: Map<int, bool>.from(litCaches),
      );

  void reset(Random rng, int gridSize, {Iterable<int> blockedCells = const {}}) {
    rotationStep = 0; // Start cleanly with Top Half {0, 1} Lit
    isFullLightSurge = false;
    sweepsUntilFullLight = kSweepsPerFullLight;
    darkQuadrants
      ..clear()
      ..addAll(clockwiseDarkSteps[rotationStep]);
    litCaches.clear();
    _spawnCachesInLitQuadrants(rng, gridSize, blockedCells: blockedCells);
  }

  /// Advances the auto-timer phase:
  /// - After [kSweepsPerFullLight] sweeps, lifts ALL blackouts for 8s (Full-Light Surge).
  /// - When Full-Light Surge ends, resumes half-board clockwise sweep.
  /// Returns true if Full-Light Surge just activated.
  bool advanceTimerPhase(
    Random rng,
    int gridSize, {
    Iterable<int> blockedCells = const {},
  }) {
    if (isFullLightSurge) {
      isFullLightSurge = false;
      sweepsUntilFullLight = kSweepsPerFullLight;
      rotationStep = (rotationStep + 1) & 3;
      darkQuadrants
        ..clear()
        ..addAll(clockwiseDarkSteps[rotationStep]);
      litCaches.removeWhere((idx, _) => isIndexDark(idx, gridSize));
      _spawnCachesInLitQuadrants(rng, gridSize, blockedCells: blockedCells);
      return false;
    }

    sweepsUntilFullLight--;
    if (sweepsUntilFullLight <= 0) {
      isFullLightSurge = true;
      sweepsUntilFullLight = 0;
      darkQuadrants.clear();
      _spawnCachesInLitQuadrants(rng, gridSize, blockedCells: blockedCells, maxCaches: 3);
      return true;
    }

    rotationStep = (rotationStep + 1) & 3;
    darkQuadrants
      ..clear()
      ..addAll(clockwiseDarkSteps[rotationStep]);
    litCaches.removeWhere((idx, _) => isIndexDark(idx, gridSize));
    _spawnCachesInLitQuadrants(rng, gridSize, blockedCells: blockedCells);
    return false;
  }

  /// Manual 'Spin ↻' or emergency rescue rotation across the 4 half-board steps.
  /// Does not consume or cancel an active Full-Light Surge, and does not advance
  /// the surge counter (prevents free-surge tap exploits).
  void rotateClockwise(
    Random rng,
    int gridSize, {
    Iterable<int> blockedCells = const {},
    int? forcedStep,
  }) {
    if (isFullLightSurge && forcedStep == null) {
      return;
    }
    if (forcedStep != null) {
      isFullLightSurge = false;
      rotationStep = forcedStep & 3;
    } else {
      rotationStep = (rotationStep + 1) & 3;
    }
    darkQuadrants
      ..clear()
      ..addAll(clockwiseDarkSteps[rotationStep]);

    // Prune caches that fell into newly darkened quadrants
    litCaches.removeWhere((idx, _) => isIndexDark(idx, gridSize));
    _spawnCachesInLitQuadrants(rng, gridSize, blockedCells: blockedCells);
  }

  void _spawnCachesInLitQuadrants(
    Random rng,
    int gridSize, {
    Iterable<int> blockedCells = const {},
    int maxCaches = 2,
  }) {
    if (litCaches.length >= maxCaches) return;
    final blocked = blockedCells is Set<int> ? blockedCells : blockedCells.toSet();
    final total = gridSize * gridSize;
    final candidates = <int>[];
    for (int i = 0; i < total; i++) {
      if (!isIndexDark(i, gridSize) && !blocked.contains(i) && !litCaches.containsKey(i)) {
        candidates.add(i);
      }
    }
    if (candidates.isEmpty) return;
    candidates.shuffle(rng);
    final needed = min(maxCaches - litCaches.length, candidates.length);
    for (int k = 0; k < needed; k++) {
      litCaches[candidates[k]] = rng.nextBool();
    }
  }

  Map<String, dynamic> toJson() => {
        'rotationStep': rotationStep,
        'isFullLightSurge': isFullLightSurge,
        'sweepsUntilFullLight': sweepsUntilFullLight,
        'darkQuadrants': darkQuadrants.toList(),
        'litCaches': litCaches.map((k, v) => MapEntry(k.toString(), v)),
      };

  static QuadrantBlackoutState? fromJson(Map<String, dynamic>? json, {required int gridSize}) {
    if (json == null) return null;
    final rawStep = json['rotationStep'];
    final step = (rawStep is int && rawStep >= 0 && rawStep <= 3) ? rawStep : 0;
    final surge = json['isFullLightSurge'] == true;
    final rawSweeps = json['sweepsUntilFullLight'];
    final sweeps = surge
        ? 0
        : ((rawSweeps is int && rawSweeps >= 1 && rawSweeps <= kSweepsPerFullLight)
            ? rawSweeps
            : kSweepsPerFullLight);

    final dark = surge ? <int>{} : Set<int>.from(clockwiseDarkSteps[step]);
    final caches = <int, bool>{};
    final total = gridSize * gridSize;
    final rawCaches = json['litCaches'];
    if (rawCaches is Map) {
      rawCaches.forEach((k, v) {
        final idx = int.tryParse(k.toString());
        if (idx != null && idx >= 0 && idx < total && v is bool) {
          caches[idx] = v;
        }
      });
    }

    return QuadrantBlackoutState(
      darkQuadrants: dark,
      rotationStep: step,
      isFullLightSurge: surge,
      sweepsUntilFullLight: sweeps,
      litCaches: caches,
    );
  }
}
