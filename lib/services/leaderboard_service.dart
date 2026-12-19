import 'dart:convert';
import 'dart:math';
import 'dart:ui';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'storage_manager.dart';

class LeaderboardEntry {
  final String id;
  final String name;
  final String countryCode;
  final int score;
  final int gridSize;
  final String gameId;
  final DateTime achievedAt;
  final DateTime? crownedAt;

  const LeaderboardEntry({
    required this.id,
    required this.name,
    required this.countryCode,
    required this.score,
    this.gridSize = 8,
    this.gameId = LeaderboardService.gameClassicBento,
    required this.achievedAt,
    this.crownedAt,
  });

  int daysAtTopOne({DateTime? now}) {
    final ref = (crownedAt ?? achievedAt).toUtc();
    final current = (now ?? DateTime.now()).toUtc();
    final diff = current.difference(ref).inDays;
    return max(1, diff + 1);
  }

  String get formattedDate {
    final d = achievedAt.toLocal();
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final dd = d.day.toString().padLeft(2, '0');
    return '$dd-${months[d.month - 1]}-${d.year}';
  }

  String get countryFlag => LeaderboardService.flagForCountry(countryCode);

  Map<String, dynamic> toJson() => {
        'id': id,
        'player_name': name,
        'country_code': countryCode,
        'score': score,
        'grid_size': gridSize,
        'game_id': gameId,
        'achieved_at': achievedAt.toUtc().toIso8601String(),
        if (crownedAt != null) 'crowned_at': crownedAt!.toUtc().toIso8601String(),
      };

  static LeaderboardEntry? fromJson(Map<String, dynamic> json) {
    final rawName = json['player_name'] ?? json['name'];
    final rawCountry = json['country_code'] ?? json['countryCode'];
    final rawScore = json['score'];
    if (rawName is! String || rawScore is! int) return null;
    if (rawScore < 0 || rawScore > 10000000) return null;

    final cleanName = LeaderboardService.sanitizeName(rawName);
    if (cleanName.isEmpty) return null;

    final cleanCountry = LeaderboardService.sanitizeCountryCode(
      rawCountry is String ? rawCountry : 'SG',
    );

    final rawGrid = json['grid_size'] ?? json['gridSize'];
    final grid = (rawGrid is int && rawGrid >= 1 && rawGrid <= 100) ? rawGrid : 8;

    final rawGame = json['game_id'] ?? json['gameId'];
    final gameId = rawGame is String
        ? LeaderboardService.sanitizeGameId(rawGame)
        : LeaderboardService.gameClassicBento;

    final achievedRaw = json['achieved_at'] ?? json['achievedAt'];
    final achieved = achievedRaw is String
        ? (DateTime.tryParse(achievedRaw) ?? DateTime.now().toUtc())
        : DateTime.now().toUtc();

    final crownedRaw = json['crowned_at'] ?? json['crownedAt'];
    final crowned = crownedRaw is String ? DateTime.tryParse(crownedRaw) : null;

    return LeaderboardEntry(
      id: (json['id'] ?? '${cleanName}_$rawScore').toString(),
      name: cleanName,
      countryCode: cleanCountry,
      score: rawScore,
      gridSize: grid,
      gameId: gameId,
      achievedAt: achieved,
      crownedAt: crowned,
    );
  }
}

class LeaderboardService {
  static final LeaderboardService _instance = LeaderboardService._internal();
  factory LeaderboardService() => _instance;
  LeaderboardService._internal();

  static const String _defaultSupabaseUrl = 'https://ilvfxxfuxglsjzzogbwm.supabase.co';
  static const String _defaultSupabaseKey = 'sb_publishable_PvK_bZ99sK9bh7CzswsGSw_LM4KdpcF';

  static const String _supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: _defaultSupabaseUrl,
  );
  static const String _supabaseKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: _defaultSupabaseKey,
  );

  static const String gameClassicBento = 'bento_stretch';
  static const String gameSpinSwap = 'spin_swap';
  static const String gameMacroSwap = 'macro_swap';
  static const String gameBridgeRunner = 'bridge_runner';

  static const List<(String id, String label, String emoji)> supportedGames = [
    (gameClassicBento, 'Classic Bento', '🍱'),
    (gameSpinSwap, 'Spin & Swap', '🍣'),
    (gameMacroSwap, 'Block Swap', '🧊'),
    (gameBridgeRunner, 'Bridge Runner', '🏃'),
  ];

  static String sanitizeGameId(String raw) {
    final clean = raw.trim().toLowerCase();
    for (final g in supportedGames) {
      if (g.$1 == clean) return clean;
    }
    return gameClassicBento;
  }

  static const String _keyCachedEntriesPrefix = 'bento_leaderboard_cache_v2_';
  static const String _keySyncedBestPrefix = 'bento_leaderboard_synced_best_v1_';
  static const String _keyPlayerName = 'bento_leaderboard_player_name';
  static const String _keyPlayerCountry = 'bento_leaderboard_player_country';

  static final LeaderboardEntry seedTopEntry = LeaderboardEntry(
    id: 'seed-aileen-20261113',
    name: 'Aileen',
    countryCode: 'SG',
    score: 68230,
    gridSize: 8,
    gameId: gameClassicBento,
    achievedAt: DateTime.utc(2026, 11, 13),
    crownedAt: DateTime.utc(2026, 11, 13),
  );

  static const List<(String code, String label)> supportedCountries = [
    ('SG', 'Singapore'),
    ('MY', 'Malaysia'),
    ('US', 'United States'),
    ('GB', 'United Kingdom'),
    ('JP', 'Japan'),
    ('KR', 'South Korea'),
    ('AU', 'Australia'),
    ('CA', 'Canada'),
    ('ID', 'Indonesia'),
    ('TH', 'Thailand'),
    ('PH', 'Philippines'),
    ('VN', 'Vietnam'),
    ('IN', 'India'),
    ('TW', 'Taiwan'),
    ('HK', 'Hong Kong'),
    ('DE', 'Germany'),
    ('FR', 'France'),
  ];

  final Map<String, List<LeaderboardEntry>> _cacheByGame = {};
  bool _hasSeededRemote = false;
  DateTime? _lastHeartbeatAt;
  bool _isSyncing = false;

  static String flagForCountry(String code) {
    final upper = sanitizeCountryCode(code);
    final first = upper.codeUnitAt(0) - 0x41 + 0x1F1E6;
    final second = upper.codeUnitAt(1) - 0x41 + 0x1F1E6;
    return String.fromCharCodes([first, second]);
  }

  static const List<String> _blockedNameTerms = [
    'fuck', 'shit', 'bitch', 'asshole', 'cunt', 'nigger', 'faggot', 'retard', 'slut', 'whore',
  ];

  static String sanitizeName(String raw) {
    final stripped = raw
        .replaceAll(RegExp(r'[\x00-\x1F\x7F<>]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final lower = stripped.toLowerCase();
    for (final term in _blockedNameTerms) {
      if (lower.contains(term)) {
        return '';
      }
    }
    if (stripped.length > 18) {
      return stripped.substring(0, 18).trim();
    }
    return stripped;
  }

  static String sanitizeCountryCode(String raw) {
    final upper = raw.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z]'), '');
    if (upper.length == 2) return upper;
    return 'SG';
  }

  Future<String> getSavedPlayerName() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyPlayerName) ?? '';
  }

  Future<String> getSavedCountryCode() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_keyPlayerCountry);
    if (saved != null && saved.length == 2) return saved;
    final localeCountry = PlatformDispatcher.instance.locale.countryCode;
    return sanitizeCountryCode(localeCountry ?? 'SG');
  }

  Future<void> savePlayerProfile(String name, String countryCode) async {
    final prefs = await SharedPreferences.getInstance();
    final cleanName = sanitizeName(name);
    final cleanCountry = sanitizeCountryCode(countryCode);
    if (cleanName.length >= 2) {
      await prefs.setString(_keyPlayerName, cleanName);
    }
    await prefs.setString(_keyPlayerCountry, cleanCountry);
  }

  /// Builds REST headers compatible with both new opaque `sb_publishable_*` keys
  /// (apikey only) and legacy HS256 JWT `eyJ...` keys (apikey + Bearer).
  static Map<String, String> buildSupabaseHeaders(String apiKey) {
    final headers = <String, String>{
      'apikey': apiKey,
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (apiKey.startsWith('eyJ')) {
      headers['Authorization'] = 'Bearer $apiKey';
    }
    return headers;
  }

  Map<String, String> get _headers => buildSupabaseHeaders(_supabaseKey);

  Uri _restUri([String query = '']) {
    final base = _supabaseUrl.endsWith('/') ? _supabaseUrl.substring(0, _supabaseUrl.length - 1) : _supabaseUrl;
    return Uri.parse('$base/rest/v1/bento_leaderboard$query');
  }

  Uri _rpcUri(String fnName) {
    final base = _supabaseUrl.endsWith('/') ? _supabaseUrl.substring(0, _supabaseUrl.length - 1) : _supabaseUrl;
    return Uri.parse('$base/rest/v1/rpc/$fnName');
  }

  static String playerGameKey(String name, String countryCode, String gameId) =>
      '${sanitizeName(name).toLowerCase()}|${sanitizeCountryCode(countryCode)}|${sanitizeGameId(gameId)}';

  /// Collapses repeated rows for the same (player_name, country_code, game_id),
  /// keeping only the player's highest score (earliest achievedAt on ties).
  static List<LeaderboardEntry> deduplicateEntries(List<LeaderboardEntry> entries) {
    final bestByKey = <String, LeaderboardEntry>{};
    for (final e in entries) {
      final key = playerGameKey(e.name, e.countryCode, e.gameId);
      final cur = bestByKey[key];
      if (cur == null) {
        bestByKey[key] = e;
        continue;
      }
      final replace = e.score > cur.score ||
          (e.score == cur.score && e.achievedAt.isBefore(cur.achievedAt));
      if (replace) {
        bestByKey[key] = LeaderboardEntry(
          id: e.id,
          name: e.name,
          countryCode: e.countryCode,
          score: e.score,
          gridSize: e.gridSize,
          gameId: e.gameId,
          achievedAt: e.achievedAt,
          crownedAt: e.crownedAt ?? cur.crownedAt,
        );
      } else if (cur.crownedAt == null && e.crownedAt != null) {
        bestByKey[key] = LeaderboardEntry(
          id: cur.id,
          name: cur.name,
          countryCode: cur.countryCode,
          score: cur.score,
          gridSize: cur.gridSize,
          gameId: cur.gameId,
          achievedAt: cur.achievedAt,
          crownedAt: e.crownedAt,
        );
      }
    }
    return bestByKey.values.toList();
  }

  /// Fetches top 50 deduplicated scores for [gameId] in a single network request (no N+1) with local cache fallback.
  Future<(List<LeaderboardEntry> entries, bool isLiveCloud)> fetchTopScores({
    String gameId = gameClassicBento,
    http.Client? client,
  }) async {
    final cleanGameId = sanitizeGameId(gameId);
    final local = await _loadLocalCache(cleanGameId);
    final httpClient = client ?? http.Client();
    final shouldClose = client == null;

    try {
      final uri = _restUri(
        '?select=id,player_name,country_code,score,grid_size,game_id,achieved_at,crowned_at'
        '&game_id=eq.$cleanGameId&order=score.desc,achieved_at.asc&limit=150',
      );
      var resp = await httpClient.get(uri, headers: _headers).timeout(const Duration(seconds: 6));

      // Backwards-compatible fallback if Supabase table doesn't have game_id column yet
      if (resp.statusCode == 400 && cleanGameId == gameClassicBento) {
        final legacyUri = _restUri(
          '?select=id,player_name,country_code,score,grid_size,achieved_at,crowned_at'
          '&order=score.desc,achieved_at.asc&limit=150',
        );
        resp = await httpClient.get(legacyUri, headers: _headers).timeout(const Duration(seconds: 6));
      }

      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final decoded = jsonDecode(resp.body);
        if (decoded is List) {
          final parsed = <LeaderboardEntry>[];
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final entry = LeaderboardEntry.fromJson(item);
              if (entry != null && entry.gameId == cleanGameId) {
                parsed.add(entry);
              }
            }
          }

          // If remote table is empty for Classic Bento, seed Aileen's #1 entry once
          if (parsed.isEmpty && cleanGameId == gameClassicBento && !_hasSeededRemote) {
            _hasSeededRemote = true;
            await _postEntryToRemote(httpClient, seedTopEntry);
            parsed.add(seedTopEntry);
          }

          final merged = _mergeWithSeedIfEmpty(parsed, cleanGameId);
          await _saveLocalCache(merged, cleanGameId);
          return (merged, true);
        }
      }
    } catch (_) {
      // Network offline or table not yet created: gracefully use local cache + seed
    } finally {
      if (shouldClose) httpClient.close();
    }

    return (local, false);
  }

  Future<(List<LeaderboardEntry> entries, bool syncedToCloud, String? error)> submitScore({
    required String name,
    required String countryCode,
    required int score,
    int gridSize = 8,
    String gameId = gameClassicBento,
    http.Client? client,
  }) async {
    final cleanGameId = sanitizeGameId(gameId);
    final cleanName = sanitizeName(name);
    if (cleanName.length < 2) {
      return (await _loadLocalCache(cleanGameId), false, 'Please enter at least 2 characters for your name.');
    }
    if (score < 0 || score > 10000000) {
      return (await _loadLocalCache(cleanGameId), false, 'Score out of valid range.');
    }

    final cleanCountry = sanitizeCountryCode(countryCode);
    await savePlayerProfile(cleanName, cleanCountry);

    final (existing, existingIsLive) = await fetchTopScores(gameId: cleanGameId, client: client);
    final targetKey = playerGameKey(cleanName, cleanCountry, cleanGameId);
    int? existingPlayerBest;
    for (final e in existing) {
      if (playerGameKey(e.name, e.countryCode, e.gameId) == targetKey) {
        if (existingPlayerBest == null || e.score > existingPlayerBest) {
          existingPlayerBest = e.score;
        }
      }
    }

    // Prevent duplicate row insertion when the player's equal/higher score is already recorded on live cloud
    if (existingIsLive && existingPlayerBest != null && existingPlayerBest >= score) {
      await _recordSyncedBest(cleanGameId, existingPlayerBest);
      return (
        existing,
        true,
        existingPlayerBest == score
            ? '✅ Score ($score pts) is already on Global Scoreboard!'
            : '✅ Higher score ($existingPlayerBest pts) is already recorded!',
      );
    }

    final currentTopScore = existing.isNotEmpty ? existing.first.score : 0;
    final now = DateTime.now().toUtc();
    final isNewTopOne = score > currentTopScore;

    final newEntry = LeaderboardEntry(
      id: 'local-${now.microsecondsSinceEpoch}',
      name: cleanName,
      countryCode: cleanCountry,
      score: score,
      gridSize: gridSize.clamp(1, 100),
      gameId: cleanGameId,
      achievedAt: now,
      crownedAt: isNewTopOne ? now : null,
    );

    final httpClient = client ?? http.Client();
    final shouldClose = client == null;
    var synced = false;
    try {
      synced = await _postEntryToRemote(httpClient, newEntry);
    } finally {
      if (shouldClose) httpClient.close();
    }

    if (synced) {
      await _recordSyncedBest(cleanGameId, score);
      final (refreshed, isLive) = await fetchTopScores(gameId: cleanGameId, client: client);
      return (refreshed, isLive, null);
    }

    // Fallback: deduplicate and merge into local cache
    final mergedLocal = _mergeWithSeedIfEmpty([...existing, newEntry], cleanGameId);
    await _saveLocalCache(mergedLocal, cleanGameId);
    return (mergedLocal, false, null);
  }

  Future<bool> _postEntryToRemote(http.Client client, LeaderboardEntry entry) async {
    try {
      // 1. Prefer idempotent server-side upsert RPC when available (prevents duplicate player rows)
      final rpcPayload = <String, dynamic>{
        'p_player_name': entry.name,
        'p_country_code': entry.countryCode,
        'p_score': entry.score,
        'p_grid_size': entry.gridSize,
        'p_game_id': entry.gameId,
        'p_achieved_at': entry.achievedAt.toUtc().toIso8601String(),
        if (entry.crownedAt != null) 'p_crowned_at': entry.crownedAt!.toUtc().toIso8601String(),
      };
      final rpcResp = await client
          .post(
            _rpcUri('bento_submit_score'),
            headers: _headers,
            body: jsonEncode(rpcPayload),
          )
          .timeout(const Duration(seconds: 6));
      if (rpcResp.statusCode >= 200 && rpcResp.statusCode < 300) {
        return true;
      }

      // 2. Fallback to direct table insert if RPC has not yet been deployed
      final payload = <String, dynamic>{
        'player_name': entry.name,
        'country_code': entry.countryCode,
        'score': entry.score,
        'grid_size': entry.gridSize,
        'game_id': entry.gameId,
        'achieved_at': entry.achievedAt.toUtc().toIso8601String(),
        if (entry.crownedAt != null) 'crowned_at': entry.crownedAt!.toUtc().toIso8601String(),
      };
      var resp = await client
          .post(
            _restUri(),
            headers: {..._headers, 'Prefer': 'return=representation'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 6));

      // Legacy fallback if Supabase table doesn't have game_id column yet
      if (resp.statusCode == 400 && entry.gameId == gameClassicBento) {
        payload.remove('game_id');
        resp = await client
            .post(
              _restUri(),
              headers: {..._headers, 'Prefer': 'return=representation'},
              body: jsonEncode(payload),
            )
            .timeout(const Duration(seconds: 6));
      }
      return resp.statusCode >= 200 && resp.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  List<LeaderboardEntry> _mergeWithSeedIfEmpty(List<LeaderboardEntry> list, String gameId) {
    final result = deduplicateEntries(list);
    if (result.isEmpty && gameId == gameClassicBento) {
      result.add(seedTopEntry);
    }
    result.sort((a, b) {
      final cmp = b.score.compareTo(a.score);
      if (cmp != 0) return cmp;
      return a.achievedAt.compareTo(b.achievedAt);
    });
    return result.take(50).toList();
  }

  Future<List<LeaderboardEntry>> _loadLocalCache(String gameId) async {
    final cached = _cacheByGame[gameId];
    if (cached != null && cached.isNotEmpty) return cached;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_keyCachedEntriesPrefix$gameId');
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final parsed = <LeaderboardEntry>[];
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final entry = LeaderboardEntry.fromJson(item);
              if (entry != null) parsed.add(entry);
            }
          }
          if (parsed.isNotEmpty) {
            final merged = _mergeWithSeedIfEmpty(parsed, gameId);
            _cacheByGame[gameId] = merged;
            return merged;
          }
        }
      }
    } catch (_) {}
    final fallback = gameId == gameClassicBento ? [seedTopEntry] : <LeaderboardEntry>[];
    _cacheByGame[gameId] = fallback;
    return fallback;
  }

  Future<void> _saveLocalCache(List<LeaderboardEntry> entries, String gameId) async {
    _cacheByGame[gameId] = entries;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '$_keyCachedEntriesPrefix$gameId',
        jsonEncode(entries.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<int> _getSyncedBest(String gameId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getInt('$_keySyncedBestPrefix$gameId') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<void> _recordSyncedBest(String gameId, int score) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cur = prefs.getInt('$_keySyncedBestPrefix$gameId') ?? 0;
      if (score > cur) {
        await prefs.setInt('$_keySyncedBestPrefix$gameId', score);
      }
    } catch (_) {}
  }

  /// Warms all game leaderboards in a single batch query (no N+1) to keep the
  /// free-tier Supabase project active and syncs any unsynced personal bests.
  Future<bool> pingAndSyncAllGames(
    StorageManager storage, {
    http.Client? client,
    bool force = false,
  }) async {
    if (_isSyncing) return false;
    final now = DateTime.now().toUtc();
    if (!force &&
        _lastHeartbeatAt != null &&
        now.difference(_lastHeartbeatAt!) < const Duration(minutes: 5)) {
      return false;
    }

    _isSyncing = true;
    _lastHeartbeatAt = now;
    final httpClient = client ?? http.Client();
    final shouldClose = client == null;
    var ok = false;

    try {
      final uri = _restUri(
        '?select=id,player_name,country_code,score,grid_size,game_id,achieved_at,crowned_at'
        '&order=score.desc,achieved_at.asc&limit=250',
      );
      final resp = await httpClient.get(uri, headers: _headers).timeout(const Duration(seconds: 6));
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        ok = true;
        final decoded = jsonDecode(resp.body);
        if (decoded is List) {
          final grouped = <String, List<LeaderboardEntry>>{
            for (final g in supportedGames) g.$1: <LeaderboardEntry>[],
          };
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final entry = LeaderboardEntry.fromJson(item);
              if (entry != null && grouped.containsKey(entry.gameId)) {
                grouped[entry.gameId]!.add(entry);
              }
            }
          }
          for (final g in supportedGames) {
            final merged = _mergeWithSeedIfEmpty(grouped[g.$1]!, g.$1);
            await _saveLocalCache(merged, g.$1);
          }
        }
      }

      // Auto-sync any new personal bests if player has a saved profile name
      final savedName = sanitizeName(await getSavedPlayerName());
      if (savedName.length >= 2) {
        final country = await getSavedCountryCode();
        final localBests = <(String gameId, int score, int gridSize)>[
          (gameClassicBento, storage.getStretchBlocksHighScore(), 8),
          (gameSpinSwap, storage.getSpinSwapHighScore(), 7),
          (gameMacroSwap, storage.getMacroSwapHighScore(), 8),
          (gameBridgeRunner, storage.getBridgeRunnerHighScore(), 19),
        ];
        for (final item in localBests) {
          if (item.$2 <= 0 || item.$2 > 10000000) continue;
          final topList = _cacheByGame[item.$1] ?? const <LeaderboardEntry>[];
          final targetKey = playerGameKey(savedName, country, item.$1);
          int remoteBest = 0;
          for (final e in topList) {
            if (playerGameKey(e.name, e.countryCode, e.gameId) == targetKey && e.score > remoteBest) {
              remoteBest = e.score;
            }
          }
          if (remoteBest > 0) {
            await _recordSyncedBest(item.$1, remoteBest);
          }
          final syncedBest = max(await _getSyncedBest(item.$1), remoteBest);
          if (item.$2 > syncedBest) {
            final currentTop = topList.isNotEmpty ? topList.first.score : 0;
            final entry = LeaderboardEntry(
              id: 'auto-${DateTime.now().toUtc().microsecondsSinceEpoch}',
              name: savedName,
              countryCode: country,
              score: item.$2,
              gridSize: item.$3,
              gameId: item.$1,
              achievedAt: DateTime.now().toUtc(),
              crownedAt: item.$2 > currentTop ? DateTime.now().toUtc() : null,
            );
            final posted = await _postEntryToRemote(httpClient, entry);
            if (posted) {
              await _recordSyncedBest(item.$1, item.$2);
            }
          }
        }
      }
    } catch (_) {
      // Offline or transient failure: ignore silently so gameplay is never blocked
    } finally {
      _isSyncing = false;
      if (shouldClose) httpClient.close();
    }
    return ok;
  }

  /// Automatically submits a new personal best to Supabase if the player has a saved name.
  Future<void> autoSubmitIfEligible({
    required String gameId,
    required int score,
    int gridSize = 8,
    http.Client? client,
  }) async {
    if (score <= 0 || score > 10000000) return;
    final cleanGameId = sanitizeGameId(gameId);
    final savedName = sanitizeName(await getSavedPlayerName());
    if (savedName.length < 2) return;
    final syncedBest = await _getSyncedBest(cleanGameId);
    if (score <= syncedBest) return;
    final country = await getSavedCountryCode();
    await submitScore(
      name: savedName,
      countryCode: country,
      score: score,
      gridSize: gridSize,
      gameId: cleanGameId,
      client: client,
    );
  }
}
