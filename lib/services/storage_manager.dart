import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum ObstacleGameFilter {
  all,
  classicBento,
  spinSwap,
  mazeRunner,
}

class StorageManager {
  static final StorageManager _instance = StorageManager._internal();
  factory StorageManager() => _instance;
  StorageManager._internal();

  static const String _keyCompletedLevels = 'tidy_completed_levels';
  static const String _keyBestDevPrefix = 'tidy_best_dev_';

  SharedPreferences? _prefs;
  bool _isInitialized = false;

  // In-memory cache with fallback defaults
  final Map<int, double> _bestDeviations = {}; // levelId -> lowest % reached
  final Set<int> _completedLevels = {1}; // Level 1 unlocked by default

  bool get isInitialized => _isInitialized;

  /// Loads saved progress asynchronously from persistent device disk
  Future<void> init() async {
    if (_isInitialized) return;
    try {
      _prefs = await SharedPreferences.getInstance();
      final savedCompleted = _prefs?.getStringList(_keyCompletedLevels);
      if (savedCompleted != null && savedCompleted.isNotEmpty) {
        for (final item in savedCompleted) {
          final id = int.tryParse(item);
          if (id != null) {
            _completedLevels.add(id);
          }
        }
      }

      // Load all saved best deviations
      final keys = _prefs?.getKeys() ?? {};
      for (final key in keys) {
        if (key.startsWith(_keyBestDevPrefix)) {
          final idStr = key.substring(_keyBestDevPrefix.length);
          final id = int.tryParse(idStr);
          final val = _prefs?.getDouble(key);
          if (id != null && val != null) {
            _bestDeviations[id] = val;
          }
        }
        if (key.startsWith(_keyMazeStarsPrefix)) {
          final idStr = key.substring(_keyMazeStarsPrefix.length);
          final id = int.tryParse(idStr);
          final val = _prefs?.getInt(key);
          if (id != null && val != null) {
            _mazeBestStars[id] = val;
          }
        }
        if (key.startsWith(_keyLabyrinthStarsPrefix)) {
          final idStr = key.substring(_keyLabyrinthStarsPrefix.length);
          final id = int.tryParse(idStr);
          final val = _prefs?.getInt(key);
          if (id != null && val != null) {
            _labyrinthBestStars[id] = val;
          }
        }
      }

      // Load BentoFlex progress
      _stretchHighScore = _prefs?.getInt(_keyStretchHighScore) ?? 0;
      _spinSwapHighScore = _prefs?.getInt(_keySpinSwapHighScore) ?? 0;
      _spinSwapFixedStage = (_prefs?.getInt(_keySpinSwapFixedStage) ?? 1).clamp(1, 999);
      _macroSwapHighScore = _prefs?.getInt(_keyMacroSwapHighScore) ?? 0;
      _bridgeRunnerHighScore = _prefs?.getInt(_keyBridgeRunnerHighScore) ?? 0;
      _bridgeRunnerBestStage = (_prefs?.getInt(_keyBridgeRunnerBestStage) ?? 1).clamp(1, 999);
      _dailyStreak = _prefs?.getInt(_keyDailyStreak) ?? 0;
      _lastDailyDate = _prefs?.getString(_keyLastDailyDate);
      _questStage = _prefs?.getInt(_keyQuestStage) ?? 1;
      _isLightTheme = _prefs?.getBool(_keyIsLightTheme) ?? false;
      _chefExp = (_prefs?.getInt(_keyChefExp) ?? 0).clamp(0, 10000000);
      _modesTriedMask = _prefs?.getInt(_keyModesTriedMask) ?? 0;
      _streakShields = (_prefs?.getInt(_keyStreakShields) ?? 1).clamp(0, 9);
      _pwaInstallBonusClaimed = _prefs?.getBool(_keyPwaInstallBonusClaimed) ?? false;

      // Load Obstacles & Ad Settings
      _enableWasabi = _prefs?.getBool(_keyEnableWasabi) ?? true;
      _enablePhantom = _prefs?.getBool(_keyEnablePhantom) ?? true;
      _enableLockedPieces = _prefs?.getBool(_keyEnableLockedPieces) ?? true;
      _enablePlacementTimer = _prefs?.getBool(_keyEnablePlacementTimer) ?? true;
      _placementTimerSeconds = _prefs?.getInt(_keyPlacementTimerSeconds) ?? 8;
      _enableFrozenGlaze = _prefs?.getBool(_keyEnableFrozenGlaze) ?? true;
      _enableChiliBomb = _prefs?.getBool(_keyEnableChiliBomb) ?? true;
      _enableMysterySteam = _prefs?.getBool(_keyEnableMysterySteam) ?? true;
      _enableMirrorRotation = _prefs?.getBool(_keyEnableMirrorRotation) ?? true;
      _enableGroupRotation = _prefs?.getBool(_keyEnableGroupRotation) ?? true;
      _enableQuadrantBlackout = _prefs?.getBool(_keyEnableQuadrantBlackout) ?? true;
      _enableSushiSwapRow = _prefs?.getBool(_keyEnableSushiSwapRow) ?? true;
      _enableSpellingBeeRow = _prefs?.getBool(_keyEnableSpellingBeeRow) ?? true;
      _enableBonusTiles = _prefs?.getBool(_keyEnableBonusTiles) ?? true;

      // Load Audio & BGM Settings
      _isMusicEnabled = _prefs?.getBool(_keyIsMusicEnabled) ?? true;
      _isSoundEnabled = _prefs?.getBool(_keyIsSoundEnabled) ?? true;
      final savedBgm = _prefs?.getString(_keySelectedBgmTrack);
      if (savedBgm != null && allowedBgmAssets.contains(savedBgm)) {
        _selectedBgmTrack = savedBgm;
      }

      _adsEnabled = _prefs?.getBool(_keyAdsEnabled) ?? true;
      _isAdsRemoved = _prefs?.getBool(_keyIsAdsRemoved) ?? false;
      if (_isAdsRemoved) {
        _adsEnabled = false;
      }
      _prefsUpdatedAtMs = _prefs?.getInt(_keyPrefsUpdatedAtMs) ?? 0;
      _activeGameUpdatedAtMs = _prefs?.getInt(_keyActiveGameUpdatedAtMs) ?? 0;
    } catch (_) {
      // Graceful fallback to memory cache if disk IO unavailable
    }
    _isInitialized = true;
  }

  double? getBestDeviation(int levelId) => _bestDeviations[levelId];

  bool isLevelUnlocked(int levelId) {
    if (levelId == 1) return true;
    return _completedLevels.contains(levelId - 1);
  }

  bool isLevelCompleted(int levelId) => _completedLevels.contains(levelId);

  Future<void> recordCompletion(int levelId, double deviation) async {
    _completedLevels.add(levelId);
    _completedLevels.add(levelId + 1); // unlock next

    final currentBest = _bestDeviations[levelId];
    if (currentBest == null || deviation < currentBest) {
      _bestDeviations[levelId] = deviation;
      await _prefs?.setDouble('$_keyBestDevPrefix$levelId', deviation);
    }

    final strList = _completedLevels.map((e) => e.toString()).toList();
    await _prefs?.setStringList(_keyCompletedLevels, strList);
    _notifySync();
  }

  static const String _keyStretchHighScore = 'bento_stretch_high_score';
  static const String _keySpinSwapHighScore = 'bento_spin_swap_high_score';
  static const String _keySpinSwapFixedStage = 'bento_spin_swap_fixed_stage';
  static const String _keyMacroSwapHighScore = 'bento_macro_swap_high_score';
  static const String _keyBridgeRunnerHighScore = 'bento_bridge_runner_high_score';
  static const String _keyBridgeRunnerBestStage = 'bento_bridge_runner_best_stage';
  static const String _keyActiveStretchGame = 'bento_active_stretch_game_v1';
  static const String _keyMazeStarsPrefix = 'maze_stretch_stars_';
  static const String _keyLabyrinthStarsPrefix = 'bento_labyrinth_stars_';
  static const String _keyDailyStreak = 'bento_daily_streak';
  static const String _keyLastDailyDate = 'bento_last_daily_date';
  static const String _keyQuestStage = 'bento_quest_stage';
  static const String _keyIsLightTheme = 'bento_is_light_theme';
  static const String _keyChefExp = 'bento_chef_exp_v1';
  static const String _keyModesTriedMask = 'bento_modes_tried_mask_v1';
  static const String _keyStreakShields = 'bento_streak_shields_v1';
  static const String _keyPwaInstallBonusClaimed = 'bento_pwa_install_bonus_v1';

  // Supported mode IDs for the "X / 6 Modes Tried" discovery checklist
  static const List<String> discoverableModes = <String>[
    'bento_endless',
    'bento_daily',
    'bento_quest',
    'spin_swap',
    'macro_swap',
    'bridge_runner',
  ];

  // Obstacle & Monetization Keys
  static const String _keyEnableWasabi = 'bento_enable_wasabi';
  static const String _keyEnablePhantom = 'bento_enable_phantom';
  static const String _keyEnableLockedPieces = 'bento_enable_locked_pieces';
  static const String _keyEnablePlacementTimer = 'bento_enable_placement_timer';
  static const String _keyPlacementTimerSeconds = 'bento_placement_timer_seconds';
  static const String _keyEnableFrozenGlaze = 'bento_enable_frozen_glaze';
  static const String _keyEnableChiliBomb = 'bento_enable_chili_bomb';
  static const String _keyEnableMysterySteam = 'bento_enable_mystery_steam';
  static const String _keyEnableMirrorRotation = 'bento_enable_mirror_rotation';
  static const String _keyEnableGroupRotation = 'bento_enable_group_rotation';
  static const String _keyEnableQuadrantBlackout = 'bento_enable_quadrant_blackout';
  static const String _keyEnableSushiSwapRow = 'bento_enable_sushi_swap_row';
  static const String _keyEnableSpellingBeeRow = 'bento_enable_spelling_bee_row';
  static const String _keyEnableBonusTiles = 'bento_enable_bonus_tiles';
  static const String _keySelectedBgmTrack = 'bento_selected_bgm_track';
  static const String _keyIsMusicEnabled = 'bento_is_music_enabled';
  static const String _keyIsSoundEnabled = 'bento_is_sound_enabled';
  static const String _keyAdsEnabled = 'bento_ads_enabled';
  static const String _keyIsAdsRemoved = 'bento_is_ads_removed';
  static const String _keyPrefsUpdatedAtMs = 'bento_prefs_updated_at_ms';
  static const String _keyActiveGameUpdatedAtMs = 'bento_active_game_updated_at_ms';

  VoidCallback? onSyncableMutation;
  int _prefsUpdatedAtMs = 0;
  int _activeGameUpdatedAtMs = 0;

  void _notifySync() {
    onSyncableMutation?.call();
  }

  Future<void> _touchPrefsTimestamp() async {
    _prefsUpdatedAtMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    await _prefs?.setInt(_keyPrefsUpdatedAtMs, _prefsUpdatedAtMs);
  }

  static const Set<String> allowedBgmAssets = {
    'audio/bgm_sweet_harmony.wav',
    'audio/bgm_sushi_rush.wav',
    'audio/bgm_zen_garden.wav',
    'audio/bgm_midnight_izakaya.wav',
  };

  int _stretchHighScore = 0;
  int _spinSwapHighScore = 0;
  int _spinSwapFixedStage = 1;
  int _macroSwapHighScore = 0;
  int _bridgeRunnerHighScore = 0;
  int _bridgeRunnerBestStage = 1;
  int _dailyStreak = 0;
  String? _lastDailyDate;
  int _questStage = 1;
  bool _isLightTheme = false;
  int _chefExp = 0;
  int _modesTriedMask = 0;
  int _streakShields = 1;
  bool _pwaInstallBonusClaimed = false;
  final Map<int, int> _mazeBestStars = {};
  final Map<int, int> _labyrinthBestStars = {};

  // Obstacle Settings State (defaults: all enabled, timer 8s)
  bool _enableWasabi = true;
  bool _enablePhantom = true;
  bool _enableLockedPieces = true;
  bool _enablePlacementTimer = true;
  int _placementTimerSeconds = 8;
  bool _enableFrozenGlaze = true;
  bool _enableChiliBomb = true;
  bool _enableMysterySteam = true;
  bool _enableMirrorRotation = true;
  bool _enableGroupRotation = true;
  bool _enableQuadrantBlackout = true;
  bool _enableSushiSwapRow = true;
  bool _enableSpellingBeeRow = true;
  bool _enableBonusTiles = true;

  // Audio & BGM Settings State
  String _selectedBgmTrack = 'audio/bgm_sweet_harmony.wav';
  bool _isMusicEnabled = true;
  bool _isSoundEnabled = true;

  // AdMob Settings State (default: checked, can pay to remove)
  bool _adsEnabled = true;
  bool _isAdsRemoved = false;

  bool get isLightTheme => _isLightTheme;

  // Obstacle Getters & Setters
  bool get enableWasabi => _enableWasabi;
  Future<void> setEnableWasabi(bool val) async {
    _enableWasabi = val;
    await _prefs?.setBool(_keyEnableWasabi, val);
    await _touchPrefsTimestamp();
    _notifySync();
  }

  bool get enablePhantom => _enablePhantom;
  Future<void> setEnablePhantom(bool val) async {
    _enablePhantom = val;
    await _prefs?.setBool(_keyEnablePhantom, val);
    await _touchPrefsTimestamp();
    _notifySync();
  }

  bool get enableLockedPieces => _enableLockedPieces;
  Future<void> setEnableLockedPieces(bool val) async {
    _enableLockedPieces = val;
    await _prefs?.setBool(_keyEnableLockedPieces, val);
    await _touchPrefsTimestamp();
    _notifySync();
  }

  bool get enablePlacementTimer => _enablePlacementTimer;
  Future<void> setEnablePlacementTimer(bool val) async {
    _enablePlacementTimer = val;
    await _prefs?.setBool(_keyEnablePlacementTimer, val);
    await _touchPrefsTimestamp();
    _notifySync();
  }

  int get placementTimerSeconds => _placementTimerSeconds;
  Future<void> setPlacementTimerSeconds(int val) async {
    _placementTimerSeconds = val;
    await _prefs?.setInt(_keyPlacementTimerSeconds, val);
    await _touchPrefsTimestamp();
    _notifySync();
  }

  bool get enableFrozenGlaze => _enableFrozenGlaze;
  Future<void> setEnableFrozenGlaze(bool val) async {
    _enableFrozenGlaze = val;
    await _prefs?.setBool(_keyEnableFrozenGlaze, val);
    await _touchPrefsTimestamp();
    _notifySync();
  }

  bool get enableChiliBomb => _enableChiliBomb;
  Future<void> setEnableChiliBomb(bool val) async {
    _enableChiliBomb = val;
    await _prefs?.setBool(_keyEnableChiliBomb, val);
    await _touchPrefsTimestamp();
    _notifySync();
  }

  bool get enableMysterySteam => _enableMysterySteam;
  Future<void> setEnableMysterySteam(bool val) async {
    _enableMysterySteam = val;
    await _prefs?.setBool(_keyEnableMysterySteam, val);
    await _touchPrefsTimestamp();
    _notifySync();
  }

  bool get enableMirrorRotation => _enableMirrorRotation;
  Future<void> setEnableMirrorRotation(bool val) async {
    _enableMirrorRotation = val;
    await _prefs?.setBool(_keyEnableMirrorRotation, val);
    await _touchPrefsTimestamp();
    _notifySync();
  }

  bool get enableGroupRotation => _enableGroupRotation;
  Future<void> setEnableGroupRotation(bool val) async {
    _enableGroupRotation = val;
    await _prefs?.setBool(_keyEnableGroupRotation, val);
    await _touchPrefsTimestamp();
    _notifySync();
  }

  bool get enableQuadrantBlackout => _enableQuadrantBlackout;
  Future<void> setEnableQuadrantBlackout(bool val) async {
    _enableQuadrantBlackout = val;
    await _prefs?.setBool(_keyEnableQuadrantBlackout, val);
    await _touchPrefsTimestamp();
    _notifySync();
  }

  bool get enableSushiSwapRow => _enableSushiSwapRow;
  Future<void> setEnableSushiSwapRow(bool val) async {
    _enableSushiSwapRow = val;
    await _prefs?.setBool(_keyEnableSushiSwapRow, val);
    await _touchPrefsTimestamp();
    _notifySync();
  }

  bool get enableSpellingBeeRow => _enableSpellingBeeRow;
  Future<void> setEnableSpellingBeeRow(bool val) async {
    _enableSpellingBeeRow = val;
    await _prefs?.setBool(_keyEnableSpellingBeeRow, val);
    await _touchPrefsTimestamp();
    _notifySync();
  }

  bool get enableBonusTiles => _enableBonusTiles;
  Future<void> setEnableBonusTiles(bool val) async {
    _enableBonusTiles = val;
    await _prefs?.setBool(_keyEnableBonusTiles, val);
    await _touchPrefsTimestamp();
    _notifySync();
  }

  String get selectedBgmTrack => _selectedBgmTrack;
  Future<void> setSelectedBgmTrack(String assetPath) async {
    if (!allowedBgmAssets.contains(assetPath)) return;
    _selectedBgmTrack = assetPath;
    await _prefs?.setString(_keySelectedBgmTrack, assetPath);
    await _touchPrefsTimestamp();
    _notifySync();
  }

  bool get isMusicEnabled => _isMusicEnabled;
  Future<void> setMusicEnabled(bool val) async {
    _isMusicEnabled = val;
    await _prefs?.setBool(_keyIsMusicEnabled, val);
    await _touchPrefsTimestamp();
    _notifySync();
  }

  bool get isSoundEnabled => _isSoundEnabled;
  Future<void> setSoundEnabled(bool val) async {
    _isSoundEnabled = val;
    await _prefs?.setBool(_keyIsSoundEnabled, val);
    await _touchPrefsTimestamp();
    _notifySync();
  }

  int get enabledObstacleCount {
    int count = 0;
    if (_enableWasabi) count++;
    if (_enablePhantom) count++;
    if (_enableLockedPieces) count++;
    if (_enablePlacementTimer) count++;
    if (_enableFrozenGlaze) count++;
    if (_enableChiliBomb) count++;
    if (_enableMysterySteam) count++;
    if (_enableMirrorRotation) count++;
    if (_enableGroupRotation) count++;
    if (_enableQuadrantBlackout) count++;
    if (_enableSushiSwapRow) count++;
    if (_enableSpellingBeeRow) count++;
    return count;
  }

  int enabledObstacleCountFor(ObstacleGameFilter filter) {
    switch (filter) {
      case ObstacleGameFilter.all:
      case ObstacleGameFilter.classicBento:
        return enabledObstacleCount;
      case ObstacleGameFilter.spinSwap:
        int c = 0;
        if (_enableFrozenGlaze) c++;
        if (_enableChiliBomb) c++;
        if (_enableMirrorRotation) c++;
        if (_enableGroupRotation) c++;
        if (_enableQuadrantBlackout) c++;
        return c;
      case ObstacleGameFilter.mazeRunner:
        int c = 0;
        if (_enableMirrorRotation) c++;
        if (_enableGroupRotation) c++;
        return c;
    }
  }

  int totalObstacleCountFor(ObstacleGameFilter filter) {
    switch (filter) {
      case ObstacleGameFilter.all:
      case ObstacleGameFilter.classicBento:
        return 12;
      case ObstacleGameFilter.spinSwap:
        return 5;
      case ObstacleGameFilter.mazeRunner:
        return 2;
    }
  }

  Future<void> setObstaclesForFilter(ObstacleGameFilter filter, bool enabled) async {
    switch (filter) {
      case ObstacleGameFilter.all:
      case ObstacleGameFilter.classicBento:
        await setAllObstacles(enabled);
        break;
      case ObstacleGameFilter.spinSwap:
        _enableFrozenGlaze = enabled;
        _enableChiliBomb = enabled;
        _enableMirrorRotation = enabled;
        _enableGroupRotation = enabled;
        _enableQuadrantBlackout = enabled;
        await _prefs?.setBool(_keyEnableFrozenGlaze, enabled);
        await _prefs?.setBool(_keyEnableChiliBomb, enabled);
        await _prefs?.setBool(_keyEnableMirrorRotation, enabled);
        await _prefs?.setBool(_keyEnableGroupRotation, enabled);
        await _prefs?.setBool(_keyEnableQuadrantBlackout, enabled);
        await _touchPrefsTimestamp();
        _notifySync();
        break;
      case ObstacleGameFilter.mazeRunner:
        _enableMirrorRotation = enabled;
        _enableGroupRotation = enabled;
        await _prefs?.setBool(_keyEnableMirrorRotation, enabled);
        await _prefs?.setBool(_keyEnableGroupRotation, enabled);
        await _touchPrefsTimestamp();
        _notifySync();
        break;
    }
  }

  Future<void> setAllObstacles(bool enabled) async {
    _enableWasabi = enabled;
    _enablePhantom = enabled;
    _enableLockedPieces = enabled;
    _enablePlacementTimer = enabled;
    _enableFrozenGlaze = enabled;
    _enableChiliBomb = enabled;
    _enableMysterySteam = enabled;
    _enableMirrorRotation = enabled;
    _enableGroupRotation = enabled;
    _enableQuadrantBlackout = enabled;
    _enableSushiSwapRow = enabled;
    _enableSpellingBeeRow = enabled;
    await _prefs?.setBool(_keyEnableWasabi, enabled);
    await _prefs?.setBool(_keyEnablePhantom, enabled);
    await _prefs?.setBool(_keyEnableLockedPieces, enabled);
    await _prefs?.setBool(_keyEnablePlacementTimer, enabled);
    await _prefs?.setBool(_keyEnableFrozenGlaze, enabled);
    await _prefs?.setBool(_keyEnableChiliBomb, enabled);
    await _prefs?.setBool(_keyEnableMysterySteam, enabled);
    await _prefs?.setBool(_keyEnableMirrorRotation, enabled);
    await _prefs?.setBool(_keyEnableGroupRotation, enabled);
    await _prefs?.setBool(_keyEnableQuadrantBlackout, enabled);
    await _prefs?.setBool(_keyEnableSushiSwapRow, enabled);
    await _prefs?.setBool(_keyEnableSpellingBeeRow, enabled);
    await _touchPrefsTimestamp();
    _notifySync();
  }

  // AdMob Getters & Setters
  bool get adsEnabled => !_isAdsRemoved && _adsEnabled;
  Future<void> setAdsEnabled(bool val) async {
    if (_isAdsRemoved && val) return;
    _adsEnabled = val;
    await _prefs?.setBool(_keyAdsEnabled, val);
  }

  bool get isAdsRemoved => _isAdsRemoved;
  Future<void> setAdsRemoved(bool val) async {
    _isAdsRemoved = val;
    if (val) {
      _adsEnabled = false;
      await _prefs?.setBool(_keyAdsEnabled, false);
    }
    await _prefs?.setBool(_keyIsAdsRemoved, val);
  }

  Future<void> setLightTheme(bool val) async {
    _isLightTheme = val;
    await _prefs?.setBool(_keyIsLightTheme, val);
  }

  int getStretchBlocksHighScore() => _stretchHighScore;

  Future<void> saveStretchBlocksHighScore(int score) async {
    if (score > _stretchHighScore) {
      _stretchHighScore = score;
      await _prefs?.setInt(_keyStretchHighScore, score);
      _notifySync();
    }
  }

  int getSpinSwapHighScore() => _spinSwapHighScore;

  Future<void> saveSpinSwapHighScore(int score) async {
    if (score > _spinSwapHighScore && score >= 0) {
      _spinSwapHighScore = score;
      await _prefs?.setInt(_keySpinSwapHighScore, score);
      _notifySync();
    }
  }

  int getSpinSwapFixedStage() => _spinSwapFixedStage;

  Future<void> saveSpinSwapFixedStage(int stage) async {
    final clamped = stage.clamp(1, 999);
    if (clamped > _spinSwapFixedStage) {
      _spinSwapFixedStage = clamped;
      await _prefs?.setInt(_keySpinSwapFixedStage, clamped);
      _notifySync();
    }
  }

  int getMacroSwapHighScore() => _macroSwapHighScore;

  Future<void> saveMacroSwapHighScore(int score) async {
    if (score > _macroSwapHighScore && score >= 0) {
      _macroSwapHighScore = score;
      await _prefs?.setInt(_keyMacroSwapHighScore, score);
      _notifySync();
    }
  }

  int getBridgeRunnerHighScore() => _bridgeRunnerHighScore;

  Future<void> saveBridgeRunnerHighScore(int score) async {
    final clamped = score.clamp(0, 10000000);
    if (clamped > _bridgeRunnerHighScore) {
      _bridgeRunnerHighScore = clamped;
      await _prefs?.setInt(_keyBridgeRunnerHighScore, clamped);
      _notifySync();
    }
  }

  int getBridgeRunnerBestStage() => _bridgeRunnerBestStage;

  Future<void> saveBridgeRunnerBestStage(int stage) async {
    final clamped = stage.clamp(1, 999);
    if (clamped > _bridgeRunnerBestStage) {
      _bridgeRunnerBestStage = clamped;
      await _prefs?.setInt(_keyBridgeRunnerBestStage, clamped);
      _notifySync();
    }
  }

  String? getActiveStretchGame() => _prefs?.getString(_keyActiveStretchGame);

  Future<void> saveActiveStretchGame(String jsonState) async {
    _activeGameUpdatedAtMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    await _prefs?.setString(_keyActiveStretchGame, jsonState);
    await _prefs?.setInt(_keyActiveGameUpdatedAtMs, _activeGameUpdatedAtMs);
    _notifySync();
  }

  Future<void> clearActiveStretchGame() async {
    _activeGameUpdatedAtMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    await _prefs?.remove(_keyActiveStretchGame);
    await _prefs?.setInt(_keyActiveGameUpdatedAtMs, _activeGameUpdatedAtMs);
    _notifySync();
  }

  // Compatibility accessors
  int getVortexHighScore() => 0;
  Future<void> saveVortexHighScore(int score) async {}

  // Daily Streak tracking
  int getDailyStreak() => _dailyStreak;
  String? getLastDailyDate() => _lastDailyDate;

  bool isDailyCompletedToday(String todayStr) => _lastDailyDate == todayStr;

  Future<void> recordDailyCompleted(String todayStr) async {
    if (_lastDailyDate == todayStr) return; // already completed today

    if (_lastDailyDate != null) {
      final lastDate = DateTime.tryParse(_lastDailyDate!);
      final today = DateTime.tryParse(todayStr);
      if (lastDate != null && today != null) {
        final diff = today.difference(lastDate).inDays;
        if (diff == 1) {
          _dailyStreak++;
        } else if (diff == 2 && _streakShields > 0) {
          // Consume 1 Matcha Streak Shield to rescue a 1-day gap
          _streakShields--;
          await _prefs?.setInt(_keyStreakShields, _streakShields);
          _dailyStreak++;
        } else {
          _dailyStreak = 1; // reset streak if skipped >1 day or no shield left
        }
      } else {
        _dailyStreak = 1;
      }
    } else {
      _dailyStreak = 1;
    }
    _lastDailyDate = todayStr;
    await _prefs?.setInt(_keyDailyStreak, _dailyStreak);
    await _prefs?.setString(_keyLastDailyDate, todayStr);
    await addChefExp(10); // Daily play EXP bonus
    _notifySync();
  }

  // Chef EXP, Mode Discovery & Streak Shield meta-progression
  int get chefExp => _chefExp;
  int get chefLevel => (_chefExp ~/ 100) + 1;
  int get expIntoCurrentLevel => _chefExp % 100;
  int get expForNextLevel => 100;
  int get streakShields => _streakShields;
  bool get pwaInstallBonusClaimed => _pwaInstallBonusClaimed;
  int get modesTriedMask => _modesTriedMask;

  int get modesTriedCount {
    var count = 0;
    for (var i = 0; i < discoverableModes.length; i++) {
      if ((_modesTriedMask & (1 << i)) != 0) count++;
    }
    return count;
  }

  bool hasTriedMode(String modeId) {
    final idx = discoverableModes.indexOf(modeId);
    if (idx < 0) return false;
    return (_modesTriedMask & (1 << idx)) != 0;
  }

  /// Marks a game mode as tried; grants +50 EXP on first discovery.
  Future<bool> markModeTried(String modeId) async {
    final idx = discoverableModes.indexOf(modeId);
    if (idx < 0) return false;
    final bit = 1 << idx;
    if ((_modesTriedMask & bit) != 0) return false;
    _modesTriedMask |= bit;
    await _prefs?.setInt(_keyModesTriedMask, _modesTriedMask);
    await addChefExp(50);
    _notifySync();
    return true;
  }

  Future<void> addChefExp(int amount) async {
    if (amount <= 0) return;
    _chefExp = (_chefExp + amount).clamp(0, 10000000);
    await _prefs?.setInt(_keyChefExp, _chefExp);
  }

  Future<void> awardStreakShield([int count = 1]) async {
    if (count <= 0) return;
    _streakShields = (_streakShields + count).clamp(0, 9);
    await _prefs?.setInt(_keyStreakShields, _streakShields);
    _notifySync();
  }

  /// Claims a one-time +100 EXP & +1 Streak Shield reward for pinning the PWA.
  Future<bool> claimPwaInstallBonus() async {
    if (_pwaInstallBonusClaimed) return false;
    _pwaInstallBonusClaimed = true;
    await _prefs?.setBool(_keyPwaInstallBonusClaimed, true);
    await awardStreakShield(1);
    await addChefExp(100);
    _notifySync();
    return true;
  }

  // Bento Labyrinth mode progress
  int getLabyrinthStars(int levelIndex) => _labyrinthBestStars[levelIndex] ?? 0;

  Future<void> saveLabyrinthStars(int levelIndex, int stars) async {
    final cur = _labyrinthBestStars[levelIndex] ?? 0;
    if (stars > cur) {
      _labyrinthBestStars[levelIndex] = stars;
      await _prefs?.setInt('$_keyLabyrinthStarsPrefix$levelIndex', stars);
    }
  }

  // Bento Quest / Stage mode progress
  int getQuestStageUnlocked() => _questStage;

  Future<void> saveQuestStageUnlocked(int stage) async {
    if (stage > _questStage) {
      _questStage = stage;
      await _prefs?.setInt(_keyQuestStage, stage);
    }
  }

  int getMazeStars(int levelIndex) => _mazeBestStars[levelIndex] ?? 0;

  Future<void> saveMazeStars(int levelIndex, int stars) async {
    final current = _mazeBestStars[levelIndex] ?? 0;
    if (stars > current) {
      _mazeBestStars[levelIndex] = stars;
      await _prefs?.setInt('$_keyMazeStarsPrefix$levelIndex', stars);
    }
  }

  Future<void> resetProgress() async {
    _bestDeviations.clear();
    _completedLevels.clear();
    _completedLevels.add(1);
    _stretchHighScore = 0;
    _spinSwapHighScore = 0;
    _spinSwapFixedStage = 1;
    _macroSwapHighScore = 0;
    _bridgeRunnerHighScore = 0;
    _bridgeRunnerBestStage = 1;
    _dailyStreak = 0;
    _lastDailyDate = null;
    _questStage = 1;
    _chefExp = 0;
    _modesTriedMask = 0;
    _streakShields = 1;
    _pwaInstallBonusClaimed = false;
    _mazeBestStars.clear();
    _labyrinthBestStars.clear();

    if (_prefs != null) {
      await _prefs!.remove(_keyCompletedLevels);
      await _prefs!.remove(_keyStretchHighScore);
      await _prefs!.remove(_keySpinSwapHighScore);
      await _prefs!.remove(_keySpinSwapFixedStage);
      await _prefs!.remove(_keyMacroSwapHighScore);
      await _prefs!.remove(_keyBridgeRunnerHighScore);
      await _prefs!.remove(_keyBridgeRunnerBestStage);
      await _prefs!.remove(_keyActiveStretchGame);
      await _prefs!.remove(_keyDailyStreak);
      await _prefs!.remove(_keyLastDailyDate);
      await _prefs!.remove(_keyQuestStage);
      await _prefs!.remove(_keyChefExp);
      await _prefs!.remove(_keyModesTriedMask);
      await _prefs!.remove(_keyStreakShields);
      await _prefs!.remove(_keyPwaInstallBonusClaimed);
      final keys = _prefs!.getKeys();
      for (final key in keys) {
        if (key.startsWith(_keyBestDevPrefix) ||
            key.startsWith(_keyMazeStarsPrefix) ||
            key.startsWith(_keyLabyrinthStarsPrefix)) {
          await _prefs!.remove(key);
        }
      }
    }
  }

  /// Exports all progression, preferences, and active Classic Bento board for Supabase sync.
  Map<String, dynamic> toCloudPayload() {
    return {
      'v': 1,
      'scores': {
        'stretch': _stretchHighScore,
        'spin_swap': _spinSwapHighScore,
        'spin_swap_stage': _spinSwapFixedStage,
        'macro_swap': _macroSwapHighScore,
        'bridge_runner': _bridgeRunnerHighScore,
        'bridge_runner_stage': _bridgeRunnerBestStage,
        'quest_stage': _questStage,
      },
      'streak': {
        'count': _dailyStreak,
        'last_date': _lastDailyDate,
        'shields': _streakShields,
      },
      'meta': {
        'chef_exp': _chefExp,
        'modes_tried_mask': _modesTriedMask,
        'pwa_bonus_claimed': _pwaInstallBonusClaimed,
      },
      'completed_levels': _completedLevels.toList()..sort(),
      'best_deviations': {
        for (final e in _bestDeviations.entries) e.key.toString(): e.value,
      },
      'maze_stars': {
        for (final e in _mazeBestStars.entries) e.key.toString(): e.value,
      },
      'labyrinth_stars': {
        for (final e in _labyrinthBestStars.entries) e.key.toString(): e.value,
      },
      'active_stretch_game': getActiveStretchGame(),
      'active_game_updated_at_ms': _activeGameUpdatedAtMs,
      'prefs_updated_at_ms': _prefsUpdatedAtMs,
      'prefs': {
        'is_light_theme': _isLightTheme,
        'selected_bgm_track': _selectedBgmTrack,
        'is_music_enabled': _isMusicEnabled,
        'is_sound_enabled': _isSoundEnabled,
        'enable_wasabi': _enableWasabi,
        'enable_phantom': _enablePhantom,
        'enable_locked_pieces': _enableLockedPieces,
        'enable_placement_timer': _enablePlacementTimer,
        'placement_timer_seconds': _placementTimerSeconds,
        'enable_frozen_glaze': _enableFrozenGlaze,
        'enable_chili_bomb': _enableChiliBomb,
        'enable_mystery_steam': _enableMysterySteam,
        'enable_mirror_rotation': _enableMirrorRotation,
        'enable_group_rotation': _enableGroupRotation,
        'enable_quadrant_blackout': _enableQuadrantBlackout,
        'enable_sushi_swap_row': _enableSushiSwapRow,
        'enable_spelling_bee_row': _enableSpellingBeeRow,
        'enable_bonus_tiles': _enableBonusTiles,
      },
    };
  }

  /// Deterministically merges a remote cloud save into local storage without losing offline progress.
  Future<void> mergeFromCloudPayload(Map<String, dynamic> remote) async {
    final scores = remote['scores'];
    if (scores is Map<String, dynamic>) {
      final s = scores['stretch'];
      if (s is int && s > _stretchHighScore) {
        _stretchHighScore = s;
        await _prefs?.setInt(_keyStretchHighScore, s);
      }
      final ss = scores['spin_swap'];
      if (ss is int && ss > _spinSwapHighScore && ss >= 0) {
        _spinSwapHighScore = ss;
        await _prefs?.setInt(_keySpinSwapHighScore, ss);
      }
      final sss = scores['spin_swap_stage'];
      if (sss is int && sss.clamp(1, 999) > _spinSwapFixedStage) {
        _spinSwapFixedStage = sss.clamp(1, 999);
        await _prefs?.setInt(_keySpinSwapFixedStage, _spinSwapFixedStage);
      }
      final ms = scores['macro_swap'];
      if (ms is int && ms > _macroSwapHighScore && ms >= 0) {
        _macroSwapHighScore = ms;
        await _prefs?.setInt(_keyMacroSwapHighScore, ms);
      }
      final br = scores['bridge_runner'];
      if (br is int && br.clamp(0, 10000000) > _bridgeRunnerHighScore) {
        _bridgeRunnerHighScore = br.clamp(0, 10000000);
        await _prefs?.setInt(_keyBridgeRunnerHighScore, _bridgeRunnerHighScore);
      }
      final brs = scores['bridge_runner_stage'];
      if (brs is int && brs.clamp(1, 999) > _bridgeRunnerBestStage) {
        _bridgeRunnerBestStage = brs.clamp(1, 999);
        await _prefs?.setInt(_keyBridgeRunnerBestStage, _bridgeRunnerBestStage);
      }
      final qs = scores['quest_stage'];
      if (qs is int && qs > _questStage) {
        _questStage = qs;
        await _prefs?.setInt(_keyQuestStage, qs);
      }
    }

    final streak = remote['streak'];
    if (streak is Map<String, dynamic>) {
      final rCount = streak['count'];
      final rDate = streak['last_date'];
      final rShields = streak['shields'];
      if (rShields is int && rShields.clamp(0, 9) > _streakShields) {
        _streakShields = rShields.clamp(0, 9);
        await _prefs?.setInt(_keyStreakShields, _streakShields);
      }
      if (rDate is String && rDate.isNotEmpty) {
        final remoteDt = DateTime.tryParse(rDate);
        final localDt = _lastDailyDate != null ? DateTime.tryParse(_lastDailyDate!) : null;
        if (remoteDt != null &&
            (localDt == null ||
                remoteDt.isAfter(localDt) ||
                (remoteDt.isAtSameMomentAs(localDt) && rCount is int && rCount > _dailyStreak))) {
          _lastDailyDate = rDate;
          if (rCount is int && rCount >= 0) {
            _dailyStreak = rCount;
            await _prefs?.setInt(_keyDailyStreak, _dailyStreak);
          }
          await _prefs?.setString(_keyLastDailyDate, rDate);
        }
      }
    }

    final meta = remote['meta'];
    if (meta is Map<String, dynamic>) {
      final rExp = meta['chef_exp'];
      if (rExp is int && rExp.clamp(0, 10000000) > _chefExp) {
        _chefExp = rExp.clamp(0, 10000000);
        await _prefs?.setInt(_keyChefExp, _chefExp);
      }
      final rMask = meta['modes_tried_mask'];
      if (rMask is int) {
        final mergedMask = _modesTriedMask | rMask;
        if (mergedMask != _modesTriedMask) {
          _modesTriedMask = mergedMask;
          await _prefs?.setInt(_keyModesTriedMask, _modesTriedMask);
        }
      }
      if (meta['pwa_bonus_claimed'] == true && !_pwaInstallBonusClaimed) {
        _pwaInstallBonusClaimed = true;
        await _prefs?.setBool(_keyPwaInstallBonusClaimed, true);
      }
    }

    final completed = remote['completed_levels'];
    if (completed is List) {
      var changed = false;
      for (final item in completed) {
        if (item is int && _completedLevels.add(item)) {
          changed = true;
        }
      }
      if (changed) {
        await _prefs?.setStringList(
          _keyCompletedLevels,
          _completedLevels.map((e) => e.toString()).toList(),
        );
      }
    }

    final devs = remote['best_deviations'];
    if (devs is Map<String, dynamic>) {
      for (final entry in devs.entries) {
        final id = int.tryParse(entry.key);
        final val = entry.value;
        if (id != null && val is num) {
          final d = val.toDouble();
          final cur = _bestDeviations[id];
          if (cur == null || d < cur) {
            _bestDeviations[id] = d;
            await _prefs?.setDouble('$_keyBestDevPrefix$id', d);
          }
        }
      }
    }

    final maze = remote['maze_stars'];
    if (maze is Map<String, dynamic>) {
      for (final entry in maze.entries) {
        final id = int.tryParse(entry.key);
        final val = entry.value;
        if (id != null && val is int && val > (_mazeBestStars[id] ?? 0)) {
          _mazeBestStars[id] = val;
          await _prefs?.setInt('$_keyMazeStarsPrefix$id', val);
        }
      }
    }

    final lab = remote['labyrinth_stars'];
    if (lab is Map<String, dynamic>) {
      for (final entry in lab.entries) {
        final id = int.tryParse(entry.key);
        final val = entry.value;
        if (id != null && val is int && val > (_labyrinthBestStars[id] ?? 0)) {
          _labyrinthBestStars[id] = val;
          await _prefs?.setInt('$_keyLabyrinthStarsPrefix$id', val);
        }
      }
    }

    final remoteActiveMs = remote['active_game_updated_at_ms'];
    if (remoteActiveMs is int && remoteActiveMs > _activeGameUpdatedAtMs) {
      _activeGameUpdatedAtMs = remoteActiveMs;
      await _prefs?.setInt(_keyActiveGameUpdatedAtMs, remoteActiveMs);
      final activeJson = remote['active_stretch_game'];
      if (activeJson is String && activeJson.isNotEmpty) {
        // Validate JSON before persisting
        try {
          jsonDecode(activeJson);
          await _prefs?.setString(_keyActiveStretchGame, activeJson);
        } catch (_) {}
      } else {
        await _prefs?.remove(_keyActiveStretchGame);
      }
    }

    final remotePrefsMs = remote['prefs_updated_at_ms'];
    final rPrefs = remote['prefs'];
    if (remotePrefsMs is int && remotePrefsMs > _prefsUpdatedAtMs && rPrefs is Map<String, dynamic>) {
      _prefsUpdatedAtMs = remotePrefsMs;
      await _prefs?.setInt(_keyPrefsUpdatedAtMs, remotePrefsMs);

      if (rPrefs['is_light_theme'] is bool) {
        await setLightTheme(rPrefs['is_light_theme'] as bool);
      }
      if (rPrefs['selected_bgm_track'] is String) {
        await setSelectedBgmTrack(rPrefs['selected_bgm_track'] as String);
      }
      if (rPrefs['is_music_enabled'] is bool) {
        await setMusicEnabled(rPrefs['is_music_enabled'] as bool);
      }
      if (rPrefs['is_sound_enabled'] is bool) {
        await setSoundEnabled(rPrefs['is_sound_enabled'] as bool);
      }
      if (rPrefs['enable_wasabi'] is bool) {
        _enableWasabi = rPrefs['enable_wasabi'] as bool;
        await _prefs?.setBool(_keyEnableWasabi, _enableWasabi);
      }
      if (rPrefs['enable_phantom'] is bool) {
        _enablePhantom = rPrefs['enable_phantom'] as bool;
        await _prefs?.setBool(_keyEnablePhantom, _enablePhantom);
      }
      if (rPrefs['enable_locked_pieces'] is bool) {
        _enableLockedPieces = rPrefs['enable_locked_pieces'] as bool;
        await _prefs?.setBool(_keyEnableLockedPieces, _enableLockedPieces);
      }
      if (rPrefs['enable_placement_timer'] is bool) {
        _enablePlacementTimer = rPrefs['enable_placement_timer'] as bool;
        await _prefs?.setBool(_keyEnablePlacementTimer, _enablePlacementTimer);
      }
      if (rPrefs['placement_timer_seconds'] is int) {
        final sec = rPrefs['placement_timer_seconds'] as int;
        if (sec == 6 || sec == 8 || sec == 12) {
          _placementTimerSeconds = sec;
          await _prefs?.setInt(_keyPlacementTimerSeconds, sec);
        }
      }
      if (rPrefs['enable_frozen_glaze'] is bool) {
        _enableFrozenGlaze = rPrefs['enable_frozen_glaze'] as bool;
        await _prefs?.setBool(_keyEnableFrozenGlaze, _enableFrozenGlaze);
      }
      if (rPrefs['enable_chili_bomb'] is bool) {
        _enableChiliBomb = rPrefs['enable_chili_bomb'] as bool;
        await _prefs?.setBool(_keyEnableChiliBomb, _enableChiliBomb);
      }
      if (rPrefs['enable_mystery_steam'] is bool) {
        _enableMysterySteam = rPrefs['enable_mystery_steam'] as bool;
        await _prefs?.setBool(_keyEnableMysterySteam, _enableMysterySteam);
      }
      if (rPrefs['enable_mirror_rotation'] is bool) {
        _enableMirrorRotation = rPrefs['enable_mirror_rotation'] as bool;
        await _prefs?.setBool(_keyEnableMirrorRotation, _enableMirrorRotation);
      }
      if (rPrefs['enable_group_rotation'] is bool) {
        _enableGroupRotation = rPrefs['enable_group_rotation'] as bool;
        await _prefs?.setBool(_keyEnableGroupRotation, _enableGroupRotation);
      }
      if (rPrefs['enable_quadrant_blackout'] is bool) {
        _enableQuadrantBlackout = rPrefs['enable_quadrant_blackout'] as bool;
        await _prefs?.setBool(_keyEnableQuadrantBlackout, _enableQuadrantBlackout);
      }
      if (rPrefs['enable_sushi_swap_row'] is bool) {
        _enableSushiSwapRow = rPrefs['enable_sushi_swap_row'] as bool;
        await _prefs?.setBool(_keyEnableSushiSwapRow, _enableSushiSwapRow);
      }
      if (rPrefs['enable_spelling_bee_row'] is bool) {
        _enableSpellingBeeRow = rPrefs['enable_spelling_bee_row'] as bool;
        await _prefs?.setBool(_keyEnableSpellingBeeRow, _enableSpellingBeeRow);
      }
      if (rPrefs['enable_bonus_tiles'] is bool) {
        _enableBonusTiles = rPrefs['enable_bonus_tiles'] as bool;
        await _prefs?.setBool(_keyEnableBonusTiles, _enableBonusTiles);
      }
    }
  }
}
