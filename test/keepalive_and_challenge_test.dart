import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ocd_perfectionist/services/challenge_share_service.dart';
import 'package:ocd_perfectionist/services/leaderboard_service.dart';
import 'package:ocd_perfectionist/services/storage_manager.dart';
import 'package:ocd_perfectionist/widgets/global_scoreboard_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Supabase Key Header Compatibility', () {
    test('Opaque sb_publishable_* key sends apikey only (no Bearer JWT header)', () {
      final headers = LeaderboardService.buildSupabaseHeaders('sb_publishable_test_key_123');
      expect(headers['apikey'], equals('sb_publishable_test_key_123'));
      expect(headers.containsKey('Authorization'), isFalse);
    });

    test('Legacy eyJ* JWT key sends both apikey and Authorization Bearer header', () {
      final headers = LeaderboardService.buildSupabaseHeaders('eyJhbGciOiJIUzI1NiJ9.payload.sig');
      expect(headers['apikey'], equals('eyJhbGciOiJIUzI1NiJ9.payload.sig'));
      expect(headers['Authorization'], equals('Bearer eyJhbGciOiJIUzI1NiJ9.payload.sig'));
    });
  });

  group('ChallengeShareService Security & Formatting', () {
    test('Parses valid incoming friend challenge URL and sanitizes hostile parameters', () {
      final uri = Uri.parse(
        'https://ruiroute.co/?challenge=1&game=spin_swap&seed=20261219&target=12400&name=Dexter',
      );
      final parsed = ChallengeShareService.parseChallengeFromUri(uri);
      expect(parsed, isNotNull);
      expect(parsed!.gameId, equals('spin_swap'));
      expect(parsed.seed, equals(20261219));
      expect(parsed.targetScore, equals(12400));
      expect(parsed.challengerName, equals('Dexter'));

      final hostile = Uri.parse(
        'https://ruiroute.co/?challenge=1&game=drop_table&seed=-999&target=999999999&name=%3Cscript%3E',
      );
      final sanitized = ChallengeShareService.parseChallengeFromUri(hostile);
      expect(sanitized, isNotNull);
      expect(sanitized!.gameId, equals(LeaderboardService.gameClassicBento));
      expect(sanitized.seed, equals(999));
      expect(sanitized.targetScore, equals(10000000));
      expect(sanitized.challengerName, equals('script'));
    });

    test('Builds clean challenge URL and emoji score receipt', () {
      final url = ChallengeShareService.buildChallengeUrl(
        gameId: LeaderboardService.gameClassicBento,
        seed: 20261219,
        targetScore: 14200,
        challengerName: 'Aileen',
        baseUri: Uri.parse('https://ruiroute.co/'),
      );
      expect(url, contains('challenge=1'));
      expect(url, contains('game=bento_stretch'));
      expect(url, contains('seed=20261219'));
      expect(url, contains('target=14200'));
      expect(url, contains('name=Aileen'));

      final receipt = ChallengeShareService.buildEmojiReceipt(
        gameLabel: 'Daily Bento',
        score: 6200,
        combo: 4,
        streak: 5,
        isDaily: true,
      );
      expect(receipt, contains('6,200 pts'));
      expect(receipt, contains('Best Combo: 4×'));
      expect(receipt, contains('Streak: 5d'));
    });
  });

  group('Leaderboard Weekly Time Window Filter', () {
    test('Filters strictly to entries within last 7 days UTC', () {
      final now = DateTime.utc(2026, 12, 19);
      final recent = LeaderboardEntry(
        id: '1',
        name: 'Recent',
        countryCode: 'SG',
        score: 1000,
        gridSize: 8,
        gameId: 'bento_stretch',
        achievedAt: now.subtract(const Duration(days: 2)),
        crownedAt: now.subtract(const Duration(days: 2)),
      );
      final old = LeaderboardEntry(
        id: '2',
        name: 'Old',
        countryCode: 'SG',
        score: 9000,
        gridSize: 8,
        gameId: 'bento_stretch',
        achievedAt: now.subtract(const Duration(days: 12)),
        crownedAt: now.subtract(const Duration(days: 12)),
      );

      final all = filterEntriesByWindow([recent, old], weeklyOnly: false, now: now);
      final weekly = filterEntriesByWindow([recent, old], weeklyOnly: true, now: now);
      expect(all.length, equals(2));
      expect(weekly.length, equals(1));
      expect(weekly.first.name, equals('Recent'));
    });
  });

  group('Chef EXP, Mode Discovery & Streak Shield Meta-Progression', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageManager();
      await storage.init();
      await storage.resetProgress();
    });

    test('Awards +50 EXP once per new mode and merges meta fields deterministically', () async {
      final storage = StorageManager();
      expect(storage.chefLevel, equals(1));
      expect(storage.modesTriedCount, equals(0));
      expect(storage.streakShields, equals(1));

      final first = await storage.markModeTried('spin_swap');
      final repeat = await storage.markModeTried('spin_swap');
      expect(first, isTrue);
      expect(repeat, isFalse);
      expect(storage.chefExp, equals(50));
      expect(storage.modesTriedCount, equals(1));

      final bonus1 = await storage.claimPwaInstallBonus();
      final bonus2 = await storage.claimPwaInstallBonus();
      expect(bonus1, isTrue);
      expect(bonus2, isFalse);
      expect(storage.chefExp, equals(150));
      expect(storage.chefLevel, equals(2));
      expect(storage.streakShields, equals(2));

      await storage.mergeFromCloudPayload({
        'streak': {'shields': 4},
        'meta': {
          'chef_exp': 320,
          'modes_tried_mask': 1 | 2,
          'pwa_bonus_claimed': true,
        },
      });
      expect(storage.chefExp, equals(320));
      expect(storage.chefLevel, equals(4));
      expect(storage.streakShields, equals(4));
      expect(storage.modesTriedCount, equals(3)); // spin_swap + bento_endless + bento_daily
    });
  });
}
