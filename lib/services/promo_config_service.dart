import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class PromoItem {
  final String id;
  final String kind; // 'app' or 'blog'
  final String emoji;
  final String name;
  final String tagline;
  final String description;
  final String url;
  final Color accent;
  final int sortOrder;

  const PromoItem({
    required this.id,
    required this.kind,
    required this.emoji,
    required this.name,
    required this.tagline,
    required this.description,
    required this.url,
    required this.accent,
    this.sortOrder = 0,
  });

  bool get isBlog => kind == 'blog';

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'emoji': emoji,
        'name': name,
        'tagline': tagline,
        'description': description,
        'url': url,
        'accent_hex': '#${accent.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}',
        'sort_order': sortOrder,
      };

  static PromoItem? fromJson(Map<String, dynamic> json) {
    final rawId = json['id'];
    final rawName = json['name'];
    final rawTagline = json['tagline'];
    final rawUrl = json['url'];
    if (rawId is! String || rawName is! String || rawTagline is! String || rawUrl is! String) {
      return null;
    }

    final id = _sanitizeText(rawId, maxLen: 48);
    final name = _sanitizeText(rawName, maxLen: 48);
    final tagline = _sanitizeText(rawTagline, maxLen: 96);
    final url = _sanitizeHttpsUrl(rawUrl);
    if (id.isEmpty || name.isEmpty || tagline.isEmpty || url == null) {
      return null;
    }

    final rawKind = (json['kind'] is String ? (json['kind'] as String).trim().toLowerCase() : 'app');
    final kind = rawKind == 'blog' ? 'blog' : 'app';

    final rawEmoji = json['emoji'];
    final emoji = (rawEmoji is String && _sanitizeText(rawEmoji, maxLen: 8).isNotEmpty)
        ? _sanitizeText(rawEmoji, maxLen: 8)
        : '🚀';

    final rawDesc = json['description'];
    final description = rawDesc is String ? _sanitizeText(rawDesc, maxLen: 260) : '';

    final rawAccent = json['accent_hex'];
    final accent = _parseHexColor(rawAccent is String ? rawAccent : null) ?? const Color(0xFFFF4D6D);

    final rawSort = json['sort_order'];
    final sortOrder = rawSort is int ? rawSort : 0;

    return PromoItem(
      id: id,
      kind: kind,
      emoji: emoji,
      name: name,
      tagline: tagline,
      description: description.isEmpty ? tagline : description,
      url: url,
      accent: accent,
      sortOrder: sortOrder,
    );
  }

  static String _sanitizeText(String raw, {required int maxLen}) {
    final cleaned = raw.replaceAll(RegExp(r'[\x00-\x1F\x7F<>]'), '').trim();
    if (cleaned.length <= maxLen) return cleaned;
    return cleaned.substring(0, maxLen).trim();
  }

  static String? _sanitizeHttpsUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.length > 256) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme.toLowerCase() != 'https' || uri.host.isEmpty) {
      return null;
    }
    return uri.toString();
  }

  static Color? _parseHexColor(String? raw) {
    if (raw == null) return null;
    final hex = raw.trim().replaceFirst('#', '');
    if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(hex)) return null;
    final val = int.tryParse('FF$hex', radix: 16);
    return val != null ? Color(val) : null;
  }
}

/// Remote-controlled cross-promo configuration backed by Supabase PostgREST.
/// Performs a single batched query (no N+1) with a 5-minute cooldown and local
/// SharedPreferences cache. Defaults to empty [] so the section stays hidden
/// until items are explicitly enabled (`is_visible = true`) in Supabase.
class PromoConfigService {
  static final PromoConfigService _instance = PromoConfigService._internal();
  factory PromoConfigService() => _instance;
  PromoConfigService._internal();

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

  static const String _keyCachedPromos = 'bento_promo_items_cache_v1';

  final ValueNotifier<List<PromoItem>> itemsNotifier =
      ValueNotifier<List<PromoItem>>(const <PromoItem>[]);

  DateTime? _lastFetchAt;
  bool _isFetching = false;
  bool _cacheLoaded = false;

  Map<String, String> get _headers => {
        'apikey': _supabaseKey,
        if (_supabaseKey.startsWith('eyJ')) 'Authorization': 'Bearer $_supabaseKey',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };

  Uri _restUri() {
    final base = _supabaseUrl.endsWith('/')
        ? _supabaseUrl.substring(0, _supabaseUrl.length - 1)
        : _supabaseUrl;
    return Uri.parse(
      '$base/rest/v1/app_promo_items'
      '?select=id,kind,emoji,name,tagline,description,url,accent_hex,sort_order'
      '&is_visible=eq.true'
      '&order=sort_order.asc,id.asc'
      '&limit=20',
    );
  }

  Future<void> loadCached() async {
    if (_cacheLoaded) return;
    _cacheLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_keyCachedPromos);
      if (raw == null || raw.isEmpty) {
        itemsNotifier.value = const <PromoItem>[];
        return;
      }
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final parsed = <PromoItem>[];
        for (final row in decoded) {
          if (row is Map<String, dynamic>) {
            final item = PromoItem.fromJson(row);
            if (item != null) parsed.add(item);
          }
        }
        itemsNotifier.value = List<PromoItem>.unmodifiable(parsed);
      }
    } catch (_) {
      itemsNotifier.value = const <PromoItem>[];
    }
  }

  Future<void> _saveCache(List<PromoItem> items) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _keyCachedPromos,
        jsonEncode(items.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  @visibleForTesting
  void resetForTest() {
    _lastFetchAt = null;
    _isFetching = false;
    _cacheLoaded = false;
    itemsNotifier.value = const <PromoItem>[];
  }

  /// Fetches visible promo items in a single query. Returns true when remote
  /// responded cleanly (including `[]` when all items are hidden).
  Future<bool> fetchPromoItems({
    http.Client? client,
    bool force = false,
  }) async {
    await loadCached();
    if (_isFetching) return false;

    final now = DateTime.now().toUtc();
    if (!force &&
        _lastFetchAt != null &&
        now.difference(_lastFetchAt!) < const Duration(minutes: 5)) {
      return false;
    }

    _isFetching = true;
    _lastFetchAt = now;
    final httpClient = client ?? http.Client();
    final shouldClose = client == null;

    try {
      final resp = await httpClient
          .get(_restUri(), headers: _headers)
          .timeout(const Duration(seconds: 6));

      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final decoded = jsonDecode(resp.body);
        if (decoded is List) {
          final parsed = <PromoItem>[];
          for (final row in decoded) {
            if (row is Map<String, dynamic>) {
              final item = PromoItem.fromJson(row);
              if (item != null) parsed.add(item);
            }
          }
          parsed.sort((a, b) {
            final cmp = a.sortOrder.compareTo(b.sortOrder);
            return cmp != 0 ? cmp : a.id.compareTo(b.id);
          });
          final unmodifiable = List<PromoItem>.unmodifiable(parsed);
          itemsNotifier.value = unmodifiable;
          await _saveCache(unmodifiable);
          return true;
        }
      } else if (resp.statusCode == 404) {
        // Table not yet deployed in Supabase: keep section hidden.
        itemsNotifier.value = const <PromoItem>[];
        await _saveCache(const <PromoItem>[]);
        return true;
      }
    } catch (_) {
      // Offline or transient error: keep last cached list (defaults to []).
    } finally {
      _isFetching = false;
      if (shouldClose) httpClient.close();
    }
    return false;
  }
}
