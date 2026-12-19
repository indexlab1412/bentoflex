import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'leaderboard_service.dart';
import 'storage_manager.dart';

enum CloudSyncState {
  idle,
  syncing,
  synced,
  offline,
  error,
}

class CloudSyncStatus {
  final CloudSyncState state;
  final DateTime? lastSyncedAt;
  final String? message;

  const CloudSyncStatus({
    this.state = CloudSyncState.idle,
    this.lastSyncedAt,
    this.message,
  });
}

/// Free-tier Supabase cross-device continuation service.
/// Uses a 12-character high-entropy Chef Sync Code (BENTO-XXXX-XXXX-XXXX)
/// hashed server-side inside SECURITY DEFINER Postgres RPCs.
class CloudSyncService {
  static final CloudSyncService _instance = CloudSyncService._internal();
  factory CloudSyncService() => _instance;
  CloudSyncService._internal();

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

  static const String _keySyncCode = 'bento_cloud_sync_code_v1';
  static const String _keyLastSyncedAt = 'bento_cloud_last_synced_at_v1';
  static const String _keyPlayerName = 'bento_leaderboard_player_name';
  static const String _keyPlayerCountry = 'bento_leaderboard_player_country';

  static const String _alphabet = '23456789ABCDEFGHJKMNPQRSTUVWXYZ';
  static final RegExp _validCodePattern = RegExp(
    r'^BENTO-[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{4}-[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{4}-[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{4}$',
  );

  final ValueNotifier<CloudSyncStatus> statusNotifier =
      ValueNotifier<CloudSyncStatus>(const CloudSyncStatus());

  String? _cachedSyncCode;
  DateTime? _lastPullAt;
  Timer? _debounceTimer;
  bool _isBusy = false;

  Map<String, String> get _headers => {
        'apikey': _supabaseKey,
        if (_supabaseKey.startsWith('eyJ')) 'Authorization': 'Bearer $_supabaseKey',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };

  Uri _rpcUri(String fnName) {
    final base = _supabaseUrl.endsWith('/')
        ? _supabaseUrl.substring(0, _supabaseUrl.length - 1)
        : _supabaseUrl;
    return Uri.parse('$base/rest/v1/rpc/$fnName');
  }

  /// Generates a 12-char high-entropy Chef Sync Code using Random.secure().
  static String generateSyncCode([Random? rng]) {
    final random = rng ?? Random.secure();
    String chunk() => List.generate(
          4,
          (_) => _alphabet[random.nextInt(_alphabet.length)],
        ).join();
    return 'BENTO-${chunk()}-${chunk()}-${chunk()}';
  }

  /// Normalizes user-entered codes (accepts with or without dashes/BENTO prefix).
  static String? normalizeSyncCode(String raw) {
    final upper = raw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    String body;
    if (upper.startsWith('BENTO') && upper.length == 17) {
      body = upper.substring(5);
    } else if (upper.length == 12) {
      body = upper;
    } else {
      return null;
    }
    final formatted =
        'BENTO-${body.substring(0, 4)}-${body.substring(4, 8)}-${body.substring(8, 12)}';
    return _validCodePattern.hasMatch(formatted) ? formatted : null;
  }

  static String maskSyncCode(String code) {
    if (!_validCodePattern.hasMatch(code)) return 'BENTO-••••-••••-••••';
    return 'BENTO-••••-••••-${code.substring(code.length - 4)}';
  }

  Future<String> getOrCreateSyncCode() async {
    if (_cachedSyncCode != null && _validCodePattern.hasMatch(_cachedSyncCode!)) {
      return _cachedSyncCode!;
    }
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getString(_keySyncCode);
    if (existing != null && _validCodePattern.hasMatch(existing)) {
      _cachedSyncCode = existing;
      final savedSyncMs = prefs.getInt(_keyLastSyncedAt);
      if (savedSyncMs != null && statusNotifier.value.lastSyncedAt == null) {
        statusNotifier.value = CloudSyncStatus(
          state: CloudSyncState.synced,
          lastSyncedAt: DateTime.fromMillisecondsSinceEpoch(savedSyncMs, isUtc: true),
        );
      }
      return existing;
    }
    final fresh = generateSyncCode();
    _cachedSyncCode = fresh;
    await prefs.setString(_keySyncCode, fresh);
    return fresh;
  }

  Future<void> _setSyncCode(String code) async {
    _cachedSyncCode = code;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keySyncCode, code);
  }

  /// Debounces background pushes after gameplay or settings mutations (saves free-tier quota).
  void scheduleDebouncedPush(StorageManager storage) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(seconds: 3), () {
      unawaited(pushNow(storage));
    });
  }

  Future<Map<String, dynamic>> _buildFullPayload(StorageManager storage) async {
    final payload = storage.toCloudPayload();
    final prefs = await SharedPreferences.getInstance();
    final playerName = prefs.getString(_keyPlayerName);
    final playerCountry = prefs.getString(_keyPlayerCountry);
    if (playerName != null && playerName.isNotEmpty) {
      payload['player_name'] = LeaderboardService.sanitizeName(playerName);
    }
    if (playerCountry != null && playerCountry.length == 2) {
      payload['country_code'] = LeaderboardService.sanitizeCountryCode(playerCountry);
    }
    return payload;
  }

  Future<void> _applyProfileFromPayload(Map<String, dynamic> payload) async {
    final prefs = await SharedPreferences.getInstance();
    final remoteName = payload['player_name'];
    final remoteCountry = payload['country_code'];
    final curName = prefs.getString(_keyPlayerName) ?? '';
    if (curName.isEmpty && remoteName is String) {
      final clean = LeaderboardService.sanitizeName(remoteName);
      if (clean.length >= 2) {
        await prefs.setString(_keyPlayerName, clean);
      }
    }
    if (remoteCountry is String && remoteCountry.length == 2) {
      final curCountry = prefs.getString(_keyPlayerCountry);
      if (curCountry == null || curCountry.isEmpty) {
        await prefs.setString(
          _keyPlayerCountry,
          LeaderboardService.sanitizeCountryCode(remoteCountry),
        );
      }
    }
  }

  /// Pulls remote save, merges using deterministic high-water marks, and pushes
  /// back if local has newer/higher progress.
  Future<bool> pullAndMerge(
    StorageManager storage, {
    http.Client? client,
    bool force = false,
  }) async {
    if (_isBusy) return false;
    final now = DateTime.now().toUtc();
    if (!force &&
        _lastPullAt != null &&
        now.difference(_lastPullAt!) < const Duration(minutes: 2)) {
      return false;
    }

    _isBusy = true;
    _lastPullAt = now;
    statusNotifier.value = CloudSyncStatus(
      state: CloudSyncState.syncing,
      lastSyncedAt: statusNotifier.value.lastSyncedAt,
    );

    final httpClient = client ?? http.Client();
    final shouldClose = client == null;

    try {
      final code = await getOrCreateSyncCode();
      final resp = await httpClient
          .post(
            _rpcUri('bento_sync_pull'),
            headers: _headers,
            body: jsonEncode({'p_sync_code': code}),
          )
          .timeout(const Duration(seconds: 6));

      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final decoded = jsonDecode(resp.body);
        if (decoded is Map<String, dynamic>) {
          final found = decoded['found'] == true;
          if (found && decoded['payload'] is Map<String, dynamic>) {
            final remotePayload = decoded['payload'] as Map<String, dynamic>;
            await storage.mergeFromCloudPayload(remotePayload);
            await _applyProfileFromPayload(remotePayload);
          } else {
            // First time pushing this device's save to cloud
            final localPayload = await _buildFullPayload(storage);
            await httpClient
                .post(
                  _rpcUri('bento_sync_push'),
                  headers: _headers,
                  body: jsonEncode({'p_sync_code': code, 'p_payload': localPayload}),
                )
                .timeout(const Duration(seconds: 6));
          }

          await _markSyncedNow(now);
          return true;
        }
      }
      statusNotifier.value = CloudSyncStatus(
        state: CloudSyncState.offline,
        lastSyncedAt: statusNotifier.value.lastSyncedAt,
        message: 'Cloud sync unavailable (${resp.statusCode})',
      );
      return false;
    } catch (_) {
      statusNotifier.value = CloudSyncStatus(
        state: CloudSyncState.offline,
        lastSyncedAt: statusNotifier.value.lastSyncedAt,
        message: 'Offline — saved locally',
      );
      return false;
    } finally {
      _isBusy = false;
      if (shouldClose) httpClient.close();
    }
  }

  Future<bool> pushNow(
    StorageManager storage, {
    http.Client? client,
  }) async {
    if (_isBusy) return false;
    _isBusy = true;
    statusNotifier.value = CloudSyncStatus(
      state: CloudSyncState.syncing,
      lastSyncedAt: statusNotifier.value.lastSyncedAt,
    );

    final httpClient = client ?? http.Client();
    final shouldClose = client == null;

    try {
      final code = await getOrCreateSyncCode();
      final payload = await _buildFullPayload(storage);
      final resp = await httpClient
          .post(
            _rpcUri('bento_sync_push'),
            headers: _headers,
            body: jsonEncode({'p_sync_code': code, 'p_payload': payload}),
          )
          .timeout(const Duration(seconds: 6));

      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        await _markSyncedNow(DateTime.now().toUtc());
        return true;
      }
      statusNotifier.value = CloudSyncStatus(
        state: CloudSyncState.error,
        lastSyncedAt: statusNotifier.value.lastSyncedAt,
        message: 'Sync error (${resp.statusCode})',
      );
      return false;
    } catch (_) {
      statusNotifier.value = CloudSyncStatus(
        state: CloudSyncState.offline,
        lastSyncedAt: statusNotifier.value.lastSyncedAt,
        message: 'Offline — saved locally',
      );
      return false;
    } finally {
      _isBusy = false;
      if (shouldClose) httpClient.close();
    }
  }

  /// Links this device to an existing Chef Sync Code from another device,
  /// merges both saves using high-water marks, and updates the cloud copy.
  Future<(bool ok, String message)> linkWithCode(
    String rawCode,
    StorageManager storage, {
    http.Client? client,
  }) async {
    final normalized = normalizeSyncCode(rawCode);
    if (normalized == null) {
      return (false, 'Invalid Chef Sync Code. Format: BENTO-XXXX-XXXX-XXXX');
    }

    final httpClient = client ?? http.Client();
    final shouldClose = client == null;
    statusNotifier.value = CloudSyncStatus(
      state: CloudSyncState.syncing,
      lastSyncedAt: statusNotifier.value.lastSyncedAt,
    );

    try {
      final pullResp = await httpClient
          .post(
            _rpcUri('bento_sync_pull'),
            headers: _headers,
            body: jsonEncode({'p_sync_code': normalized}),
          )
          .timeout(const Duration(seconds: 6));

      if (pullResp.statusCode < 200 || pullResp.statusCode >= 300) {
        statusNotifier.value = CloudSyncStatus(
          state: CloudSyncState.error,
          lastSyncedAt: statusNotifier.value.lastSyncedAt,
        );
        return (false, 'Could not reach cloud sync (${pullResp.statusCode}).');
      }

      final decoded = jsonDecode(pullResp.body);
      if (decoded is! Map<String, dynamic> || decoded['found'] != true) {
        statusNotifier.value = CloudSyncStatus(
          state: CloudSyncState.idle,
          lastSyncedAt: statusNotifier.value.lastSyncedAt,
        );
        return (false, 'No cloud save found for that code yet.');
      }

      await _setSyncCode(normalized);
      if (decoded['payload'] is Map<String, dynamic>) {
        final remotePayload = decoded['payload'] as Map<String, dynamic>;
        await storage.mergeFromCloudPayload(remotePayload);
        await _applyProfileFromPayload(remotePayload);
      }

      final mergedPayload = await _buildFullPayload(storage);
      await httpClient
          .post(
            _rpcUri('bento_sync_push'),
            headers: _headers,
            body: jsonEncode({'p_sync_code': normalized, 'p_payload': mergedPayload}),
          )
          .timeout(const Duration(seconds: 6));

      await _markSyncedNow(DateTime.now().toUtc());
      return (true, 'Device linked & progress merged! Syncing automatically.');
    } catch (_) {
      statusNotifier.value = CloudSyncStatus(
        state: CloudSyncState.offline,
        lastSyncedAt: statusNotifier.value.lastSyncedAt,
      );
      return (false, 'Network unavailable. Please check your connection and try again.');
    } finally {
      if (shouldClose) httpClient.close();
    }
  }

  /// Permanently deletes the remote cloud save and resets local progress + sync code
  /// for Apple App Store (5.1.1(v)) and Google Play Data Safety compliance.
  Future<bool> deleteCloudSaveAndReset(
    StorageManager storage, {
    http.Client? client,
  }) async {
    final httpClient = client ?? http.Client();
    final shouldClose = client == null;
    var remoteDeleted = false;

    try {
      final code = await getOrCreateSyncCode();
      final resp = await httpClient
          .post(
            _rpcUri('bento_sync_delete'),
            headers: _headers,
            body: jsonEncode({'p_sync_code': code}),
          )
          .timeout(const Duration(seconds: 6));
      remoteDeleted = resp.statusCode >= 200 && resp.statusCode < 300;
    } catch (_) {
      remoteDeleted = false;
    } finally {
      if (shouldClose) httpClient.close();
    }

    await storage.resetProgress();
    final prefs = await SharedPreferences.getInstance();
    final rotatedCode = generateSyncCode();
    _cachedSyncCode = rotatedCode;
    await prefs.setString(_keySyncCode, rotatedCode);
    await prefs.remove(_keyLastSyncedAt);
    statusNotifier.value = const CloudSyncStatus(state: CloudSyncState.idle);
    return remoteDeleted;
  }

  Future<void> _markSyncedNow(DateTime now) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyLastSyncedAt, now.millisecondsSinceEpoch);
    statusNotifier.value = CloudSyncStatus(
      state: CloudSyncState.synced,
      lastSyncedAt: now,
    );
  }
}
