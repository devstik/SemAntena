import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/radio_station.dart';

class PreferencesService {
  static const _keyLastRadioId = 'last_radio_id';
  static const _keyFavorites = 'favorites';
  static const _keyAddedStations = 'added_stations';
  static const _keyAutoPlayBluetooth = 'auto_play_bluetooth';
  static const _keyLowDataMode = 'low_data_mode';
  static const _keyLocalCity = 'local_city';
  static const _keyStationFailures = 'station_failures';
  static const _keyPlayHistory = 'play_history';
  static const _keySearchHistory = 'search_history';
  static const _keySearchCachePrefix = 'search_cache_';
  static const _keyAlarmConfig = 'alarm_config';
  static const _keyPlayEvents = 'play_events';

  static PreferencesService? _instance;
  late SharedPreferences _prefs;

  PreferencesService._();

  static Future<PreferencesService> getInstance() async {
    if (_instance == null) {
      _instance = PreferencesService._();
      _instance!._prefs = await SharedPreferences.getInstance();
    }
    return _instance!;
  }

  String? getLastRadioId() => _prefs.getString(_keyLastRadioId);

  Future<void> saveLastRadioId(String id) =>
      _prefs.setString(_keyLastRadioId, id);

  bool getAutoPlayBluetooth() => _prefs.getBool(_keyAutoPlayBluetooth) ?? true;

  Future<void> setAutoPlayBluetooth(bool value) =>
      _prefs.setBool(_keyAutoPlayBluetooth, value);

  bool getLowDataMode() => _prefs.getBool(_keyLowDataMode) ?? false;

  Future<void> setLowDataMode(bool value) =>
      _prefs.setBool(_keyLowDataMode, value);

  String getLocalCity() => _prefs.getString(_keyLocalCity) ?? 'Fortaleza';

  Future<void> setLocalCity(String city) =>
      _prefs.setString(_keyLocalCity, city.trim());

  List<String> getFavorites() => _prefs.getStringList(_keyFavorites) ?? [];

  List<RadioStation> getAddedStations() {
    final encodedStations = _prefs.getStringList(_keyAddedStations) ?? [];
    return encodedStations
        .map(_decodeStation)
        .whereType<RadioStation>()
        .toList();
  }

  List<RadioStation> getLibraryStations() {
    final seen = <String>{};
    return [
      ...kRadioStations,
      ...getAddedStations(),
    ].where((station) => seen.add(station.id)).toList();
  }

  Future<bool> addStation(RadioStation station) async {
    if (isStationAdded(station.id)) return false;

    final stations = getAddedStations();
    final hasSameStream = getLibraryStations().any(
      (saved) =>
          saved.streamUrl.isNotEmpty && saved.streamUrl == station.streamUrl,
    );
    if (hasSameStream) return false;

    stations.add(station);
    return _prefs.setStringList(
      _keyAddedStations,
      stations.map((station) => jsonEncode(station.toJson())).toList(),
    );
  }

  bool isStationAdded(String id) =>
      getLibraryStations().any((station) => station.id == id);

  Future<void> toggleFavorite(String id) async {
    final favorites = getFavorites();
    if (favorites.contains(id)) {
      favorites.remove(id);
    } else {
      favorites.add(id);
    }
    await _prefs.setStringList(_keyFavorites, favorites);
  }

  bool isFavorite(String id) => getFavorites().contains(id);

  int getStationFailureCount(String id) => _stationFailures()[id] ?? 0;

  Future<void> markStationFailure(String id) async {
    final failures = _stationFailures();
    failures[id] = (failures[id] ?? 0) + 1;
    await _saveStationFailures(failures);
  }

  Future<void> clearStationFailure(String id) async {
    final failures = _stationFailures();
    if (failures.remove(id) == null) return;
    await _saveStationFailures(failures);
  }

  // ── Play history ─────────────────────────────────────────────────────────────

  List<RadioStation> getPlayHistory() {
    final encoded = _prefs.getStringList(_keyPlayHistory) ?? [];
    return encoded.map(_decodeStation).whereType<RadioStation>().toList();
  }

  Future<void> addToPlayHistory(RadioStation station) async {
    final history = getPlayHistory();
    history.removeWhere((s) => s.id == station.id);
    history.insert(0, station);
    await _prefs.setStringList(
      _keyPlayHistory,
      history.take(20).map((s) => jsonEncode(s.toJson())).toList(),
    );
  }

  // ── Search history (city chips) ───────────────────────────────────────────────

  List<String> getSearchHistory() =>
      _prefs.getStringList(_keySearchHistory) ?? [];

  Future<void> addToSearchHistory(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    final history = getSearchHistory();
    history.remove(q);
    history.insert(0, q);
    await _prefs.setStringList(_keySearchHistory, history.take(10).toList());
  }

  // ── Search result cache (offline) ────────────────────────────────────────────

  List<RadioStation>? getSearchCache(String key) {
    try {
      final raw = _prefs.getString('$_keySearchCachePrefix$key');
      if (raw == null) return null;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final ts = decoded['ts'] as int;
      if (DateTime.now().millisecondsSinceEpoch - ts > 86400000) return null;
      final list = decoded['stations'] as List;
      return list
          .map((s) => _decodeStation(jsonEncode(s)))
          .whereType<RadioStation>()
          .toList();
    } catch (_) {
      return null;
    }
  }

  Future<void> setSearchCache(String key, List<RadioStation> stations) async {
    if (stations.isEmpty) return;
    await _prefs.setString(
      '$_keySearchCachePrefix$key',
      jsonEncode({
        'ts': DateTime.now().millisecondsSinceEpoch,
        'stations': stations.map((s) => s.toJson()).toList(),
      }),
    );
  }

  // ── Alarm ─────────────────────────────────────────────────────────────────────

  Map<String, dynamic>? getAlarmConfig() {
    try {
      final raw = _prefs.getString(_keyAlarmConfig);
      if (raw == null) return null;
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<void> setAlarmConfig(int hour, int minute, String stationId) =>
      _prefs.setString(
        _keyAlarmConfig,
        jsonEncode({'hour': hour, 'minute': minute, 'stationId': stationId}),
      );

  Future<void> clearAlarmConfig() => _prefs.remove(_keyAlarmConfig);

  // ── Play events (statistics) ──────────────────────────────────────────────────

  Future<void> recordPlay(String stationId) async {
    final events = _getPlayEvents();
    events.add({'id': stationId, 'ts': DateTime.now().millisecondsSinceEpoch});
    final cutoff = DateTime.now()
        .subtract(const Duration(days: 30))
        .millisecondsSinceEpoch;
    final filtered =
        events.where((e) => (e['ts'] as int) > cutoff).toList();
    await _prefs.setString(_keyPlayEvents, jsonEncode(filtered));
  }

  Map<String, int> getWeeklyPlayCounts() {
    final cutoff = DateTime.now()
        .subtract(const Duration(days: 7))
        .millisecondsSinceEpoch;
    final counts = <String, int>{};
    for (final e in _getPlayEvents()) {
      if ((e['ts'] as int) < cutoff) continue;
      final id = e['id'] as String;
      counts[id] = (counts[id] ?? 0) + 1;
    }
    return counts;
  }

  List<Map<String, dynamic>> _getPlayEvents() {
    try {
      final raw = _prefs.getString(_keyPlayEvents) ?? '[]';
      return (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
    } catch (_) {
      return [];
    }
  }

  RadioStation? _decodeStation(String value) {
    try {
      final decoded = jsonDecode(value);
      if (decoded is! Map<String, dynamic>) return null;
      return RadioStation.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  Map<String, int> _stationFailures() {
    try {
      final decoded = jsonDecode(_prefs.getString(_keyStationFailures) ?? '{}');
      if (decoded is! Map<String, dynamic>) return {};
      return decoded.map((key, value) => MapEntry(key, value as int));
    } catch (_) {
      return {};
    }
  }

  Future<void> _saveStationFailures(Map<String, int> failures) =>
      _prefs.setString(_keyStationFailures, jsonEncode(failures));
}
