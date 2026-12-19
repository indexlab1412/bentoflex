import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ocd_perfectionist/services/leaderboard_service.dart';
import 'package:ocd_perfectionist/services/storage_manager.dart';

void main() {
  group('LeaderboardService Deduplication & Idempotent Sync', () {
    test('deduplicateEntries keeps only highest score per player+country+game', () {
      final t1 = DateTime.utc(2026, 11, 20, 10, 0);
      final t2 = DateTime.utc(2026, 11, 21, 10, 0);
      final entries = [
        LeaderboardEntry(
          id: '1',
          name: 'Dexter',
          countryCode: 'SG',
          score: 1200,
          gameId: LeaderboardService.gameClassicBento,
          achievedAt: t1,
        ),
        LeaderboardEntry(
          id: '2',
          name: 'dexter',
          countryCode: 'sg',
          score: 2500,
          gameId: LeaderboardService.gameClassicBento,
          achievedAt: t2,
        ),
        LeaderboardEntry(
          id: '3',
          name: 'Dexter',
          countryCode: 'SG',
          score: 2500,
          gameId: LeaderboardService.gameClassicBento,
          achievedAt: t1,
        ),
        LeaderboardEntry(
          id: '4',
          name: 'Dexter',
          countryCode: 'SG',
          score: 900,
          gameId: LeaderboardService.gameSpinSwap,
          achievedAt: t1,
        ),
      ];

      final deduped = LeaderboardService.deduplicateEntries(entries);
      expect(deduped.length, equals(2));

      final classic = deduped.firstWhere((e) => e.gameId == LeaderboardService.gameClassicBento);
      expect(classic.score, equals(2500));
      expect(classic.achievedAt, equals(t1)); // earliest achievedAt wins tie

      final spin = deduped.firstWhere((e) => e.gameId == LeaderboardService.gameSpinSwap);
      expect(spin.score, equals(900));
    });

    test('submitScore skips duplicate POST when equal score already exists on cloud', () async {
      SharedPreferences.setMockInitialValues({});
      var postCount = 0;

      final client = MockClient((req) async {
        if (req.method == 'GET') {
          return http.Response(
            jsonEncode([
              {
                'id': 'row-1',
                'player_name': 'Aileen',
                'country_code': 'SG',
                'score': 68230,
                'grid_size': 8,
                'game_id': LeaderboardService.gameClassicBento,
                'achieved_at': '2026-11-13T00:00:00Z',
              },
              {
                'id': 'row-2',
                'player_name': 'Aileen',
                'country_code': 'SG',
                'score': 68230,
                'grid_size': 8,
                'game_id': LeaderboardService.gameClassicBento,
                'achieved_at': '2026-11-14T00:00:00Z',
              },
            ]),
            200,
          );
        }
        postCount++;
        return http.Response(jsonEncode({'ok': true}), 200);
      });

      final service = LeaderboardService();
      final (entries, isLive, feedback) = await service.submitScore(
        name: 'Aileen',
        countryCode: 'SG',
        score: 68230,
        gameId: LeaderboardService.gameClassicBento,
        client: client,
      );

      expect(isLive, isTrue);
      expect(entries.length, equals(1));
      expect(postCount, equals(0));
      expect(feedback, contains('already'));
    });

    test('pingAndSyncAllGames records remoteBest and avoids re-posting same score', () async {
      SharedPreferences.setMockInitialValues({
        'bento_leaderboard_player_name': 'ChefKen',
        'bento_leaderboard_player_country': 'SG',
        'stretch_high_score': 4500,
      });
      final storage = StorageManager();
      await storage.init();

      var postCount = 0;
      final client = MockClient((req) async {
        if (req.method == 'GET') {
          return http.Response(
            jsonEncode([
              {
                'id': 'row-ken',
                'player_name': 'ChefKen',
                'country_code': 'SG',
                'score': 4500,
                'grid_size': 8,
                'game_id': LeaderboardService.gameClassicBento,
                'achieved_at': '2026-11-28T00:00:00Z',
              },
            ]),
            200,
          );
        }
        postCount++;
        return http.Response(jsonEncode({'ok': true}), 200);
      });

      final service = LeaderboardService();
      final ok = await service.pingAndSyncAllGames(storage, client: client, force: true);
      expect(ok, isTrue);
      expect(postCount, equals(0));
    });
  });
}
