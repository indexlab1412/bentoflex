import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ocd_perfectionist/screens/bridge_runner_screen.dart';
import 'package:ocd_perfectionist/services/leaderboard_service.dart';
import 'package:ocd_perfectionist/services/storage_manager.dart';
import 'package:ocd_perfectionist/widgets/sushi_gate_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Maze Bridge Runner: In-Route Sushi Grids, Gravity & Endless Mode', () {
    test('Level builds longer maze with non-overlapping Gaps, Sushi Grids and O(1) maps', () {
      final level = Level(6, Random(42), mRows: 9, enableMirror: true, enableGroup: true);
      expect(level.nCols, 19);
      expect(level.nRows, 28);
      expect(level.gaps.length, greaterThanOrEqualTo(5));
      expect(level.sushiGates.length, greaterThanOrEqualTo(1));

      for (final g in level.gaps) {
        for (final tIdx in g.tiles) {
          expect(level.gapByTile[tIdx], equals(g));
          expect(level.gateByTile.containsKey(tIdx), isFalse);
        }
      }
      for (final gate in level.sushiGates) {
        expect(gate.puzzleBoard.length, 9);
        expect(MiniSushiEngine.remainingCount(gate.puzzleBoard), 9);
        for (final tIdx in gate.tiles) {
          expect(level.gateByTile[tIdx], equals(gate));
          expect(level.gridCellByTile[tIdx]?.$1, equals(gate));
        }
      }
    });

    test('MiniSushiEngine clears 3-in-a-line, applies gravity, and drops +3 on wrong rotation', () {
      final board = <MiniSushiTile?>[
        MiniSushiTile(id: 1, color: 0, quarterTurns: 0), // (0,0) red H
        MiniSushiTile(id: 2, color: 1, quarterTurns: 0), // (0,1) honey H
        MiniSushiTile(id: 3, color: 2, quarterTurns: 0), // (0,2) matcha H
        MiniSushiTile(id: 4, color: 0, quarterTurns: 0), // (1,0) red H
        MiniSushiTile(id: 5, color: 0, quarterTurns: 1), // (1,1) red V -> 1 rotate makes row 1 match!
        MiniSushiTile(id: 6, color: 0, quarterTurns: 0), // (1,2) red H
        MiniSushiTile(id: 7, color: 1, quarterTurns: 0), // (2,0) honey H
        MiniSushiTile(id: 8, color: 2, quarterTurns: 0), // (2,1) matcha H
        MiniSushiTile(id: 9, color: 3, quarterTurns: 0), // (2,2) blue H
      ];

      expect(MiniSushiEngine.findMatches(board), isEmpty);

      // Rotate (1,1) to Horizontal -> Row 1 clears (3 blocks), Row 0 drops into Row 1!
      expect(MiniSushiEngine.rotateTile(board, MiniSushiEngine.idx(1, 1)), isTrue);
      final res = MiniSushiEngine.resolveAfterMove(board, Random(1), movesSinceLastClear: 1);
      expect(res.clearedCount, 3);
      expect(MiniSushiEngine.remainingCount(board), 6);
      // Top row should now be empty (null), and old Row 0 tiles (ids 1,2,3) dropped to Row 1!
      expect(board[0], isNull);
      expect(board[1], isNull);
      expect(board[2], isNull);
      expect(board[3]?.id, 1);
      expect(board[4]?.id, 2);
      expect(board[5]?.id, 3);

      // Wrong rotation match in Row 2: make (2,0), (2,1), (2,2) same color with one vertical
      board[6] = MiniSushiTile(id: 10, color: 2, quarterTurns: 0);
      board[7] = MiniSushiTile(id: 11, color: 2, quarterTurns: 1); // Wrong vertical!
      board[8] = MiniSushiTile(id: 12, color: 2, quarterTurns: 0);
      final wrongRes = MiniSushiEngine.resolveAfterMove(board, Random(2), movesSinceLastClear: 1);
      expect(wrongRes.wrongRotationTriggered, isTrue);
      expect(wrongRes.penaltySpawned, 3);
      expect(MiniSushiEngine.remainingCount(board), 9);
    });

    testWidgets('BridgeRunnerScreen renders Endless/Stages toggle, Freeze, Sushi Grid, and scrollable tray',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: BridgeRunnerScreen(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('MAZE BRIDGE RUNNER'), findsOneWidget);
      expect(find.text('🌊 Endless Sprint'), findsOneWidget);
      expect(find.text('🏛️ Stage Chambers'), findsOneWidget);
      expect(find.text('🍵 Freeze (1)'), findsOneWidget);
      expect(find.textContaining('Gate ('), findsOneWidget);
      expect(find.text('Start Sprint'), findsOneWidget);
      expect(find.byType(ListView), findsOneWidget);
    });

    test('All chasms have exact area match with provided pieces and Big Chasm has no empty floor corners', () {
      for (var seed = 1; seed <= 15; seed++) {
        final level = Level(6, Random(seed), mRows: 10);
        final totalGapTiles = level.gaps.fold<int>(0, (sum, g) => sum + g.tiles.length);
        final totalPieceArea = level.pieces.fold<int>(0, (sum, p) => sum + p.area);
        expect(totalGapTiles, equals(totalPieceArea), reason: 'Seed $seed gap vs piece area mismatch');

        // Verify Big Chasm bounding box (3x5 = 15) has no un-gapped floor corners
        final bigPit = level.gaps.firstWhere((g) => g.isBigPit);
        final minX = bigPit.minX(level.nCols);
        final minY = bigPit.minY(level.nCols);
        expect(bigPit.maxX(level.nCols) - minX + 1, equals(3));
        expect(bigPit.maxY(level.nCols) - minY + 1, equals(5));
        for (var dy = 0; dy < 5; dy++) {
          for (var dx = 0; dx < 3; dx++) {
            final idx = (minY + dy) * level.nCols + (minX + dx);
            if (!bigPit.tiles.contains(idx)) {
              expect(level.floor[idx], isFalse, reason: 'Seed $seed has empty floor corner at ($dx, $dy)');
            }
          }
        }
      }
    });

    test('LeaderboardService pingAndSyncAllGames warms all 4 games in one batch request and syncs Bridge Runner', () async {
      SharedPreferences.setMockInitialValues({
        'bento_leaderboard_player_name': 'Tester',
        'bento_leaderboard_player_country': 'SG',
        'bento_bridge_runner_high_score': 4200,
      });
      final storage = StorageManager();
      await storage.init();

      var getCalls = 0;
      var postCalls = 0;
      final mockClient = MockClient((req) async {
        if (req.method == 'GET') {
          getCalls++;
          return http.Response(
            jsonEncode([
              {
                'id': '1',
                'player_name': 'Aileen',
                'country_code': 'SG',
                'score': 68230,
                'grid_size': 8,
                'game_id': LeaderboardService.gameClassicBento,
                'achieved_at': '2026-11-13T00:00:00Z',
              },
            ]),
            200,
          );
        }
        if (req.method == 'POST') {
          postCalls++;
          return http.Response(jsonEncode([jsonDecode(req.body)]), 201);
        }
        return http.Response('Not Found', 404);
      });

      final ok = await LeaderboardService().pingAndSyncAllGames(
        storage,
        client: mockClient,
        force: true,
      );
      expect(ok, isTrue);
      expect(getCalls, equals(1)); // Single batch query (no N+1)
      expect(postCalls, greaterThanOrEqualTo(1));
    });
  });
}
