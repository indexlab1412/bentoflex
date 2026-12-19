import 'dart:math';

/// Curated Center Word bank & single-letter badge helpers for Bento Spelling Bee.
class SpellingBeeWords {
  static const String kWildcardLetter = '★';

  static const List<String> _words3 = <String>[
    'TEA',
    'ZEN',
    'SOY',
    'ROE',
    'BUN',
    'FIG',
    'PIE',
    'JAM',
    'OAT',
  ];

  static const List<String> _words4 = <String>[
    'MISO',
    'RICE',
    'TOFU',
    'SOBA',
    'ROLL',
    'NORI',
    'UDON',
    'PLUM',
    'CAKE',
    'YUZU',
    'TARO',
    'MAKI',
  ];

  static const List<String> _words5 = <String>[
    'BENTO',
    'SUSHI',
    'MOCHI',
    'RAMEN',
    'GYOZA',
    'DANGO',
  ];

  /// Picks a 3-4 letter Center Word for 8x8 (or up to 5 letters for 10x10).
  static String pickNextWord(Random rng, {required int gridSize, String? previous}) {
    final pool = <String>[
      ..._words3,
      ..._words4,
      if (gridSize >= 10) ..._words5,
    ];
    final filtered = previous != null && pool.length > 1
        ? pool.where((w) => w != previous).toList()
        : pool;
    return filtered[rng.nextInt(filtered.length)];
  }

  /// Centered starting column for [word] on a [gridSize]-wide row.
  static int startColFor(String word, int gridSize) {
    return ((gridSize - word.length) ~/ 2).clamp(0, max(0, gridSize - word.length));
  }

  /// Validates that [letter] is a legal uppercase A-Z or wildcard '★'.
  static bool isValidLetter(String? letter) {
    if (letter == null || letter.length != 1) return false;
    if (letter == kWildcardLetter) return true;
    final code = letter.codeUnitAt(0);
    return code >= 65 && code <= 90;
  }

  /// Checks whether [pieceLetter] satisfies a Center Word slot expecting [expectedLetter].
  static bool matchesGhostSlot(String? pieceLetter, String expectedLetter) {
    if (pieceLetter == null) return false;
    return pieceLetter == expectedLetter || pieceLetter == kWildcardLetter;
  }

  /// Computes the new row-major cell index of the single lettered cell when a
  /// (oldW x oldH) rectangular piece rotates 90° CW into (oldH x oldW).
  static int rotateCellIndex90CW(int cellIndex, int oldW, int oldH) {
    final area = oldW * oldH;
    if (area <= 1 || cellIndex < 0 || cellIndex >= area) return 0;
    final ox = cellIndex % oldW;
    final oy = cellIndex ~/ oldW;
    final nx = oldH - 1 - oy;
    final ny = ox;
    return ny * oldH + nx;
  }

  /// Safely clamps a single letter cell index when stretching wider/taller.
  static int remapCellIndexForForm(int cellIndex, int area) {
    if (area <= 1) return 0;
    return cellIndex.clamp(0, area - 1);
  }
}
