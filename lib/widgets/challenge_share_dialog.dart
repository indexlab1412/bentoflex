import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/audio_manager.dart';
import '../services/challenge_share_service.dart';
import '../services/haptics_manager.dart';
import '../services/leaderboard_service.dart';
import '../services/storage_manager.dart';

/// Reusable dark/light-themed, SafeArea-aware "Jio a Friend" share dialog.
/// Supports emoji score receipts, WhatsApp, Telegram, Web Share API, and Clipboard.
Future<void> showChallengeShareDialog(
  BuildContext context, {
  String gameId = LeaderboardService.gameClassicBento,
  String gameLabel = 'Classic Bento',
  int score = 0,
  int combo = 0,
  bool isDaily = false,
  int? seed,
}) async {
  final storage = StorageManager();
  final leaderboard = LeaderboardService();
  final shareService = ChallengeShareService();
  final isLight = storage.isLightTheme;

  final playerName = await leaderboard.getSavedPlayerName();
  final challengerName = playerName.trim().length >= 2 ? playerName.trim() : 'Chef';
  final safeSeed = seed ?? ChallengeShareService.todayDailySeed();

  final receipt = score > 0
      ? ChallengeShareService.buildEmojiReceipt(
          gameLabel: gameLabel,
          score: score,
          combo: combo,
          streak: storage.getDailyStreak(),
          isDaily: isDaily,
        )
      : '🍱 Come play BentoFlex: Shape & Pack!\nStretch blocks, fuse flavors & chase the #1 weekly crown.\nPlay free in your browser — no signup needed.';

  final shareUrl = score > 0
      ? ChallengeShareService.buildChallengeUrl(
          gameId: gameId,
          seed: safeSeed,
          targetScore: score,
          challengerName: challengerName,
        )
      : ChallengeShareService.buildInviteUrl();

  if (!context.mounted) return;

  final bg = isLight ? Colors.white : const Color(0xFF1A1D2B);
  final cardBg = isLight ? const Color(0xFFF1F5FB) : const Color(0xFF23273A);
  final borderColor = isLight ? const Color(0xFFD5DDF0) : const Color(0xFF333954);
  final titleColor = isLight ? const Color(0xFF1E2130) : Colors.white;
  final bodyColor = isLight ? const Color(0xFF4A4E69) : Colors.white70;

  await showDialog<void>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Dialog(
        backgroundColor: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: borderColor, width: 1.5),
        ),
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('📣', style: TextStyle(fontSize: 22)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            score > 0 ? 'Jio a Friend to Beat This' : 'Jio Your Friends',
                            style: TextStyle(
                              color: titleColor,
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            score > 0
                                ? 'Send a direct challenge link for $gameLabel'
                                : 'Share BentoFlex — instant play, zero login',
                            style: TextStyle(
                              color: bodyColor,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.close_rounded, color: bodyColor),
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: borderColor),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        receipt,
                        style: TextStyle(
                          color: titleColor,
                          fontSize: 12.5,
                          height: 1.4,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SelectableText(
                        shareUrl,
                        style: TextStyle(
                          color: isLight ? const Color(0xFF0077B6) : const Color(0xFF06D6A0),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF25D366),
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const Icon(Icons.chat_rounded, size: 17),
                        label: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('WhatsApp', style: TextStyle(fontWeight: FontWeight.w900)),
                        ),
                        onPressed: () {
                          HapticsManager().tickNudge();
                          AudioManager().playClick();
                          shareService.openWhatsAppShare(receipt, shareUrl);
                          Navigator.of(ctx).pop();
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF229ED9),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const Icon(Icons.send_rounded, size: 17),
                        label: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('Telegram', style: TextStyle(fontWeight: FontWeight.w900)),
                        ),
                        onPressed: () {
                          HapticsManager().tickNudge();
                          AudioManager().playClick();
                          shareService.openTelegramShare(receipt, shareUrl);
                          Navigator.of(ctx).pop();
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: titleColor,
                      side: BorderSide(color: borderColor, width: 1.4),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.share_rounded, size: 17),
                    label: const Text(
                      'Share / Copy Challenge Link',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    onPressed: () async {
                      HapticsManager().tickNudge();
                      AudioManager().playClick();
                      final usedNativeShare = await shareService.shareChallenge(
                        title: 'BentoFlex Challenge',
                        message: receipt,
                        url: shareUrl,
                      );
                      if (!usedNativeShare) {
                        await Clipboard.setData(ClipboardData(text: '$receipt\n$shareUrl'));
                      }
                      if (!ctx.mounted) return;
                      Navigator.of(ctx).pop();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            behavior: SnackBarBehavior.floating,
                            content: Text(
                              usedNativeShare
                                  ? '✅ Challenge shared!'
                                  : '📋 Challenge message & link copied!',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            backgroundColor: const Color(0xFF06D6A0),
                            duration: const Duration(seconds: 2),
                          ),
                        );
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
