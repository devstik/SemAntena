import 'dart:async';

import 'package:flutter/material.dart';

import 'package:just_audio/just_audio.dart';
import '../models/radio_station.dart';
import '../services/audio_handler.dart';
import '../services/bluetooth_service.dart';
import '../services/preferences_service.dart';
import '../services/sleep_timer_service.dart';
import '../services/widget_service.dart';
import '../widgets/mini_player.dart';
import '../widgets/radio_card.dart';
import '../services/alarm_service.dart';
import 'car_mode_screen.dart';
import 'discover_screen.dart';

enum _StationProfile { local, news, gospel, football, favorites }

bool _matchesLocalCity(RadioStation station, String city) {
  final searchable = _normalizeStationText(
    '${station.name} ${station.description}',
  );
  final normalizedCity = _normalizeStationText(city);
  if (normalizedCity.isEmpty) return false;
  return searchable.contains(normalizedCity);
}

bool _matchesProfile(
  RadioStation station,
  _StationProfile profile, {
  required Set<String> favorites,
  required String localCity,
}) {
  final searchable = _normalizeStationText(
    '${station.name} ${station.description} ${station.genre}',
  );

  return switch (profile) {
    _StationProfile.local => _matchesLocalCity(station, localCity),
    _StationProfile.news =>
      searchable.contains('news') ||
          searchable.contains('notic') ||
          searchable.contains('jornalismo'),
    _StationProfile.gospel =>
      searchable.contains('gospel') ||
          searchable.contains('catolica') ||
          searchable.contains('deus') ||
          searchable.contains('jerusalem') ||
          searchable.contains('canaa'),
    _StationProfile.football =>
      searchable.contains('futebol') || searchable.contains('esporte'),
    _StationProfile.favorites => favorites.contains(station.id),
  };
}

String _normalizeStationText(String value) => value
    .toLowerCase()
    .replaceAll('á', 'a')
    .replaceAll('à', 'a')
    .replaceAll('â', 'a')
    .replaceAll('ã', 'a')
    .replaceAll('é', 'e')
    .replaceAll('ê', 'e')
    .replaceAll('í', 'i')
    .replaceAll('ó', 'o')
    .replaceAll('ô', 'o')
    .replaceAll('õ', 'o')
    .replaceAll('ú', 'u')
    .replaceAll('ç', 'c');

class HomeScreen extends StatefulWidget {
  final RadioAudioHandler audioHandler;
  final PreferencesService prefs;

  const HomeScreen({
    super.key,
    required this.audioHandler,
    required this.prefs,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  RadioStation? _currentStation;
  final _bluetooth = BluetoothService();
  final _sleepTimer = SleepTimerService();
  final _subscriptions = <StreamSubscription>[];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _listenBluetooth();
    _listenErrors();
    _registerAlarmCallback();
  }

  void _registerAlarmCallback() {
    AlarmService.onAlarmTriggered = _playStationById;
    final pending = AlarmService.pendingStationId;
    if (pending != null) {
      AlarmService.pendingStationId = null;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _playStationById(pending),
      );
    }
  }

  void _playStationById(String id) {
    final station = _allStations.firstWhere(
      (s) => s.id == id,
      orElse: () => _allStations.first,
    );
    _playStation(station);
  }

  void _listenErrors() {
    _subscriptions.add(
      widget.audioHandler.errorStream.listen((msg) {
        if (!mounted) return;
        final station = _currentStation;
        if (station != null) {
          widget.prefs.markStationFailure(station.id);
          _tryAutoSkip(station);
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.error_outline, color: Colors.white, size: 20),
                const SizedBox(width: 8),
                Expanded(child: Text(msg)),
              ],
            ),
            backgroundColor: Colors.red[700],
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        );
        setState(() {});
      }),
    );

    _subscriptions.add(
      widget.audioHandler.processingStateStream.listen((state) {
        final station = _currentStation;
        if (state == ProcessingState.ready && station != null) {
          widget.prefs.clearStationFailure(station.id);
          if (mounted) setState(() {});
        }
      }),
    );
  }

  void _listenBluetooth() {
    _subscriptions.add(
      _bluetooth.bluetoothA2dpStream.listen((connected) {
        if (connected && widget.prefs.getAutoPlayBluetooth()) {
          _onBluetoothConnected();
        }
      }),
    );
  }

  Future<void> _onBluetoothConnected() async {
    final lastId = widget.prefs.getLastRadioId();
    if (lastId == null) return;
    final station = _allStations.firstWhere(
      (s) => s.id == lastId,
      orElse: () => _allStations.first,
    );
    await _playStation(station);
    if (!mounted) return;
    // Abre modo carro automaticamente
    _openCarMode();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.bluetooth_audio, color: Colors.white, size: 20),
            const SizedBox(width: 8),
            Text('Bluetooth conectado — tocando ${station.name}'),
          ],
        ),
        backgroundColor: Colors.blueAccent,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  Future<void> _playStation(RadioStation station) async {
    setState(() => _currentStation = station);
    final error = await widget.audioHandler.playStation(station);
    if (error == null) {
      await widget.prefs.saveLastRadioId(station.id);
      await widget.prefs.addToPlayHistory(station);
      await widget.prefs.recordPlay(station.id);
      await WidgetService.update(
        stationName: station.name,
        genre: station.genre,
        isPlaying: true,
      );
    }
  }

  void _openCarMode() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CarModeScreen(
          audioHandler: widget.audioHandler,
          stations: _allStations,
          favoriteIds: widget.prefs.getFavorites().toSet(),
          localCity: widget.prefs.getLocalCity(),
          currentStation: _currentStation,
          onPlay: _playStation,
        ),
      ),
    );
  }

  Future<void> _openDiscover({
    String? initialQuery,
    String? initialState,
  }) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DiscoverScreen(
          audioHandler: widget.audioHandler,
          prefs: widget.prefs,
          onPlay: _playStation,
          initialQuery: initialQuery,
          initialState: initialState,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  void _showSleepTimer() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _SleepTimerSheet(
        timer: _sleepTimer,
        onStop: () => widget.audioHandler.stop(),
      ),
    );
  }

  Future<void> _showDriverSettings() async {
    final cityController = TextEditingController(
      text: widget.prefs.getLocalCity(),
    );
    var autoPlay = widget.prefs.getAutoPlayBluetooth();
    var lowData = widget.prefs.getLowDataMode();

    await showModalBottomSheet(
      context: context,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => StatefulBuilder(
        builder: (context, setModalState) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Preferências do carro',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                value: autoPlay,
                contentPadding: EdgeInsets.zero,
                title: const Text('Tocar ao conectar Bluetooth'),
                secondary: const Icon(Icons.bluetooth_audio),
                onChanged: (value) {
                  setModalState(() => autoPlay = value);
                  widget.prefs.setAutoPlayBluetooth(value);
                  setState(() {});
                },
              ),
              SwitchListTile(
                value: lowData,
                contentPadding: EdgeInsets.zero,
                title: const Text('Modo econômico'),
                secondary: const Icon(Icons.data_saver_on_outlined),
                onChanged: (value) {
                  setModalState(() => lowData = value);
                  widget.prefs.setLowDataMode(value);
                  setState(() {});
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: cityController,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: 'Cidade local',
                  prefixIcon: Icon(Icons.location_city),
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => _saveLocalCity(cityController.text),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  icon: const Icon(Icons.check),
                  label: const Text('Salvar cidade'),
                  onPressed: () {
                    _saveLocalCity(cityController.text);
                    Navigator.pop(context);
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    cityController.dispose();
  }

  void _tryAutoSkip(RadioStation failed) {
    final stations = _allStations;
    final idx = stations.indexWhere((s) => s.id == failed.id);
    if (idx < 0 || idx >= stations.length - 1) return;
    Future.delayed(const Duration(seconds: 3), () {
      if (!mounted) return;
      if (_currentStation?.id != failed.id) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Rádio indisponível — trocando automaticamente...'),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 2),
        ),
      );
      _playStation(stations[idx + 1]);
    });
  }

  void _showAlarmSheet() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _AlarmSheet(
        prefs: widget.prefs,
        stations: _allStations,
      ),
    );
  }

  void _showStatsSheet() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _StatsSheet(
        prefs: widget.prefs,
        stations: _allStations,
      ),
    );
  }

  void _saveLocalCity(String value) {
    final city = value.trim();
    if (city.isEmpty) return;
    widget.prefs.setLocalCity(city);
    setState(() {});
  }

  List<RadioStation> get _allStations =>
      _rankStations(widget.prefs.getLibraryStations());

  List<RadioStation> get _fortalezaStations => _allStations
      .where(
        (station) => _matchesLocalCity(station, widget.prefs.getLocalCity()),
      )
      .toList();

  List<RadioStation> get _favorites =>
      _allStations.where((s) => widget.prefs.isFavorite(s.id)).toList();

  List<RadioStation> get _playHistory => widget.prefs.getPlayHistory();

  List<RadioStation> _stationsForProfile(_StationProfile profile) {
    return _rankStations(
      _allStations.where(
        (station) => _matchesProfile(
          station,
          profile,
          favorites: widget.prefs.getFavorites().toSet(),
          localCity: widget.prefs.getLocalCity(),
        ),
      ),
    );
  }

  List<RadioStation> _rankStations(Iterable<RadioStation> stations) {
    final list = stations.toList();
    list.sort((a, b) {
      final failures = widget.prefs
          .getStationFailureCount(a.id)
          .compareTo(widget.prefs.getStationFailureCount(b.id));
      if (failures != 0) return failures;

      if (widget.prefs.getLowDataMode()) {
        final dataMode = _streamDataRank(a).compareTo(_streamDataRank(b));
        if (dataMode != 0) return dataMode;
      }

      return 0;
    });
    return list;
  }

  int _streamDataRank(RadioStation station) {
    final url = station.streamUrl.toLowerCase();
    if (url.contains('.m3u8') || url.contains('/hls/')) return 1;
    return 0;
  }

  Future<void> _playFirstForProfile(_StationProfile profile) async {
    final stations = _stationsForProfile(profile);
    if (stations.isEmpty) {
      if (!mounted) return;
      if (profile == _StationProfile.local) {
        await _openDiscover(initialQuery: widget.prefs.getLocalCity());
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nenhuma rádio encontrada para esse perfil'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (profile == _StationProfile.local) {
      _tabController.animateTo(1);
    } else if (profile == _StationProfile.favorites) {
      _tabController.animateTo(2);
    }
    await _playStation(stations.first);
  }

  void _toggleFavorite(String id) {
    widget.prefs.toggleFavorite(id);
    setState(() {});
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF6C63FF), Color(0xFF3B82F6)],
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.radio, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 10),
            const Text(
              'SemAntena',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
            ),
          ],
        ),
        actions: [
          // Descobrir
          IconButton(
            tooltip: 'Descobrir rádios',
            icon: const Icon(Icons.search, size: 22),
            onPressed: () => _openDiscover(),
          ),
          // Modo carro
          IconButton(
            tooltip: 'Modo Carro',
            icon: const Icon(Icons.directions_car_outlined, size: 22),
            onPressed: _openCarMode,
          ),
          // Sleep timer
          ValueListenableBuilder<Duration?>(
            valueListenable: _sleepTimer.remaining,
            builder: (_, dur, __) => IconButton(
              tooltip: 'Timer de descanso',
              icon: dur != null
                  ? Badge(
                      label: Text(
                        _sleepTimer.formattedRemaining,
                        style: const TextStyle(fontSize: 8),
                      ),
                      child: const Icon(Icons.bedtime, size: 22),
                    )
                  : const Icon(Icons.bedtime_outlined, size: 22),
              color: dur != null ? Colors.orange : null,
              onPressed: _showSleepTimer,
            ),
          ),
          // Overflow: alarm + stats
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, size: 22),
            onSelected: (value) {
              if (value == 'alarm') _showAlarmSheet();
              if (value == 'stats') _showStatsSheet();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'alarm',
                child: Row(
                  children: [
                    Icon(Icons.alarm, size: 20),
                    SizedBox(width: 12),
                    Text('Despertador'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'stats',
                child: Row(
                  children: [
                    Icon(Icons.bar_chart, size: 20),
                    SizedBox(width: 12),
                    Text('Estatísticas'),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(width: 4),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: cs.primary,
          unselectedLabelColor: cs.onSurfaceVariant,
          indicatorColor: cs.primary,
          labelStyle: const TextStyle(fontSize: 13),
          tabs: [
            const Tab(text: 'Todas'),
            Tab(text: widget.prefs.getLocalCity()),
            const Tab(text: 'Favoritas'),
            const Tab(text: 'Recentes'),
          ],
        ),
      ),
      body: Column(
        children: [
          _DriverQuickPanel(
            localCity: widget.prefs.getLocalCity(),
            autoPlayBluetooth: widget.prefs.getAutoPlayBluetooth(),
            lowDataMode: widget.prefs.getLowDataMode(),
            onSettings: _showDriverSettings,
            onProfile: _playFirstForProfile,
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _RadioList(
                  stations: _allStations,
                  currentStation: _currentStation,
                  prefs: widget.prefs,
                  onPlay: _playStation,
                  onFavoriteToggle: _toggleFavorite,
                ),
                _RadioList(
                  stations: _fortalezaStations,
                  currentStation: _currentStation,
                  prefs: widget.prefs,
                  onPlay: _playStation,
                  onFavoriteToggle: _toggleFavorite,
                  header: _LocalHeader(city: widget.prefs.getLocalCity()),
                  emptyMessage:
                      'Nenhuma rádio de ${widget.prefs.getLocalCity()} salva ainda.\nBusque pela cidade e toque em + para adicionar.',
                  emptyActionLabel: 'Buscar ${widget.prefs.getLocalCity()}',
                  onEmptyAction: () =>
                      _openDiscover(initialQuery: widget.prefs.getLocalCity()),
                ),
                _RadioList(
                  stations: _favorites,
                  currentStation: _currentStation,
                  prefs: widget.prefs,
                  onPlay: _playStation,
                  onFavoriteToggle: _toggleFavorite,
                  emptyMessage:
                      'Nenhuma rádio favorita ainda.\nToque no ♥ para adicionar.',
                ),
                _RadioList(
                  stations: _playHistory,
                  currentStation: _currentStation,
                  prefs: widget.prefs,
                  onPlay: _playStation,
                  onFavoriteToggle: _toggleFavorite,
                  emptyMessage: 'Nenhuma rádio ouvida ainda.\nToque em uma rádio para começar.',
                ),
              ],
            ),
          ),
          if (_currentStation != null)
            MiniPlayer(
              station: _currentStation!,
              audioHandler: widget.audioHandler,
              sleepTimer: _sleepTimer,
              onCarMode: _openCarMode,
            ),
        ],
      ),
    );
  }
}

// ── Sleep Timer Bottom Sheet ──────────────────────────────────────────────────

class _SleepTimerSheet extends StatelessWidget {
  final SleepTimerService timer;
  final VoidCallback onStop;
  const _SleepTimerSheet({required this.timer, required this.onStop});

  static const _options = [
    (label: '15 min', duration: Duration(minutes: 15)),
    (label: '30 min', duration: Duration(minutes: 30)),
    (label: '45 min', duration: Duration(minutes: 45)),
    (label: '1 hora', duration: Duration(hours: 1)),
    (label: '2 horas', duration: Duration(hours: 2)),
  ];

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Timer de descanso',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          const Text(
            'A rádio para automaticamente',
            style: TextStyle(color: Colors.grey, fontSize: 13),
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: _options
                .map(
                  (o) => GestureDetector(
                    onTap: () {
                      timer.start(o.duration, onStop);
                      Navigator.pop(context);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF6C63FF).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: const Color(0xFF6C63FF).withValues(alpha: 0.3),
                        ),
                      ),
                      child: Text(
                        o.label,
                        style: const TextStyle(
                          color: Color(0xFF6C63FF),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
          if (timer.isActive) ...[
            const SizedBox(height: 16),
            GestureDetector(
              onTap: () {
                timer.cancel();
                Navigator.pop(context);
              },
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
                ),
                child: const Center(
                  child: Text(
                    'Cancelar timer',
                    style: TextStyle(
                      color: Colors.red,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

// ── Driver Quick Panel ───────────────────────────────────────────────────────

class _DriverQuickPanel extends StatelessWidget {
  final String localCity;
  final bool autoPlayBluetooth;
  final bool lowDataMode;
  final VoidCallback onSettings;
  final Future<void> Function(_StationProfile) onProfile;

  const _DriverQuickPanel({
    required this.localCity,
    required this.autoPlayBluetooth,
    required this.lowDataMode,
    required this.onSettings,
    required this.onProfile,
  });

  @override
  Widget build(BuildContext context) {
    final quickProfiles = [
      (
        profile: _StationProfile.local,
        label: localCity,
        icon: Icons.location_on_outlined,
      ),
      (
        profile: _StationProfile.news,
        label: 'Notícias',
        icon: Icons.article_outlined,
      ),
      (
        profile: _StationProfile.gospel,
        label: 'Gospel',
        icon: Icons.church_outlined,
      ),
      (
        profile: _StationProfile.football,
        label: 'Futebol',
        icon: Icons.sports_soccer,
      ),
      (
        profile: _StationProfile.favorites,
        label: 'Favoritas',
        icon: Icons.favorite_border,
      ),
    ];

    return Container(
      color: Theme.of(context).colorScheme.surface,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.directions_car_outlined,
                color: Theme.of(context).colorScheme.primary,
                size: 20,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Modo motorista',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
              ),
              IconButton(
                tooltip: 'Preferências',
                icon: const Icon(Icons.tune, size: 20),
                onPressed: onSettings,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final item in quickProfiles)
                ActionChip(
                  avatar: Icon(
                    item.icon,
                    size: 16,
                    color: const Color(0xFF6C63FF),
                  ),
                  label: Text(item.label),
                  onPressed: () => onProfile(item.profile),
                  backgroundColor: const Color(0xFFF0EEFF),
                  labelStyle: const TextStyle(
                    color: Color(0xFF4A4A5A),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                  side: BorderSide.none,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _StatusPill(
                icon: Icons.do_not_disturb_on_outlined,
                label: 'Sem anúncios do app',
                color: const Color(0xFF2E7D32),
              ),
              _StatusPill(
                icon: autoPlayBluetooth
                    ? Icons.bluetooth_connected
                    : Icons.bluetooth_disabled,
                label: autoPlayBluetooth
                    ? 'Bluetooth automático'
                    : 'Bluetooth manual',
                color: autoPlayBluetooth ? Colors.blueAccent : Colors.grey,
              ),
              _StatusPill(
                icon: Icons.data_saver_on_outlined,
                label: lowDataMode ? 'Economia ativa' : 'Qualidade normal',
                color: lowDataMode ? Colors.orange : Colors.grey,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _StatusPill({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Local Header ──────────────────────────────────────────────────────────────

class _LocalHeader extends StatelessWidget {
  final String city;

  const _LocalHeader({required this.city});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0097A7), Color(0xFF006064)],
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Text('🌊', style: TextStyle(fontSize: 22)),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Rádios de $city',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
              Text(
                'Rádios locais primeiro',
                style: TextStyle(color: Colors.white70, fontSize: 11),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Radio List ────────────────────────────────────────────────────────────────

class _RadioList extends StatelessWidget {
  final List<RadioStation> stations;
  final RadioStation? currentStation;
  final PreferencesService prefs;
  final Future<void> Function(RadioStation) onPlay;
  final void Function(String) onFavoriteToggle;
  final String emptyMessage;
  final Widget? header;
  final String? emptyActionLabel;
  final VoidCallback? onEmptyAction;

  const _RadioList({
    required this.stations,
    required this.currentStation,
    required this.prefs,
    required this.onPlay,
    required this.onFavoriteToggle,
    this.emptyMessage = '',
    this.header,
    this.emptyActionLabel,
    this.onEmptyAction,
  });

  @override
  Widget build(BuildContext context) {
    if (stations.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                emptyMessage.isEmpty
                    ? 'Nenhuma rádio encontrada.'
                    : emptyMessage,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.grey, fontSize: 15),
              ),
              if (emptyActionLabel != null && onEmptyAction != null) ...[
                const SizedBox(height: 14),
                FilledButton.icon(
                  icon: const Icon(Icons.search),
                  label: Text(emptyActionLabel!),
                  onPressed: onEmptyAction,
                ),
              ],
            ],
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      itemCount: stations.length + (header != null ? 1 : 0),
      itemBuilder: (context, index) {
        if (header != null && index == 0) return header!;
        final station = stations[header != null ? index - 1 : index];
        return RadioCard(
          station: station,
          isPlaying: currentStation?.id == station.id,
          isFavorite: prefs.isFavorite(station.id),
          hasIssue: prefs.getStationFailureCount(station.id) > 0,
          onTap: () => onPlay(station),
          onFavorite: () => onFavoriteToggle(station.id),
        );
      },
    );
  }
}

// ── Alarm Sheet ───────────────────────────────────────────────────────────────

class _AlarmSheet extends StatefulWidget {
  final PreferencesService prefs;
  final List<RadioStation> stations;
  const _AlarmSheet({required this.prefs, required this.stations});

  @override
  State<_AlarmSheet> createState() => _AlarmSheetState();
}

class _AlarmSheetState extends State<_AlarmSheet> {
  TimeOfDay? _time;
  RadioStation? _station;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final cfg = widget.prefs.getAlarmConfig();
    if (cfg != null) {
      _time = TimeOfDay(hour: cfg['hour'] as int, minute: cfg['minute'] as int);
      _station = widget.stations.firstWhere(
        (s) => s.id == cfg['stationId'],
        orElse: () => widget.stations.first,
      );
    }
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _time ?? TimeOfDay.now(),
    );
    if (picked != null) setState(() => _time = picked);
  }

  Future<void> _save() async {
    if (_time == null || _station == null) return;
    setState(() => _saving = true);
    await AlarmService.schedule(_time!, _station!, widget.prefs);
    if (!mounted) return;
    setState(() => _saving = false);
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(
        'Despertador definido para ${_time!.format(context)} — ${_station!.name}',
      ),
      behavior: SnackBarBehavior.floating,
    ));
  }

  Future<void> _cancel() async {
    await AlarmService.cancel(widget.prefs);
    if (!mounted) return;
    setState(() {
      _time = null;
      _station = null;
    });
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('Despertador cancelado'),
      behavior: SnackBarBehavior.floating,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final hasAlarm = widget.prefs.getAlarmConfig() != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Despertador com rádio',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          const Text('Acorde ouvindo sua rádio favorita',
              style: TextStyle(color: Colors.grey, fontSize: 13)),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.access_time),
                  label: Text(_time == null
                      ? 'Escolher horário'
                      : _time!.format(context)),
                  onPressed: _pickTime,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<RadioStation>(
            initialValue: _station,
            hint: const Text('Escolher rádio'),
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              contentPadding:
                  EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
            items: widget.stations
                .map((s) => DropdownMenuItem(value: s, child: Text(s.name)))
                .toList(),
            onChanged: (s) => setState(() => _station = s),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2),
                    )
                  : const Icon(Icons.alarm_on),
              label: const Text('Definir despertador'),
              onPressed: (_time != null && _station != null && !_saving)
                  ? _save
                  : null,
            ),
          ),
          if (hasAlarm) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.alarm_off, color: Colors.red),
                label: const Text('Cancelar despertador',
                    style: TextStyle(color: Colors.red)),
                onPressed: _cancel,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Stats Sheet ───────────────────────────────────────────────────────────────

class _StatsSheet extends StatelessWidget {
  final PreferencesService prefs;
  final List<RadioStation> stations;
  const _StatsSheet({required this.prefs, required this.stations});

  @override
  Widget build(BuildContext context) {
    final counts = prefs.getWeeklyPlayCounts();
    final total = counts.values.fold(0, (a, b) => a + b);

    final sorted = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final top = sorted.take(5).toList();

    String stationName(String id) {
      try {
        return stations.firstWhere((s) => s.id == id).name;
      } catch (_) {
        return id;
      }
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Estatísticas da semana',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          Row(
            children: [
              _StatCard(
                label: 'Reproduções',
                value: '$total',
                icon: Icons.play_circle_outline,
                color: const Color(0xFF6C63FF),
              ),
              const SizedBox(width: 12),
              _StatCard(
                label: 'Rádios únicas',
                value: '${counts.keys.length}',
                icon: Icons.radio,
                color: const Color(0xFF0097A7),
              ),
            ],
          ),
          if (top.isNotEmpty) ...[
            const SizedBox(height: 20),
            const Text('Mais ouvidas',
                style:
                    TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
            const SizedBox(height: 8),
            ...top.asMap().entries.map((entry) {
              final rank = entry.key + 1;
              final e = entry.value;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    SizedBox(
                      width: 24,
                      child: Text('$rank.',
                          style: TextStyle(
                              color: rank == 1
                                  ? const Color(0xFF6C63FF)
                                  : Colors.grey,
                              fontWeight: FontWeight.bold)),
                    ),
                    Expanded(
                      child: Text(stationName(e.key),
                          overflow: TextOverflow.ellipsis),
                    ),
                    Text('${e.value}×',
                        style: const TextStyle(color: Colors.grey)),
                  ],
                ),
              );
            }),
          ] else
            const Padding(
              padding: EdgeInsets.only(top: 16),
              child: Text('Nenhuma rádio ouvida ainda esta semana.',
                  style: TextStyle(color: Colors.grey)),
            ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.2)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 8),
            Text(value,
                style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                    color: color)),
            Text(label,
                style:
                    const TextStyle(fontSize: 12, color: Colors.grey)),
          ],
        ),
      ),
    );
  }
}
