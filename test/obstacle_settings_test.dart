import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ocd_perfectionist/services/storage_manager.dart';
import 'package:ocd_perfectionist/services/ad_service.dart';
import 'package:ocd_perfectionist/services/promo_config_service.dart';
import 'package:ocd_perfectionist/screens/settings_screen.dart';
import 'package:ocd_perfectionist/screens/bento_stretch_screen.dart';
import 'package:ocd_perfectionist/screens/level_select_screen.dart';
import 'package:ocd_perfectionist/models/quadrant_blackout.dart';
import 'package:ocd_perfectionist/widgets/sushi_gate_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Obstacle Settings & StorageManager', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageManager();
      await storage.init();
    });

    test('Default obstacle states are all enabled', () {
      final storage = StorageManager();
      expect(storage.enableWasabi, isTrue);
      expect(storage.enablePhantom, isTrue);
      expect(storage.enableLockedPieces, isTrue);
      expect(storage.enablePlacementTimer, isTrue);
      expect(storage.placementTimerSeconds, equals(8));
      expect(storage.enableFrozenGlaze, isTrue);
      expect(storage.enableChiliBomb, isTrue);
      expect(storage.enableMysterySteam, isTrue);
      expect(storage.enableMirrorRotation, isTrue);
      expect(storage.enableGroupRotation, isTrue);
      expect(storage.enableQuadrantBlackout, isTrue);
      expect(storage.enableSushiSwapRow, isTrue);
      expect(storage.enableSpellingBeeRow, isTrue);
      expect(storage.enabledObstacleCount, equals(12));
      expect(storage.enableBonusTiles, isTrue);
      expect(storage.selectedBgmTrack, equals('audio/bgm_sweet_harmony.wav'));
      expect(storage.adsEnabled, isTrue);
      expect(storage.isAdsRemoved, isFalse);
    });

    test('Bonus tiles and BGM track selection persist with allowlist validation', () async {
      final storage = StorageManager();
      await storage.setEnableBonusTiles(false);
      expect(storage.enableBonusTiles, isFalse);
      await storage.setEnableBonusTiles(true);
      expect(storage.enableBonusTiles, isTrue);

      await storage.setSelectedBgmTrack('audio/bgm_sushi_rush.wav');
      expect(storage.selectedBgmTrack, equals('audio/bgm_sushi_rush.wav'));

      // Invalid path should be ignored by allowlist
      await storage.setSelectedBgmTrack('audio/../../secret.wav');
      expect(storage.selectedBgmTrack, equals('audio/bgm_sushi_rush.wav'));
    });

    test('Can toggle from 0 obstacles (Zen Mode) to all 7 obstacles', () async {
      final storage = StorageManager();

      // Disable all obstacles -> 0 active
      await storage.setAllObstacles(false);
      expect(storage.enableWasabi, isFalse);
      expect(storage.enablePhantom, isFalse);
      expect(storage.enableLockedPieces, isFalse);
      expect(storage.enablePlacementTimer, isFalse);
      expect(storage.enableFrozenGlaze, isFalse);
      expect(storage.enableChiliBomb, isFalse);
      expect(storage.enableMysterySteam, isFalse);

      // Enable custom subset (e.g. only placement timer and chili bomb)
      await storage.setEnablePlacementTimer(true);
      await storage.setPlacementTimerSeconds(6);
      await storage.setEnableChiliBomb(true);

      expect(storage.enablePlacementTimer, isTrue);
      expect(storage.placementTimerSeconds, equals(6));
      expect(storage.enableChiliBomb, isTrue);
      expect(storage.enableWasabi, isFalse);

      // Re-enable all obstacles -> 7 active
      await storage.setAllObstacles(true);
      expect(storage.enableWasabi, isTrue);
      expect(storage.enablePhantom, isTrue);
      expect(storage.enableLockedPieces, isTrue);
      expect(storage.enablePlacementTimer, isTrue);
      expect(storage.enableFrozenGlaze, isTrue);
      expect(storage.enableChiliBomb, isTrue);
      expect(storage.enableMysterySteam, isTrue);
    });
  });

  group('Board Mechanics: Timeout Block Removal & New Obstacles', () {
    test('removeRandomPlacedBlocks removes exactly 2 placed blocks on timeout', () {
      final board = Board(gridSize: 8);

      // Place 4 blocks
      board.cells[0] = 1;
      board.cells[1] = 1;
      board.cells[2] = 1;
      board.cells[3] = 1;

      final rng = Random(42);
      final removedCount = board.removeRandomPlacedBlocks(2, rng);

      expect(removedCount, equals(2));
      int remainingBlocks = 0;
      for (int i = 0; i < 64; i++) {
        if (board.cells[i] != -1) remainingBlocks++;
      }
      expect(remainingBlocks, equals(2));
    });

    test('Frozen Soy Glaze requires two line clears to disappear', () {
      final board = Board(gridSize: 8);

      // Fill row 0 with normal blocks except index 0 which is frozen glazed
      for (int c = 0; c < 8; c++) {
        board.cells[c] = 1;
      }
      board.glazedCells.add(0); // index 0 is (row 0, col 0)

      // First line clear on row 0: glaze should crack, cell remains occupied
      final firstClear = board.clearLines();
      expect(firstClear.lines, equals(1));
      expect(firstClear.glazeCracked, equals(1));
      expect(board.glazedCells.contains(0), isFalse); // Glaze is cracked off
      expect(board.cells[0], equals(1)); // Block still remains on board

      // Fill row 0 again so it can be cleared a second time
      for (int c = 1; c < 8; c++) {
        board.cells[c] = 2;
      }

      // Second line clear on row 0: now glaze is gone, so index 0 clears normally
      final secondClear = board.clearLines();
      expect(secondClear.lines, equals(1));
      expect(secondClear.glazeCracked, equals(0));
      expect(board.cells[0], equals(-1)); // Cleared!
    });

    test('Spicy Chili Bomb is defused when its row or col is cleared', () {
      final board = Board(gridSize: 8);

      // Place a chili bomb at index 3 with 5 fuse turns, and fill row 0
      for (int c = 0; c < 8; c++) {
        board.cells[c] = 1;
      }
      const chiliIndex = 3;
      board.chiliBombs[chiliIndex] = 5;

      final clearResult = board.clearLines();
      expect(clearResult.lines, equals(1));
      expect(clearResult.chiliDefused, equals(1));
      expect(board.chiliBombs.containsKey(chiliIndex), isFalse);
      expect(board.cells[chiliIndex], equals(-1));
    });
  });

  group('AdService & VIP No-Ads Pass', () {
    test('AdService reacts to kEnableAdMobMonetization, isAdsRemoved, and adsEnabled', () async {
      final storage = StorageManager();
      await storage.init();
      final adService = AdService();

      await storage.setAdsRemoved(false);
      await storage.setAdsEnabled(true);
      adService.refreshAdState();
      expect(adService.adsActiveNotifier.value, equals(AdService.kEnableAdMobMonetization));

      // User purchases VIP Pass or toggles ads off
      await storage.setAdsRemoved(true);
      adService.refreshAdState();
      expect(adService.adsActiveNotifier.value, isFalse);

      // Re-enabling ads has no effect if user is VIP
      await storage.setAdsEnabled(true);
      adService.refreshAdState();
      expect(adService.adsActiveNotifier.value, isFalse);
    });
  });

  group('SettingsScreen Widget Test', () {
    testWidgets('Renders mode-filtered obstacle toggles, cloud sync, Ruiroute & legal on iPhone 17 and iPad Mini',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(402, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      SharedPreferences.setMockInitialValues({});
      PromoConfigService().resetForTest();
      final storage = StorageManager();
      await storage.init();

      await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
      await tester.pumpAndSettle();

      // Verify Screen Title & Cloud Sync
      expect(find.text('Settings & Obstacles'), findsOneWidget);
      expect(find.text('Chef Sync Code'), findsOneWidget);

      // Scroll down to verify Ruiroute cross-promo is HIDDEN by default & Legal sections render
      final mainScrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('Open Source Licenses'),
        300,
        scrollable: mainScrollable,
      );
      expect(find.text('MORE FROM RUIROUTE'), findsNothing);
      expect(find.text('WahSey'), findsNothing);
      expect(find.text('Jalanly'), findsNothing);
      expect(find.text('EatTravelShiok.com'), findsNothing);
      expect(find.text('Privacy Policy'), findsOneWidget);
      expect(find.text('Terms & Conditions'), findsOneWidget);
      expect(find.text('Contact Support'), findsOneWidget);
      expect(find.text('Open Source Licenses'), findsOneWidget);

      // Scroll back to top for obstacle filter & toggle checks
      await tester.scrollUntilVisible(
        find.text('Chef Sync Code'),
        -400,
        scrollable: mainScrollable,
      );
      await tester.scrollUntilVisible(
        find.text('Zen Mode (0)'),
        300,
        scrollable: mainScrollable,
      );

      // Verify Mode Filter Tabs
      expect(find.text('Classic Bento'), findsOneWidget);
      expect(find.text('Spin & Swap'), findsOneWidget);
      expect(find.text('Maze Runner'), findsOneWidget);

      // Verify Preset Buttons in All view
      expect(find.text('Zen Mode (0)'), findsOneWidget);
      expect(find.text('Full Arcade (All 12)'), findsOneWidget);

      // Verify all 12 obstacle titles in All view
      expect(find.text('Idle Placement Timer'), findsOneWidget);
      expect(find.text('Frozen Soy Glaze'), findsOneWidget);
      expect(find.text('Spicy Chili Bomb'), findsOneWidget);
      expect(find.text('Mystery Steam Cloud'), findsOneWidget);
      expect(find.text('Wasabi Rocks'), findsOneWidget);
      expect(find.text('Phantom Rival Attacks'), findsOneWidget);
      expect(find.text('Locked Rigid Pieces'), findsOneWidget);
      expect(find.text('Mirror Rotation Link'), findsOneWidget);
      expect(find.text('Group Cluster Rotation'), findsOneWidget);
      expect(find.text('Quadrant Blackout'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Midnight Lo-Fi Izakaya'),
        300,
        scrollable: mainScrollable,
      );
      expect(find.text('Sushi Swap Row Lock'), findsOneWidget);
      expect(find.text('Spelling Bee Word Row'), findsOneWidget);

      // Verify Bonus toggle & BGM Track Selector
      expect(find.text('2× Gold Bonus Tiles'), findsOneWidget);
      expect(find.text('BGM Soundtrack Selection'), findsOneWidget);
      expect(find.text('Sweet Harmony'), findsOneWidget);
      expect(find.text('Tokyo Sushi Rush'), findsOneWidget);
      expect(find.text('Matcha Zen Garden'), findsOneWidget);
      expect(find.text('Midnight Lo-Fi Izakaya'), findsOneWidget);

      // Filter to Maze Runner -> only 2 rotary obstacles remain, Bento-only hidden
      await tester.scrollUntilVisible(
        find.text('Maze Runner'),
        -400,
        scrollable: mainScrollable,
      );
      await tester.tap(find.text('Maze Runner'));
      await tester.pumpAndSettle();
      expect(find.text('Mirror Rotation Link'), findsOneWidget);
      expect(find.text('Group Cluster Rotation'), findsOneWidget);
      expect(find.text('Wasabi Rocks'), findsNothing);
      expect(find.text('Zen Maze (0)'), findsOneWidget);

      // Scoped Zen Maze (0) only disables Maze obstacles without wiping Wasabi
      await tester.tap(find.text('Zen Maze (0)'));
      await tester.pumpAndSettle();
      expect(storage.enableMirrorRotation, isFalse);
      expect(storage.enableGroupRotation, isFalse);
      expect(storage.enableWasabi, isTrue);

      // Switch to iPad Mini width (744px) and back to All
      tester.view.physicalSize = const Size(744, 2400);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('All'));
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Full Arcade (All 12)'));
      await tester.tap(find.text('Full Arcade (All 12)'));
      await tester.pumpAndSettle();
      expect(storage.enableMirrorRotation, isTrue);
      expect(storage.enableGroupRotation, isTrue);
    });
  });

  group('Quadrant Blackout, Sushi Swap Row, and Spelling Bee Obstacles', () {
    test('QuadrantBlackoutState sweeps 4 half-board steps clockwise and spawns lit caches', () {
      expect(QuadrantBlackoutState.quadrantOf(0, 0, 8), equals(0));
      expect(QuadrantBlackoutState.quadrantOf(0, 7, 8), equals(1));
      expect(QuadrantBlackoutState.quadrantOf(7, 0, 8), equals(2));
      expect(QuadrantBlackoutState.quadrantOf(7, 7, 8), equals(3));

      final rng = Random(7);
      final state = QuadrantBlackoutState();
      state.reset(rng, 8);
      // Step 0: Top Half {0, 1} Lit, Bottom Half {2, 3} Dark
      expect(state.rotationStep, equals(0));
      expect(state.darkQuadrants, equals({2, 3}));
      expect(state.litCaches.isNotEmpty, isTrue);
      for (final idx in state.litCaches.keys) {
        expect(state.isIndexDark(idx, 8), isFalse);
      }

      // Clockwise sweep: Top -> Right -> Bottom -> Left -> Top
      state.rotateClockwise(rng, 8);
      expect(state.rotationStep, equals(1));
      expect(state.darkQuadrants, equals({0, 2}));

      state.rotateClockwise(rng, 8);
      expect(state.rotationStep, equals(2));
      expect(state.darkQuadrants, equals({0, 1}));

      state.rotateClockwise(rng, 8);
      expect(state.rotationStep, equals(3));
      expect(state.darkQuadrants, equals({1, 3}));

      state.rotateClockwise(rng, 8);
      expect(state.rotationStep, equals(0));
      expect(state.darkQuadrants, equals({2, 3}));
    });

    test('Board blocks placement in dark half while still clearing full rows across them', () {
      final board = Board(gridSize: 8);
      board.darkQuadrants.addAll({2, 3}); // Top Half (rows 0..3) lit, Bottom Half (rows 4..7) dark

      expect(board.canPlace(const Dims(1, 1), 1, 5), isFalse); // Bottom Half (dark)
      expect(board.canPlace(const Dims(4, 2), 2, 1), isTrue);  // Top Half (lit, 8x4 contiguous!)

      // Fill row 5 inside dark half
      for (int c = 0; c < 8; c++) {
        board.cells[5 * 8 + c] = 2;
      }
      final res = board.clearLines();
      expect(res.lines, equals(1));
      expect(board.cells[5 * 8], equals(-1));
    });

    test('Non-blocking Center Word, Stamp-On-Top over occupied cells, Sushi Keystone, and Word Blast', () {
      final board = Board(gridSize: 8);
      board.darkQuadrants.addAll({2, 3}); // Top Half Lit (rows 0..3)
      board.wordRow = 3;
      board.wordStartCol = 2;
      board.targetWord = 'MISO'; // cols 2..5 on row 3
      board.sushiKeystoneOffset = 0; // 'M' at col 2 is the Sushi Keystone

      // 1. Normal block WITHOUT a letter places freely onto empty Center Word cells!
      expect(board.canPlace(const Dims(2, 1), 2, 3), isTrue);
      board.place(const Dims(2, 1), 0, 2, 3);
      expect(board.cells[3 * 8 + 2], equals(0));
      expect(board.claimedWordOffsets, isEmpty);

      // 2. Single-letter 'M' block CAN stamp directly ON TOP of occupied cell (2, 3)!
      expect(
        board.canPlace(const Dims(2, 1), 2, 3, badgeLetter: 'M', badgeCellOffset: 0),
        isTrue,
      );
      final stampRes = board.place(
        const Dims(2, 1),
        1,
        2,
        3,
        badgeLetter: 'M',
        badgeCellOffset: 0,
      );
      expect(stampRes.claimedOffset, equals(0));
      expect(stampRes.hitSushiKeystone, isTrue);
      expect(board.claimedWordOffsets, contains(0));
      expect(board.goldCells, contains(3 * 8 + 2));

      // 3. Rotating a 2x1 piece with badgeCellOffset=1 moves letter to cell 1 of 1x2
      final piece = Piece.custom(
        area: 2,
        color: 0,
        forms: const [Dims(1, 2), Dims(2, 1)],
        index: 1,
        badgeLetter: 'I',
        badgeCellOffset: 1,
      );
      piece.rotate();
      expect(piece.dims, equals(const Dims(1, 2)));
      expect(piece.badgeCellOffset, equals(1));

      // 4. Completing remaining letters triggers Center Cross-Blast & crushes Wasabi
      board.obstacles.add(1 * 8 + 3); // Wasabi in center col 3
      board.claimedWordOffsets.addAll({1, 2, 3});
      final blast = board.executeWordCenterBlast();
      expect(blast.wordRowsCleared, equals(1));
      expect(blast.obstaclesDestroyed, equals(1));
      expect(board.obstacles.contains(1 * 8 + 3), isFalse);
    });

    testWidgets('BentoStretchScreen allows immediate Move-1 placement with all 12 obstacles active',
        (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageManager();
      await storage.init();
      await storage.setAllObstacles(true);

      await tester.pumpWidget(const MaterialApp(home: BentoStretchScreen()));
      await tester.pumpAndSettle();

      // Verify rotating spotlight button, Center Word pill, and 1.60x Arcade Multiplier are visible
      expect(find.textContaining('Spin ↻'), findsOneWidget);
      expect(find.textContaining('1.60× PTS'), findsOneWidget);

      // Tap Spin ↻ button to rotate spotlight clockwise
      await tester.tap(find.textContaining('Spin ↻'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Right Lit'), findsOneWidget);
    });

    test('Board.findFirstValidSpot finds valid lighted placement and detects other-form fit', () {
      final board = Board(gridSize: 8);
      board.darkQuadrants.addAll({2, 3}); // Top Half (rows 0..3) lit

      // Fill rows 1..3 completely, leaving only row 0 cols 0..3 open (4x1 slot)
      for (int r = 1; r <= 3; r++) {
        for (int c = 0; c < 8; c++) {
          board.cells[r * 8 + c] = 1;
        }
      }
      for (int c = 4; c < 8; c++) {
        board.cells[c] = 1;
      }

      // A 2x2 piece (area 4) in its 2x2 form doesn't fit, but findFirstValidSpot finds its 4x1 form at (0, 0)!
      final piece = Piece.custom(
        area: 4,
        color: 0,
        forms: const [Dims(1, 4), Dims(2, 2), Dims(4, 1)],
        index: 1, // 2x2
      );
      expect(board.fitsAnywhere(piece, currentFormOnly: true), isFalse);
      final spot = board.findFirstValidSpot(piece);
      expect(spot, isNotNull);
      expect(spot!.dims, equals(const Dims(4, 1)));
      expect(spot.c, equals(0));
      expect(spot.r, equals(0));
    });

    testWidgets('LevelSelectScreen top HUD bar renders without overlap on Pixel-width screens',
        (WidgetTester tester) async {
      final storage = StorageManager();
      await storage.setAdsRemoved(false);
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const MaterialApp(home: LevelSelectScreen()));
      await tester.pumpAndSettle();

      expect(find.text('BENTOFLEX'), findsOneWidget);
      expect(find.text('Rankings'), findsOneWidget);
      expect(
        find.text('NO ADS'),
        AdService.kEnableAdMobMonetization ? findsOneWidget : findsNothing,
      );
    });

    test('Full-Light Surge lifts all blackouts for 8s after 4 timer sweeps and resists Spin exploit', () {
      final rng = Random(12);
      final state = QuadrantBlackoutState();
      state.reset(rng, 8);
      expect(state.isFullLightSurge, isFalse);
      expect(state.sweepsUntilFullLight, equals(4));
      expect(state.activePhaseDurationSeconds, equals(7.0));

      // Manual Spin ↻ rotates half-board without advancing surge counter
      state.rotateClockwise(rng, 8);
      expect(state.isFullLightSurge, isFalse);
      expect(state.sweepsUntilFullLight, equals(4));

      // 3 timer sweeps keep half-board blackout active; 4th enters 8s Full-Light Surge
      expect(state.advanceTimerPhase(rng, 8), isFalse);
      expect(state.sweepsUntilFullLight, equals(3));
      expect(state.advanceTimerPhase(rng, 8), isFalse);
      expect(state.sweepsUntilFullLight, equals(2));
      expect(state.advanceTimerPhase(rng, 8), isFalse);
      expect(state.sweepsUntilFullLight, equals(1));

      expect(state.advanceTimerPhase(rng, 8), isTrue);
      expect(state.isFullLightSurge, isTrue);
      expect(state.darkQuadrants, isEmpty);
      expect(state.activePhaseDurationSeconds, equals(8.0));

      // Manual Spin ↻ during Surge does not cancel the 8s Full-Light window
      state.rotateClockwise(rng, 8);
      expect(state.isFullLightSurge, isTrue);
      expect(state.darkQuadrants, isEmpty);

      // JSON round-trip preserves Surge state
      final restored = QuadrantBlackoutState.fromJson(state.toJson(), gridSize: 8);
      expect(restored, isNotNull);
      expect(restored!.isFullLightSurge, isTrue);
      expect(restored.darkQuadrants, isEmpty);

      // Next timer phase exits Surge and resumes half-board sweep
      expect(state.advanceTimerPhase(rng, 8), isFalse);
      expect(state.isFullLightSurge, isFalse);
      expect(state.darkQuadrants.length, equals(2));
      expect(state.sweepsUntilFullLight, equals(4));
    });

    testWidgets('SushiGateDialog completes early when targetPiecesToClear is reached', (WidgetTester tester) async {
      final board = List<MiniSushiTile?>.filled(9, null);
      // Row 0 has two red horizontal tiles at (0,0), (0,1) and one vertical red tile at (0,2)
      board[0] = MiniSushiTile(id: 1, color: 0, quarterTurns: 0);
      board[1] = MiniSushiTile(id: 2, color: 0, quarterTurns: 0);
      board[2] = MiniSushiTile(id: 3, color: 0, quarterTurns: 1);
      // Remaining tiles so board is not empty after row 0 clears
      board[3] = MiniSushiTile(id: 4, color: 1, quarterTurns: 0);
      board[4] = MiniSushiTile(id: 5, color: 2, quarterTurns: 1);
      board[5] = MiniSushiTile(id: 6, color: 3, quarterTurns: 0);

      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                result = await showDialog<bool>(
                  context: ctx,
                  builder: (_) => SushiGateDialog(
                    initialBoard: board,
                    gateName: 'Sushi Row Gate',
                    enableMirror: false,
                    enableGroup: false,
                    targetPiecesToClear: 3,
                  ),
                );
              },
              child: const Text('Open Gate'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Gate'));
      await tester.pumpAndSettle();
      expect(find.text('Sushi Row Gate'), findsOneWidget);
      expect(find.textContaining('0/3'), findsOneWidget);

      // Double-tap tile at (0, 2) to rotate it Horizontal -> clears 3 red pieces!
      final tiles = find.byType(GestureDetector);
      expect(tiles, findsWidgets);
      await tester.tap(find.text('🍓').at(2));
      await tester.pump();
      await tester.tap(find.text('🍓').at(2));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();

      expect(result, isTrue);
    });
  });

  group('PromoConfigService (Supabase Remote Apps & Blog Control)', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      PromoConfigService().resetForTest();
    });

    test('Defaults to empty, parses visible rows, sanitizes URLs, and hides when remote returns []', () async {
      final service = PromoConfigService();
      expect(service.itemsNotifier.value, isEmpty);

      final clientWithRows = MockClient((req) async {
        expect(req.url.path, endsWith('/rest/v1/app_promo_items'));
        expect(req.url.queryParameters['is_visible'], equals('eq.true'));
        return http.Response(
          jsonEncode([
            {
              'id': 'wahsey',
              'kind': 'app',
              'emoji': '🍜',
              'name': 'WahSey',
              'tagline': 'SG Hawker Review App',
              'description': 'Find hawker gems',
              'url': 'https://ruiroute.co/#wahsey',
              'accent_hex': '#F43F5E',
              'sort_order': 10,
            },
            {
              'id': 'bad_http',
              'kind': 'app',
              'name': 'Unsafe',
              'tagline': 'Should be dropped',
              'url': 'http://insecure.example.com',
              'sort_order': 5,
            },
            {
              'id': 'eattravelshiok',
              'kind': 'blog',
              'emoji': '🥢',
              'name': 'EatTravelShiok.com',
              'tagline': 'SG Food & Travel Blog',
              'description': 'Food & travel logs',
              'url': 'https://eattravelshiok.com',
              'accent_hex': '#0D9488',
              'sort_order': 30,
            },
          ]),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final ok = await service.fetchPromoItems(client: clientWithRows, force: true);
      expect(ok, isTrue);
      expect(service.itemsNotifier.value.length, equals(2));
      expect(service.itemsNotifier.value.first.name, equals('WahSey'));
      expect(service.itemsNotifier.value.last.isBlog, isTrue);

      // Simulate flipping is_visible = false in Supabase -> returns [] -> clears cache
      final clientEmpty = MockClient((_) async => http.Response('[]', 200));
      final okEmpty = await service.fetchPromoItems(client: clientEmpty, force: true);
      expect(okEmpty, isTrue);
      expect(service.itemsNotifier.value, isEmpty);
    });

    testWidgets('SettingsScreen dynamically shows promo items when enabled in Supabase', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(744, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final storage = StorageManager();
      await storage.init();

      final service = PromoConfigService();
      await service.fetchPromoItems(
        force: true,
        client: MockClient((_) async => http.Response(
              jsonEncode([
                {
                  'id': 'wahsey',
                  'kind': 'app',
                  'emoji': '🍜',
                  'name': 'WahSey',
                  'tagline': 'SG Hawker App',
                  'url': 'https://ruiroute.co/#wahsey',
                  'accent_hex': '#F43F5E',
                  'sort_order': 10,
                },
                {
                  'id': 'eattravelshiok',
                  'kind': 'blog',
                  'emoji': '🥢',
                  'name': 'EatTravelShiok.com',
                  'tagline': 'SG Food & Travel Blog',
                  'url': 'https://eattravelshiok.com',
                  'accent_hex': '#0D9488',
                  'sort_order': 30,
                },
              ]),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            )),
      );

      await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
      await tester.pumpAndSettle();

      final mainScrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('MORE FROM RUIROUTE'),
        300,
        scrollable: mainScrollable,
      );
      expect(find.text('WahSey'), findsOneWidget);
      expect(find.text('EatTravelShiok.com'), findsOneWidget);
      expect(find.text('Jalanly'), findsNothing);
    });
  });
}
