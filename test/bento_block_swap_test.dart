import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ocd_perfectionist/screens/bento_block_swap_screen.dart';

int _occupiedCellCount(List<MacroBlock> blocks) {
  final grid = MacroBentoEngine.buildOccupancy(blocks);
  return grid.where((cell) => cell != null).length;
}

void main() {
  group('MacroBentoEngine Full-Grid Deterministic Unit Tests', () {
    test('fillFullGrid populates 100% of 8x8 grid (64/64 cells) with zero overlaps', () {
      final blocks = <MacroBlock>[];
      MacroBentoEngine.fillFullGrid(blocks, Random(42), 1, guardMatches: true);

      expect(_occupiedCellCount(blocks), 64);
      final totalArea = blocks.fold<int>(0, (sum, b) => sum + b.area);
      expect(totalArea, 64);
    });

    test('tryMoveDirection moves 1 step and preserves 100% full-grid occupancy', () {
      final blocks = <MacroBlock>[];
      var nextId = MacroBentoEngine.fillFullGrid(blocks, Random(7), 1, guardMatches: true);

      final mover = blocks.firstWhere((b) => b.r < kMacroGrid - b.h);
      final oldR = mover.r;
      final updatedId = MacroBentoEngine.tryMoveDirection(blocks, mover.id, 1, 0, nextId);

      expect(updatedId, isNotNull);
      expect(mover.r, oldR + 1);
      expect(_occupiedCellCount(blocks), 64);
    });

    test('tryRotate pivots 4x1 -> 1x4 and 2x1 -> 1x2 while preserving 64/64 cells', () {
      final blocks = <MacroBlock>[
        MacroBlock(id: 1, r: 2, c: 2, w: 4, h: 1, color: 0),
        MacroBlock(id: 2, r: 4, c: 2, w: 2, h: 1, color: 1),
      ];
      var nextId = MacroBentoEngine.fillFullGrid(blocks, Random(11), 3, guardMatches: false);

      nextId = MacroBentoEngine.tryRotate(blocks, 1, nextId)!;
      expect(blocks.firstWhere((b) => b.id == 1).w, 1);
      expect(blocks.firstWhere((b) => b.id == 1).h, 4);
      expect(_occupiedCellCount(blocks), 64);

      nextId = MacroBentoEngine.tryRotate(blocks, 2, nextId)!;
      expect(blocks.firstWhere((b) => b.id == 2).w, 1);
      expect(blocks.firstWhere((b) => b.id == 2).h, 2);
      expect(_occupiedCellCount(blocks), 64);
    });

    test('tryMorph reshapes 4x1 <-> 2x2 and affects surrounding neighbors', () {
      final blocks = <MacroBlock>[
        MacroBlock(id: 1, r: 2, c: 2, w: 4, h: 1, color: 0),
        MacroBlock(id: 2, r: 1, c: 2, w: 1, h: 1, color: 2), // neighbor 1x1
      ];
      var nextId = MacroBentoEngine.fillFullGrid(blocks, Random(9), 3, guardMatches: false);

      nextId = MacroBentoEngine.tryMorph(blocks, 1, nextId)!;
      final morphed = blocks.firstWhere((b) => b.id == 1);
      expect(morphed.w, 2);
      expect(morphed.h, 2);
      expect(_occupiedCellCount(blocks), 64);
      expect(blocks.any((b) => b.isShockwaved), isTrue);
    });

    test('fuseTouchingUnits merges 1x1 + 1x1 -> 2x1 and findColorMatchIds clears area >= 4', () {
      int nextId = 100;
      final blocks = <MacroBlock>[
        MacroBlock(id: 1, r: 0, c: 0, w: 1, h: 1, color: 0),
        MacroBlock(id: 2, r: 0, c: 1, w: 1, h: 1, color: 0),
        MacroBlock(id: 3, r: 2, c: 0, w: 2, h: 2, color: 3), // standalone 2x2 (area 4) does not self-clear
        MacroBlock(id: 4, r: 2, c: 2, w: 1, h: 1, color: 3), // touches 2x2 -> total area 5 >= 4!
      ];

      final fusions = MacroBentoEngine.fuseTouchingUnits(blocks, () => nextId++);
      expect(fusions, 1);
      expect(blocks.any((b) => b.w == 2 && b.h == 1 && b.color == 0), isTrue);

      final matched = MacroBentoEngine.findColorMatchIds(blocks);
      expect(matched, containsAll([3, 4]));
    });

    test('hasTouchingSameColorUnits detects adjacent 1x1 same-color fusion and preserves feature flags', () {
      final blocks = <MacroBlock>[
        MacroBlock(id: 1, r: 0, c: 0, w: 1, h: 1, color: 2, isBonus: true),
        MacroBlock(id: 2, r: 0, c: 1, w: 1, h: 1, color: 2, isFrozen: true),
        MacroBlock(id: 3, r: 2, c: 2, w: 2, h: 2, color: 4, bombFuse: 5),
      ];
      expect(MacroBentoEngine.hasTouchingSameColorUnits(blocks), isTrue);
      final copied = blocks[2].copy();
      expect(copied.bombFuse, 5);
      expect(blocks[0].copy().isBonus, isTrue);
      expect(blocks[1].copy().isFrozen, isTrue);
    });

    test('tryRotate with enforceSingleRotation locks block after 1 rotation', () {
      final blocks = <MacroBlock>[
        MacroBlock(id: 1, r: 2, c: 2, w: 2, h: 1, color: 0),
      ];
      var nextId = MacroBentoEngine.fillFullGrid(blocks, Random(5), 2, guardMatches: false);
      final first = MacroBentoEngine.tryRotate(blocks, 1, nextId, enforceSingleRotation: true);
      expect(first, isNotNull);
      expect(blocks.firstWhere((b) => b.id == 1).hasSingleRotated, isTrue);

      final second = MacroBentoEngine.tryRotate(blocks, 1, first!, enforceSingleRotation: true);
      expect(second, isNull);
    });
  });

  group('BentoBlockSwapScreen Full-Grid Widget Tests', () {
    testWidgets('Renders Full-Grid BentoBlockSwapScreen, directional controls, Pause, and modes',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: BentoBlockSwapScreen(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('BENTO BLOCK SWAP'), findsOneWidget);
      expect(find.text('🌊 Endless Full-Grid'), findsOneWidget);
      expect(find.text('Rotate ↻'), findsOneWidget);
      expect(find.text('Morph ❖'), findsOneWidget);
      expect(find.byTooltip('Pause'), findsOneWidget);

      await tester.tap(find.byTooltip('Pause'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('GAME PAUSED'), findsOneWidget);

      await tester.tap(find.text('Resume Game'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('GAME PAUSED'), findsNothing);

      await tester.tap(find.text('⚙️ Fixed Tray Puzzle'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('CASCADES'), findsOneWidget);
    });
  });
}
