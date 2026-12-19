import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'leaderboard_service.dart';
import 'web_platform_bridge.dart';

/// Parsed & sanitized incoming friend challenge from URL query parameters.
@immutable
class FriendChallenge {
  final String gameId;
  final int seed;
  final int targetScore;
  final String challengerName;

  const FriendChallenge({
    required this.gameId,
    required this.seed,
    required this.targetScore,
    required this.challengerName,
  });

  String get gameLabel {
    for (final g in LeaderboardService.supportedGames) {
      if (g.$1 == gameId) return g.$2;
    }
    return 'Classic Bento';
  }

  String get gameEmoji {
    for (final g in LeaderboardService.supportedGames) {
      if (g.$1 == gameId) return g.$3;
    }
    return '🍱';
  }
}

/// Builds sanitized async "Jio a Friend" challenge links, Wordle-style emoji
/// score receipts, and handles native Web Share / WhatsApp / Telegram / Clipboard.
class ChallengeShareService {
  static final ChallengeShareService _instance = ChallengeShareService._internal();
  factory ChallengeShareService() => _instance;
  ChallengeShareService._internal();

  static const String _fallbackWebOrigin = 'https://ruiroute.co';

  FriendChallenge? _pendingChallenge;
  bool _challengeDismissed = false;

  /// Reads & sanitizes `?challenge=1&game=...&seed=...&target=...&name=...` from a URI.
  static FriendChallenge? parseChallengeFromUri(Uri uri) {
    final flag = uri.queryParameters['challenge'];
    if (flag != '1' && flag != 'true') return null;

    final rawGame = uri.queryParameters['game'] ?? LeaderboardService.gameClassicBento;
    final gameId = LeaderboardService.sanitizeGameId(rawGame);

    final parsedSeed = int.tryParse(uri.queryParameters['seed'] ?? '') ?? todayDailySeed();
    final safeSeed = parsedSeed.abs().clamp(1, 2147483640);

    final parsedTarget = int.tryParse(uri.queryParameters['target'] ?? '') ?? 0;
    final safeTarget = parsedTarget.clamp(0, 10000000);

    final rawName = uri.queryParameters['name'] ?? 'Friend';
    final cleanName = LeaderboardService.sanitizeName(rawName);
    final safeName = cleanName.length >= 2 ? cleanName : 'Friend';

    return FriendChallenge(
      gameId: gameId,
      seed: safeSeed,
      targetScore: safeTarget,
      challengerName: safeName,
    );
  }

  FriendChallenge? getActiveIncomingChallenge() {
    if (_challengeDismissed) return null;
    if (_pendingChallenge != null) return _pendingChallenge;
    if (kIsWeb) {
      _pendingChallenge = parseChallengeFromUri(Uri.base);
    }
    return _pendingChallenge;
  }

  void dismissIncomingChallenge() {
    _challengeDismissed = true;
    _pendingChallenge = null;
  }

  static int todayDailySeed([DateTime? now]) {
    final dt = (now ?? DateTime.now()).toLocal();
    return dt.year * 10000 + dt.month * 100 + dt.day;
  }

  /// Resolves the safe public base URL for shareable challenge links.
  static String resolveShareOrigin({Uri? baseUri}) {
    final uri = baseUri ?? (kIsWeb ? Uri.base : null);
    if (uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty) {
      final path = uri.path.isEmpty ? '/' : uri.path;
      return uri.replace(path: path, queryParameters: null, fragment: '').toString();
    }
    return _fallbackWebOrigin;
  }

  static String buildChallengeUrl({
    required String gameId,
    required int seed,
    required int targetScore,
    required String challengerName,
    Uri? baseUri,
  }) {
    final origin = Uri.parse(resolveShareOrigin(baseUri: baseUri));
    final safeName = LeaderboardService.sanitizeName(challengerName);
    final params = <String, String>{
      'challenge': '1',
      'game': LeaderboardService.sanitizeGameId(gameId),
      'seed': seed.abs().clamp(1, 2147483640).toString(),
      'target': targetScore.clamp(0, 10000000).toString(),
      'name': safeName.length >= 2 ? safeName : 'Chef',
    };
    return origin.replace(queryParameters: params, fragment: '').toString();
  }

  static String buildInviteUrl({Uri? baseUri}) {
    return resolveShareOrigin(baseUri: baseUri);
  }

  static String formatScoreWithCommas(int value) {
    final s = value.toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final revIdx = s.length - i;
      buf.write(s[i]);
      if (revIdx > 1 && revIdx % 3 == 1) {
        buf.write(',');
      }
    }
    return buf.toString();
  }

  /// Generates a compact Wordle/Jio-Kaki-style emoji receipt for WhatsApp/Telegram.
  static String buildEmojiReceipt({
    required String gameLabel,
    required int score,
    int combo = 0,
    int streak = 0,
    bool isDaily = false,
  }) {
    final filledSlots = (score ~/ 1500).clamp(1, 5);
    const palette = ['🟩', '🟨', '🟧', '🟥', '⭐'];
    final bar = List.generate(
      5,
      (i) => i < filledSlots ? palette[i] : '⬛',
    ).join();

    final title = isDaily ? 'BentoFlex Daily Bento' : 'BentoFlex · $gameLabel';
    final lines = <String>[
      '🍱 $title',
      '$bar ${formatScoreWithCommas(score)} pts',
    ];
    if (combo > 1) {
      lines.add('🔥 Best Combo: $combo×');
    }
    if (streak > 0 && isDaily) {
      lines.add('🗓️ Streak: ${streak}d');
    }
    lines.add('Can you beat my score on this exact board?');
    return lines.join('\n');
  }

  Future<bool> shareChallenge({
    required String title,
    required String message,
    required String url,
  }) async {
    final fullText = '$message\n$url';
    if (kIsWeb) {
      final shared = await webShareText(title: title, text: message, url: url);
      if (shared) return true;
    }
    await Clipboard.setData(ClipboardData(text: fullText));
    return false;
  }

  void openWhatsAppShare(String message, String url) {
    final encoded = Uri.encodeComponent('$message\n$url');
    webOpenExternalUrl('https://wa.me/?text=$encoded');
  }

  void openTelegramShare(String message, String url) {
    final encodedUrl = Uri.encodeComponent(url);
    final encodedText = Uri.encodeComponent(message);
    webOpenExternalUrl('https://t.me/share/url?url=$encodedUrl&text=$encodedText');
  }

  bool get canInstallPwa => kIsWeb && webCanInstallPwa();

  Future<bool> promptInstallPwa() async {
    if (!kIsWeb) return false;
    return webPromptInstallPwa();
  }
}
