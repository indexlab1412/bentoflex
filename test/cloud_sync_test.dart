import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ocd_perfectionist/services/cloud_sync_service.dart';
import 'package:ocd_perfectionist/services/leaderboard_service.dart';
import 'package:ocd_perfectionist/services/storage_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CloudSyncService & Deterministic Merge', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageManager();
      await storage.init();
      await storage.resetProgress();
      await storage.setAllObstacles(true);
      await storage.setPlacementTimerSeconds(8);
    });

    test('Generates valid high-entropy Chef Sync Code and normalizes user input', () {
      final code = CloudSyncService.generateSyncCode();
      expect(code, startsWith('BENTO-'));
      expect(code.length, equals(20));
      expect(CloudSyncService.normalizeSyncCode(code), equals(code));
      expect(
        CloudSyncService.normalizeSyncCode(code.toLowerCase().replaceAll('-', '')),
        equals(code),
      );
      expect(CloudSyncService.normalizeSyncCode('bad-code'), isNull);
      expect(CloudSyncService.maskSyncCode(code), endsWith(code.substring(16)));
    });

    test('mergeFromCloudPayload uses deterministic high-water marks and newer board snapshot', () async {
      final storage = StorageManager();
      await storage.saveStretchBlocksHighScore(500);
      await storage.saveSpinSwapHighScore(1200);
      await storage.saveActiveStretchGame('{"score":100}');

      final futureMs = DateTime.now().toUtc().millisecondsSinceEpoch + 60000;
      await storage.mergeFromCloudPayload({
        'scores': {
          'stretch': 950,
          'spin_swap': 400, // lower than local 1200 -> keep 1200
          'bridge_runner': 3300,
          'bridge_runner_stage': 7,
        },
        'completed_levels': [1, 2, 3],
        'active_stretch_game': '{"score":450}',
        'active_game_updated_at_ms': futureMs,
        'prefs_updated_at_ms': futureMs,
        'prefs': {
          'enable_wasabi': false,
          'placement_timer_seconds': 12,
        },
      });

      expect(storage.getStretchBlocksHighScore(), equals(950));
      expect(storage.getSpinSwapHighScore(), equals(1200));
      expect(storage.getBridgeRunnerHighScore(), equals(3300));
      expect(storage.getBridgeRunnerBestStage(), equals(7));
      expect(storage.isLevelCompleted(3), isTrue);
      expect(storage.getActiveStretchGame(), equals('{"score":450}'));
      expect(storage.enableWasabi, isFalse);
      expect(storage.placementTimerSeconds, equals(12));
    });

    test('linkWithCode pulls remote save, merges, and pushes back via Supabase RPC', () async {
      final storage = StorageManager();
      await storage.saveStretchBlocksHighScore(200);

      var pushCount = 0;
      final mockClient = MockClient((req) async {
        if (req.url.path.endsWith('/bento_sync_pull')) {
          return http.Response(
            jsonEncode({
              'found': true,
              'payload': {
                'scores': {'stretch': 800, 'spin_swap': 650},
              },
            }),
            200,
          );
        }
        if (req.url.path.endsWith('/bento_sync_push')) {
          pushCount++;
          return http.Response(jsonEncode({'ok': true}), 200);
        }
        return http.Response('Not found', 404);
      });

      final res = await CloudSyncService().linkWithCode(
        'BENTO-2345-6789-ABCD',
        storage,
        client: mockClient,
      );

      expect(res.$1, isTrue);
      expect(pushCount, equals(1));
      expect(storage.getStretchBlocksHighScore(), equals(800));
      expect(storage.getSpinSwapHighScore(), equals(650));
    });

    test('deleteCloudSaveAndReset calls bento_sync_delete and resets local scores', () async {
      final storage = StorageManager();
      await storage.saveStretchBlocksHighScore(999);

      var deleteCalled = false;
      final mockClient = MockClient((req) async {
        if (req.url.path.endsWith('/bento_sync_delete')) {
          deleteCalled = true;
          return http.Response(jsonEncode({'ok': true, 'deleted': true}), 200);
        }
        return http.Response('Not found', 404);
      });

      final deleted = await CloudSyncService().deleteCloudSaveAndReset(
        storage,
        client: mockClient,
      );

      expect(deleted, isTrue);
      expect(deleteCalled, isTrue);
      expect(storage.getStretchBlocksHighScore(), equals(0));
    });

    test('LeaderboardService.sanitizeName blocks offensive terms', () {
      expect(LeaderboardService.sanitizeName('ChefAileen'), equals('ChefAileen'));
      expect(LeaderboardService.sanitizeName('bad_shit_name'), isEmpty);
    });
  });
}
