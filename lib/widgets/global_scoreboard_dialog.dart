import 'dart:math';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/leaderboard_service.dart';
import '../services/storage_manager.dart';

String formatLeaderboardScore(int value) {
  final s = value.toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return buf.toString();
}

int _bestScoreForGame(StorageManager storage, String gameId, int currentScore, String initialGameId) {
  int stored = 0;
  switch (gameId) {
    case LeaderboardService.gameSpinSwap:
      stored = storage.getSpinSwapHighScore();
      break;
    case LeaderboardService.gameMacroSwap:
      stored = storage.getMacroSwapHighScore();
      break;
    case LeaderboardService.gameBridgeRunner:
      stored = storage.getBridgeRunnerHighScore();
      break;
    case LeaderboardService.gameClassicBento:
    default:
      stored = storage.getStretchBlocksHighScore();
      break;
  }
  return gameId == initialGameId ? max(currentScore, stored) : stored;
}

/// Filters leaderboard entries strictly on already-fetched timestamps (zero extra network calls).
List<LeaderboardEntry> filterEntriesByWindow(
  List<LeaderboardEntry> entries, {
  required bool weeklyOnly,
  DateTime? now,
}) {
  if (!weeklyOnly) return entries;
  final cutoff = (now ?? DateTime.now().toUtc()).subtract(const Duration(days: 7));
  return entries.where((e) => !e.achievedAt.toUtc().isBefore(cutoff)).toList();
}

Future<void> showGlobalScoreboardDialog(
  BuildContext context, {
  int currentScore = 0,
  int gridSize = 8,
  String initialGameId = LeaderboardService.gameClassicBento,
}) async {
  final storage = StorageManager();
  final leaderboard = LeaderboardService();
  final isLight = storage.isLightTheme;

  var selectedGameId = LeaderboardService.sanitizeGameId(initialGameId);
  var entries = selectedGameId == LeaderboardService.gameClassicBento
      ? <LeaderboardEntry>[LeaderboardService.seedTopEntry]
      : <LeaderboardEntry>[];
  var isLiveCloud = false;
  var isLoading = true;
  var isSubmitting = false;
  var showWeeklyOnly = false;
  String? feedbackMsg;
  var selectedCountry = await leaderboard.getSavedCountryCode();
  final savedName = await leaderboard.getSavedPlayerName();
  final nameController = TextEditingController(text: savedName);
  final prefs = await SharedPreferences.getInstance();
  final hiddenIds = (prefs.getStringList('bento_hidden_leaderboard_ids_v1') ?? []).toSet();

  if (!context.mounted) {
    nameController.dispose();
    return;
  }

  await showDialog<void>(
    context: context,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setDialogState) {
          if (isLoading) {
            isLoading = false;
            leaderboard.fetchTopScores(gameId: selectedGameId).then((res) {
              if (!ctx.mounted) return;
              setDialogState(() {
                entries = res.$1;
                isLiveCloud = res.$2;
              });
            });
          }

          final nonHidden = entries.where((e) => !hiddenIds.contains(e.id)).toList();
          final visibleEntries = filterEntriesByWindow(nonHidden, weeklyOnly: showWeeklyOnly);
          final submitScore = _bestScoreForGame(storage, selectedGameId, currentScore, initialGameId);
          final bg = isLight ? Colors.white : const Color(0xFF1A1D2B);
          final cardBg = isLight ? const Color(0xFFF1F5FB) : const Color(0xFF23273A);
          final titleColor = isLight ? const Color(0xFF1E2130) : Colors.white;
          final bodyColor = isLight ? const Color(0xFF4A4E69) : Colors.white70;
          final borderColor = isLight ? const Color(0xFFD5DDF0) : const Color(0xFF333954);
          final topEntry = visibleEntries.isNotEmpty ? visibleEntries.first : null;

          return SafeArea(
            child: Dialog(
              backgroundColor: bg,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: borderColor, width: 1.5),
              ),
              insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460, maxHeight: 620),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 10, 8),
                      child: Row(
                        children: [
                          const Text("🏆", style: TextStyle(fontSize: 20)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "Global Scoreboard",
                                  style: TextStyle(color: titleColor, fontSize: 16, fontWeight: FontWeight.w900),
                                ),
                                Text(
                                  isLiveCloud ? "🟢 Live Supabase Cloud" : "🟡 Cached & Local Standings",
                                  style: TextStyle(color: bodyColor, fontSize: 10, fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: Icon(Icons.close_rounded, color: bodyColor),
                            onPressed: () => Navigator.of(ctx).pop(),
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: borderColor),
                    // Per-Game Ranking Tabs (single Supabase table filtered by game_id)
                    SizedBox(
                      height: 40,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        children: LeaderboardService.supportedGames.map((g) {
                          final selected = g.$1 == selectedGameId;
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: GestureDetector(
                              onTap: () {
                                if (selected) return;
                                setDialogState(() {
                                  selectedGameId = g.$1;
                                  feedbackMsg = null;
                                  isLoading = true;
                                  entries = [];
                                });
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: selected ? const Color(0xFFFF0055) : cardBg,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: selected ? const Color(0xFFFF0055) : borderColor,
                                  ),
                                ),
                                child: Text(
                                  "${g.$3} ${g.$2}",
                                  style: TextStyle(
                                    color: selected ? Colors.white : titleColor,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 2, 14, 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: GestureDetector(
                              onTap: () => setDialogState(() => showWeeklyOnly = false),
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 5),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: !showWeeklyOnly
                                      ? (isLight ? const Color(0xFF1E2130) : const Color(0xFF06D6A0))
                                      : cardBg,
                                  borderRadius: BorderRadius.circular(9),
                                  border: Border.all(
                                    color: !showWeeklyOnly
                                        ? (isLight ? const Color(0xFF1E2130) : const Color(0xFF06D6A0))
                                        : borderColor,
                                  ),
                                ),
                                child: Text(
                                  'All Time',
                                  style: TextStyle(
                                    color: !showWeeklyOnly
                                        ? (isLight ? Colors.white : Colors.black)
                                        : bodyColor,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: GestureDetector(
                              onTap: () => setDialogState(() => showWeeklyOnly = true),
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 5),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: showWeeklyOnly
                                      ? (isLight ? const Color(0xFF1E2130) : const Color(0xFF06D6A0))
                                      : cardBg,
                                  borderRadius: BorderRadius.circular(9),
                                  border: Border.all(
                                    color: showWeeklyOnly
                                        ? (isLight ? const Color(0xFF1E2130) : const Color(0xFF06D6A0))
                                        : borderColor,
                                  ),
                                ),
                                child: Text(
                                  'This Week (7d)',
                                  style: TextStyle(
                                    color: showWeeklyOnly
                                        ? (isLight ? Colors.white : Colors.black)
                                        : bodyColor,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (topEntry != null)
                      Container(
                        margin: const EdgeInsets.fromLTRB(14, 4, 14, 6),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: isLight
                                ? [const Color(0xFFFFF4D6), const Color(0xFFFFE5B4)]
                                : [const Color(0xFF3A2A0A), const Color(0xFF281D0D)],
                          ),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFFFD166), width: 1.5),
                        ),
                        child: Row(
                          children: [
                            const Text("👑", style: TextStyle(fontSize: 26)),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    "${topEntry.countryFlag} ${topEntry.name} (${topEntry.countryCode})",
                                    style: TextStyle(color: titleColor, fontSize: 14, fontWeight: FontWeight.w900),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    "Top 1 since ${topEntry.formattedDate} • ${topEntry.daysAtTopOne()} day(s) at #1",
                                    style: TextStyle(color: bodyColor, fontSize: 10.5, fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              formatLeaderboardScore(topEntry.score),
                              style: TextStyle(
                                color: isLight ? const Color(0xFFB45309) : const Color(0xFFFFD166),
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                      ),
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: borderColor),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "Submit Your Best Score (${formatLeaderboardScore(submitScore)} pts)",
                            style: TextStyle(color: titleColor, fontSize: 11.5, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: SizedBox(
                                  height: 36,
                                  child: TextField(
                                    controller: nameController,
                                    maxLength: 18,
                                    style: TextStyle(color: titleColor, fontSize: 12),
                                    decoration: InputDecoration(
                                      counterText: '',
                                      hintText: 'Your name',
                                      hintStyle: TextStyle(color: bodyColor, fontSize: 12),
                                      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                      filled: true,
                                      fillColor: bg,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        borderSide: BorderSide(color: borderColor),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                height: 36,
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                decoration: BoxDecoration(
                                  color: bg,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: borderColor),
                                ),
                                child: DropdownButtonHideUnderline(
                                  child: DropdownButton<String>(
                                    value: LeaderboardService.supportedCountries.any((c) => c.$1 == selectedCountry)
                                        ? selectedCountry
                                        : 'SG',
                                    dropdownColor: bg,
                                    style: TextStyle(color: titleColor, fontSize: 12, fontWeight: FontWeight.w700),
                                    items: LeaderboardService.supportedCountries
                                        .map((c) => DropdownMenuItem<String>(
                                              value: c.$1,
                                              child: Text("${LeaderboardService.flagForCountry(c.$1)} ${c.$1}"),
                                            ))
                                        .toList(),
                                    onChanged: (val) {
                                      if (val != null) {
                                        setDialogState(() => selectedCountry = val);
                                      }
                                    },
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              SizedBox(
                                height: 36,
                                child: ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF06D6A0),
                                    foregroundColor: Colors.black,
                                    padding: const EdgeInsets.symmetric(horizontal: 12),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                  onPressed: isSubmitting
                                      ? null
                                      : () async {
                                          setDialogState(() {
                                            isSubmitting = true;
                                            feedbackMsg = null;
                                          });
                                          final res = await leaderboard.submitScore(
                                            name: nameController.text,
                                            countryCode: selectedCountry,
                                            score: submitScore,
                                            gridSize: gridSize,
                                            gameId: selectedGameId,
                                          );
                                          if (!ctx.mounted) return;
                                          setDialogState(() {
                                            isSubmitting = false;
                                            entries = res.$1;
                                            isLiveCloud = res.$2;
                                            feedbackMsg = res.$3 ??
                                                (res.$2 ? '✅ Submitted to Global Scoreboard!' : '✅ Saved locally (cloud sync pending)');
                                          });
                                        },
                                  child: Text(isSubmitting ? '...' : 'Submit', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900)),
                                ),
                              ),
                            ],
                          ),
                          if (feedbackMsg != null) ...[
                            const SizedBox(height: 5),
                            Text(feedbackMsg!, style: TextStyle(color: bodyColor, fontSize: 10.5, fontWeight: FontWeight.w700)),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Flexible(
                      child: visibleEntries.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
                              child: Text(
                                showWeeklyOnly
                                    ? "No scores posted in the last 7 days yet — submit yours to claim this week's #1 crown! 👑"
                                    : "No cloud scores yet for this game — submit your score to claim #1! 👑",
                                textAlign: TextAlign.center,
                                style: TextStyle(color: bodyColor, fontSize: 12.5, fontWeight: FontWeight.w700),
                              ),
                            )
                          : ListView.builder(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(14, 2, 14, 12),
                        itemCount: visibleEntries.length,
                        itemBuilder: (_, idx) {
                          final e = visibleEntries[idx];
                          final rankLabel = idx == 0 ? '🥇' : idx == 1 ? '🥈' : idx == 2 ? '🥉' : '#${idx + 1}';
                          return Container(
                            margin: const EdgeInsets.only(bottom: 5),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            decoration: BoxDecoration(
                              color: cardBg,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: idx == 0 ? const Color(0xFFFFD166) : borderColor),
                            ),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 28,
                                  child: Text(rankLabel, style: TextStyle(color: titleColor, fontSize: 12, fontWeight: FontWeight.w900)),
                                ),
                                Text(e.countryFlag, style: const TextStyle(fontSize: 15)),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(e.name, style: TextStyle(color: titleColor, fontSize: 12.5, fontWeight: FontWeight.w800)),
                                      Text(
                                        "${e.countryCode} • ${e.gridSize}×${e.gridSize} • ${e.formattedDate}",
                                        style: TextStyle(color: bodyColor, fontSize: 10),
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  formatLeaderboardScore(e.score),
                                  style: TextStyle(
                                    color: idx == 0
                                        ? (isLight ? const Color(0xFFB45309) : const Color(0xFFFFD166))
                                        : titleColor,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                IconButton(
                                  icon: Icon(Icons.flag_outlined, size: 15, color: bodyColor.withValues(alpha: 0.65)),
                                  tooltip: 'Report / Hide Player',
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                                  onPressed: () async {
                                    hiddenIds.add(e.id);
                                    await prefs.setStringList('bento_hidden_leaderboard_ids_v1', hiddenIds.toList());
                                    if (!ctx.mounted) return;
                                    setDialogState(() {
                                      feedbackMsg = 'Flagged & hidden "${e.name}" locally.';
                                    });
                                  },
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );

  nameController.dispose();
}
