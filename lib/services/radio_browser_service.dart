import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/radio_station.dart';
import 'preferences_service.dart';

class RadioBrowserService {
  static const _base = 'https://de1.api.radio-browser.info/json';
  static const _headers = {'User-Agent': 'SemAntena/1.0'};

  static const _knownCityStates = {
    'fortaleza': 'Ceará',
    'sobral': 'Ceará',
    'juazeiro do norte': 'Ceará',
    'senador pompeu': 'Ceará',
    'itarema': 'Ceará',
    'caucaia': 'Ceará',
    'maracanau': 'Ceará',
    'recife': 'Pernambuco',
    'sao paulo': 'São Paulo',
    'rio de janeiro': 'Rio de Janeiro',
  };

  // Detecta frequência pura: "89.1", "89,1", "104.9", "1010"
  static final _freqOnlyRegex = RegExp(r'^\d{2,4}([.,]\d{1,2})?$');

  // Detecta frequência embutida em texto: "Canaã FM 93,5" → extrai a freq
  static final _freqEmbeddedRegex = RegExp(r'\b\d{2,4}([.,]\d{1,2})?\b');

  /// Busca por frequência (89.1), nome (Jovem Pan), ou mistura (Canaã FM 93,5).
  /// [state] filtra por estado brasileiro, ex: "Ceará", "São Paulo".
  /// [prefs] habilita cache offline: resultados são salvos e retornados quando sem rede.
  static Future<List<RadioStation>> search(
    String query, {
    String? state,
    String? city,
    Iterable<RadioStation>? localStations,
    PreferencesService? prefs,
  }) async {
    final q = query.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (q.isEmpty) return [];
    final selectedState = state?.trim() ?? '';
    final selectedCity = city?.trim() ?? '';
    final cacheKey = '${q}_${selectedState}_$selectedCity'
        .replaceAll(RegExp(r'[^a-z0-9_]', caseSensitive: false), '_')
        .toLowerCase();

    final localResults = _searchLocalStations(
      q,
      state: selectedState,
      city: selectedCity,
      stations: localStations ?? kRadioStations,
    );

    List<String> queries;

    if (_freqOnlyRegex.hasMatch(q)) {
      // "93,5" → busca pelas variações de nome com a frequência
      queries = _freqVariants(q);
    } else {
      final nameOnly = q.replaceAll(_freqEmbeddedRegex, '').trim();
      if (nameOnly.isNotEmpty && nameOnly != q) {
        // "Canaã FM 93,5" → prioriza a combinação do nome com as variações da frequência
        final freqMatch = _freqEmbeddedRegex.firstMatch(q)?.group(0) ?? '';
        queries = [
          q,
          if (freqMatch.isNotEmpty)
            ..._nameAndFrequencyVariants(nameOnly, freqMatch),
          nameOnly,
          if (freqMatch.isNotEmpty) ..._freqVariants(freqMatch),
        ];
      } else {
        // "Jovem Pan", "Sertanejo" → busca direta
        queries = [q];
      }
    }

    queries = {...queries}.where((term) => term.trim().isNotEmpty).toList();

    final remoteLookups = <Future<List<RadioStation>>>[
      for (final name in queries) _fetchByName(name, state: selectedState),
    ];

    final placeQueries = <String>{
      if (selectedCity.isNotEmpty) selectedCity,
      if (_looksLikePlaceQuery(q)) q,
    };

    for (final place in placeQueries) {
      remoteLookups.add(_fetchByCity(place, state: selectedState));
      final stateFallback = selectedState.isNotEmpty
          ? selectedState
          : _knownStateForPlace(place);
      if (stateFallback.isNotEmpty &&
          _normalizeSearchText(place) != _normalizeSearchText(stateFallback)) {
        remoteLookups.add(
          _fetchByState(stateFallback)
              .then((stations) => _filterStationsByTerms(stations, place)),
        );
      }
    }

    final results = await Future.wait(remoteLookups);

    final seenIds = <String>{};
    final seenStreams = <String>{};
    final merged = [...localResults, ...results.expand((list) => list)].where((
      station,
    ) {
      final hasNewId = seenIds.add(station.id);
      final hasNewStream =
          station.streamUrl.isEmpty || seenStreams.add(station.streamUrl);
      return hasNewId && hasNewStream;
    }).toList();

    if (prefs != null) {
      if (merged.isNotEmpty) {
        await prefs.setSearchCache(cacheKey, merged);
      } else {
        final cached = prefs.getSearchCache(cacheKey);
        if (cached != null && cached.isNotEmpty) return cached;
      }
    }

    return merged;
  }

  static List<RadioStation> _searchLocalStations(
    String query, {
    String? state,
    String? city,
    required Iterable<RadioStation> stations,
  }) {
    final terms = _searchTerms(query);
    if (terms.isEmpty) return [];
    final normalizedState = state == null ? '' : _normalizeSearchText(state);
    final normalizedCity = city == null ? '' : _normalizeSearchText(city);

    return stations.where((station) {
      final searchable = _normalizeSearchText(
        '${station.name} ${station.description} ${station.genre}',
      );
      if (normalizedState.isNotEmpty && !searchable.contains(normalizedState)) {
        return false;
      }
      if (normalizedCity.isNotEmpty && !searchable.contains(normalizedCity)) {
        return false;
      }
      return terms.every(searchable.contains);
    }).toList();
  }

  static List<String> _searchTerms(String value) {
    const ignoredTerms = {'de', 'da', 'do', 'das', 'dos', 'e'};
    return _normalizeSearchText(value)
        .split(' ')
        .where((term) => term.isNotEmpty && !ignoredTerms.contains(term))
        .toList();
  }

  static bool _looksLikePlaceQuery(String query) {
    if (_freqEmbeddedRegex.hasMatch(query)) return false;

    const nonPlaceTerms = {
      'adulta',
      'adulto',
      'am',
      'bossa',
      'catolica',
      'classica',
      'classicos',
      'comunitaria',
      'ecletica',
      'educativa',
      'esporte',
      'evangelica',
      'flashback',
      'fm',
      'forro',
      'futebol',
      'gospel',
      'jazz',
      'jornalismo',
      'mpb',
      'news',
      'noticia',
      'noticias',
      'pop',
      'popular',
      'radio',
      'rock',
      'sertanejo',
      'variedades',
    };

    final terms = _searchTerms(query);
    if (terms.isEmpty || terms.length > 4) return false;
    return !terms.any(nonPlaceTerms.contains);
  }

  static String _knownStateForPlace(String place) {
    return _knownCityStates[_normalizeSearchText(place)] ?? '';
  }

  static List<RadioStation> _filterStationsByTerms(
    List<RadioStation> stations,
    String query,
  ) {
    final terms = _searchTerms(query);
    if (terms.isEmpty) return stations;

    return stations.where((station) {
      final searchable = _normalizeSearchText(
        '${station.name} ${station.description} ${station.genre}',
      );
      return terms.every(searchable.contains);
    }).toList();
  }

  static String _normalizeSearchText(String value) {
    const accents = {
      'á': 'a',
      'à': 'a',
      'â': 'a',
      'ã': 'a',
      'ä': 'a',
      'é': 'e',
      'è': 'e',
      'ê': 'e',
      'ë': 'e',
      'í': 'i',
      'ì': 'i',
      'î': 'i',
      'ï': 'i',
      'ó': 'o',
      'ò': 'o',
      'ô': 'o',
      'õ': 'o',
      'ö': 'o',
      'ú': 'u',
      'ù': 'u',
      'û': 'u',
      'ü': 'u',
      'ç': 'c',
    };

    final buffer = StringBuffer();
    for (final rune in value.toLowerCase().replaceAll(',', '.').runes) {
      final char = String.fromCharCode(rune);
      buffer.write(accents[char] ?? char);
    }

    return buffer
        .toString()
        .replaceAll(RegExp(r'[^a-z0-9.]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Gera variações de busca para frequências
  /// Ex: "89.1" → ["89.1", "89,1", "89.1 FM", "89,1 FM", "FM 89", "89 FM"]
  static List<String> _freqVariants(String q) {
    final dot = q.replaceAll(',', '.');
    final comma = q.replaceAll('.', ',');
    final intPart = dot.contains('.') ? dot.split('.').first : dot;
    return {
      dot,
      comma,
      '$dot FM',
      '$comma FM',
      'FM $intPart',
      '$intPart FM',
    }.toList();
  }

  /// Gera variações combinadas para nomes que já vêm com frequência.
  /// Ex: "Canaã FM" + "93,5" → ["Canaã FM 93,5", "Canaã FM 93.5", ...]
  static List<String> _nameAndFrequencyVariants(String name, String frequency) {
    final cleanName = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    final dot = frequency.replaceAll(',', '.');
    final comma = frequency.replaceAll('.', ',');
    final intPart = dot.contains('.') ? dot.split('.').first : dot;
    final baseName = cleanName
        .replaceFirst(RegExp(r'\s+fm$', caseSensitive: false), '')
        .trim();
    final nameWithoutTrailingFm = baseName.isEmpty ? cleanName : baseName;

    return {
      '$cleanName $dot',
      '$cleanName $comma',
      '$cleanName $dot FM',
      '$cleanName $comma FM',
      '$nameWithoutTrailingFm $dot FM',
      '$nameWithoutTrailingFm $comma FM',
      '$nameWithoutTrailingFm FM $dot',
      '$nameWithoutTrailingFm FM $comma',
      '$nameWithoutTrailingFm $intPart FM',
    }.toList();
  }

  static Future<List<RadioStation>> _fetchByName(
    String name, {
    String? state,
  }) async {
    try {
      final params = <String, String>{
        'name': name,
        'countrycode': 'BR',
        'limit': '30',
        'hidebroken': 'true',
        'order': 'clickcount',
        'reverse': 'true',
      };
      if (state != null && state.isNotEmpty) params['state'] = state;

      return _fetchStations(params);
    } catch (_) {
      return [];
    }
  }

  static Future<List<RadioStation>> _fetchByCity(
    String city, {
    String? state,
  }) async {
    final normalizedCity = city.trim();
    if (normalizedCity.isEmpty) return [];

    final params = <String, String>{
      'city': normalizedCity,
      'countrycode': 'BR',
      'limit': '80',
      'hidebroken': 'true',
      'order': 'clickcount',
      'reverse': 'true',
    };
    if (state != null && state.isNotEmpty) params['state'] = state;

    return _fetchStations(params);
  }

  static Future<List<RadioStation>> _fetchByState(String state) async {
    final normalizedState = state.trim();
    if (normalizedState.isEmpty) return [];

    final params = <String, String>{
      'state': normalizedState,
      'countrycode': 'BR',
      'limit': '80',
      'hidebroken': 'true',
      'order': 'clickcount',
      'reverse': 'true',
    };

    return _fetchStations(params);
  }

  static Future<List<RadioStation>> _fetchStations(
    Map<String, String> params,
  ) async {
    try {
      final uri = Uri.parse(
        '$_base/stations/search',
      ).replace(queryParameters: params);
      final res = await http
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return [];

      final list = jsonDecode(res.body) as List;
      return list
          .map(
            (s) => RadioStation(
              id: 'rb_${s['stationuuid']}',
              name: (s['name'] as String? ?? '').trim(),
              description: _location(s),
              streamUrl: (s['url_resolved'] ?? s['url'] ?? '') as String,
              genre: _genre(s),
              imageUrl: (s['favicon'] ?? '') as String,
              color: _colorForGenre(_genre(s)),
            ),
          )
          .where((s) => s.streamUrl.isNotEmpty && s.name.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  static String _genre(Map s) {
    final tags = (s['tags'] ?? '') as String;
    if (tags.isEmpty) return 'Variedades';
    final first = tags.split(',').first.trim();
    return first.isEmpty ? 'Variedades' : first;
  }

  static String _location(Map s) {
    final city = (s['city'] ?? '') as String;
    final state = (s['state'] ?? '') as String;
    if (city.isNotEmpty) return '$city${state.isNotEmpty ? ', $state' : ''}';
    if (state.isNotEmpty) return state;
    return 'Brasil';
  }

  static String _colorForGenre(String genre) {
    final g = genre.toLowerCase();
    if (g.contains('rock')) return 'FF212121';
    if (g.contains('news') || g.contains('notic')) return 'FFB71C1C';
    if (g.contains('sertanejo') || g.contains('forro') || g.contains('forró')) {
      return 'FF4E342E';
    }
    if (g.contains('pop')) return 'FF880E4F';
    if (g.contains('mpb') || g.contains('brasil')) return 'FF00695C';
    if (g.contains('gospel') || g.contains('religi')) return 'FF1565C0';
    if (g.contains('jazz') || g.contains('bossa')) return 'FF37474F';
    return 'FF546E7A';
  }
}
