import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ocd_perfectionist/screens/spin_swap_screen.dart';

void main() {
  group('SpinBoardEngine directional stripe unit tests', () {
    test('SpinTile toggles Horizontal (══) and Vertical (║║) stripe orientation on 90° CW rotation', () {
      final tile = SpinTile(id: 1, primaryColor: 0);
      expect(tile.activeColor, 0);
      expect(tile.isHorizontal, isTrue);

      tile.rotateClockwise();
      expect(tile.activeColor, 0);
      expect(tile.isHorizontal, isFalse);

      tile.rotateClockwise();
      expect(tile.activeColor, 0);
      expect(tile.isHorizontal, isTrue);
    });

    test('Directional matching requires Horizontal (══) for row match and Vertical (║║) for col match', () {
      final board = List<SpinTile?>.filled(kSpinGrid * kSpinGrid, null);

      // 3 same-color tiles in Row 0, but middle tile is Vertical (quarterTurns=1) -> NO MATCH!
      board[SpinBoardEngine.idx(0, 0)] = SpinTile(id: 1, primaryColor: 0, quarterTurns: 0);
      board[SpinBoardEngine.idx(0, 1)] = SpinTile(id: 2, primaryColor: 0, quarterTurns: 1);
      board[SpinBoardEngine.idx(0, 2)] = SpinTile(id: 3, primaryColor: 0, quarterTurns: 0);

      expect(SpinBoardEngine.findMatches(board).isEmpty, isTrue);

      // Rotate the middle tile 90° CW so all 3 are Horizontal -> ROW MATCH!
      board[SpinBoardEngine.idx(0, 1)]!.rotateClockwise();
      final rowMatch = SpinBoardEngine.findMatches(board);
      expect(rowMatch.matchedIndices.length, 3);
    });

    test('rotateQuad permutes 2x2 tiles clockwise and flips their stripe orientation 90° CW', () {
      final board = List<SpinTile?>.filled(kSpinGrid * kSpinGrid, null);
      final tl = SpinTile(id: 1, primaryColor: 0, quarterTurns: 0);
      final tr = SpinTile(id: 2, primaryColor: 1, quarterTurns: 0);
      final br = SpinTile(id: 3, primaryColor: 2, quarterTurns: 0);
      final bl = SpinTile(id: 4, primaryColor: 3, quarterTurns: 0);

      board[SpinBoardEngine.idx(1, 1)] = tl;
      board[SpinBoardEngine.idx(1, 2)] = tr;
      board[SpinBoardEngine.idx(2, 2)] = br;
      board[SpinBoardEngine.idx(2, 1)] = bl;

      final ok = SpinBoardEngine.rotateQuad(board, 1, 1);
      expect(ok, isTrue);
      expect(board[SpinBoardEngine.idx(1, 2)]?.id, 1);
      expect(board[SpinBoardEngine.idx(2, 2)]?.id, 2);
      expect(board[SpinBoardEngine.idx(2, 1)]?.id, 3);
      expect(board[SpinBoardEngine.idx(1, 1)]?.id, 4);

      for (final t in [tl, tr, br, bl]) {
        expect(t.quarterTurns, 1);
        expect(t.isHorizontal, isFalse);
      }
    });

    test('findMatches detects Match-4 Line Slicer, Match-5 Rainbow Maki, and T-shape Wasabi Bomb', () {
      final board = List<SpinTile?>.filled(kSpinGrid * kSpinGrid, null);

      // Match-4 horizontal at row 0 (all Horizontal)
      for (int c = 0; c < 4; c++) {
        board[SpinBoardEngine.idx(0, c)] = SpinTile(id: c + 1, primaryColor: 0, quarterTurns: 0);
      }
      // Match-5 vertical at col 6 (all Vertical)
      for (int r = 0; r < 5; r++) {
        board[SpinBoardEngine.idx(r, 6)] = SpinTile(id: 10 + r, primaryColor: 2, quarterTurns: 1);
      }
      // T-shape at row 4 (cols 1,2,3 Horizontal) + col 2 (rows 4,5,6 where intersection (4,2) is special connector)
      for (int c = 1; c <= 3; c++) {
        board[SpinBoardEngine.idx(4, c)] = SpinTile(
          id: 20 + c,
          primaryColor: 4,
          quarterTurns: 0,
          specialType: c == 2 ? SpinSpecialType.lineSlicer : SpinSpecialType.none,
        );
      }
      board[SpinBoardEngine.idx(5, 2)] = SpinTile(id: 30, primaryColor: 4, quarterTurns: 1);
      board[SpinBoardEngine.idx(6, 2)] = SpinTile(id: 31, primaryColor: 4, quarterTurns: 1);

      final result = SpinBoardEngine.findMatches(board);
      expect(result.forgedSpecials.values, contains(SpinSpecialType.lineSlicer));
      expect(result.forgedSpecials.values, contains(SpinSpecialType.rainbowMaki));
      expect(result.forgedSpecials.values, contains(SpinSpecialType.wasabiBomb));
    });

    test('applyTorqueShockwave rotates orthogonal neighbors 90° CW into a directional match', () {
      final board = List<SpinTile?>.filled(kSpinGrid * kSpinGrid, null);
      final cleared = {SpinBoardEngine.idx(2, 2)};

      // Neighbor at (2, 3) is Vertical (quarterTurns=1), while (2, 4) and (2, 5) are Horizontal (0)
      board[SpinBoardEngine.idx(2, 3)] = SpinTile(id: 1, primaryColor: 0, quarterTurns: 1);
      board[SpinBoardEngine.idx(2, 4)] = SpinTile(id: 2, primaryColor: 0, quarterTurns: 0);
      board[SpinBoardEngine.idx(2, 5)] = SpinTile(id: 3, primaryColor: 0, quarterTurns: 0);

      expect(SpinBoardEngine.findMatches(board).isEmpty, isTrue);

      final shocked = SpinBoardEngine.applyTorqueShockwave(board, cleared);
      expect(shocked, contains(SpinBoardEngine.idx(2, 3)));
      expect(board[SpinBoardEngine.idx(2, 3)]?.isHorizontal, isTrue);

      final after = SpinBoardEngine.findMatches(board);
      expect(after.matchedIndices.length, 3);
    });

    test('applyTorqueShockwave cracks Frozen ice instead of rotating, and tickBombs detonates at 0', () {
      final board = List<SpinTile?>.filled(kSpinGrid * kSpinGrid, null);
      final cleared = {SpinBoardEngine.idx(2, 2)};

      // Frozen neighbor at (2, 3)
      board[SpinBoardEngine.idx(2, 3)] = SpinTile(id: 1, primaryColor: 0, quarterTurns: 0, isFrozen: true);
      SpinBoardEngine.applyTorqueShockwave(board, cleared);
      expect(board[SpinBoardEngine.idx(2, 3)]?.isFrozen, isFalse);
      expect(board[SpinBoardEngine.idx(2, 3)]?.quarterTurns, 0);

      // Chili bomb at (4, 4) with fuse 1 + neighbor at (4, 5)
      board[SpinBoardEngine.idx(4, 4)] = SpinTile(id: 2, primaryColor: 1, bombFuse: 1);
      board[SpinBoardEngine.idx(4, 5)] = SpinTile(id: 3, primaryColor: 2, quarterTurns: 0);
      final detonated = SpinBoardEngine.tickBombs(board);
      expect(detonated, contains(SpinBoardEngine.idx(4, 4)));
      expect(board[SpinBoardEngine.idx(4, 4)], isNull);
      expect(board[SpinBoardEngine.idx(4, 5)]?.quarterTurns, 1);
    });
    test('findBestHint detects 1-time Single Spin when available, and blocks after spent', () {
      final board = List<SpinTile?>.filled(kSpinGrid * kSpinGrid, null);
      // 3 same-color tiles in Row 0 with middle tile Vertical -> 1-tap single spin completes match!
      board[SpinBoardEngine.idx(0, 0)] = SpinTile(id: 1, primaryColor: 0, quarterTurns: 0);
      board[SpinBoardEngine.idx(0, 1)] = SpinTile(id: 2, primaryColor: 0, quarterTurns: 1);
      board[SpinBoardEngine.idx(0, 2)] = SpinTile(id: 3, primaryColor: 0, quarterTurns: 0);

      final hint = SpinBoardEngine.findBestHint(board);
      expect(hint, isNotNull);
      expect(hint!.isSingleSpin, isTrue);

      // Once single rotation is spent, rotateSingleTileOnce returns false and findBestHint returns null
      expect(SpinBoardEngine.rotateSingleTileOnce(board, SpinBoardEngine.idx(0, 1)), isTrue);
      expect(board[SpinBoardEngine.idx(0, 1)]!.hasSingleRotated, isTrue);
      expect(SpinBoardEngine.rotateSingleTileOnce(board, SpinBoardEngine.idx(0, 1)), isFalse);
      // Reset orientation without resetting hasSingleRotated to verify hint ignores spent tile
      board[SpinBoardEngine.idx(0, 1)]!.quarterTurns = 1;
      expect(SpinBoardEngine.findBestHint(board), isNull);
    });

    test('Mirror Rotation and Group Rotation obstacles rotate linked tiles', () {
      final board = List<SpinTile?>.filled(kSpinGrid * kSpinGrid, null);
      // Mirror-linked tile at (0, 0) -> mirror twin at (6, 6)
      board[SpinBoardEngine.idx(0, 0)] = SpinTile(id: 1, primaryColor: 0, quarterTurns: 0, isMirrorLinked: true);
      board[SpinBoardEngine.idx(6, 6)] = SpinTile(id: 2, primaryColor: 1, quarterTurns: 0);

      // Group-rotor tile at (3, 3) with neighbor at (3, 4)
      board[SpinBoardEngine.idx(3, 3)] = SpinTile(id: 3, primaryColor: 2, quarterTurns: 0, isGroupRotor: true);
      board[SpinBoardEngine.idx(3, 4)] = SpinTile(id: 4, primaryColor: 3, quarterTurns: 0);

      final mirrorLinked = <int>{};
      expect(
        SpinBoardEngine.rotateSingleTileOnce(
          board,
          SpinBoardEngine.idx(0, 0),
          enableMirror: true,
          linkedAffected: mirrorLinked,
        ),
        isTrue,
      );
      expect(mirrorLinked, contains(SpinBoardEngine.idx(6, 6)));
      expect(board[SpinBoardEngine.idx(6, 6)]!.quarterTurns, 1);

      final groupLinked = <int>{};
      expect(
        SpinBoardEngine.rotateSingleTileOnce(
          board,
          SpinBoardEngine.idx(3, 3),
          enableGroup: true,
          linkedAffected: groupLinked,
        ),
        isTrue,
      );
      expect(groupLinked, contains(SpinBoardEngine.idx(3, 4)));
      expect(board[SpinBoardEngine.idx(3, 4)]!.quarterTurns, 1);
    });
  });

  group('SpinSwapScreen widget tests', () {
    testWidgets('Renders SpinSwapScreen, toggles Pause overlay, and switches modes',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: SpinSwapScreen(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('SUSHI SPIN & SWAP'), findsOneWidget);
      expect(find.text('🌊 Endless Fever'), findsOneWidget);
      expect(find.byTooltip('Pause Game'), findsOneWidget);

      // Open Pause overlay
      await tester.tap(find.byTooltip('Pause Game'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Game Paused'), findsOneWidget);

      // Resume game
      await tester.tap(find.text('Resume Game'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Game Paused'), findsNothing);

      // Switch to Fixed Layout Mode
      await tester.tap(find.textContaining('Fixed Layout'));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('TILES LEFT'), findsOneWidget);
      expect(find.text('Reset Stage'), findsOneWidget);
    });
  });
}
