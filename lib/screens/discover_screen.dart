import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../models/radio_station.dart';
import '../utils/share_helper.dart';
import '../services/audio_handler.dart';
import '../services/location_service.dart';
import '../services/preferences_service.dart';
import '../services/radio_browser_service.dart';

class DiscoverScreen extends StatefulWidget {
  final RadioAudioHandler audioHandler;
  final PreferencesService prefs;
  final void Function(RadioStation) onPlay;
  final String? initialQuery;
  final String? initialState;

  const DiscoverScreen({
    super.key,
    required this.audioHandler,
    required this.prefs,
    required this.onPlay,
    this.initialQuery,
    this.initialState,
  });

  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen> {
  final _controller = TextEditingController();
  List<RadioStation> _results = [];
  bool _loading = false;
  bool _detectingLocation = false;
  String _lastQuery = '';
  String? _selectedState;
  List<String> _searchHistory = [];

  static final _freqRegex = RegExp(r'^\d{2,4}([.,]\d{1,2})?$');

  static const _states = [
    'Ceará',
    'São Paulo',
    'Rio de Janeiro',
    'Minas Gerais',
    'Bahia',
    'Rio Grande do Sul',
    'Paraná',
    'Pernambuco',
    'Goiás',
    'Amazonas',
    'Pará',
    'Mato Grosso',
  ];

  @override
  void initState() {
    super.initState();
    _selectedState = widget.initialState;
    _searchHistory = widget.prefs.getSearchHistory();

    final initialQuery = widget.initialQuery?.trim();
    if (initialQuery != null && initialQuery.isNotEmpty) {
      _controller.text = initialQuery;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _search(initialQuery, forceRerun: true);
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search(String query, {bool forceRerun = false}) async {
    final q = query.trim();
    if (q.isEmpty) return;
    final key = '$q|$_selectedState';
    if (key == _lastQuery && !forceRerun) return;
    _lastQuery = key;
    setState(() => _loading = true);

    if (!_freqRegex.hasMatch(q)) {
      await widget.prefs.addToSearchHistory(q);
      if (mounted) setState(() => _searchHistory = widget.prefs.getSearchHistory());
    }

    final results = await RadioBrowserService.search(
      q,
      state: _selectedState,
      localStations: widget.prefs.getLibraryStations(),
      prefs: widget.prefs,
    );
    if (mounted) {
      setState(() {
        _results = results;
        _loading = false;
      });
    }
  }

  Future<void> _detectLocation() async {
    setState(() => _detectingLocation = true);
    final result = await LocationService.detectCity();
    if (!mounted) return;
    setState(() => _detectingLocation = false);
    if (result.success) {
      _controller.text = result.city!;
      _search(result.city!, forceRerun: true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.error ?? 'Não foi possível detectar a localização'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Descobrir Rádios',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: Column(
        children: [
          _SearchBar(controller: _controller, onSearch: _search),
          _StateFilter(
            states: _states,
            selected: _selectedState,
            onSelect: (s) {
              setState(() => _selectedState = _selectedState == s ? null : s);
              if (_controller.text.trim().isNotEmpty) {
                _search(_controller.text, forceRerun: true);
              }
            },
          ),
          _CityChips(
            cities: _searchHistory,
            detectingLocation: _detectingLocation,
            onGpsTap: _detectLocation,
            onTap: (city) {
              _controller.text = city;
              _search(city, forceRerun: true);
            },
          ),
          _HintChips(
            onTap: (hint) {
              _controller.text = hint;
              _search(hint, forceRerun: true);
            },
          ),
          Expanded(
            child: _Body(
              loading: _loading,
              results: _results,
              hasQuery: _lastQuery.isNotEmpty,
              audioHandler: widget.audioHandler,
              prefs: widget.prefs,
              onAdd: widget.prefs.addStation,
              onPlay: (station) {
                widget.onPlay(station);
                Navigator.pop(context);
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchBar extends StatelessWidget {
  final TextEditingController controller;
  final void Function(String) onSearch;

  const _SearchBar({required this.controller, required this.onSearch});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      color: cs.surface,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: TextField(
        controller: controller,
        autofocus: true,
        keyboardType: TextInputType.text,
        textInputAction: TextInputAction.search,
        onSubmitted: onSearch,
        decoration: InputDecoration(
          hintText: 'Cidade, frequência (93,5) ou nome...',
          prefixIcon: Icon(Icons.search, color: cs.primary),
          suffixIcon: ValueListenableBuilder(
            valueListenable: controller,
            builder: (_, val, __) => val.text.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.clear, size: 18),
                    onPressed: () => controller.clear(),
                  )
                : const SizedBox.shrink(),
          ),
          filled: true,
          fillColor: cs.surfaceContainerHighest,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
          contentPadding: const EdgeInsets.symmetric(vertical: 0),
        ),
      ),
    );
  }
}

class _StateFilter extends StatelessWidget {
  final List<String> states;
  final String? selected;
  final void Function(String) onSelect;

  const _StateFilter({
    required this.states,
    required this.selected,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    if (states.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;

    return Container(
      color: cs.surface,
      padding: const EdgeInsets.only(left: 12, bottom: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: states.map((state) {
            final isSelected = selected == state;
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                label: Text(state, style: const TextStyle(fontSize: 12)),
                selected: isSelected,
                showCheckmark: false,
                backgroundColor: cs.surfaceContainerHighest,
                selectedColor: cs.primary,
                labelStyle: TextStyle(
                  color: isSelected ? Colors.white : cs.onSurfaceVariant,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                ),
                side: BorderSide.none,
                onSelected: (_) => onSelect(state),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}

class _CityChips extends StatelessWidget {
  final List<String> cities;
  final bool detectingLocation;
  final VoidCallback onGpsTap;
  final void Function(String) onTap;

  static const _defaultCities = [
    'Fortaleza', 'Senador Pompeu', 'Sobral', 'Juazeiro do Norte',
    'Itarema', 'Caucaia', 'Maracanaú', 'Recife', 'São Paulo', 'Rio de Janeiro',
  ];

  const _CityChips({
    required this.cities,
    required this.detectingLocation,
    required this.onGpsTap,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final displayCities = cities.isNotEmpty ? cities : _defaultCities;
    final cs = Theme.of(context).colorScheme;
    return Container(
      color: cs.surface,
      padding: const EdgeInsets.only(left: 12, bottom: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ActionChip(
                avatar: detectingLocation
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(Icons.gps_fixed, size: 14, color: cs.primary),
                label: Text(
                  detectingLocation ? 'Detectando...' : 'Minha cidade',
                  style: const TextStyle(fontSize: 12),
                ),
                backgroundColor: cs.primary.withValues(alpha: 0.12),
                labelStyle: TextStyle(color: cs.primary),
                side: BorderSide.none,
                onPressed: detectingLocation ? null : onGpsTap,
              ),
            ),
            ...displayCities.map(
              (city) => Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ActionChip(
                  avatar: Icon(Icons.history, size: 14, color: cs.secondary),
                  label: Text(city, style: const TextStyle(fontSize: 12)),
                  backgroundColor: cs.secondary.withValues(alpha: 0.1),
                  labelStyle: TextStyle(color: cs.secondary),
                  side: BorderSide.none,
                  onPressed: () => onTap(city),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HintChips extends StatelessWidget {
  final void Function(String) onTap;
  const _HintChips({required this.onTap});

  static const _hints = [
    '88.9',
    '92.5',
    '93.5',
    '101.7',
    'Sertanejo',
    'Gospel',
    'MPB',
    'Rock',
    'Forró',
  ];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      color: cs.surface,
      padding: const EdgeInsets.only(left: 12, bottom: 10),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: _hints
              .map(
                (h) => Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ActionChip(
                    label: Text(h, style: const TextStyle(fontSize: 12)),
                    backgroundColor: cs.primary.withValues(alpha: 0.1),
                    labelStyle: TextStyle(color: cs.primary),
                    side: BorderSide.none,
                    onPressed: () => onTap(h),
                  ),
                ),
              )
              .toList(),
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  final bool loading;
  final List<RadioStation> results;
  final bool hasQuery;
  final RadioAudioHandler audioHandler;
  final PreferencesService prefs;
  final Future<bool> Function(RadioStation) onAdd;
  final void Function(RadioStation) onPlay;

  const _Body({
    required this.loading,
    required this.results,
    required this.hasQuery,
    required this.audioHandler,
    required this.prefs,
    required this.onAdd,
    required this.onPlay,
  });

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFF6C63FF)),
      );
    }
    if (!hasQuery) {
      final subtle = Theme.of(context).colorScheme.onSurfaceVariant;
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.radio, size: 64, color: subtle.withValues(alpha: 0.4)),
            const SizedBox(height: 12),
            Text(
              'Digite cidade, frequência ou nome da rádio',
              style: TextStyle(color: subtle),
            ),
            const SizedBox(height: 4),
            Text(
              'Ex: Fortaleza, Sobral, 93.5 FM, Canaã FM',
              style: TextStyle(color: subtle, fontSize: 12),
            ),
          ],
        ),
      );
    }
    if (results.isEmpty) {
      return Center(
        child: Text(
          'Nenhuma rádio encontrada.\nTente outro nome ou frequência.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: results.length,
      itemBuilder: (context, i) => _ResultTile(
        station: results[i],
        isAdded: prefs.isStationAdded(results[i].id),
        onAdd: () => onAdd(results[i]),
        onPlay: () => onPlay(results[i]),
      ),
    );
  }
}

class _ResultTile extends StatefulWidget {
  final RadioStation station;
  final bool isAdded;
  final Future<bool> Function() onAdd;
  final VoidCallback onPlay;

  const _ResultTile({
    required this.station,
    required this.isAdded,
    required this.onAdd,
    required this.onPlay,
  });

  @override
  State<_ResultTile> createState() => _ResultTileState();
}

class _ResultTileState extends State<_ResultTile> {
  late bool _added;

  @override
  void initState() {
    super.initState();
    _added = widget.isAdded;
  }

  @override
  void didUpdateWidget(covariant _ResultTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.station.id != widget.station.id) {
      _added = widget.isAdded;
    }
  }

  Color get _color {
    try {
      return Color(int.parse(widget.station.color, radix: 16));
    } catch (_) {
      return Colors.blueGrey;
    }
  }

  Future<void> _handleAdd() async {
    final added = await widget.onAdd();
    if (!mounted) return;
    setState(() => _added = true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          added
              ? '${widget.station.name} adicionada'
              : '${widget.station.name} já está na sua lista',
        ),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 6),
        ],
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [_color, _color.withValues(alpha: 0.6)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Center(
            child: Text(
              widget.station.name[0].toUpperCase(),
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 20,
              ),
            ),
          ),
        ),
        title: Text(
          widget.station.name,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          '${widget.station.genre} • ${widget.station.description}',
          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: _added ? 'Já adicionada' : 'Adicionar rádio',
              icon: Icon(
                _added ? Icons.check_circle : Icons.add_circle_outline,
                color: _added ? const Color(0xFF22C55E) : cs.onSurfaceVariant,
                size: 24,
              ),
              onPressed: _added ? null : _handleAdd,
            ),
            IconButton(
              tooltip: 'Compartilhar',
              icon: Icon(Icons.share_outlined, color: cs.onSurfaceVariant, size: 22),
              onPressed: () => Share.share(
                ShareHelper.buildText(
                  stationName: widget.station.name,
                  streamUrl: widget.station.streamUrl,
                ),
              ),
            ),
            IconButton(
              icon: Icon(Icons.play_circle_filled, color: _color, size: 32),
              onPressed: widget.onPlay,
            ),
          ],
        ),
      ),
    );
  }
}
