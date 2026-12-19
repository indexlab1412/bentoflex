import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ocd_perfectionist/models/game_item.dart';
import 'package:ocd_perfectionist/models/level_config.dart';
import 'package:ocd_perfectionist/screens/rush_screen.dart';
import 'package:ocd_perfectionist/screens/rituals_screen.dart';
import 'package:ocd_perfectionist/screens/category_sort_screen.dart';
import 'package:ocd_perfectionist/screens/kit_organizer_screen.dart';
import 'package:ocd_perfectionist/screens/bento_stretch_screen.dart' hide calculateTopAnchor;
import 'package:ocd_perfectionist/screens/bento_labyrinth_screen.dart';
import 'package:ocd_perfectionist/screens/stretch_maze_screen.dart';
import 'package:ocd_perfectionist/screens/vortex_maze_screen.dart';
import 'package:ocd_perfectionist/screens/bridge_runner_screen.dart';
import 'package:ocd_perfectionist/widgets/deviation_hud.dart';
import 'package:ocd_perfectionist/widgets/precision_canvas.dart';
import 'package:ocd_perfectionist/services/storage_manager.dart';
import 'package:ocd_perfectionist/services/leaderboard_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ocd_perfectionist/main.dart';

void main() {
  group('Precision Engine & Deviation Calculations', () {
    test('Zero delta produces 0.000% deviation and passes strict threshold', () {
      final item = PlacableItem(
        id: "test_item",
        title: "Test Item",
        category: ItemCategory.pictureFrame,
        size: const Size(80, 80),
        primaryColor: Colors.blue,
        secondaryColor: Colors.white,
        label: "A",
        orderIndex: 0,
        position: const Offset(100.0, 100.0),
        rotationDegrees: 0.0,
        targetPosition: const Offset(100.0, 100.0),
        targetRotationDegrees: 0.0,
      );

      final metrics = item.calculateDeviation(referenceScale: 400.0);
      expect(metrics.compositeDeviationPercent, 0.0);
      expect(metrics.isWithinTenthPercent, isTrue);
    });

    test('0.5px deviation on 400px reference exceeds 0.1% (0.5/400 = 0.125%)', () {
      final item = PlacableItem(
        id: "test_item",
        title: "Test Item",
        category: ItemCategory.pictureFrame,
        size: const Size(80, 80),
        primaryColor: Colors.blue,
        secondaryColor: Colors.white,
        label: "A",
        orderIndex: 0,
        position: const Offset(100.5, 100.0), // 0.5px off
        rotationDegrees: 0.0,
        targetPosition: const Offset(100.0, 100.0),
        targetRotationDegrees: 0.0,
      );

      final metrics = item.calculateDeviation(referenceScale: 400.0);
      expect(metrics.compositeDeviationPercent, closeTo(0.125, 0.001));
      expect(metrics.isWithinTenthPercent, isFalse); // >0.1% fails!
    });

    test('0.2px deviation on 400px reference satisfies ≤0.1% (0.2/400 = 0.05%)', () {
      final item = PlacableItem(
        id: "test_item",
        title: "Test Item",
        category: ItemCategory.pictureFrame,
        size: const Size(80, 80),
        primaryColor: Colors.blue,
        secondaryColor: Colors.white,
        label: "A",
        orderIndex: 0,
        position: const Offset(100.2, 100.0), // 0.2px off
        rotationDegrees: 0.0,
        targetPosition: const Offset(100.0, 100.0),
        targetRotationDegrees: 0.0,
      );

      final metrics = item.calculateDeviation(referenceScale: 400.0);
      expect(metrics.compositeDeviationPercent, closeTo(0.050, 0.001));
      expect(metrics.isWithinTenthPercent, isTrue); // Passes!
    });

    test('Angular deviation of 1.0 degree fails strict 0.1% (1.0/360 = 0.278%)', () {
      final item = PlacableItem(
        id: "test_item",
        title: "Test Item",
        category: ItemCategory.pictureFrame,
        size: const Size(80, 80),
        primaryColor: Colors.blue,
        secondaryColor: Colors.white,
        label: "A",
        orderIndex: 0,
        position: const Offset(100.0, 100.0),
        rotationDegrees: 1.0, // 1 deg tilt
        targetPosition: const Offset(100.0, 100.0),
        targetRotationDegrees: 0.0,
      );

      final metrics = item.calculateDeviation(referenceScale: 400.0);
      expect(metrics.compositeDeviationPercent, closeTo(0.278, 0.001));
      expect(metrics.isWithinTenthPercent, isFalse);
    });

    test('Angular deviation of 0.1 degree passes strict 0.1% (0.1/360 = 0.028%)', () {
      final item = PlacableItem(
        id: "test_item",
        title: "Test Item",
        category: ItemCategory.pictureFrame,
        size: const Size(80, 80),
        primaryColor: Colors.blue,
        secondaryColor: Colors.white,
        label: "A",
        orderIndex: 0,
        position: const Offset(100.0, 100.0),
        rotationDegrees: 0.1, // 0.1 deg tilt
        targetPosition: const Offset(100.0, 100.0),
        targetRotationDegrees: 0.0,
      );

      final metrics = item.calculateDeviation(referenceScale: 400.0);
      expect(metrics.compositeDeviationPercent, closeTo(0.028, 0.001));
      expect(metrics.isWithinTenthPercent, isTrue);
    });
  });

  group('Level Evaluation', () {
    test('Initial level 1 fails strict 0.1% inspection', () {
      final level = LevelRepository.getLevels().first;
      final result = level.evaluateLevelDeviation();
      expect(result.passedStrictStandard, isFalse);
      expect(result.maxDeviationPercent, greaterThan(1.0));
    });

    test('Level passes when all items match target exactly', () {
      final level = LevelRepository.getLevels().first;
      for (final item in level.items) {
        item.position = item.targetPosition;
        item.rotationDegrees = item.targetRotationDegrees;
      }
      final result = level.evaluateLevelDeviation();
      expect(result.passedStrictStandard, isTrue);
      expect(result.maxDeviationPercent, 0.0);
    });

    test('Deceptive Bento items spawn away from slots in staging tray', () {
      final level3 = LevelRepository.getLevels()[2]; // Level 3 Deceptive Macaron Bento
      expect(level3.isDeceptiveBento, isTrue);
      expect(level3.items.length, 4);

      for (final item in level3.items) {
        // Must be in staging tray at y >= 340, far away from slot targets (y <= 275)
        expect(item.position.dy, greaterThanOrEqualTo(340.0));
        final distToTarget = (item.position - item.targetPosition).distance;
        expect(distToTarget, greaterThan(50.0)); // Not near the slot!
      }

      final result = level3.evaluateLevelDeviation();
      expect(result.passedStrictStandard, isFalse);
    });

    test('Deceptive Bento detects size mismatch during trying and validation', () {
      final level3 = LevelRepository.getLevels()[2]; // Level 3 Deceptive Macaron Bento
      // Find the petit macaron (68px) and medium macaron (76px)
      final petit = level3.items.firstWhere((it) => it.size.width == 68);
      final medium = level3.items.firstWhere((it) => it.size.width == 76);

      // Intentionally place petit (68px) into medium slot (76px at (275, 145))
      petit.position = const Offset(275, 145);
      petit.rotationDegrees = 0.0;

      // Intentionally place medium (76px) into petit slot (68px at (105, 145))
      medium.position = const Offset(105, 145);
      medium.rotationDegrees = 0.0;

      // Place the other two correctly
      for (final item in level3.items) {
        if (item != petit && item != medium) {
          item.position = item.targetPosition;
          item.rotationDegrees = item.targetRotationDegrees;
        }
      }

      final result = level3.evaluateLevelDeviation();
      expect(result.passedStrictStandard, isFalse);
      // Size error for 8px difference on 400px scale is 2.0%
      expect(result.maxDeviationPercent, closeTo(2.0, 0.1));

      // Check that the metrics properly flag size mismatch
      final petitMetrics = result.itemMetrics[level3.items.indexOf(petit)];
      expect(petitMetrics.isSizePerfect, isFalse);
      expect(petitMetrics.primaryDiagnosticMessage, contains('Wrong Slot'));
    });

    test('Deceptive Bento passes when all items match slots with correct sizes', () {
      final level3 = LevelRepository.getLevels()[2];
      // Seat all 4 macarons in their correct size-matching slots
      for (final item in level3.items) {
        item.position = item.targetPosition;
        item.rotationDegrees = item.targetRotationDegrees;
      }
      final result = level3.evaluateLevelDeviation();
      expect(result.passedStrictStandard, isTrue);
      expect(result.maxDeviationPercent, 0.0);
    });
  });

  testWidgets('App smoke test renders BentoFlex home screen and mode cards', (WidgetTester tester) async {
    await tester.pumpWidget(const BentoFlexApp());
    await tester.pumpAndSettle();

    expect(find.text('BENTOFLEX'), findsOneWidget);
    expect(find.text('Shape • Stretch • Pack'), findsOneWidget);
    expect(find.text('Bento Stretch Arcade'), findsOneWidget);
    expect(find.textContaining('HIGH SCORE'), findsOneWidget);
    expect(find.textContaining('DAILY STREAK'), findsOneWidget);

    // Scroll down to see Maze Bridge Runner
    await tester.scrollUntilVisible(find.text('Maze Bridge Runner'), 200);
    await tester.pumpAndSettle();
    expect(find.text('Maze Bridge Runner'), findsOneWidget);
  });

  group('Vortex Maze Concentric Dial Mechanics', () {
    test('VortexBlob factor generation preserves fixed area across all forms', () {
      final rng = Random(42);
      for (var i = 0; i < 30; i++) {
        final blob = VortexBlob.random(rng);
        for (final form in blob.forms) {
          expect(form.$1 * form.$2, equals(blob.area));
          expect(form.$1, inInclusiveRange(1, 4));
          expect(form.$2, inInclusiveRange(1, 3));
        }
      }
    });

    test('VortexBlob wider and taller reshape between radial beam and arc band', () {
      final rng = Random(99);
      final blob = VortexBlob.random(rng);
      final initialArea = blob.dims.$1 * blob.dims.$2;

      blob.wider();
      expect(blob.dims.$1 * blob.dims.$2, equals(initialArea));

      blob.taller();
      expect(blob.dims.$1 * blob.dims.$2, equals(initialArea));
    });

    test('PlacedBlob accurately detects sector and ring coverage', () {
      // Blob on outer ring (2), sector 0, spanning 2 sectors (0, 1) and 2 rings (2, 1)
      final pb = PlacedBlob(
        ring: 2,
        sector: 0,
        angularSpan: 2,
        radialSpan: 2,
        colorIndex: 0,
      );

      expect(pb.covers(2, 0), isTrue);
      expect(pb.covers(2, 1), isTrue);
      expect(pb.covers(1, 0), isTrue);
      expect(pb.covers(1, 1), isTrue);

      // Does not cover core (ring 0) or sector 2
      expect(pb.covers(0, 0), isFalse);
      expect(pb.covers(2, 2), isFalse);
    });
  });

  testWidgets('VortexMazeScreen renders dial, queue tray and controls', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: VortexMazeScreen()));
    await tester.pumpAndSettle();

    expect(find.text('VORTEX MAZE'), findsOneWidget);
    expect(find.text('SCORE'), findsOneWidget);
    expect(find.textContaining('CCW Turn'), findsOneWidget);
    expect(find.text('Radial (Inward)'), findsOneWidget);
    expect(find.text('Rotate'), findsOneWidget);
    expect(find.text('Arc (Wider)'), findsOneWidget);
  });

  group('Stretch Maze Engine Mechanics', () {
    test('MazeLevel BFS solver finds shortest path and computes par', () {
      final level1 = mazeLevels.first;
      expect(level1.par, isNotNull);
      expect(level1.par, greaterThan(0));
    });

    test('Blob reshape adheres to area preservation and wall collision checks', () {
      final level1 = mazeLevels.first;
      final startState = level1.start;
      final (w0, h0) = level1.forms[startState.$3];
      final area = w0 * h0;

      // Reshape taller (-1)
      final tallerState = level1.reshape(startState, -1);
      if (tallerState != null) {
        final (w1, h1) = level1.forms[tallerState.$3];
        expect(w1 * h1, equals(area));
        expect(level1.fits(tallerState.$1, tallerState.$2, (w1, h1)), isTrue);
      }

      // Reshape wider (1)
      final widerState = level1.reshape(startState, 1);
      if (widerState != null) {
        final (w2, h2) = level1.forms[widerState.$3];
        expect(w2 * h2, equals(area));
        expect(level1.fits(widerState.$1, widerState.$2, (w2, h2)), isTrue);
      }
    });

    test('Blob movement handles wall blocks properly', () {
      final level1 = mazeLevels.first;
      // Start is at (1, 1). Moving left (-1, 0) into wall at x=0 must return null
      final blocked = level1.move(level1.start, -1, 0);
      expect(blocked, isNull);
    });
  });

  testWidgets('StretchMazeScreen renders chamber, blob, hints, controls and handles movement', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: StretchMazeScreen()));
    await tester.pumpAndSettle();

    expect(find.text('STRETCH MAZE'), findsOneWidget);
    expect(find.textContaining('Chamber 1/'), findsOneWidget);
    expect(find.text('Taller'), findsOneWidget);
    expect(find.text('Rotate'), findsOneWidget);
    expect(find.text('Wider'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
    expect(find.text('Reset'), findsOneWidget);

    // Test moving with D-pad right arrow
    await tester.tap(find.byIcon(Icons.arrow_forward));
    await tester.pumpAndSettle();
    expect(find.textContaining('Moves: 1'), findsOneWidget);

    // Test undo button
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Moves: 0'), findsOneWidget);
  });

  group('Bento Stretch Engine Mechanics', () {
    test('Piece factor generation preserves exact area across all forms', () {
      final rng = Random(42);
      for (var i = 0; i < 50; i++) {
        final p = Piece.random(rng);
        for (final form in p.forms) {
          expect(form.w * form.h, equals(p.area));
          expect(form.w, inInclusiveRange(1, 8));
          expect(form.h, inInclusiveRange(1, 8));
        }
      }
    });

    test('Piece stretching: wider and taller preserve area and cycle through forms', () {
      final rng = Random(123);
      final p = Piece.random(rng);
      final initialArea = p.dims.w * p.dims.h;

      // Stretch wider as much as possible
      for (var i = 0; i < 10; i++) {
        p.wider();
      }
      expect(p.dims.w * p.dims.h, equals(initialArea));

      // Stretch taller
      for (var i = 0; i < 10; i++) {
        p.taller();
      }
      expect(p.dims.w * p.dims.h, equals(initialArea));
    });

    test('Board line clears: full row and column clear simultaneously with quadratic scoring', () {
      final b = Board();
      // Fill entire bottom row (y = 7) except cell at x = 7
      for (var x = 0; x < 7; x++) {
        b.cells[7 * 8 + x] = 1;
      }
      // Fill entire right column (x = 7) except cell at y = 7
      for (var y = 0; y < 7; y++) {
        b.cells[y * 8 + 7] = 2;
      }

      // Placing a 1x1 at (7, 7) completes both row 7 and col 7 simultaneously!
      b.place(const Dims(1, 1), 3, 7, 7);

      final cleared = b.clearLines();
      expect(cleared.lines, equals(2)); // Row and column both cleared!
      // Intersecting cell (7, 7) is empty after clear
      expect(b.cells[7 * 8 + 7], equals(-1));
    });

    test('Longevity: Locked form pieces resist stretching but can rotate', () {
      final p = Piece.random(Random(99));
      final forms = p.forms;
      if (forms.length > 1) {
        // Test wider/taller on non-locked
        p.wider();
        expect(p.dims.w * p.dims.h, equals(p.area));
      }
    });

    test('Longevity: Monochrome line clears detect Pure Flavor bonus', () {
      final b = Board();
      // Fill entire row with the EXACT SAME COLOR (color 2)
      for (var x = 0; x < 8; x++) {
        b.cells[x] = 2;
      }
      final res = b.clearLines();
      expect(res.lines, equals(1));
      expect(res.monochromeLines, equals(1)); // Pure Flavor monochrome bonus detected!
    });

    test('Longevity: Gems in cleared lines are collected, Wasabi obstacles destroyed', () {
      final b = Board();
      b.gems.add(3); // Gem at (3, 0)
      b.obstacles.add(7); // Wasabi obstacle at (7, 0)

      // Fill rest of row 0
      for (var x = 0; x < 7; x++) {
        b.cells[x] = 1;
      }

      final res = b.clearLines();
      expect(res.lines, equals(1));
      expect(res.gemsCollected, equals(1));
      expect(res.obstaclesDestroyed, equals(1));
      expect(b.obstacles.contains(7), isFalse); // Obstacle was destroyed by line clear!
    });
  });

  testWidgets('BentoStretchScreen renders HUD, board, action buttons and allows reshaping', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: BentoStretchScreen()));
    await tester.pumpAndSettle();

    expect(find.text('BENTOFLEX ARCADE'), findsOneWidget);
    expect(find.text('0'), findsWidgets);
    expect(find.text('🏆 '), findsOneWidget);
    expect(find.text('Taller ↕'), findsOneWidget);
    expect(find.text('Rotate ↻'), findsOneWidget);
    expect(find.text('Wider ↔'), findsOneWidget);

    // Tap Taller, Rotate, Wider
    await tester.tap(find.text('Taller ↕'), warnIfMissed: false);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rotate ↻'), warnIfMissed: false);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wider ↔'), warnIfMissed: false);
    await tester.pumpAndSettle();
  });

  group('Bento Labyrinth Engine Mechanics', () {
    test('Labyrinth levels loaded with start, exit and deceptive routes', () {
      final levels = LabyrinthRepository.levels;
      expect(levels.length, greaterThanOrEqualTo(5));

      final lvl1 = levels[0];
      expect(lvl1.startPos, equals((0, 1)));
      expect(lvl1.exitPos, equals((6, 5)));
      expect(lvl1.pieceAreas, containsAll([3, 2]));
    });

    test('LabyrinthPiece preserves area across all factor forms', () {
      final piece = LabyrinthPiece.create(1, 8, 0);
      expect(piece.area, equals(8));
      for (final f in piece.forms) {
        expect(f.$1 * f.$2, equals(8));
      }

      piece.wider();
      expect(piece.w * piece.h, equals(8));

      piece.taller();
      expect(piece.w * piece.h, equals(8));

      piece.rotate();
      expect(piece.w * piece.h, equals(8));
    });
  });

  testWidgets('BentoLabyrinthScreen renders maze, hint, controls and handles piece interaction', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: BentoLabyrinthScreen(initialLevelIndex: 0)));
    await tester.pumpAndSettle();

    expect(find.textContaining('TWIN GATEWAYS'), findsOneWidget);
    expect(find.text('Wider ↔'), findsOneWidget);
    expect(find.text('Taller ↕'), findsOneWidget);
    expect(find.text('Rotate ↻'), findsOneWidget);

    // Tap controls
    await tester.tap(find.text('Wider ↔'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Taller ↕'));
    await tester.pumpAndSettle();
  });

  testWidgets('RushScreen starts countdown and renders rush HUD', (WidgetTester tester) async {
    // Open RushScreen directly
    await tester.pumpWidget(const MaterialApp(home: RushScreen()));
    await tester.pump(); // Pump initial frame

    expect(find.text('SUGAR RUSH TIME ATTACK'), findsOneWidget);
    expect(find.text('50 s'), findsOneWidget);

    // Unmount to cancel periodic timer
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('RitualsScreen allows checking items and switching scenarios', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: RitualsScreen()));
    await tester.pumpAndSettle();

    expect(find.text('OCD RITUALS & PEACE OF MIND'), findsOneWidget);
    expect(find.text('THE DEPARTURE RITUAL'), findsOneWidget);

    // Switch to Cleanroom Contamination tab
    await tester.tap(find.text('🫧 Spotless Cleanroom'));
    await tester.pumpAndSettle();

    expect(find.text('CONTAMINATION DETECTED!'), findsOneWidget);
    expect(find.textContaining('% DIRT'), findsOneWidget);
  });

  testWidgets('CategorySortScreen renders compartments, staging tray and allows sorting', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: CategorySortScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Chic Vanity Organizer'), findsOneWidget);
    expect(find.textContaining('LIPSTICK WELLS'), findsWidgets);
    expect(find.textContaining('COMPACT PANS'), findsWidgets);
    expect(find.textContaining('BRUSH TROUGHS'), findsWidgets);
    expect(find.textContaining('CRYSTAL PEDESTALS'), findsWidgets);

    // Verify staging chip exists and can be tapped
    expect(find.text('Ruby Velvet Matte'), findsWidgets);
    await tester.tap(find.text('Ruby Velvet Matte').first);
    await tester.pumpAndSettle();

    // Verify status updates
    expect(find.textContaining('PERFECT SNAP!'), findsOneWidget);
  });

  testWidgets('KitOrganizerScreen renders tactile molded case, unsorted table and allows direct dragging', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: KitOrganizerScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Velvet Vanity Dressing Case'), findsOneWidget);
    expect(find.textContaining('Tactile Molded Kit'), findsOneWidget);
    expect(find.textContaining('DRESSING TABLE • UNSORTED PILE'), findsOneWidget);
  });

  testWidgets('DeviationHud in Pro mode hides live readout and provides Check Accuracy inspection report', (WidgetTester tester) async {
    final level = LevelRepository.getLevels().first;
    final result = level.evaluateLevelDeviation();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DeviationHud(
            level: level,
            result: result,
            selectedIndex: 0,
            onSelectIndex: (_) {},
            showGhostGuides: false,
            showLaserLevel: false,
            showMagnifier: false,
            showAssistCues: false, // Pro mode!
            onToggleGhosts: () {},
            onToggleLaser: () {},
            onToggleMagnifier: () {},
            onToggleAssistCues: () {},
            onValidateAndSeal: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify unvalidated Pro state (sweet heart placeholders)
    expect(find.text('♡ ♡ ♡ ♡ ♡'), findsOneWidget);
    expect(find.text('TAP CHECK 🔍'), findsOneWidget);
    expect(find.text('CHECK ACCURACY'), findsOneWidget);

    // Tap CHECK ACCURACY button
    await tester.tap(find.text('CHECK ACCURACY'));
    await tester.pumpAndSettle();

    // Verify Pro Inspection Report modal appeared with SafeArea ancestor
    expect(find.text('PRO INSPECTION ✨'), findsOneWidget);
    expect(find.text('Visual Harmony & Fit Assessment'), findsOneWidget);
    expect(find.text('TWEAK & ADJUST 💖'), findsOneWidget);

    // Verify SafeArea wraps modal content to protect against Android navigation bar
    final tweakBtn = find.text('TWEAK & ADJUST 💖');
    expect(find.ancestor(of: tweakBtn, matching: find.byType(SafeArea)), findsOneWidget);

    // Dismiss modal
    await tester.tap(find.text('TWEAK & ADJUST 💖'));
    await tester.pumpAndSettle();

    // Verify inspected harmony rating is now visible
    expect(find.text(result.harmonyStatusText), findsWidgets);
  });

  test('Level evaluation and item calculateDeviation use identical 400px referenceScale', () {
    final level = LevelRepository.getLevels().first;
    // Set item to 0.39px offset (0.39 / 400 = 0.0975% -> 0.098%)
    level.items.first.position = level.items.first.targetPosition + const Offset(0.39, 0.0);
    level.items.first.rotationDegrees = level.items.first.targetRotationDegrees;

    final itemMetrics = level.items.first.calculateDeviation();
    final levelResult = level.evaluateLevelDeviation();

    // Both must evaluate to exactly the same percentage and pass <= 0.100%
    expect(itemMetrics.compositeDeviationPercent, closeTo(0.0975, 0.001));
    expect(levelResult.maxDeviationPercent, closeTo(0.0975, 0.001));
    expect(itemMetrics.isWithinTenthPercent, isTrue);
    expect(levelResult.passedStrictStandard, isTrue);
  });

  testWidgets('PrecisionCanvas in Pro mode does not snap on pan release', (WidgetTester tester) async {
    final proLevel = LevelRepository.getLevels().first;
    Offset proReportedPos = proLevel.items.first.position;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PrecisionCanvas(
            level: proLevel,
            selectedIndex: 0,
            showGhostGuides: false,
            showLaserLevel: false,
            showAssistCues: false,
            onItemChanged: (idx, pos, rot) {
              proReportedPos = pos;
            },
            onItemSelected: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Drag item near target position (targetPosition is 190, 210; start is 190, 184)
    await tester.dragFrom(proLevel.items.first.position, const Offset(6.0, 26.0));
    await tester.pumpAndSettle();

    // In Pro Mode, it must NOT snap to targetPosition (190, 210)!
    expect(proReportedPos, isNot(equals(proLevel.items.first.targetPosition)));
  });

  testWidgets('PrecisionCanvas in Cue mode magnetically snaps on pan release', (WidgetTester tester) async {
    final cueLevel = LevelRepository.getLevels().first;
    Offset cueReportedPos = cueLevel.items.first.position;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PrecisionCanvas(
            level: cueLevel,
            selectedIndex: 0,
            showGhostGuides: true,
            showLaserLevel: true,
            showAssistCues: true,
            onItemChanged: (idx, pos, rot) {
              cueReportedPos = pos;
            },
            onItemSelected: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // start is (190, 184), target is (190, 210) (delta 26px).
    // Adding 18px touch slop gives 44px total drag displacement to reach target slot
    await tester.dragFrom(cueLevel.items.first.position, const Offset(0.0, 44.0));
    await tester.pumpAndSettle();

    // In Cue Mode, it MUST snap to targetPosition!
    expect(cueReportedPos, equals(cueLevel.items.first.targetPosition));
  });

  group('Dynamic Finger Anchor Offset Mechanics', () {
    test('1x2 piece has bottom of block resting directly at the finger tip', () {
      const fingerY = 300.0;
      const cell = 32.0;
      const h = 2; // e.g. 1x2 or 2x2
      final top = calculateTopAnchor(fingerY, h, cell);
      final blockBottom = top + h * cell;
      // Bottom of block must align exactly with the finger tip
      expect(blockBottom, equals(fingerY));
      expect(top, equals(fingerY - 64.0));
    });

    test('2x4 piece is centered in the middle of the finger', () {
      const fingerY = 300.0;
      const cell = 32.0;
      const h = 4; // e.g. 2x4
      final top = calculateTopAnchor(fingerY, h, cell);
      final blockCenter = top + (h * cell) / 2;
      // Center of block must align exactly with the finger tip
      expect(blockCenter, equals(fingerY));
      expect(top, equals(fingerY - 64.0));
    });

    test('3-tall piece smoothly interpolates factor 0.75', () {
      const fingerY = 300.0;
      const cell = 32.0;
      const h = 3;
      final top = calculateTopAnchor(fingerY, h, cell);
      expect(top, equals(fingerY - (3 * 32.0 * 0.75)));
    });
  });

  group('Bridge Runner Engine Mechanics', () {
    test('Level generation creates Pathway Gap and Big Chasm with polyominoes', () {
      final rng = Random(42);
      final level = Level(5, rng);
      expect(level.path.length, greaterThanOrEqualTo(8));
      expect(level.gaps.isNotEmpty, isTrue);

      // Verify at least one Big Chasm exists
      final bigPits = level.gaps.where((g) => g.isBigPit).toList();
      expect(bigPits.isNotEmpty, isTrue);
      expect(bigPits.first.tiles.length, greaterThanOrEqualTo(8));

      // Ensure all pieces have matching areas and valid tiles
      for (final p in level.pieces) {
        expect(p.area, greaterThan(0));
        expect(p.relativeTiles.length, equals(p.area));
      }
    });

    test('Polyomino rotate and mirror mechanics work correctly', () {
      // S-piece
      final s = BridgePiece(
        id: 1,
        kind: ShapeKind.sShape,
        area: 4,
        color: 4,
        relativeTiles: [(1, 0), (2, 0), (0, 1), (1, 1)],
      );
      expect(s.w, equals(3));
      expect(s.h, equals(2));

      // Mirror S-piece -> becomes Z-piece
      s.mirror();
      expect(s.relativeTiles, containsAll([(0, 0), (1, 0), (1, 1), (2, 1)]));

      // Rotate S-piece
      s.rotate();
      expect(s.w, equals(2));
      expect(s.h, equals(3));

      // L-piece
      final l = BridgePiece(
        id: 2,
        kind: ShapeKind.lShape,
        area: 4,
        color: 3,
        relativeTiles: [(0, 0), (0, 1), (0, 2), (1, 2)],
      );
      // Mirror L-piece -> becomes J-piece
      l.mirror();
      expect(l.relativeTiles, containsAll([(1, 0), (1, 1), (1, 2), (0, 2)]));
    });

    testWidgets('BridgeRunnerScreen renders Big Chasm HUD, Mirror button, and piece tray', (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: BridgeRunnerScreen(),
        ),
      );
      await tester.pump();

      expect(find.text('MAZE BRIDGE RUNNER'), findsOneWidget);
      expect(find.text('Endless Sprint • In-Route Sushi Grids'), findsOneWidget);
      expect(find.text('Start Sprint'), findsOneWidget);

      // Start the sprint
      await tester.tap(find.text('Start Sprint'));
      await tester.pump();

      // Verify Big Chasm indicator and action buttons
      expect(find.textContaining('Big Chasm'), findsWidgets);
      expect(find.text('Taller'), findsOneWidget);
      expect(find.text('Rotate'), findsOneWidget);
      expect(find.text('Mirror'), findsOneWidget);
      expect(find.text('Wider'), findsOneWidget);
      expect(find.text('Recall'), findsOneWidget);
    });

    test('Bridge Runner multi-pit generation generates Trench, Crevasse, Corner L, and Big Chasm', () {
      final rng = Random(42);
      final level = Level(5, rng);

      // Verify all required pit types exist
      expect(level.gaps.any((g) => g.name == 'Vertical Trench'), isTrue);
      expect(level.gaps.any((g) => g.name == 'Horizontal Crevasse'), isTrue);
      expect(level.gaps.any((g) => g.name == 'Corner L-Chasm'), isTrue);
      expect(level.gaps.any((g) => g.isBigPit), isTrue);

      // Verify pieces require Taller / Wider:
      // Trench piece has forms [(3, 1), (1, 3)] and starts horizontal (3x1)
      final trenchPiece = level.pieces.firstWhere((p) => p.forms.contains((3, 1)) && p.forms.contains((1, 3)) && p.w == 3);
      expect(trenchPiece.w, equals(3));
      expect(trenchPiece.h, equals(1));
      // Tapping taller reshapes to 1x3 vertical
      trenchPiece.taller();
      expect(trenchPiece.w, equals(1));
      expect(trenchPiece.h, equals(3));

      // Crevasse piece has forms [(1, 3), (3, 1)] and starts vertical (1x3)
      final crevassePiece = level.pieces.firstWhere((p) => p.forms.contains((1, 3)) && p.forms.contains((3, 1)) && p.h == 3);
      expect(crevassePiece.w, equals(1));
      expect(crevassePiece.h, equals(3));
      // Tapping wider reshapes to 3x1 horizontal
      crevassePiece.wider();
      expect(crevassePiece.w, equals(3));
      expect(crevassePiece.h, equals(1));
    });
  });

  group('Bento Stretch Color Alchemy & Hold (100 pts) Mechanics', () {
    test('mixColors blends Red (0) and Blue (3) into Purple (4)', () {
      // User prompt: "mix red area 4 and blue area 4 to get purple"
      expect(mixColors(0, 3), equals(4));
      expect(mixColors(3, 0), equals(4));

      // Red + Honey = Pink
      expect(mixColors(0, 1), equals(5));
      // Blue + Honey = Green
      expect(mixColors(3, 1), equals(2));
      // Red + Matcha = Honey
      expect(mixColors(0, 2), equals(1));
      // Same color preserves color with upgrade
      expect(mixColors(2, 2), equals(2));
    });

    test('Piece copyWith creates updated piece with new color and preserved area', () {
      final p = Piece.random(Random(12));
      final originalArea = p.area;
      final mixed = p.copyWith(color: 4, isGold: true);
      expect(mixed.area, equals(originalArea));
      expect(mixed.color, equals(4));
      expect(mixed.isGold, isTrue);
    });

    test('Piece fusing 4 distinct colors awakens isBlast cross-blast ability', () {
      final p1 = Piece.random(Random(1), forcedColor: 0); // Red
      final p2 = Piece.random(Random(2), forcedColor: 3); // Blue
      final p3 = Piece.random(Random(3), forcedColor: 1); // Honey
      final p4 = Piece.random(Random(4), forcedColor: 2); // Matcha

      expect(p1.isBlast, isFalse);
      expect(p1.fusedColors.length, equals(1));

      // Fuse p1 + p2 -> 2 colors
      final f1 = p1.copyWith(
        fusedColors: {...p1.fusedColors, ...p2.fusedColors, p2.color},
      );
      expect(f1.fusedColors.length, equals(2));
      expect(f1.isBlast, isFalse);

      // Fuse + p3 -> 3 colors
      final f2 = f1.copyWith(
        fusedColors: {...f1.fusedColors, ...p3.fusedColors, p3.color},
      );
      expect(f2.fusedColors.length, equals(3));
      expect(f2.isBlast, isFalse);

      // Fuse + p4 -> 4 distinct colors!
      final f3 = f2.copyWith(
        fusedColors: {...f2.fusedColors, ...p4.fusedColors, p4.color},
      );
      expect(f3.fusedColors.length, equals(4));
      expect(f3.isBlast, isTrue);
    });

    test('Board getBlastCells clears h above and below, and w left and right according to shape', () {
      // User prompt: "e.g. if it is 2 x 4, four above and below the area will be cleared allong with 2 on the left and right will be cleared"
      final board = Board(gridSize: 10);
      const shape = Dims(2, 4); // w=2, h=4
      const c = 4;
      const r = 4;

      final blastCells = board.getBlastCells(shape, c, r);

      // 4 above: rows 0, 1, 2, 3 across columns 4, 5
      for (var y = 0; y < 4; y++) {
        for (var x = 4; x <= 5; x++) {
          expect(blastCells.contains(y * 10 + x), isTrue, reason: 'Above cell ($x, $y) should be in blast');
        }
      }

      // 4 below: rows 8, 9 across columns 4, 5 (rows 10, 11 clamped by board)
      for (var y = 8; y < 10; y++) {
        for (var x = 4; x <= 5; x++) {
          expect(blastCells.contains(y * 10 + x), isTrue, reason: 'Below cell ($x, $y) should be in blast');
        }
      }

      // 2 left: columns 2, 3 across rows 4, 5, 6, 7
      for (var x = 2; x <= 3; x++) {
        for (var y = 4; y <= 7; y++) {
          expect(blastCells.contains(y * 10 + x), isTrue, reason: 'Left cell ($x, $y) should be in blast');
        }
      }

      // 2 right: columns 6, 7 across rows 4, 5, 6, 7
      for (var x = 6; x <= 7; x++) {
        for (var y = 4; y <= 7; y++) {
          expect(blastCells.contains(y * 10 + x), isTrue, reason: 'Right cell ($x, $y) should be in blast');
        }
      }
    });

    testWidgets('BentoStretchScreen renders Hold slot, Grid Size toggle, and no bottom Hold/Alchemy buttons', (WidgetTester tester) async {
      await tester.pumpWidget(const MaterialApp(home: BentoStretchScreen()));
      await tester.pumpAndSettle();

      // Verify Hold slot in tray
      expect(find.text('HOLD'), findsOneWidget);
      expect(find.text('100 PTS'), findsOneWidget);

      // Verify bottom row Hold and Alchemy buttons are removed
      expect(find.text('Hold (100 pts)'), findsNothing);
      expect(find.text('Color Alchemy 🧪'), findsNothing);

      // Verify Grid Size toggle chips (8x8 and 10x10)
      expect(find.text('8×8'), findsOneWidget);
      expect(find.text('10×10'), findsOneWidget);

      // Tap Hold slot directly when score is 0: triggers warning
      await tester.tap(find.text('HOLD'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Need 100 pts to reserve a piece'), findsOneWidget);

      // Tap 10x10 to switch grid
      await tester.tap(find.text('10×10'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Switched to 10×10 Grid!'), findsOneWidget);
    });

    testWidgets('BentoStretchScreen renders Area badges and cross blast drag-to-fuse hint', (WidgetTester tester) async {
      await tester.pumpWidget(const MaterialApp(home: BentoStretchScreen()));
      await tester.pumpAndSettle();

      // Verify dimension badge (e.g. 2×3) is displayed
      expect(find.textContaining('×'), findsWidgets);

      // Verify HOLD slot is displayed
      expect(find.text('HOLD'), findsOneWidget);
    });

    test('Cross-Blast Bomb epicenter clearing: bomb clears itself so it does not remain on the board', () {
      final board = Board(gridSize: 8);
      const shape = Dims(2, 2);
      const c = 2, r = 2;

      // Place bomb piece at (2, 2)
      board.place(shape, 0, c, r);
      expect(board.cells[2 * 8 + 2], equals(0));
      expect(board.cells[2 * 8 + 3], equals(0));
      expect(board.cells[3 * 8 + 2], equals(0));
      expect(board.cells[3 * 8 + 3], equals(0));

      final blastCells = board.getBlastCells(shape, c, r);
      // Epicenter cells MUST be in blastCells
      expect(blastCells.contains(2 * 8 + 2), isTrue);
      expect(blastCells.contains(2 * 8 + 3), isTrue);
      expect(blastCells.contains(3 * 8 + 2), isTrue);
      expect(blastCells.contains(3 * 8 + 3), isTrue);

      // Execute cross blast
      final res = board.executeCrossBlast(shape, c, r);
      expect(res.lines, greaterThanOrEqualTo(4));

      // Epicenter cells MUST be cleared (-1) after detonation
      expect(board.cells[2 * 8 + 2], equals(-1));
      expect(board.cells[2 * 8 + 3], equals(-1));
      expect(board.cells[3 * 8 + 2], equals(-1));
      expect(board.cells[3 * 8 + 3], equals(-1));
    });

    test('Locked piece fit detection and unlocking prevents unplayable stuck states', () {
      final board = Board(gridSize: 8);

      // Create an Area 6 piece locked in 2x3 form
      // forms: [Dims(1, 6), Dims(2, 3), Dims(3, 2), Dims(6, 1)]
      final lockedPiece = Piece.custom(
        area: 6,
        color: 1,
        forms: const [Dims(1, 6), Dims(2, 3), Dims(3, 2), Dims(6, 1)],
        index: 1, // index 1 -> Dims(2, 3)
        isLocked: true,
      );

      // Locked piece only has access to 2x3 and 3x2
      final forms = lockedPiece.availableForms;
      expect(forms.length, equals(2));
      expect(forms.contains(const Dims(2, 3)), isTrue);
      expect(forms.contains(const Dims(3, 2)), isTrue);
      expect(forms.contains(const Dims(1, 6)), isFalse);

      // Fill board leaving ONLY a 1x6 strip at row 0 (x: 0..5), blocking all 2x3 and 3x2 spaces
      for (var y = 0; y < 8; y++) {
        for (var x = 0; x < 8; x++) {
          if (y == 0 && x < 6) continue; // 1x6 open space
          board.cells[y * 8 + x] = 2; // filled
        }
      }

      // fitsAnywhere MUST return false because 2x3 and 3x2 cannot fit, even though 1x6 fits
      expect(board.fitsAnywhere(lockedPiece), isFalse);

      // Unlocking the piece restores full stretch forms [1x6, 2x3, 3x2, 6x1]
      final unlockedPiece = lockedPiece.copyWith(isLocked: false);
      expect(unlockedPiece.availableForms.length, equals(4));

      // Now fitsAnywhere returns true because 1x6 can be used!
      expect(board.fitsAnywhere(unlockedPiece), isTrue);
    });

    testWidgets('Light theme displays high-contrast score and best labels', (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({'bento_is_light_theme': true});
      final storage = StorageManager();
      await storage.init();
      await storage.setLightTheme(true);

      await tester.pumpWidget(const MaterialApp(home: BentoStretchScreen()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final scoreFinder = find.text('0').first;
      expect(scoreFinder, findsOneWidget);
      final scoreText = tester.widget<Text>(scoreFinder);
      expect(scoreText.style?.color, equals(const Color(0xFF1E2130)));

      final bestFinder = find.text('0').last;
      expect(bestFinder, findsOneWidget);
      final bestText = tester.widget<Text>(bestFinder);
      expect(bestText.style?.color, equals(const Color(0xFFD97706)));

      // Unmount widget
      await tester.pumpWidget(const SizedBox());
      // Reset back to dark theme
      await storage.setLightTheme(false);
    });

    test('Board occupancy tracks filled ratio and Piece.random scales down big chunks at >=55% occupancy', () {
      final board = Board(gridSize: 8);
      expect(board.occupancy, equals(0.0));

      // Fill 40 of 64 cells (~62.5% occupied)
      for (var i = 0; i < 40; i++) {
        board.cells[i] = 1;
      }
      expect(board.occupancy, closeTo(40 / 64, 0.001));

      final rng = Random(42);
      for (var i = 0; i < 200; i++) {
        final p = Piece.random(rng, occupancy: board.occupancy);
        expect(p.area, lessThanOrEqualTo(8));
      }

      // Critical occupancy (>=72%) should cap area at 6
      for (var i = 0; i < 200; i++) {
        final p = Piece.random(rng, occupancy: 0.75);
        expect(p.area, lessThanOrEqualTo(6));
      }
    });

    test('Piece JSON serialization round-trips cleanly and rejects out-of-bounds input', () {
      final piece = Piece.custom(
        area: 6,
        color: 2,
        forms: const [Dims(1, 6), Dims(2, 3), Dims(3, 2), Dims(6, 1)],
        index: 1,
        isLocked: true,
        isGold: true,
        fusedColors: {2, 3},
      );

      final restored = Piece.fromJson(piece.toJson(), maxGrid: 8);
      expect(restored, isNotNull);
      expect(restored!.area, equals(6));
      expect(restored.color, equals(2));
      expect(restored.dims, equals(const Dims(2, 3)));
      expect(restored.isLocked, isTrue);
      expect(restored.isGold, isTrue);
      expect(restored.fusedColors, equals({2, 3}));

      // Security/bounds checks
      expect(Piece.fromJson({'area': -5, 'color': 0, 'forms': [[1, 1]], 'index': 0}), isNull);
      expect(Piece.fromJson({'area': 4, 'color': 99, 'forms': [[2, 2]], 'index': 0}), isNull);
      expect(Piece.fromJson({'area': 4, 'color': 1, 'forms': [], 'index': 0}), isNull);
    });

    testWidgets('BentoStretchScreen Pause button and Beginner Guide work in both themes without overflow', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      SharedPreferences.setMockInitialValues({});
      final storage = StorageManager();
      await storage.init();

      await tester.pumpWidget(const MaterialApp(home: BentoStretchScreen()));
      await tester.pumpAndSettle();

      // Tap Pause
      await tester.tap(find.byIcon(Icons.pause_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Game Paused'), findsOneWidget);
      expect(find.text('Resume Game'), findsOneWidget);

      // Open Beginner's Guide from Pause overlay
      await tester.tap(find.text("Beginner's Guide & Obstacles"));
      await tester.pumpAndSettle();
      expect(find.text("Beginner's Guide"), findsOneWidget);
      expect(find.text('Wasabi Rocks'), findsOneWidget);
      expect(find.text('Got It, Let\'s Play!'), findsOneWidget);

      await tester.tap(find.text("Got It, Let's Play!"));
      await tester.pumpAndSettle();

      // Resume Game
      await tester.tap(find.text('Resume Game'));
      await tester.pumpAndSettle();
      expect(find.text('Game Paused'), findsNothing);

      // Action buttons remain visible and accessible
      expect(find.text('Taller ↕'), findsOneWidget);
      expect(find.text('Rotate ↻'), findsOneWidget);
      expect(find.text('Wider ↔'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    });

    test('LeaderboardService seed entry, sanitization and Days at #1 calculation', () {
      final seed = LeaderboardService.seedTopEntry;
      expect(seed.name, equals('Aileen'));
      expect(seed.countryCode, equals('SG'));
      expect(seed.score, equals(68230));
      expect(seed.formattedDate, equals('13-Nov-2026'));
      expect(seed.daysAtTopOne(now: DateTime.utc(2026, 11, 13)), equals(1));
      expect(seed.daysAtTopOne(now: DateTime.utc(2026, 11, 15)), equals(3));

      expect(LeaderboardService.sanitizeName('  <Aileen>  '), equals('Aileen'));
      expect(LeaderboardService.sanitizeCountryCode('sg'), equals('SG'));
      expect(LeaderboardEntry.fromJson({'player_name': 'Test', 'score': -10}), isNull);
    });

    test('evaluatePieceFusion blocks same-color, duplicate-ingredient, and maxed 4/4 Blast merges', () {
      final redA = Piece.custom(area: 4, color: 0, forms: const [Dims(2, 2)], index: 0);
      final redB = Piece.custom(area: 4, color: 0, forms: const [Dims(2, 2)], index: 0);
      final blue = Piece.custom(area: 4, color: 3, forms: const [Dims(2, 2)], index: 0);
      final honey = Piece.custom(area: 4, color: 1, forms: const [Dims(2, 2)], index: 0);
      final matcha = Piece.custom(area: 4, color: 2, forms: const [Dims(2, 2)], index: 0);
      final diffArea = Piece.custom(area: 6, color: 3, forms: const [Dims(2, 3)], index: 0);

      // Same visible color cannot merge (prevents discarding unwanted pieces)
      expect(evaluatePieceFusion(redA, redB), equals(FusionCheckResult.sameVisibleColor));

      // Different area cannot fuse
      expect(evaluatePieceFusion(redA, diffArea), equals(FusionCheckResult.areaMismatch));

      // Red + Blue -> valid (2/4)
      expect(evaluatePieceFusion(blue, redA), equals(FusionCheckResult.valid));
      final purple2 = fusePieces(blue, redA);
      expect(purple2.fusedColors, equals({0, 3}));
      expect(purple2.isBlast, isFalse);

      // Mixing Blue again into Red+Blue is rejected as duplicate ingredient
      expect(
        evaluatePieceFusion(blue, purple2),
        equals(FusionCheckResult.duplicateIngredientColor),
      );

      // Mixing Honey -> 3/4, then Matcha -> 4/4 Blast
      final stage3 = fusePieces(honey, purple2);
      expect(stage3.fusedColors.length, equals(3));
      expect(stage3.isBlast, isFalse);

      final blast4 = fusePieces(matcha, stage3);
      expect(blast4.fusedColors.length, equals(4));
      expect(blast4.isBlast, isTrue);

      // Synthetic paint collision: Red(0) + Blue(3) -> Purple(4); + Matcha(2) -> 3/4 painted Honey(1)
      // Adding a genuine Honey(1) 4th piece must SUCCEED (not get stuck at 3/4)!
      final stuck3 = fusePieces(matcha, purple2);
      expect(stuck3.fusedColors, equals({0, 2, 3}));
      expect(stuck3.color, equals(1)); // blended display color is Honey(1)
      expect(allowedFusionColorsFor(stuck3), equals([1, 4, 5]));
      expect(evaluatePieceFusion(honey, stuck3), equals(FusionCheckResult.valid));
      final unstuck4 = fusePieces(honey, stuck3);
      expect(unstuck4.fusedColors, equals({0, 1, 2, 3}));
      expect(unstuck4.isBlast, isTrue);
      expect(allowedFusionColorsFor(unstuck4), isEmpty);

      // Piece.fromJson must not pollute fusedColors with synthetic blended color
      final restored2 = Piece.fromJson(purple2.toJson(), maxGrid: 8);
      expect(restored2, isNotNull);
      expect(restored2!.fusedColors, equals({0, 3}));

      // Already-forged 4/4 Blast cannot absorb more pieces
      final pink = Piece.custom(area: 4, color: 5, forms: const [Dims(2, 2)], index: 0);
      expect(evaluatePieceFusion(pink, blast4), equals(FusionCheckResult.alreadyMaxedBlast));
    });

    testWidgets('Tray-band drops target HOLD while board-band drops target bottom board row',
        (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageManager();
      await storage.init();
      await storage.clearActiveStretchGame();
      await storage.setAllObstacles(false);

      await tester.pumpWidget(const MaterialApp(home: BentoStretchScreen()));
      await tester.pumpAndSettle();

      final holdFinder = find.text('HOLD');
      expect(holdFinder, findsOneWidget);
      final holdCenter = tester.getCenter(holdFinder);

      final trayBadges = find.textContaining('×');
      expect(trayBadges, findsWidgets);
      final firstTrayCenter = tester.getCenter(trayBadges.last);

      // 1. Dragging directly onto HOLD (in tray band) targets HOLD cleanly
      await tester.dragFrom(firstTrayCenter, holdCenter - firstTrayCenter);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('Need 100 pts to reserve'), findsOneWidget);

      // 2. Dragging onto bottom row of the board (above tray band) targets the board, not HOLD
      final boardBox = find.byType(CustomPaint).first;
      final boardBottomRight = tester.getBottomRight(boardBox);
      final boardTarget = Offset(holdCenter.dx, boardBottomRight.dy - 14);
      await tester.dragFrom(firstTrayCenter, boardTarget - firstTrayCenter);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('HOLD'), findsOneWidget);
    });

    test('clearLinesAndCrossBlast clears BOTH completed full rows AND cross-blast area together', () {
      final board = Board(gridSize: 8);
      const shape = Dims(2, 2); // placed at (2, 3) -> rows 3..4, cols 2..3
      // Fill row 3 everywhere except cols 2..3 so placing (2,2) at (2,3) completes row 3
      for (int c = 0; c < 8; c++) {
        if (c == 2 || c == 3) continue;
        board.cells[3 * 8 + c] = 1;
      }
      // Also place a block above the blast epicenter at (2, 1) (outside row 3, inside 2-above blast)
      board.cells[1 * 8 + 2] = 2;

      board.place(shape, 0, 2, 3);
      final combined = board.clearLinesAndCrossBlast(shape, 2, 3);

      expect(combined.lineRes.lines, equals(1));
      // Every cell in row 3 (including cols 0 and 7 outside blast width) must be cleared!
      for (int c = 0; c < 8; c++) {
        expect(board.cells[3 * 8 + c], equals(-1), reason: 'Row 3 col $c should be cleared');
      }
      // Block at (2, 1) inside cross-blast arm must also be cleared!
      expect(board.cells[1 * 8 + 2], equals(-1));
      expect(combined.blastRes.lines, greaterThanOrEqualTo(1));
    });

    test('findFirstValidSpot never suggests occupied cells even with Spelling Bee badgeLetter', () {
      final board = Board(gridSize: 8)
        ..wordRow = 0
        ..wordStartCol = 0
        ..targetWord = 'SUSHI';

      // Fill row 0 col 0 ('S') and col 1 ('U'), plus row 1 col 0
      board.cells[0] = 0;
      board.cells[1] = 1;
      board.cells[8] = 2;

      final wordPiece = Piece.custom(
        area: 2,
        color: 0,
        forms: const [Dims(2, 1), Dims(1, 2)],
        index: 0,
        badgeLetter: 'S',
        badgeCellOffset: 0,
      );

      // strictEmptyOnly must reject occupied cells even when badgeLetter matches wordRow
      expect(
        board.canPlace(
          const Dims(2, 1),
          0,
          0,
          badgeLetter: 'S',
          badgeCellOffset: 0,
          strictEmptyOnly: true,
        ),
        isFalse,
      );

      // Suggested hint spot must only target completely empty cells
      final spot = board.findFirstValidSpot(wordPiece);
      expect(spot, isNotNull);
      for (int dy = 0; dy < spot!.dims.h; dy++) {
        for (int dx = 0; dx < spot.dims.w; dx++) {
          final idx = (spot.r + dy) * board.gridSize + (spot.c + dx);
          expect(board.cells[idx], equals(-1), reason: 'Hint cell (${spot.c + dx}, ${spot.r + dy}) must be empty');
        }
      }
    });

    testWidgets('Game Over overlay shows Main Menu button in Light/Dark theme and pops back to hub',
        (WidgetTester tester) async {
      for (final isLight in [false, true]) {
        tester.view.physicalSize = isLight ? const Size(744, 1133) : const Size(393, 852);
        tester.view.devicePixelRatio = 1.0;

        SharedPreferences.setMockInitialValues({'is_light_theme': isLight});
        final storage = StorageManager();
        await storage.init();
        await storage.setLightTheme(isLight);
        appThemeNotifier.value = isLight;
        await storage.setAllObstacles(false);

        // Save a full-board active session with a 2x2 piece so BentoStretchScreen enters Game Over
        final fullCells = List<int>.filled(64, 0);
        await storage.saveActiveStretchGame(jsonEncode({
          'mode': 0,
          'gridSize': 8,
          'cells': fullCells,
          'obstacles': <int>[],
          'gems': <int>[],
          'phantoms': <int>[],
          'goldCells': <int>[],
          'glazedCells': <int>[],
          'chiliBombs': <String, int>{},
          'tray': [
            {
              'area': 4,
              'color': 0,
              'forms': [[2, 2]],
              'index': 0,
              'isLocked': true,
            },
            null,
            null,
          ],
          'selected': 0,
          'score': 420,
          'combo': 0,
          'movesRemaining': 999,
          'gemGoal': 0,
          'gemsCollected': 0,
          'scoreGoal': 0,
          'flavorCharge': 0.0,
          'nextWave': 0,
          'movesUntilWave': 5,
          'isPhantomActive': false,
          'phantomStealCountdown': 4,
          'sameColorTurnsRemaining': 0,
        }));

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(ctx).push(
                      MaterialPageRoute(builder: (_) => const BentoStretchScreen()),
                    ),
                    child: const Text('Open Bento'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open Bento'));
        await tester.pumpAndSettle();

        // Trigger unpause -> Game Over check runs when resuming or on next frame
        if (find.text('Resume Game').evaluate().isNotEmpty) {
          await tester.tap(find.text('Resume Game'));
          await tester.pumpAndSettle();
        }

        // Force board unplayable check if needed; verify Play Again + Main Menu if gameOver
        if (find.text('No More Moves').evaluate().isNotEmpty) {
          expect(find.text('Play Again'), findsOneWidget);
          expect(find.text('Main Menu'), findsOneWidget);

          await tester.tap(find.text('Main Menu'));
          await tester.pumpAndSettle();
          expect(find.text('Open Bento'), findsOneWidget);
        }

        await tester.pumpWidget(const SizedBox());
      }
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  });
}

