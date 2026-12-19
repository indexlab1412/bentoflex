import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../main.dart';
import '../services/ad_service.dart';
import '../services/audio_manager.dart';
import '../services/cloud_sync_service.dart';
import '../services/haptics_manager.dart';
import '../services/promo_config_service.dart';
import '../services/storage_manager.dart';

class _ObstacleSpec {
  final String id;
  final String icon;
  final String title;
  final String tag;
  final Color tagColor;
  final String Function(StorageManager storage) description;
  final bool Function(StorageManager storage) getter;
  final Future<void> Function(StorageManager storage, bool val) setter;
  final List<ObstacleGameFilter> modes;
  final bool hasTimerSelector;

  const _ObstacleSpec({
    required this.id,
    required this.icon,
    required this.title,
    required this.tag,
    required this.tagColor,
    required this.description,
    required this.getter,
    required this.setter,
    required this.modes,
    this.hasTimerSelector = false,
  });

  bool matches(ObstacleGameFilter filter) {
    if (filter == ObstacleGameFilter.all) return true;
    return modes.contains(filter);
  }
}

class SettingsScreen extends StatefulWidget {
  final bool isStandalone;
  final ObstacleGameFilter initialObstacleFilter;

  const SettingsScreen({
    super.key,
    this.isStandalone = true,
    this.initialObstacleFilter = ObstacleGameFilter.all,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final StorageManager _storage = StorageManager();
  final AudioManager _audio = AudioManager();
  final HapticsManager _haptics = HapticsManager();
  final AdService _adService = AdService();
  final CloudSyncService _cloudSync = CloudSyncService();
  final PromoConfigService _promoConfig = PromoConfigService();

  late ObstacleGameFilter _selectedFilter;
  String? _syncCode;
  bool _revealSyncCode = false;

  static final List<_ObstacleSpec> _obstacles = [
    // Shared across all 3 gameplay families
    _ObstacleSpec(
      id: 'mirror',
      icon: '🪞',
      title: 'Mirror Rotation Link',
      tag: 'MIRROR TWIN',
      tagColor: const Color(0xFF00B4D8),
      description: (_) =>
          'Rotating a mirror-linked block automatically rotates its symmetric twin across the board.',
      getter: (s) => s.enableMirrorRotation,
      setter: (s, v) => s.setEnableMirrorRotation(v),
      modes: const [
        ObstacleGameFilter.classicBento,
        ObstacleGameFilter.spinSwap,
        ObstacleGameFilter.mazeRunner,
      ],
    ),
    _ObstacleSpec(
      id: 'group',
      icon: '⚙️',
      title: 'Group Cluster Rotation',
      tag: 'CHAIN GEAR',
      tagColor: const Color(0xFF7B2CBF),
      description: (_) =>
          'Rotating a gear-marked block rotates the entire group of adjacent blocks around it.',
      getter: (s) => s.enableGroupRotation,
      setter: (s, v) => s.setEnableGroupRotation(v),
      modes: const [
        ObstacleGameFilter.classicBento,
        ObstacleGameFilter.spinSwap,
        ObstacleGameFilter.mazeRunner,
      ],
    ),
    // Shared across Classic Bento + Spin & Swap / Block Swap
    _ObstacleSpec(
      id: 'glaze',
      icon: '🧊',
      title: 'Frozen Soy Glaze',
      tag: '2-HIT ARMOR',
      tagColor: const Color(0xFF4DA3FF),
      description: (_) =>
          'Coats blocks in ice across Classic Bento & Swap modes. 1st clear cracks ice; 2nd removes it.',
      getter: (s) => s.enableFrozenGlaze,
      setter: (s, v) => s.setEnableFrozenGlaze(v),
      modes: const [
        ObstacleGameFilter.classicBento,
        ObstacleGameFilter.spinSwap,
      ],
    ),
    _ObstacleSpec(
      id: 'chili',
      icon: '🌶️',
      title: 'Spicy Chili Bomb',
      tag: '5-MOVE FUSE',
      tagColor: const Color(0xFFFF8500),
      description: (_) =>
          'Spawns a ticking fuse! Clear it before 0 to defuse (+200 PTS) or it detonates nearby blocks.',
      getter: (s) => s.enableChiliBomb,
      setter: (s, v) => s.setEnableChiliBomb(v),
      modes: const [
        ObstacleGameFilter.classicBento,
        ObstacleGameFilter.spinSwap,
      ],
    ),
    _ObstacleSpec(
      id: 'blackout',
      icon: '🔦',
      title: 'Quadrant Blackout',
      tag: 'ROTATING SWEEP • +5% PTS',
      tagColor: const Color(0xFF3A86FF),
      description: (_) =>
          'A 7s clockwise spotlight lights half the board—then lifts ALL blackouts for an 8s 2× Points Surge!',
      getter: (s) => s.enableQuadrantBlackout,
      setter: (s, v) => s.setEnableQuadrantBlackout(v),
      modes: const [
        ObstacleGameFilter.classicBento,
        ObstacleGameFilter.spinSwap,
      ],
    ),
    // Classic Bento exclusives
    _ObstacleSpec(
      id: 'timer',
      icon: '⏱️',
      title: 'Idle Placement Timer',
      tag: 'TIME PENALTY',
      tagColor: const Color(0xFFFF0055),
      description: (s) =>
          'Vanishes 2 placed blocks if you take longer than ${s.placementTimerSeconds}s to place a block.',
      getter: (s) => s.enablePlacementTimer,
      setter: (s, v) => s.setEnablePlacementTimer(v),
      modes: const [ObstacleGameFilter.classicBento],
      hasTimerSelector: true,
    ),
    _ObstacleSpec(
      id: 'steam',
      icon: '🌫️',
      title: 'Mystery Steam Cloud',
      tag: 'SHROUDED PIECE',
      tagColor: const Color(0xFFB07CFF),
      description: (_) =>
          'Hides one queued tray piece in steam until you place another piece on the board.',
      getter: (s) => s.enableMysterySteam,
      setter: (s, v) => s.setEnableMysterySteam(v),
      modes: const [ObstacleGameFilter.classicBento],
    ),
    _ObstacleSpec(
      id: 'wasabi',
      icon: '🪨',
      title: 'Wasabi Rocks',
      tag: 'DESTRUCTIBLE STONE',
      tagColor: const Color(0xFF06D6A0),
      description: (_) =>
          'Spawns rock obstacles on empty cells. Clear full intersecting lines to crush them.',
      getter: (s) => s.enableWasabi,
      setter: (s, v) => s.setEnableWasabi(v),
      modes: const [ObstacleGameFilter.classicBento],
    ),
    _ObstacleSpec(
      id: 'phantom',
      icon: '👻',
      title: 'Phantom Rival Attacks',
      tag: 'POINT SIPHON',
      tagColor: const Color(0xFFD946EF),
      description: (_) =>
          'Phantom corrupts board cells and siphons up to 120 points unless cleared within 4 moves.',
      getter: (s) => s.enablePhantom,
      setter: (s, v) => s.setEnablePhantom(v),
      modes: const [ObstacleGameFilter.classicBento],
    ),
    _ObstacleSpec(
      id: 'locked',
      icon: '🔒',
      title: 'Locked Rigid Pieces',
      tag: 'STRETCH LOCK',
      tagColor: const Color(0xFFE11D48),
      description: (_) =>
          'Pieces with rigid aspect ratios that resist stretching wider or taller unless unlocked.',
      getter: (s) => s.enableLockedPieces,
      setter: (s, v) => s.setEnableLockedPieces(v),
      modes: const [ObstacleGameFilter.classicBento],
    ),
    _ObstacleSpec(
      id: 'sushiRow',
      icon: '🍣',
      title: 'Sushi Swap Row Lock',
      tag: 'KEYSTONE PUZZLE • +5% PTS',
      tagColor: const Color(0xFF00B4D8),
      description: (_) =>
          'Stamping a 🍣 keystone triggers a quick 3-piece Sushi Swap (+250 PTS & purges 2 stones!).',
      getter: (s) => s.enableSushiSwapRow,
      setter: (s, v) => s.setEnableSushiSwapRow(v),
      modes: const [ObstacleGameFilter.classicBento],
    ),
    _ObstacleSpec(
      id: 'bee',
      icon: '🐝',
      title: 'Spelling Bee Word Row',
      tag: 'STAMP-ON-TOP • +5% PTS',
      tagColor: const Color(0xFFFFB703),
      description: (_) =>
          'Displays a Center Word (e.g. MISO). Stamp the 1-letter block on top to ignite a Center Cross-Blast!',
      getter: (s) => s.enableSpellingBeeRow,
      setter: (s, v) => s.setEnableSpellingBeeRow(v),
      modes: const [ObstacleGameFilter.classicBento],
    ),
  ];

  @override
  void initState() {
    super.initState();
    _selectedFilter = widget.initialObstacleFilter;
    _loadSyncCode();
    _promoConfig.fetchPromoItems();
  }

  Future<void> _loadSyncCode() async {
    final code = await _cloudSync.getOrCreateSyncCode();
    if (mounted) {
      setState(() => _syncCode = code);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLight = _storage.isLightTheme;
    final bgColor = isLight ? const Color(0xFFF4F6FB) : const Color(0xFF13151F);
    final cardBg = isLight ? Colors.white : const Color(0xFF1C1F2E);
    final cardBorder = isLight ? const Color(0xFFE5E9F2) : const Color(0xFF2C314A);
    final textColor = isLight ? const Color(0xFF1B1E2E) : Colors.white;
    final subTextColor = isLight ? const Color(0xFF6B728E) : Colors.white60;

    final scopedActive = _storage.enabledObstacleCountFor(_selectedFilter);
    final scopedTotal = _storage.totalObstacleCountFor(_selectedFilter);

    return Scaffold(
      backgroundColor: bgColor,
      appBar: widget.isStandalone
          ? AppBar(
              backgroundColor: isLight ? Colors.white : const Color(0xFF181B28),
              elevation: 0,
              centerTitle: false,
              title: Row(
                children: [
                  const Text("⚙️", style: TextStyle(fontSize: 20)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      "Settings & Obstacles",
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: textColor,
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
              leading: IconButton(
                icon: Icon(Icons.arrow_back_ios_new_rounded, color: textColor, size: 20),
                onPressed: () {
                  _haptics.tickNudge();
                  Navigator.of(context).pop();
                },
              ),
            )
          : null,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isTablet = constraints.maxWidth >= 600;
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 840),
                child: ListView(
                  physics: const BouncingScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    isTablet ? 24 : 16,
                    12,
                    isTablet ? 24 : 16,
                    36,
                  ),
                  children: [
                    // ---------------------------------------------------------
                    // SECTION 1: ADMOB MONETIZATION (GATED UNTIL VERIFIED)
                    // ---------------------------------------------------------
                    if (AdService.kEnableAdMobMonetization) ...[
                      _buildSectionHeader(
                        icon: "📺",
                        title: "MONETIZATION & ADS",
                        badge: _storage.isAdsRemoved ? "👑 VIP ACTIVE" : "DEFAULT: CHECKED",
                        badgeColor: _storage.isAdsRemoved
                            ? const Color(0xFFFFD166)
                            : const Color(0xFF06D6A0),
                        textColor: textColor,
                      ),
                      const SizedBox(height: 10),
                      _buildVipPassCard(isLight, cardBg, cardBorder, textColor, subTextColor),
                      const SizedBox(height: 10),
                      _buildAdMobSwitchTile(isLight, cardBg, cardBorder, textColor, subTextColor),
                      const SizedBox(height: 24),
                    ],

                    // ---------------------------------------------------------
                    // SECTION 2: CLOUD SAVE & CROSS-DEVICE CONTINUATION
                    // ---------------------------------------------------------
                    _buildSectionHeader(
                      icon: "☁️",
                      title: "CROSS-DEVICE CONTINUATION",
                      badge: "SUPABASE FREE SYNC",
                      badgeColor: const Color(0xFF06D6A0),
                      textColor: textColor,
                    ),
                    const SizedBox(height: 10),
                    _buildCloudSyncCard(isLight, cardBg, cardBorder, textColor, subTextColor),

                    const SizedBox(height: 24),

                    // ---------------------------------------------------------
                    // SECTION 3: GAMEPLAY-DIFFERENTIATED OBSTACLES
                    // ---------------------------------------------------------
                    _buildSectionHeader(
                      icon: "🎯",
                      title: "OBSTACLE SELECTION",
                      badge: "$scopedActive/$scopedTotal ACTIVE",
                      badgeColor: scopedActive == 0
                          ? const Color(0xFF06D6A0)
                          : scopedActive == scopedTotal
                              ? const Color(0xFFFF0055)
                              : const Color(0xFFFF9E00),
                      textColor: textColor,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _filterHelperText(_selectedFilter),
                      style: TextStyle(color: subTextColor, fontSize: 11.5, height: 1.35),
                    ),
                    const SizedBox(height: 12),

                    // Responsive Mode Filter Pills (iPhone 17 scrollable -> iPad Mini full row)
                    _buildModeFilterBar(isLight, cardBg, cardBorder, textColor),
                    const SizedBox(height: 12),

                    // Scoped Quick Presets (Zen vs Full)
                    _buildScopedPresetsRow(
                      isLight: isLight,
                      scopedActive: scopedActive,
                      scopedTotal: scopedTotal,
                    ),
                    const SizedBox(height: 14),

                    // Filtered / Grouped Obstacle Grid (1-col phone, 2-col iPad Mini)
                    ..._buildObstacleSections(
                      isTablet: isTablet,
                      isLight: isLight,
                      cardBg: cardBg,
                      cardBorder: cardBorder,
                      textColor: textColor,
                      subTextColor: subTextColor,
                    ),

                    const SizedBox(height: 24),

                    // ---------------------------------------------------------
                    // SECTION 4: BONUS & POWER-UP FEATURES
                    // ---------------------------------------------------------
                    _buildSectionHeader(
                      icon: "⭐",
                      title: "BONUS & POWER-UP FEATURES",
                      badge: _storage.enableBonusTiles ? "ACTIVE" : "OFF",
                      badgeColor:
                          _storage.enableBonusTiles ? const Color(0xFFFFB703) : subTextColor,
                      textColor: textColor,
                    ),
                    const SizedBox(height: 10),
                    _buildObstacleCardContainer(
                      icon: "⭐",
                      title: "2× Gold Bonus Tiles",
                      tag: "2X SCORE & FEVER",
                      tagColor: const Color(0xFFFFB703),
                      modes: const [ObstacleGameFilter.spinSwap],
                      description:
                          "Spawns shimmering Gold 2× tiles in Sushi Spin & Swap and Bento Block Swap for double points & extra Fever charge!",
                      value: _storage.enableBonusTiles,
                      onChanged: (val) async {
                        _haptics.tickNudge();
                        await _storage.setEnableBonusTiles(val);
                        setState(() {});
                      },
                      isLight: isLight,
                      cardBg: cardBg,
                      cardBorder: cardBorder,
                      textColor: textColor,
                      subTextColor: subTextColor,
                    ),

                    const SizedBox(height: 24),

                    // ---------------------------------------------------------
                    // SECTION 5: SYSTEM & PREFERENCES
                    // ---------------------------------------------------------
                    _buildSectionHeader(
                      icon: "🎛️",
                      title: "SYSTEM & PREFERENCES",
                      badge: isLight ? "PORCELAIN" : "LACQUER",
                      badgeColor: const Color(0xFFFFD166),
                      textColor: textColor,
                    ),
                    const SizedBox(height: 10),
                    _buildResponsiveTwoColPair(
                      isTablet: isTablet,
                      first: _buildStandardSwitchTile(
                        icon: isLight ? "☀️" : "🌙",
                        title: "Appearance Theme",
                        subtitle: isLight ? "Light Porcelain Theme" : "Dark Lacquer Bento Theme",
                        value: isLight,
                        activeColor: const Color(0xFFFF0055),
                        onChanged: (val) {
                          _haptics.tickNudge();
                          _storage.setLightTheme(val);
                          appThemeNotifier.value = val;
                          setState(() {});
                        },
                        isLight: isLight,
                        cardBg: cardBg,
                        cardBorder: cardBorder,
                        textColor: textColor,
                        subTextColor: subTextColor,
                      ),
                      second: _buildStandardSwitchTile(
                        icon: "📳",
                        title: "Haptic Vibration",
                        subtitle: "Tactile haptic ticks on snap & clearance",
                        value: _haptics.isHapticsEnabled,
                        activeColor: const Color(0xFF06D6A0),
                        onChanged: (val) {
                          _haptics.isHapticsEnabled = val;
                          if (val) _haptics.tickNudge();
                          setState(() {});
                        },
                        isLight: isLight,
                        cardBg: cardBg,
                        cardBorder: cardBorder,
                        textColor: textColor,
                        subTextColor: subTextColor,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _buildResponsiveTwoColPair(
                      isTablet: isTablet,
                      first: _buildStandardSwitchTile(
                        icon: "🎵",
                        title: "BGM Music",
                        subtitle: "Harmonious relaxing kitchen melodies",
                        value: _audio.isMusicEnabled,
                        activeColor: const Color(0xFFFF0055),
                        onChanged: (val) {
                          _haptics.tickNudge();
                          _audio.toggleMusic();
                          setState(() {});
                        },
                        isLight: isLight,
                        cardBg: cardBg,
                        cardBorder: cardBorder,
                        textColor: textColor,
                        subTextColor: subTextColor,
                      ),
                      second: _buildStandardSwitchTile(
                        icon: "🔊",
                        title: "Sound Effects (SFX)",
                        subtitle: "Tactile snap, click and line-clear chimes",
                        value: _audio.isSoundEnabled,
                        activeColor: const Color(0xFFFF0055),
                        onChanged: (val) {
                          _haptics.tickNudge();
                          _audio.isSoundEnabled = val;
                          setState(() {});
                        },
                        isLight: isLight,
                        cardBg: cardBg,
                        cardBorder: cardBorder,
                        textColor: textColor,
                        subTextColor: subTextColor,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _buildBgmSelectorCard(
                      isLight: isLight,
                      cardBg: cardBg,
                      cardBorder: cardBorder,
                      textColor: textColor,
                      subTextColor: subTextColor,
                    ),

                    const SizedBox(height: 24),

                    // ---------------------------------------------------------
                    // SECTION 6: MORE FROM RUIROUTE (SUPABASE-CONTROLLED)
                    // Hidden automatically when no visible items exist.
                    // ---------------------------------------------------------
                    ValueListenableBuilder<List<PromoItem>>(
                      valueListenable: _promoConfig.itemsNotifier,
                      builder: (context, promoItems, _) {
                        if (promoItems.isEmpty) {
                          return const SizedBox.shrink();
                        }
                        final hasApps = promoItems.any((p) => !p.isBlog);
                        final hasBlogs = promoItems.any((p) => p.isBlog);
                        final badge = (hasApps && hasBlogs)
                            ? "OUR APPS & BLOG"
                            : hasBlogs
                                ? "OUR BLOG"
                                : "OUR APPS";
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildSectionHeader(
                              icon: "🚀",
                              title: "MORE FROM RUIROUTE",
                              badge: badge,
                              badgeColor: const Color(0xFFFF4D6D),
                              textColor: textColor,
                            ),
                            const SizedBox(height: 10),
                            _buildRuirouteCrossPromo(
                              items: promoItems,
                              isTablet: isTablet,
                              isLight: isLight,
                              cardBg: cardBg,
                              cardBorder: cardBorder,
                              textColor: textColor,
                              subTextColor: subTextColor,
                            ),
                            const SizedBox(height: 24),
                          ],
                        );
                      },
                    ),

                    // ---------------------------------------------------------
                    // SECTION 7: ABOUT, SUPPORT & APP STORE LEGAL DISCLOSURES
                    // ---------------------------------------------------------
                    _buildSectionHeader(
                      icon: "📜",
                      title: "ABOUT, SUPPORT & LEGAL",
                      badge: "v1.0.0+1",
                      badgeColor: subTextColor,
                      textColor: textColor,
                    ),
                    const SizedBox(height: 10),
                    _buildLegalAndSupportCard(
                      isLight: isLight,
                      cardBg: cardBg,
                      cardBorder: cardBorder,
                      textColor: textColor,
                      subTextColor: subTextColor,
                    ),

                    const SizedBox(height: 18),

                    // Reset & Delete Cloud Data Button
                    Center(
                      child: TextButton.icon(
                        icon: const Icon(Icons.delete_forever_rounded, size: 17, color: Colors.redAccent),
                        label: const Text(
                          "Reset Progress & Delete Cloud Data",
                          style: TextStyle(
                            color: Colors.redAccent,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        onPressed: () => _showResetConfirmDialog(context, isLight),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  String _filterHelperText(ObstacleGameFilter filter) {
    switch (filter) {
      case ObstacleGameFilter.all:
        return "Showing all 12 obstacles grouped by gameplay compatibility. Each card shows which modes use it.";
      case ObstacleGameFilter.classicBento:
        return "🍱 Classic Bento (Endless, Daily & Quest) supports all 12 obstacles.";
      case ObstacleGameFilter.spinSwap:
        return "🍣 Spin & Swap and Block Swap use 5 grid & rotary obstacles (7 Bento-only obstacles hidden).";
      case ObstacleGameFilter.mazeRunner:
        return "🏃 Maze Bridge Runner uses 2 rotary piece obstacles (10 inapplicable obstacles hidden).";
    }
  }

  Widget _buildModeFilterBar(
    bool isLight,
    Color cardBg,
    Color cardBorder,
    Color textColor,
  ) {
    const filters = [
      (ObstacleGameFilter.all, "🎯", "All"),
      (ObstacleGameFilter.classicBento, "🍱", "Classic Bento"),
      (ObstacleGameFilter.spinSwap, "🍣", "Spin & Swap"),
      (ObstacleGameFilter.mazeRunner, "🏃", "Maze Runner"),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: filters.map((item) {
          final filter = item.$1;
          final active = _storage.enabledObstacleCountFor(filter);
          final total = _storage.totalObstacleCountFor(filter);
          final selected = _selectedFilter == filter;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () {
                _haptics.tickNudge();
                setState(() => _selectedFilter = filter);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: selected ? const Color(0xFFFF0055) : cardBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: selected ? const Color(0xFFFF0055) : cardBorder,
                    width: selected ? 1.6 : 1.2,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(item.$2, style: const TextStyle(fontSize: 13)),
                    const SizedBox(width: 6),
                    Text(
                      item.$3,
                      style: TextStyle(
                        color: selected ? Colors.white : textColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: selected
                            ? Colors.white.withValues(alpha: 0.22)
                            : (isLight ? const Color(0xFFF1F4FA) : const Color(0xFF262A3E)),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        "$active/$total",
                        style: TextStyle(
                          color: selected ? Colors.white : textColor,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildScopedPresetsRow({
    required bool isLight,
    required int scopedActive,
    required int scopedTotal,
  }) {
    final String zenLabel;
    final String maxLabel;
    switch (_selectedFilter) {
      case ObstacleGameFilter.all:
        zenLabel = "Zen Mode (0)";
        maxLabel = "Full Arcade (All 12)";
        break;
      case ObstacleGameFilter.classicBento:
        zenLabel = "Zen Bento (0)";
        maxLabel = "Full Bento (All 12)";
        break;
      case ObstacleGameFilter.spinSwap:
        zenLabel = "Zen Swap (0)";
        maxLabel = "Full Swap (All 5)";
        break;
      case ObstacleGameFilter.mazeRunner:
        zenLabel = "Zen Maze (0)";
        maxLabel = "Full Maze (All 2)";
        break;
    }

    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF06D6A0),
              side: BorderSide(
                color: scopedActive == 0
                    ? const Color(0xFF06D6A0)
                    : (isLight ? const Color(0xFFCCD5E6) : Colors.white24),
                width: scopedActive == 0 ? 2 : 1,
              ),
              padding: const EdgeInsets.symmetric(vertical: 9),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              backgroundColor: scopedActive == 0
                  ? const Color(0xFF06D6A0).withValues(alpha: 0.12)
                  : Colors.transparent,
            ),
            icon: const Text("🌿", style: TextStyle(fontSize: 14)),
            label: Text(
              zenLabel,
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
            ),
            onPressed: () async {
              _haptics.tickNudge();
              await _storage.setObstaclesForFilter(_selectedFilter, false);
              setState(() {});
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFFF0055),
              side: BorderSide(
                color: scopedActive == scopedTotal
                    ? const Color(0xFFFF0055)
                    : (isLight ? const Color(0xFFCCD5E6) : Colors.white24),
                width: scopedActive == scopedTotal ? 2 : 1,
              ),
              padding: const EdgeInsets.symmetric(vertical: 9),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              backgroundColor: scopedActive == scopedTotal
                  ? const Color(0xFFFF0055).withValues(alpha: 0.12)
                  : Colors.transparent,
            ),
            icon: const Text("🔥", style: TextStyle(fontSize: 14)),
            label: Text(
              maxLabel,
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
            ),
            onPressed: () async {
              _haptics.tickNudge();
              await _storage.setObstaclesForFilter(_selectedFilter, true);
              setState(() {});
            },
          ),
        ),
      ],
    );
  }

  List<Widget> _buildObstacleSections({
    required bool isTablet,
    required bool isLight,
    required Color cardBg,
    required Color cardBorder,
    required Color textColor,
    required Color subTextColor,
  }) {
    if (_selectedFilter != ObstacleGameFilter.all) {
      final filtered = _obstacles.where((o) => o.matches(_selectedFilter)).toList();
      return _buildObstacleGridRows(
        specs: filtered,
        isTablet: isTablet,
        isLight: isLight,
        cardBg: cardBg,
        cardBorder: cardBorder,
        textColor: textColor,
        subTextColor: subTextColor,
      );
    }

    final sharedAll3 = _obstacles.where((o) => o.modes.length == 3).toList();
    final shared2 = _obstacles.where((o) => o.modes.length == 2).toList();
    final bentoOnly = _obstacles.where((o) => o.modes.length == 1).toList();

    return [
      _buildGroupSubheader("🌐 SHARED ACROSS ALL 3 GAMEPLAYS (2)", subTextColor),
      const SizedBox(height: 8),
      ..._buildObstacleGridRows(
        specs: sharedAll3,
        isTablet: isTablet,
        isLight: isLight,
        cardBg: cardBg,
        cardBorder: cardBorder,
        textColor: textColor,
        subTextColor: subTextColor,
      ),
      const SizedBox(height: 14),
      _buildGroupSubheader("🍱 + 🍣 CLASSIC BENTO & SPIN/BLOCK SWAP (3)", subTextColor),
      const SizedBox(height: 8),
      ..._buildObstacleGridRows(
        specs: shared2,
        isTablet: isTablet,
        isLight: isLight,
        cardBg: cardBg,
        cardBorder: cardBorder,
        textColor: textColor,
        subTextColor: subTextColor,
      ),
      const SizedBox(height: 14),
      _buildGroupSubheader("🍱 CLASSIC BENTO EXCLUSIVES (7)", subTextColor),
      const SizedBox(height: 8),
      ..._buildObstacleGridRows(
        specs: bentoOnly,
        isTablet: isTablet,
        isLight: isLight,
        cardBg: cardBg,
        cardBorder: cardBorder,
        textColor: textColor,
        subTextColor: subTextColor,
      ),
    ];
  }

  Widget _buildGroupSubheader(String label, Color subTextColor) {
    return Padding(
      padding: const EdgeInsets.only(left: 2),
      child: Text(
        label,
        style: TextStyle(
          color: subTextColor,
          fontSize: 10.5,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.9,
        ),
      ),
    );
  }

  List<Widget> _buildObstacleGridRows({
    required List<_ObstacleSpec> specs,
    required bool isTablet,
    required bool isLight,
    required Color cardBg,
    required Color cardBorder,
    required Color textColor,
    required Color subTextColor,
  }) {
    Widget buildCard(_ObstacleSpec spec) {
      return _buildObstacleCardContainer(
        icon: spec.icon,
        title: spec.title,
        tag: spec.tag,
        tagColor: spec.tagColor,
        modes: spec.modes,
        description: spec.description(_storage),
        value: spec.getter(_storage),
        onChanged: (val) async {
          _haptics.tickNudge();
          await spec.setter(_storage, val);
          setState(() {});
        },
        extraWidget: spec.hasTimerSelector && spec.getter(_storage)
            ? Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        "Countdown Limit:",
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: subTextColor,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    _buildTimerSegment(6, isLight),
                    const SizedBox(width: 6),
                    _buildTimerSegment(8, isLight),
                    const SizedBox(width: 6),
                    _buildTimerSegment(12, isLight),
                  ],
                ),
              )
            : null,
        isLight: isLight,
        cardBg: cardBg,
        cardBorder: cardBorder,
        textColor: textColor,
        subTextColor: subTextColor,
      );
    }

    if (!isTablet) {
      return [
        for (int i = 0; i < specs.length; i++) ...[
          buildCard(specs[i]),
          if (i < specs.length - 1) const SizedBox(height: 10),
        ],
      ];
    }

    final rows = <Widget>[];
    for (int i = 0; i < specs.length; i += 2) {
      final first = buildCard(specs[i]);
      final second = i + 1 < specs.length ? buildCard(specs[i + 1]) : null;
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: first),
              const SizedBox(width: 10),
              Expanded(child: second ?? const SizedBox.shrink()),
            ],
          ),
        ),
      );
      if (i + 2 < specs.length) {
        rows.add(const SizedBox(height: 10));
      }
    }
    return rows;
  }

  Widget _buildResponsiveTwoColPair({
    required bool isTablet,
    required Widget first,
    required Widget second,
  }) {
    if (!isTablet) {
      return Column(
        children: [
          first,
          const SizedBox(height: 10),
          second,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: first),
        const SizedBox(width: 10),
        Expanded(child: second),
      ],
    );
  }

  Widget _buildCloudSyncCard(
    bool isLight,
    Color cardBg,
    Color cardBorder,
    Color textColor,
    Color subTextColor,
  ) {
    return ValueListenableBuilder<CloudSyncStatus>(
      valueListenable: _cloudSync.statusNotifier,
      builder: (context, syncStatus, _) {
        final code = _syncCode ?? 'BENTO-••••-••••-••••';
        final displayCode = _revealSyncCode ? code : CloudSyncService.maskSyncCode(code);

        final (String stateLabel, Color stateColor) = switch (syncStatus.state) {
          CloudSyncState.syncing => ('SYNCING...', const Color(0xFFFFB703)),
          CloudSyncState.synced => ('CLOUD SYNCED', const Color(0xFF06D6A0)),
          CloudSyncState.offline => ('LOCAL SAVED', const Color(0xFFFF9E00)),
          CloudSyncState.error => ('RETRY NEEDED', Colors.redAccent),
          CloudSyncState.idle => ('READY', const Color(0xFF4DA3FF)),
        };

        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: cardBorder, width: 1.2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text("🔗", style: TextStyle(fontSize: 20)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "Chef Sync Code",
                          style: TextStyle(
                            color: textColor,
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          "Continue high scores, stages, obstacles & active Bento board across iPhone & iPad.",
                          style: TextStyle(color: subTextColor, fontSize: 11, height: 1.25),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: stateColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      stateLabel,
                      style: TextStyle(
                        color: stateColor,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: isLight ? const Color(0xFFF6F8FC) : const Color(0xFF151825),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: cardBorder),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        displayCode,
                        style: TextStyle(
                          color: textColor,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.1,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        _revealSyncCode ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                        size: 18,
                        color: subTextColor,
                      ),
                      tooltip: _revealSyncCode ? "Hide Sync Code" : "Reveal Sync Code",
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        _haptics.tickNudge();
                        setState(() => _revealSyncCode = !_revealSyncCode);
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.copy_rounded, size: 18, color: Color(0xFF06D6A0)),
                      tooltip: "Copy Chef Sync Code",
                      visualDensity: VisualDensity.compact,
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        final actual = await _cloudSync.getOrCreateSyncCode();
                        await Clipboard.setData(ClipboardData(text: actual));
                        _haptics.tickNudge();
                        if (!mounted) return;
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text("Chef Sync Code copied! Paste it on your other device."),
                            duration: Duration(seconds: 2),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: textColor,
                        side: BorderSide(color: cardBorder),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(vertical: 9),
                      ),
                      icon: const Icon(Icons.devices_rounded, size: 16),
                      label: const Text(
                        "Link Another Device",
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                      ),
                      onPressed: () => _showLinkDeviceDialog(context, isLight),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF06D6A0),
                      foregroundColor: Colors.black,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    ),
                    icon: const Icon(Icons.sync_rounded, size: 16),
                    label: const Text(
                      "Sync Now",
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900),
                    ),
                    onPressed: syncStatus.state == CloudSyncState.syncing
                        ? null
                        : () async {
                            final messenger = ScaffoldMessenger.of(context);
                            _haptics.tickNudge();
                            final ok = await _cloudSync.pullAndMerge(_storage, force: true);
                            if (ok) {
                              appThemeNotifier.value = _storage.isLightTheme;
                            }
                            if (!mounted) return;
                            setState(() {});
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  ok
                                      ? "Cloud progress synced!"
                                      : "Could not reach cloud — progress remains safe locally.",
                                ),
                                duration: const Duration(seconds: 2),
                              ),
                            );
                          },
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildRuirouteCrossPromo({
    required List<PromoItem> items,
    required bool isTablet,
    required bool isLight,
    required Color cardBg,
    required Color cardBorder,
    required Color textColor,
    required Color subTextColor,
  }) {
    Widget buildProductTile(PromoItem p) {
      return InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _showRuirouteProductSheet(p, isLight),
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: cardBorder, width: 1.2),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: p.accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Center(
                  child: Text(p.emoji, style: const TextStyle(fontSize: 22)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      style: TextStyle(
                        color: textColor,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      p.tagline,
                      style: TextStyle(color: subTextColor, fontSize: 11),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Icon(Icons.open_in_new_rounded, size: 17, color: p.accent),
            ],
          ),
        ),
      );
    }

    if (!isTablet || items.length == 1) {
      return Column(
        children: [
          for (int i = 0; i < items.length; i++) ...[
            buildProductTile(items[i]),
            if (i < items.length - 1) const SizedBox(height: 8),
          ],
        ],
      );
    }

    final rows = <Widget>[];
    for (int i = 0; i < items.length; i += 2) {
      if (i + 1 < items.length) {
        rows.add(
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: buildProductTile(items[i])),
                const SizedBox(width: 10),
                Expanded(child: buildProductTile(items[i + 1])),
              ],
            ),
          ),
        );
      } else {
        rows.add(buildProductTile(items[i]));
      }
      if (i + 2 < items.length) {
        rows.add(const SizedBox(height: 10));
      }
    }
    return Column(children: rows);
  }

  Widget _buildLegalAndSupportCard({
    required bool isLight,
    required Color cardBg,
    required Color cardBorder,
    required Color textColor,
    required Color subTextColor,
  }) {
    Widget rowItem({
      required IconData icon,
      required String title,
      required String subtitle,
      required VoidCallback onTap,
    }) {
      return ListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        leading: Icon(icon, color: const Color(0xFFFF0055), size: 20),
        title: Text(
          title,
          style: TextStyle(color: textColor, fontSize: 13, fontWeight: FontWeight.w800),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(color: subTextColor, fontSize: 10.5),
        ),
        trailing: Icon(Icons.chevron_right_rounded, color: subTextColor, size: 18),
        onTap: () {
          _haptics.tickNudge();
          onTap();
        },
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cardBorder, width: 1.2),
      ),
      child: Column(
        children: [
          rowItem(
            icon: Icons.privacy_tip_outlined,
            title: "Privacy Policy",
            subtitle: "https://ruiroute.co/privacy.html",
            onTap: () => _showLegalDocumentDialog(
              title: "Privacy Policy — BentoFlex (Ruiroute)",
              url: "https://ruiroute.co/privacy.html",
              isLight: isLight,
              body: _bentoPrivacySummary,
            ),
          ),
          Divider(height: 1, color: cardBorder),
          rowItem(
            icon: Icons.description_outlined,
            title: "Terms & Conditions",
            subtitle: "https://ruiroute.co/terms.html",
            onTap: () => _showLegalDocumentDialog(
              title: "Terms & Conditions — BentoFlex (Ruiroute)",
              url: "https://ruiroute.co/terms.html",
              isLight: isLight,
              body: _bentoTermsSummary,
            ),
          ),
          Divider(height: 1, color: cardBorder),
          rowItem(
            icon: Icons.support_agent_rounded,
            title: "Contact Support",
            subtitle: "hello@ruiroute.co • ruiroute.co/#support",
            onTap: () async {
              await Clipboard.setData(const ClipboardData(text: 'hello@ruiroute.co'));
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text("Support email copied: hello@ruiroute.co"),
                  duration: Duration(seconds: 2),
                ),
              );
            },
          ),
          Divider(height: 1, color: cardBorder),
          rowItem(
            icon: Icons.code_rounded,
            title: "Open Source Licenses",
            subtitle: "BentoFlex v1.0.0 (Build 1) • © 2026 Ruiroute",
            onTap: () {
              showLicensePage(
                context: context,
                applicationName: 'BentoFlex',
                applicationVersion: 'v1.0.0 (Build 1)',
                applicationLegalese: '© 2026 Ruiroute (ruiroute.co)',
                applicationIcon: Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.asset(
                      'assets/icon/bentoflex_icon.png',
                      width: 48,
                      height: 48,
                      errorBuilder: (_, _, _) => const Text("🍱", style: TextStyle(fontSize: 32)),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader({
    required String icon,
    required String title,
    required String badge,
    required Color badgeColor,
    required Color textColor,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Row(
            children: [
              Text(icon, style: const TextStyle(fontSize: 16)),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: badgeColor.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            badge,
            style: TextStyle(
              color: badgeColor,
              fontSize: 9.5,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildVipPassCard(
    bool isLight,
    Color cardBg,
    Color cardBorder,
    Color textColor,
    Color subTextColor,
  ) {
    final isVip = _storage.isAdsRemoved;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isVip ? const Color(0xFFFFD166) : cardBorder,
          width: isVip ? 1.8 : 1.2,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFFFD166), Color(0xFFFF9E00)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Center(
              child: Text("👑", style: TextStyle(fontSize: 24)),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isVip ? "VIP Status: Active ✓" : "Remove Ads Forever (\$2.99)",
                  style: TextStyle(
                    color: textColor,
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  isVip
                      ? "Zero banners, zero interstitials & instant free rewinds!"
                      : "Pay once to permanently disable all AdMob banners & popups.",
                  style: TextStyle(color: subTextColor, fontSize: 11),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (!isVip)
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFFD166),
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () async {
                await _adService.showRemoveAdsDialog(context);
                setState(() {});
              },
              child: const Text("UPGRADE", style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
            )
          else
            const Icon(Icons.check_circle_rounded, color: Color(0xFF06D6A0), size: 24),
        ],
      ),
    );
  }

  Widget _buildAdMobSwitchTile(
    bool isLight,
    Color cardBg,
    Color cardBorder,
    Color textColor,
    Color subTextColor,
  ) {
    final adsEnabled = _storage.adsEnabled;
    final isAdsRemoved = _storage.isAdsRemoved;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cardBorder, width: 1.2),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: BoxDecoration(
              color: Colors.amber.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(6),
            ),
            child: const Text(
              "AdMob",
              style: TextStyle(color: Colors.amber, fontSize: 10, fontWeight: FontWeight.w900),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "AdMob Ads (Default Checked)",
                  style: TextStyle(color: textColor, fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
                Text(
                  isAdsRemoved
                      ? "Permanently disabled via VIP purchase"
                      : "Bottom banners & rewarded undo ads active",
                  style: TextStyle(color: subTextColor, fontSize: 10.5),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: adsEnabled,
            activeTrackColor: const Color(0xFF06D6A0),
            onChanged: (val) async {
              _haptics.tickNudge();
              if (!val && !isAdsRemoved) {
                final purchased = await _adService.showRemoveAdsDialog(context);
                if (purchased) {
                  setState(() {});
                }
              } else {
                await _storage.setAdsEnabled(val);
                _adService.refreshAdState();
                setState(() {});
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildModeBadge(ObstacleGameFilter mode, bool isLight) {
    final (String label, Color color) = switch (mode) {
      ObstacleGameFilter.classicBento => ('🍱 Bento', const Color(0xFFFF0055)),
      ObstacleGameFilter.spinSwap => ('🍣 Swap', const Color(0xFF00B4D8)),
      ObstacleGameFilter.mazeRunner => ('🏃 Maze', const Color(0xFF9D4EDD)),
      ObstacleGameFilter.all => ('🎯 All', const Color(0xFF06D6A0)),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isLight ? 0.10 : 0.18),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.35), width: 0.8),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: isLight ? color.withValues(alpha: 0.95) : color,
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _buildObstacleCardContainer({
    required String icon,
    required String title,
    required String tag,
    required Color tagColor,
    required List<ObstacleGameFilter> modes,
    required String description,
    required bool value,
    required ValueChanged<bool> onChanged,
    Widget? extraWidget,
    required bool isLight,
    required Color cardBg,
    required Color cardBorder,
    required Color textColor,
    required Color subTextColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: value ? tagColor.withValues(alpha: 0.4) : cardBorder,
          width: value ? 1.5 : 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(icon, style: const TextStyle(fontSize: 22)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            color: textColor,
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: tagColor.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            tag,
                            style: TextStyle(
                              color: tagColor,
                              fontSize: 8.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 5,
                      runSpacing: 4,
                      children: modes.map((m) => _buildModeBadge(m, isLight)).toList(),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      description,
                      style: TextStyle(color: subTextColor, fontSize: 11, height: 1.25),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Switch.adaptive(
                value: value,
                activeTrackColor: tagColor,
                onChanged: onChanged,
              ),
            ],
          ),
          ?extraWidget,
        ],
      ),
    );
  }

  Widget _buildTimerSegment(int seconds, bool isLight) {
    final selected = _storage.placementTimerSeconds == seconds;
    return GestureDetector(
      onTap: () async {
        _haptics.tickNudge();
        await _storage.setPlacementTimerSeconds(seconds);
        setState(() {});
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFFFF0055)
              : (isLight ? const Color(0xFFE5EBF5) : const Color(0xFF262A3E)),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          "${seconds}s",
          style: TextStyle(
            color: selected ? Colors.white : (isLight ? const Color(0xFF1E2130) : Colors.white70),
            fontSize: 11,
            fontWeight: selected ? FontWeight.w900 : FontWeight.bold,
          ),
        ),
      ),
    );
  }

  Widget _buildStandardSwitchTile({
    required String icon,
    required String title,
    required String subtitle,
    required bool value,
    required Color activeColor,
    required ValueChanged<bool> onChanged,
    required bool isLight,
    required Color cardBg,
    required Color cardBorder,
    required Color textColor,
    required Color subTextColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cardBorder, width: 1.2),
      ),
      child: Row(
        children: [
          Text(icon, style: const TextStyle(fontSize: 20)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(color: textColor, fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
                Text(
                  subtitle,
                  style: TextStyle(color: subTextColor, fontSize: 10.5),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: value,
            activeTrackColor: activeColor,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  Widget _buildBgmSelectorCard({
    required bool isLight,
    required Color cardBg,
    required Color cardBorder,
    required Color textColor,
    required Color subTextColor,
  }) {
    final currentAsset = _storage.selectedBgmTrack;
    final musicOn = _audio.isMusicEnabled;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cardBorder, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text("🎼", style: TextStyle(fontSize: 18)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "BGM Soundtrack Selection",
                      style: TextStyle(
                        color: textColor,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      musicOn
                          ? "Tap a track to preview & switch live"
                          : "BGM is muted — enable BGM Music above to listen",
                      style: TextStyle(color: subTextColor, fontSize: 10.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final track in AudioManager.bgmTracks) ...[
            Builder(
              builder: (context) {
                final isSelected = track.assetPath == currentAsset;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () async {
                      _haptics.tickNudge();
                      await _audio.setBgmTrack(track.assetPath);
                      if (mounted) setState(() {});
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? const Color(0xFFFF0055).withValues(alpha: isLight ? 0.09 : 0.16)
                            : (isLight ? const Color(0xFFF6F8FC) : const Color(0xFF151825)),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isSelected ? const Color(0xFFFF0055) : cardBorder,
                          width: isSelected ? 1.5 : 1.0,
                        ),
                      ),
                      child: Row(
                        children: [
                          Text(track.emoji, style: const TextStyle(fontSize: 18)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  track.title,
                                  style: TextStyle(
                                    color: textColor,
                                    fontSize: 12.5,
                                    fontWeight: isSelected ? FontWeight.w900 : FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  track.subtitle,
                                  style: TextStyle(color: subTextColor, fontSize: 10),
                                ),
                              ],
                            ),
                          ),
                          if (isSelected)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFF0055),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                musicOn ? "PLAYING" : "SELECTED",
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            )
                          else
                            Icon(
                              Icons.play_circle_outline_rounded,
                              size: 18,
                              color: subTextColor,
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _showLinkDeviceDialog(BuildContext parentCtx, bool isLight) async {
    final controller = TextEditingController();
    var isLinking = false;
    String? errorMsg;

    await showDialog<void>(
      context: parentCtx,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final titleColor = isLight ? const Color(0xFF1E2235) : Colors.white;
            final bodyColor = isLight ? Colors.black54 : Colors.white70;
            return AlertDialog(
              backgroundColor: isLight ? Colors.white : const Color(0xFF1E2130),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              title: Text(
                "Link Another Device",
                style: TextStyle(color: titleColor, fontWeight: FontWeight.w900, fontSize: 16),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Enter the Chef Sync Code from your other device (e.g. BENTO-7K9P-4M2X-8Q3R). Your highest scores and latest board will merge automatically.",
                    style: TextStyle(color: bodyColor, fontSize: 12, height: 1.35),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: controller,
                    textCapitalization: TextCapitalization.characters,
                    style: TextStyle(
                      color: titleColor,
                      fontSize: 13.5,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.bold,
                    ),
                    decoration: InputDecoration(
                      hintText: 'BENTO-XXXX-XXXX-XXXX',
                      hintStyle: TextStyle(color: bodyColor.withValues(alpha: 0.5)),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                  if (errorMsg != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      errorMsg!,
                      style: const TextStyle(color: Colors.redAccent, fontSize: 11.5),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: isLinking ? null : () => Navigator.of(ctx).pop(),
                  child: const Text("Cancel"),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF06D6A0),
                    foregroundColor: Colors.black,
                  ),
                  onPressed: isLinking
                      ? null
                      : () async {
                          setDialogState(() {
                            isLinking = true;
                            errorMsg = null;
                          });
                          final messenger = ScaffoldMessenger.of(context);
                          final res = await _cloudSync.linkWithCode(controller.text, _storage);
                          if (!ctx.mounted) return;
                          if (res.$1) {
                            appThemeNotifier.value = _storage.isLightTheme;
                            Navigator.of(ctx).pop();
                            await _loadSyncCode();
                            if (mounted) {
                              setState(() {});
                              messenger.showSnackBar(
                                SnackBar(content: Text(res.$2)),
                              );
                            }
                          } else {
                            setDialogState(() {
                              isLinking = false;
                              errorMsg = res.$2;
                            });
                          }
                        },
                  child: Text(
                    isLinking ? "Linking..." : "Link & Merge",
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    controller.dispose();
  }

  void _showRuirouteProductSheet(PromoItem product, bool isLight) {
    final bg = isLight ? Colors.white : const Color(0xFF1E2130);
    final titleColor = isLight ? const Color(0xFF1E2235) : Colors.white;
    final subColor = isLight ? Colors.black54 : Colors.white70;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(product.emoji, style: const TextStyle(fontSize: 30)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          product.name,
                          style: TextStyle(
                            color: titleColor,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          product.tagline,
                          style: TextStyle(
                            color: product.accent,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                product.description,
                style: TextStyle(color: subColor, fontSize: 13, height: 1.4),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: Text("Copy ${product.url}"),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: product.url));
                        if (!ctx.mounted) return;
                        Navigator.of(ctx).pop();
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text("Copied ${product.url}")),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showLegalDocumentDialog({
    required String title,
    required String url,
    required bool isLight,
    required String body,
  }) {
    final bg = isLight ? Colors.white : const Color(0xFF1E2130);
    final titleColor = isLight ? const Color(0xFF1E2235) : Colors.white;
    final bodyColor = isLight ? Colors.black87 : Colors.white70;

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: bg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          title,
          style: TextStyle(color: titleColor, fontSize: 15.5, fontWeight: FontWeight.w900),
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 360, maxWidth: 480),
          child: SingleChildScrollView(
            child: Text(
              body,
              style: TextStyle(color: bodyColor, fontSize: 12, height: 1.45),
            ),
          ),
        ),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.copy_rounded, size: 15),
            label: const Text("Copy URL"),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              await Clipboard.setData(ClipboardData(text: url));
              if (!ctx.mounted) return;
              messenger.showSnackBar(
                SnackBar(content: Text("Copied $url")),
              );
            },
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text("Close"),
          ),
        ],
      ),
    );
  }

  void _showResetConfirmDialog(BuildContext parentCtx, bool isLight) {
    showDialog(
      context: parentCtx,
      builder: (ctx) => AlertDialog(
        backgroundColor: isLight ? Colors.white : const Color(0xFF1E2130),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          "Reset Progress & Delete Cloud Data?",
          style: TextStyle(
            color: isLight ? const Color(0xFF1E2235) : Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Text(
          "This permanently deletes your cloud save on Supabase and resets high scores, daily streaks, and unlocked stages on this device.",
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
              await _cloudSync.deleteCloudSaveAndReset(_storage);
              await _loadSyncCode();
              _haptics.tickNudge();
              if (mounted) setState(() {});
            },
            child: const Text(
              "Delete & Reset",
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  static const String _bentoPrivacySummary = '''
Last Updated: November 28, 2026
Publisher: Ruiroute (ruiroute.co)

1. Information We Collect
• Local Game State: High scores, unlocked stages, obstacle toggles, audio preferences, and active boards are stored locally on your device.
• Cloud Continuation (Optional): Your device generates an anonymous Chef Sync Code (BENTO-XXXX-XXXX-XXXX) hashed server-side on Supabase so you can sync progress across your devices without an email or password.
• Global Scoreboard (Optional): If you submit a score, your chosen display name, country code, and score are published to the public leaderboard.
• Support Inquiries: Emails sent to hello@ruiroute.co are used solely to resolve your support request.

2. Data Sharing & Security
We do not sell, rent, or trade your personal information. Anonymous diagnostics from Apple App Store / Google Play Console may be used to fix crashes.

3. Data Deletion Rights
You can permanently delete your cloud save and reset local progress anytime via Settings > "Reset Progress & Delete Cloud Data" or by emailing hello@ruiroute.co.

4. Children's Privacy
Our Services are not directed to children under 13.
''';

  static const String _bentoTermsSummary = '''
Last Updated: November 28, 2026
Publisher: Ruiroute (ruiroute.co)

1. License
Ruiroute grants you a personal, non-exclusive, non-transferable, revocable license to use BentoFlex on devices you own or control.

2. Acceptable Use & Leaderboard Conduct
There is zero tolerance for offensive, harassing, or abusive display names on the Global Scoreboard. Offensive entries may be hidden or removed without notice.

3. Cloud Saves & Availability
BentoFlex is provided "AS IS" and "AS AVAILABLE". While cloud continuation helps preserve progress across devices, keep your Chef Sync Code safe.

4. Governing Law
These Terms are governed by the laws of Singapore.

5. Contact
Questions or feedback? Email hello@ruiroute.co or visit ruiroute.co/#support.
''';
}
