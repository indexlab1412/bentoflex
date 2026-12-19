import 'package:flutter/material.dart';
import '../services/haptics_manager.dart';
import '../services/audio_manager.dart';
import '../services/storage_manager.dart';
import '../services/ad_service.dart';
import '../services/challenge_share_service.dart';
import '../services/leaderboard_service.dart';
import '../widgets/challenge_share_dialog.dart';
import '../widgets/global_scoreboard_dialog.dart';
import '../main.dart';
import 'bento_stretch_screen.dart';
import 'bridge_runner_screen.dart';
import 'spin_swap_screen.dart';
import 'bento_block_swap_screen.dart';
import 'settings_screen.dart';

class LevelSelectScreen extends StatefulWidget {
  const LevelSelectScreen({super.key});

  @override
  State<LevelSelectScreen> createState() => _LevelSelectScreenState();
}

class _LevelSelectScreenState extends State<LevelSelectScreen> with SingleTickerProviderStateMixin {
  final StorageManager _storage = StorageManager();
  final HapticsManager _haptics = HapticsManager();
  final AudioManager _audio = AudioManager();

  int _currentBottomNavIndex = 0;
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _audio.startBgm();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );

    final bool isTest = WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (!isTest) {
      _pulseController.repeat(reverse: true);
    }

    _pulseAnimation = Tween<double>(begin: 1.0, end: 1.04).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  void _toggleTheme() {
    _haptics.tickNudge();
    final newTheme = !_storage.isLightTheme;
    _storage.setLightTheme(newTheme);
    appThemeNotifier.value = newTheme;
    setState(() {});
  }

  Future<void> _pushScreenWithPausedPulse(Widget screen) async {
    _pulseController.stop();
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => screen),
    );
    if (!mounted) return;
    final bool isTest = WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (!isTest) {
      _pulseController.repeat(reverse: true);
    }
    setState(() {});
  }

  Future<void> _recordModeDiscovery(String modeId) async {
    final isNew = await _storage.markModeTried(modeId);
    if (isNew && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            '✨ New Mode Tried! +50 Chef EXP (${_storage.modesTriedCount}/6)',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          backgroundColor: const Color(0xFF06D6A0),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  void _openBentoStretch(BentoMode mode) {
    _haptics.tickNudge();
    _audio.playClick();
    final modeId = mode == BentoMode.daily
        ? 'bento_daily'
        : mode == BentoMode.quest
            ? 'bento_quest'
            : 'bento_endless';
    _recordModeDiscovery(modeId);
    _pushScreenWithPausedPulse(BentoStretchScreen(initialMode: mode));
  }

  void _openBridgeRunner() {
    _haptics.tickNudge();
    _audio.playClick();
    _recordModeDiscovery('bridge_runner');
    _pushScreenWithPausedPulse(const BridgeRunnerScreen());
  }

  void _openSpinSwap() {
    _haptics.tickNudge();
    _audio.playClick();
    _recordModeDiscovery('spin_swap');
    _pushScreenWithPausedPulse(const SpinSwapScreen());
  }

  void _openMacroBlockSwap() {
    _haptics.tickNudge();
    _audio.playClick();
    _recordModeDiscovery('macro_swap');
    _pushScreenWithPausedPulse(const BentoBlockSwapScreen());
  }

  Future<void> _handleInstallPwaTap(bool isLight) async {
    _haptics.tickNudge();
    _audio.playClick();
    final shareService = ChallengeShareService();
    if (shareService.canInstallPwa) {
      final accepted = await shareService.promptInstallPwa();
      if (accepted) {
        final awarded = await _storage.claimPwaInstallBonus();
        if (!mounted) return;
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text(
              awarded
                  ? '📲 Installed! +100 Chef EXP & +1 Streak Shield unlocked!'
                  : '📲 BentoFlex added to your Home Screen!',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            backgroundColor: const Color(0xFF06D6A0),
          ),
        );
      }
      return;
    }

    if (!mounted) return;
    final bg = isLight ? Colors.white : const Color(0xFF1A1D2B);
    final titleColor = isLight ? const Color(0xFF1E2130) : Colors.white;
    final bodyColor = isLight ? const Color(0xFF4A4E69) : Colors.white70;
    final borderColor = isLight ? const Color(0xFFD5DDF0) : const Color(0xFF333954);
    await showDialog<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: AlertDialog(
          backgroundColor: bg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: borderColor),
          ),
          title: Text('Add BentoFlex to Home Screen', style: TextStyle(color: titleColor, fontWeight: FontWeight.w900, fontSize: 16)),
          content: Text(
            '• iPhone / Safari: Tap Share (□↑) → "Add to Home Screen"\n'
            '• Android / Chrome: Tap Menu (⋮) → "Install app"\n\n'
            'Instant launch, fullscreen play & offline support!',
            style: TextStyle(color: bodyColor, fontSize: 12.5, height: 1.45, fontWeight: FontWeight.w600),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text('Got it', style: TextStyle(color: titleColor, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }

  void _launchIncomingChallenge(FriendChallenge challenge) {
    ChallengeShareService().dismissIncomingChallenge();
    switch (challenge.gameId) {
      case LeaderboardService.gameSpinSwap:
        _openSpinSwap();
        break;
      case LeaderboardService.gameMacroSwap:
        _openMacroBlockSwap();
        break;
      case LeaderboardService.gameBridgeRunner:
        _openBridgeRunner();
        break;
      case LeaderboardService.gameClassicBento:
      default:
        _openBentoStretch(BentoMode.daily);
        break;
    }
    setState(() {});
  }

  Widget _buildIncomingChallengeBanner(FriendChallenge challenge, bool isLight, Color cardBg, Color textColor, Color subTextColor) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isLight
              ? [const Color(0xFFFFF4D6), const Color(0xFFFFE5B4)]
              : [const Color(0xFF3A2510), const Color(0xFF28191D)],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFFB703), width: 1.5),
      ),
      child: Row(
        children: [
          Text(challenge.gameEmoji, style: const TextStyle(fontSize: 24)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Friend Challenge · ${challenge.gameLabel}',
                  style: TextStyle(color: textColor, fontSize: 12.5, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 2),
                Text(
                  'Beat ${challenge.challengerName}\'s ${ChallengeShareService.formatScoreWithCommas(challenge.targetScore)} pts!',
                  style: TextStyle(color: subTextColor, fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFF0055),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => _launchIncomingChallenge(challenge),
            child: const Text('Play', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900)),
          ),
          IconButton(
            icon: Icon(Icons.close_rounded, size: 18, color: subTextColor),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            tooltip: 'Dismiss',
            onPressed: () {
              ChallengeShareService().dismissIncomingChallenge();
              setState(() {});
            },
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActionStrip(bool isLight, Color cardBg, Color cardBorder, Color textColor, Color subTextColor) {
    final level = _storage.chefLevel;
    final expProgress = (_storage.expIntoCurrentLevel / _storage.expForNextLevel).clamp(0.0, 1.0);
    final modesTried = _storage.modesTriedCount;
    final shields = _storage.streakShields;

    Widget actionPill({
      required String emoji,
      required String label,
      required VoidCallback onTap,
      Color? accentBorder,
    }) {
      return Expanded(
        child: Material(
          color: cardBg,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: accentBorder ?? cardBorder),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(emoji, style: const TextStyle(fontSize: 14)),
                    const SizedBox(width: 5),
                    Text(
                      label,
                      style: TextStyle(color: textColor, fontSize: 11, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        children: [
          Row(
            children: [
              actionPill(
                emoji: '📲',
                label: 'Install App',
                accentBorder: const Color(0xFF06D6A0).withValues(alpha: 0.55),
                onTap: () => _handleInstallPwaTap(isLight),
              ),
              const SizedBox(width: 8),
              actionPill(
                emoji: '📣',
                label: 'Jio Friends',
                accentBorder: const Color(0xFFFF0055).withValues(alpha: 0.55),
                onTap: () {
                  _haptics.tickNudge();
                  _audio.playClick();
                  showChallengeShareDialog(context);
                },
              ),
              const SizedBox(width: 8),
              actionPill(
                emoji: '🗓️',
                label: 'Daily Bento',
                accentBorder: const Color(0xFFFFB703).withValues(alpha: 0.55),
                onTap: () => _openBentoStretch(BentoMode.daily),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: cardBorder),
            ),
            child: Row(
              children: [
                Text(
                  'Chef Lv $level',
                  style: TextStyle(color: textColor, fontSize: 11.5, fontWeight: FontWeight.w900),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: expProgress,
                      minHeight: 7,
                      backgroundColor: isLight ? const Color(0xFFE5EAF4) : const Color(0xFF282D42),
                      valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF06D6A0)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '$modesTried/6 Modes',
                  style: TextStyle(color: subTextColor, fontSize: 10.5, fontWeight: FontWeight.w800),
                ),
                const SizedBox(width: 8),
                Tooltip(
                  message: 'Matcha Streak Shields protect your daily streak if you miss 1 day',
                  child: Text(
                    '🛡️ $shields',
                    style: TextStyle(
                      color: isLight ? const Color(0xFF047857) : const Color(0xFF06D6A0),
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _openSettingsModal(bool isLight) {
    _haptics.tickNudge();
    _audio.playClick();
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const SettingsScreen(isStandalone: true)),
    ).then((_) => setState(() {}));
  }

  void _showResetConfirmDialog(BuildContext parentCtx, bool isLight) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isLight ? Colors.white : const Color(0xFF1E2130),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          "Reset All Progress?",
          style: TextStyle(
            color: isLight ? const Color(0xFF1E2235) : Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Text(
          "This will reset your high scores, daily streak, and quest stage to defaults.",
          style: TextStyle(color: isLight ? Colors.black54 : Colors.white70, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text("Cancel"),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () async {
              Navigator.of(ctx).pop();
              Navigator.of(parentCtx).pop();
              await _storage.resetProgress();
              _haptics.tickNudge();
              setState(() {});
            },
            child: const Text("Reset", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLight = _storage.isLightTheme;
    final highScore = _storage.getStretchBlocksHighScore();
    final spinSwapBest = _storage.getSpinSwapHighScore();
    final spinSwapStage = _storage.getSpinSwapFixedStage();
    final macroSwapBest = _storage.getMacroSwapHighScore();
    final bridgeRunnerBest = _storage.getBridgeRunnerHighScore();
    final bridgeRunnerStage = _storage.getBridgeRunnerBestStage();
    final streak = _storage.getDailyStreak();
    final questStage = _storage.getQuestStageUnlocked();

    // Theme Palette
    final bgColor = isLight ? const Color(0xFFF4F6FB) : const Color(0xFF13151F);
    final cardBg = isLight ? Colors.white : const Color(0xFF1C1F2E);
    final cardBorder = isLight ? const Color(0xFFE5E9F2) : const Color(0xFF2C314A);
    final textColor = isLight ? const Color(0xFF1B1E2E) : Colors.white;
    final subTextColor = isLight ? const Color(0xFF6B728E) : Colors.white60;

    return Scaffold(
      backgroundColor: bgColor,
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const AdMobBannerWidget(),
          BottomNavigationBar(
            currentIndex: AdService.kEnableAdMobMonetization
                ? _currentBottomNavIndex
                : _currentBottomNavIndex.clamp(0, 1),
            backgroundColor: isLight ? Colors.white : const Color(0xFF181B28),
            selectedItemColor: const Color(0xFFFF0055),
            unselectedItemColor: isLight ? const Color(0xFF757C97) : Colors.white54,
            selectedLabelStyle: const TextStyle(fontWeight: FontWeight.w900, fontSize: 11),
            unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 10),
            onTap: (idx) {
              _haptics.tickNudge();
              if (AdService.kEnableAdMobMonetization && idx == 2) {
                AdService().showRemoveAdsDialog(context).then((_) => setState(() {}));
              } else {
                setState(() => _currentBottomNavIndex = idx);
              }
            },
            items: [
              const BottomNavigationBarItem(
                icon: Text("🍱", style: TextStyle(fontSize: 18)),
                label: "Play Hub",
              ),
              const BottomNavigationBarItem(
                icon: Text("🎯", style: TextStyle(fontSize: 18)),
                label: "Obstacles & Settings",
              ),
              if (AdService.kEnableAdMobMonetization)
                const BottomNavigationBarItem(
                  icon: Text("👑", style: TextStyle(fontSize: 18)),
                  label: "VIP No-Ads",
                ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: _currentBottomNavIndex == 1
            ? const SettingsScreen(isStandalone: false)
            : Column(
                children: [
                  // TOP HUD / STATUS BAR (POPULAR MOBILE GAME STYLE)
                  _buildTopHudBar(isLight, highScore, streak, questStage),

                  // MAIN SCROLLABLE CONTENT
                  Expanded(
                    child: ListView(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                      children: [
                        if (ChallengeShareService().getActiveIncomingChallenge() != null)
                          _buildIncomingChallengeBanner(
                            ChallengeShareService().getActiveIncomingChallenge()!,
                            isLight,
                            cardBg,
                            textColor,
                            subTextColor,
                          ),

                        // Quick Stat Badges Bar
                        Container(
                          margin: const EdgeInsets.only(bottom: 14),
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                          decoration: BoxDecoration(
                            color: cardBg,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: cardBorder),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              Expanded(child: FittedBox(fit: BoxFit.scaleDown, child: _buildStatItem("HIGH SCORE", "$highScore", const Color(0xFFFFD166), "⚡", isLight))),
                              _buildStatDivider(isLight),
                              Expanded(child: FittedBox(fit: BoxFit.scaleDown, child: _buildStatItem("SUSHI SWAP", "$spinSwapBest", const Color(0xFF00B4D8), "🍣", isLight))),
                              _buildStatDivider(isLight),
                              Expanded(child: FittedBox(fit: BoxFit.scaleDown, child: _buildStatItem("MAZE RUNNER", "$bridgeRunnerBest", const Color(0xFF9D4EDD), "🏃", isLight))),
                              _buildStatDivider(isLight),
                              Expanded(child: FittedBox(fit: BoxFit.scaleDown, child: _buildStatItem("DAILY STREAK", "${streak}d", const Color(0xFFFF0055), "🔥", isLight))),
                            ],
                          ),
                        ),

                        // Explicit Global Scoreboard Banner (discoverable at a glance)
                        GestureDetector(
                          onTap: () {
                            _audio.playClick();
                            _haptics.tickNudge();
                            showGlobalScoreboardDialog(context);
                          },
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 14),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            decoration: BoxDecoration(
                              color: cardBg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: const Color(0xFFFFB703).withValues(alpha: 0.65)),
                            ),
                            child: Row(
                              children: [
                                const Text("🏆", style: TextStyle(fontSize: 20)),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        "Global Scoreboard & Rankings",
                                        style: TextStyle(color: textColor, fontSize: 13, fontWeight: FontWeight.w900),
                                      ),
                                      Text(
                                        "View top players & submit scores for every game",
                                        style: TextStyle(color: subTextColor, fontSize: 10.5, fontWeight: FontWeight.w600),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(Icons.chevron_right_rounded, color: subTextColor),
                              ],
                            ),
                          ),
                        ),

                        // HERO FEATURED BANNER ("BLOCK BLAST" / "ROYAL MATCH" SIGNATURE PLAY CARD)
                        _buildHeroArcadeCard(isLight, highScore),

                        const SizedBox(height: 14),

                        // CO-FLAGSHIP HERO CARD: SUSHI SPIN & SWAP
                        _buildSushiSwapHeroCard(isLight, spinSwapBest, spinSwapStage),

                        const SizedBox(height: 12),

                        // Jio-Kaki-inspired Quick Action Strip + Chef EXP / Mode Discovery Bar
                        _buildQuickActionStrip(isLight, cardBg, cardBorder, textColor, subTextColor),

                        const SizedBox(height: 14),

                        // 3RD MAIN GAME HERO CARD: MAZE BRIDGE RUNNER
                        _buildMazeRunnerHeroCard(isLight, bridgeRunnerBest, bridgeRunnerStage),

                        const SizedBox(height: 20),

                        // GAME MODES SECTION HEADER
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              "GAME MODES",
                              style: TextStyle(
                                color: isLight ? const Color(0xFF3B4058) : const Color(0xFFFF70A6),
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.2,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: isLight ? const Color(0xFFE9ECF6) : const Color(0xFF23283E),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                "BentoFlex v1.0",
                                style: TextStyle(
                                  color: subTextColor,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 10),

                        // 2x2 OR STACKED POPULAR GAME MODE TILES
                        _buildModeTile(
                          isLight: isLight,
                          title: "Classic Endless",
                          badge: "🔥 INFINITE ARCADE",
                          badgeColor: const Color(0xFFFF0055),
                          subtitle: "Infinite shape-shifting puzzle with combo multiplier streaks & rival chef attacks!",
                          icon: "🍱",
                          gradient: const [Color(0xFFFF0055), Color(0xFFFF5D8F)],
                          onTap: () => _openBentoStretch(BentoMode.endless),
                          stat: "Best: $highScore",
                        ),

                        const SizedBox(height: 12),

                        _buildModeTile(
                          isLight: isLight,
                          title: "Daily Bento Journey",
                          badge: streak > 0 ? "🔥 $streak DAY STREAK" : "🌟 DAILY PUZZLE",
                          badgeColor: const Color(0xFFFF9E00),
                          subtitle: "Handcrafted daily recipe! Complete today's board to boost your consecutive streak.",
                          icon: "📅",
                          gradient: const [Color(0xFFFF8500), Color(0xFFFFB703)],
                          onTap: () => _openBentoStretch(BentoMode.daily),
                          stat: "Streak: $streak Days",
                        ),

                        const SizedBox(height: 12),

                        _buildModeTile(
                          isLight: isLight,
                          title: "Stage Quest Adventure",
                          badge: "🏆 STAGE $questStage",
                          badgeColor: const Color(0xFF06D6A0),
                          subtitle: "Tactical puzzle progression with destructible Wasabi rocks and hidden gems!",
                          icon: "💎",
                          gradient: const [Color(0xFF06D6A0), Color(0xFF118AB2)],
                          onTap: () => _openBentoStretch(BentoMode.quest),
                          stat: "Unlocked: Stage $questStage",
                        ),

                        const SizedBox(height: 12),

                        _buildModeTile(
                          isLight: isLight,
                          title: "Maze Bridge Runner",
                          badge: "∞ ENDLESS & STAGES",
                          badgeColor: const Color(0xFF7B2CBF),
                          subtitle: "Endless Sprint through hazardous chasms! Build bridges & clear 3×3 In-Route Sushi Grids.",
                          icon: "🏃",
                          gradient: const [Color(0xFF7B2CBF), Color(0xFF9D4EDD)],
                          onTap: _openBridgeRunner,
                          stat: "Best: $bridgeRunnerBest",
                        ),

                        const SizedBox(height: 12),

                        _buildModeTile(
                          isLight: isLight,
                          title: "Sushi Spin & Swap",
                          badge: "∞ ENDLESS & FIXED",
                          badgeColor: const Color(0xFF00B4D8),
                          subtitle: "Endless Torque Fever! Swap blocks or spin 2×2 Lazy Susans for chain reactions.",
                          icon: "🍣",
                          gradient: const [Color(0xFF00B4D8), Color(0xFF06D6A0)],
                          onTap: _openSpinSwap,
                          stat: "Best: $spinSwapBest",
                        ),

                        const SizedBox(height: 12),

                        _buildModeTile(
                          isLight: isLight,
                          title: "Bento Block Swap",
                          badge: "🍱 1×4 & 3×3 MACRO",
                          badgeColor: const Color(0xFF7B2CBF),
                          subtitle: "Swap & rotate intact 1×4, 2×3, and 3×3 Bento blocks to trigger color chain reactions!",
                          icon: "🧊",
                          gradient: const [Color(0xFF7B2CBF), Color(0xFFFF0055)],
                          onTap: _openMacroBlockSwap,
                          stat: "Best: $macroSwapBest",
                        ),

                        const SizedBox(height: 22),

                        // POWER-UP & CHEF MECHANICS ACCORDION / TIPS CARD
                        _buildProTipsCard(isLight, cardBg, cardBorder, textColor, subTextColor),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  // TOP HUD (HEADER)
  Widget _buildTopHudBar(bool isLight, int highScore, int streak, int questStage) {
    final barBg = isLight ? Colors.white : const Color(0xFF181B28);
    final borderCol = isLight ? const Color(0xFFE8ECF5) : const Color(0xFF24293D);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: barBg,
        border: Border(bottom: BorderSide(color: borderCol, width: 1.2)),
        boxShadow: isLight
            ? [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 10, offset: const Offset(0, 2))]
            : [],
      ),
      child: Row(
        children: [
          // Player Avatar Badge (uses BentoFlex app icon)
          Container(
            padding: const EdgeInsets.all(2),
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [Color(0xFFFF0055), Color(0xFFFF9E00)]),
              shape: BoxShape.circle,
            ),
            child: ClipOval(
              child: Image.asset(
                'assets/icon/bentoflex_icon.png',
                width: 32,
                height: 32,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => CircleAvatar(
                  radius: 16,
                  backgroundColor: isLight ? Colors.white : const Color(0xFF13151F),
                  child: const Text("🍱", style: TextStyle(fontSize: 15)),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),

          // Title & Level (scales down gracefully on narrow widths / large font settings)
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        "BENTOFLEX",
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.6,
                          color: isLight ? const Color(0xFFFF0055) : const Color(0xFFFF4D6D),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFF0055).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          "PRO",
                          style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: Color(0xFFFF0055)),
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  "Shape • Stretch • Pack",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: isLight ? const Color(0xFF757C97) : Colors.white60,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),

          // High Score & Global Scoreboard Pill
          GestureDetector(
            onTap: () {
              _audio.playClick();
              _haptics.tickNudge();
              showGlobalScoreboardDialog(context);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: isLight ? const Color(0xFFFFF7E6) : const Color(0xFF2A2318),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFFB703).withValues(alpha: 0.7)),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text("🏆", style: TextStyle(fontSize: 11)),
                  SizedBox(width: 3),
                  Text(
                    "Rankings",
                    style: TextStyle(
                      color: Color(0xFFD48B00),
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
          ),

          if (AdService.kEnableAdMobMonetization) ...[
            const SizedBox(width: 4),

            // VIP No-Ads Button
            GestureDetector(
              onTap: () async {
                _haptics.tickNudge();
                await AdService().showRemoveAdsDialog(context);
                setState(() {});
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFFD166), Color(0xFFFF9E00)],
                  ),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(color: const Color(0xFFFF9E00).withValues(alpha: 0.3), blurRadius: 4),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text("👑", style: TextStyle(fontSize: 10.5)),
                    const SizedBox(width: 3),
                    Text(
                      _storage.isAdsRemoved ? "VIP" : "NO ADS",
                      style: const TextStyle(
                        color: Colors.black,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],

          const SizedBox(width: 2),

          // Theme Toggle Button (Instant ☀️ / 🌙)
          IconButton(
            icon: Icon(
              isLight ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
              color: isLight ? const Color(0xFF4A4E69) : const Color(0xFFFFD166),
              size: 19,
            ),
            tooltip: isLight ? "Switch to Dark Mode" : "Switch to Light Mode",
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            onPressed: _toggleTheme,
          ),

          // Settings Cog Button
          IconButton(
            icon: Icon(
              Icons.settings_rounded,
              color: isLight ? const Color(0xFF4A4E69) : Colors.white70,
              size: 19,
            ),
            tooltip: "Settings",
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            onPressed: () => _openSettingsModal(isLight),
          ),
        ],
      ),
    );
  }

  Widget _buildStatItem(String label, String value, Color color, String icon, bool isLight) {
    return Column(
      children: [
        Text(
          "$icon $label",
          style: TextStyle(
            color: isLight ? const Color(0xFF6B728E) : Colors.white38,
            fontSize: 9,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w900),
        ),
      ],
    );
  }

  Widget _buildStatDivider(bool isLight) {
    return Container(
      width: 1,
      height: 22,
      color: isLight ? const Color(0xFFE5E9F2) : const Color(0xFF2C314A),
    );
  }

  // HERO CARD (THE "BLOCK BLAST" POPULAR STYLE PLAY HERO)
  Widget _buildHeroArcadeCard(bool isLight, int highScore) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          colors: [Color(0xFFFF0844), Color(0xFFFF4E50)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFFF0844).withValues(alpha: 0.35),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Stack(
        children: [
          // Background decorative candy shapes (avoid Opacity saveLayer)
          Positioned(
            right: -15,
            top: -15,
            child: Text(
              "🍱",
              style: TextStyle(fontSize: 120, color: Colors.white.withValues(alpha: 0.16)),
            ),
          ),
          Positioned(
            right: 40,
            bottom: -10,
            child: Text(
              "⚡",
              style: TextStyle(fontSize: 80, color: Colors.white.withValues(alpha: 0.18)),
            ),
          ),

          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Badge
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.24),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text("⭐", style: TextStyle(fontSize: 10)),
                          SizedBox(width: 4),
                          Text(
                            "FLAGSHIP ARCADE",
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      "BEST: $highScore PTS",
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 12),

                // Hero Title
                const Text(
                  "Bento Stretch Arcade",
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.5,
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  "Shape-Shifting Block Puzzle & Color Alchemy",
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),

                const SizedBox(height: 16),

                // Feature Tags Row
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _buildHeroChip("⚡ 5X Combos"),
                    _buildHeroChip("🧪 Alchemy Bombs"),
                    _buildHeroChip("📥 Hold Slot"),
                    _buildHeroChip("🍵 Matcha Cleanse"),
                  ],
                ),

                const SizedBox(height: 18),

                // Pulsing Big Juicy Hero Play Button
                RepaintBoundary(
                  child: ScaleTransition(
                    scale: _pulseAnimation,
                    child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFFFF0844),
                      minimumSize: const Size.fromHeight(50),
                      elevation: 4,
                      shadowColor: Colors.black38,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    onPressed: () => _openBentoStretch(BentoMode.endless),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.play_arrow_rounded, size: 28),
                        SizedBox(width: 6),
                        Text(
                          "TAP TO PLAY NOW",
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeroChip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  // CO-FLAGSHIP HERO CARD: SUSHI SPIN & SWAP
  Widget _buildSushiSwapHeroCard(bool isLight, int spinSwapBest, int spinSwapStage) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          colors: [Color(0xFF0077B6), Color(0xFF00B4D8), Color(0xFF06D6A0)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF00B4D8).withValues(alpha: 0.34),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -14,
            top: -12,
            child: Text(
              "🍣",
              style: TextStyle(fontSize: 112, color: Colors.white.withValues(alpha: 0.16)),
            ),
          ),
          Positioned(
            right: 44,
            bottom: -10,
            child: Text(
              "⟳",
              style: TextStyle(fontSize: 78, color: Colors.white.withValues(alpha: 0.16)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.24),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text("🍣", style: TextStyle(fontSize: 10)),
                          SizedBox(width: 4),
                          Text(
                            "MAIN GAMEPLAY • SWAP",
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: Text(
                        "BEST: $spinSwapBest • STG $spinSwapStage",
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  "Sushi Spin & Swap",
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 25,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.4,
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  "Directional Maki Match-3, 2×2 Rotors & Torque Waves",
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _buildHeroChip("⟳ 2×2 Lazy Susan"),
                    _buildHeroChip("⭐ 2× Gold Bonus"),
                    _buildHeroChip("🌶️ Chili Bombs"),
                    _buildHeroChip("🧊 Frozen Glaze"),
                  ],
                ),
                const SizedBox(height: 16),
                RepaintBoundary(
                  child: ScaleTransition(
                    scale: _pulseAnimation,
                    child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF0077B6),
                      minimumSize: const Size.fromHeight(48),
                      elevation: 4,
                      shadowColor: Colors.black38,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    onPressed: _openSpinSwap,
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.play_arrow_rounded, size: 28),
                        SizedBox(width: 6),
                        Text(
                          "PLAY SUSHI SWAP",
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // 3RD MAIN GAME HERO CARD: MAZE BRIDGE RUNNER
  Widget _buildMazeRunnerHeroCard(bool isLight, int bestScore, int bestStage) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          colors: [Color(0xFF5A189A), Color(0xFF7B2CBF), Color(0xFFFF9E00)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF7B2CBF).withValues(alpha: 0.34),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -12,
            top: -12,
            child: Text(
              "🏃",
              style: TextStyle(fontSize: 108, color: Colors.white.withValues(alpha: 0.16)),
            ),
          ),
          Positioned(
            right: 44,
            bottom: -10,
            child: Text(
              "🍣",
              style: TextStyle(fontSize: 72, color: Colors.white.withValues(alpha: 0.16)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.24),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text("🏃", style: TextStyle(fontSize: 10)),
                          SizedBox(width: 4),
                          Text(
                            "3RD MAIN GAME • RUNNER",
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: Text(
                        "BEST: $bestScore • MAZE $bestStage",
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  "Maze Bridge Runner",
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 25,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.4,
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  "Endless Sprint, Bridge Engineering & In-Route Sushi Grids",
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _buildHeroChip("∞ Endless Sprint"),
                    _buildHeroChip("🍣 3×3 Clear Grids"),
                    _buildHeroChip("🍵 Matcha Freeze"),
                    _buildHeroChip("⭐ Big Chasm"),
                  ],
                ),
                const SizedBox(height: 16),
                RepaintBoundary(
                  child: ScaleTransition(
                    scale: _pulseAnimation,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF5A189A),
                        minimumSize: const Size.fromHeight(48),
                        elevation: 4,
                        shadowColor: Colors.black38,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      onPressed: _openBridgeRunner,
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.play_arrow_rounded, size: 28),
                          SizedBox(width: 6),
                          Text(
                            "PLAY MAZE RUNNER",
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // GAME MODE CARD (MODERN POPULAR MOBILE CARD)
  Widget _buildModeTile({
    required bool isLight,
    required String title,
    required String badge,
    required Color badgeColor,
    required String subtitle,
    required String icon,
    required List<Color> gradient,
    required VoidCallback onTap,
    required String stat,
  }) {
    final cardBg = isLight ? Colors.white : const Color(0xFF1C1F2E);
    final borderCol = isLight ? const Color(0xFFE5E9F2) : const Color(0xFF2C314A);
    final textCol = isLight ? const Color(0xFF1B1E2E) : Colors.white;
    final subTextCol = isLight ? const Color(0xFF6B728E) : Colors.white60;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: borderCol, width: 1.2),
          boxShadow: isLight
              ? [BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 10, offset: const Offset(0, 3))]
              : [BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 8, offset: const Offset(0, 2))],
        ),
        child: Row(
          children: [
            // Left gradient icon circle
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: gradient, begin: Alignment.topLeft, end: Alignment.bottomRight),
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(color: gradient.first.withValues(alpha: 0.3), blurRadius: 8, offset: const Offset(0, 3)),
                ],
              ),
              child: Center(
                child: Text(icon, style: const TextStyle(fontSize: 26)),
              ),
            ),
            const SizedBox(width: 14),

            // Middle title & info
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: badgeColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          badge,
                          style: TextStyle(
                            color: badgeColor,
                            fontSize: 9,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        stat,
                        style: TextStyle(
                          color: subTextCol,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    title,
                    style: TextStyle(
                      color: textCol,
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: subTextCol,
                      fontSize: 11,
                      height: 1.25,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),

            const SizedBox(width: 8),
            Icon(Icons.arrow_forward_ios_rounded, size: 14, color: subTextCol),
          ],
        ),
      ),
    );
  }

  // TIPS & GAME RULES ACCORDION
  Widget _buildProTipsCard(
    bool isLight,
    Color cardBg,
    Color cardBorder,
    Color textColor,
    Color subTextColor,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: cardBorder, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text("💡", style: TextStyle(fontSize: 18)),
              const SizedBox(width: 8),
              Text(
                "CHEF'S PRO SECRETS",
                style: TextStyle(
                  color: isLight ? const Color(0xFF3B4058) : const Color(0xFFFFD166),
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.8,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildTipRow(
            "📐",
            "Shape-Shifting Blocks",
            "Blocks preserve area! A 6-block piece stretches into 1×6, 2×3, 3×2, or 6×1 using Wider/Taller or rotation.",
            textColor,
            subTextColor,
          ),
          const Divider(height: 16),
          _buildTipRow(
            "💥",
            "Alchemy Cross-Blast (Bomb)",
            "Fuse 4 different colors into pieces of the SAME area to forge a Cross-Blast bomb that clears laser crosshairs!",
            textColor,
            subTextColor,
          ),
          const Divider(height: 16),
          _buildTipRow(
            "📥",
            "Hold & Reserve Slot",
            "Store any piece into the HOLD slot for 100 pts. Drag other pieces onto the hold piece to fuse colors directly!",
            textColor,
            subTextColor,
          ),
        ],
      ),
    );
  }

  Widget _buildTipRow(
    String emoji,
    String title,
    String desc,
    Color textColor,
    Color subTextColor,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(emoji, style: const TextStyle(fontSize: 16)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: textColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                desc,
                style: TextStyle(
                  color: subTextColor,
                  fontSize: 11,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
