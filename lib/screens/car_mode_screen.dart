import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import '../models/radio_station.dart';
import '../services/audio_handler.dart';
import '../services/sleep_timer_service.dart';

enum _CarQuickAction { favorites, news, gospel, football, local, stop }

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

class CarModeScreen extends StatefulWidget {
  final RadioAudioHandler audioHandler;
  final List<RadioStation> stations;
  final Set<String> favoriteIds;
  final String localCity;
  final RadioStation? currentStation;
  final Future<void> Function(RadioStation) onPlay;

  const CarModeScreen({
    super.key,
    required this.audioHandler,
    required this.stations,
    required this.favoriteIds,
    required this.localCity,
    required this.currentStation,
    required this.onPlay,
  });

  @override
  State<CarModeScreen> createState() => _CarModeScreenState();
}

class _CarModeScreenState extends State<CarModeScreen> {
  late RadioStation _station;
  late List<RadioStation> _activeStations;
  String _playlistLabel = 'Todas';
  final _timer = SleepTimerService();

  @override
  void initState() {
    super.initState();
    _station = widget.currentStation ?? widget.stations.first;
    _activeStations = widget.stations;
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
    // Mantém tela acesa enquanto no modo carro
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  int get _currentIndex =>
      _activeStations.indexWhere((s) => s.id == _station.id);

  void _prev() {
    final idx = _currentIndex;
    if (idx <= 0) return;
    _playStation(_activeStations[idx - 1]);
  }

  void _next() {
    final idx = _currentIndex;
    if (idx >= _activeStations.length - 1) return;
    _playStation(_activeStations[idx + 1]);
  }

  Future<void> _playStation(RadioStation s) async {
    setState(() => _station = s);
    await widget.onPlay(s);
  }

  Color get _color {
    try {
      return Color(int.parse(_station.color, radix: 16));
    } catch (_) {
      return const Color(0xFF6C63FF);
    }
  }

  Future<void> _runQuickAction(_CarQuickAction action) async {
    if (action == _CarQuickAction.stop) {
      await widget.audioHandler.stop();
      return;
    }

    final stations = widget.stations
        .where((station) => _matchesAction(station, action))
        .toList();
    if (stations.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nenhuma rádio encontrada para esse perfil'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final currentInProfile = stations.any(
      (station) => station.id == _station.id,
    );
    final nextStation = currentInProfile ? _station : stations.first;
    setState(() {
      _activeStations = stations;
      _playlistLabel = _labelForAction(action);
      _station = nextStation;
    });
    await widget.onPlay(nextStation);
  }

  bool _matchesAction(RadioStation station, _CarQuickAction action) {
    final searchable = _normalizeStationText(
      '${station.name} ${station.description} ${station.genre}',
    );

    return switch (action) {
      _CarQuickAction.favorites => widget.favoriteIds.contains(station.id),
      _CarQuickAction.news =>
        searchable.contains('news') ||
            searchable.contains('notic') ||
            searchable.contains('jornalismo'),
      _CarQuickAction.gospel =>
        searchable.contains('gospel') ||
            searchable.contains('catolica') ||
            searchable.contains('deus') ||
            searchable.contains('jerusalem') ||
            searchable.contains('canaa'),
      _CarQuickAction.football =>
        searchable.contains('futebol') || searchable.contains('esporte'),
      _CarQuickAction.local => searchable.contains(
        _normalizeStationText(widget.localCity),
      ),
      _CarQuickAction.stop => false,
    };
  }

  String _labelForAction(_CarQuickAction action) {
    return switch (action) {
      _CarQuickAction.favorites => 'Favoritas',
      _CarQuickAction.news => 'Notícias',
      _CarQuickAction.gospel => 'Gospel',
      _CarQuickAction.football => 'Futebol',
      _CarQuickAction.local => widget.localCity,
      _CarQuickAction.stop => 'Parado',
    };
  }

  void _showSleepTimer() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1A1A2E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _SleepTimerSheet(
        timer: _timer,
        onStop: () => widget.audioHandler.stop(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasPrev = _currentIndex > 0;
    final hasNext = _currentIndex < _activeStations.length - 1;

    return Scaffold(
      backgroundColor: const Color(0xFF0D0D1A),
      body: SafeArea(
        child: Column(
          children: [
            // Top bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white54),
                    onPressed: () => Navigator.pop(context),
                  ),
                  Expanded(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.directions_car,
                          color: Colors.white38,
                          size: 18,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Modo Carro • $_playlistLabel',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white38,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  ValueListenableBuilder<Duration?>(
                    valueListenable: _timer.remaining,
                    builder: (_, dur, __) => dur != null
                        ? GestureDetector(
                            onTap: _showSleepTimer,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.orange.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.bedtime,
                                    color: Colors.orange,
                                    size: 14,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    _timer.formattedRemaining,
                                    style: const TextStyle(
                                      color: Colors.orange,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : IconButton(
                            icon: const Icon(
                              Icons.bedtime_outlined,
                              color: Colors.white38,
                            ),
                            onPressed: _showSleepTimer,
                          ),
                  ),
                ],
              ),
            ),

            const Spacer(),

            // Avatar grande
            Container(
              width: 140,
              height: 140,
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  colors: [_color, _color.withValues(alpha: 0.3)],
                ),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: _color.withValues(alpha: 0.5),
                    blurRadius: 40,
                    spreadRadius: 5,
                  ),
                ],
              ),
              child: Center(
                child: Text(
                  _station.name[0].toUpperCase(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 64,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),

            const SizedBox(height: 32),

            // Nome e gênero
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                _station.name,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
                maxLines: 2,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              decoration: BoxDecoration(
                color: _color.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                _station.genre,
                style: TextStyle(
                  color: _color,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 12),
            StreamBuilder<String?>(
              stream: widget.audioHandler.icyTitleStream,
              builder: (_, snap) {
                final title = snap.data;
                if (title == null) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.music_note, color: _color, size: 14),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          title,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                          ),
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),

            const Spacer(),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: _CarQuickGrid(onAction: _runQuickAction),
            ),

            const SizedBox(height: 16),

            // Loading / buffering
            StreamBuilder<ProcessingState>(
              stream: widget.audioHandler.processingStateStream,
              builder: (_, snap) {
                final state = snap.data ?? ProcessingState.idle;
                if (state == ProcessingState.loading ||
                    state == ProcessingState.buffering) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            color: _color,
                            strokeWidth: 2,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Conectando...',
                          style: TextStyle(color: _color, fontSize: 12),
                        ),
                      ],
                    ),
                  );
                }
                return const SizedBox(height: 22);
              },
            ),

            // Controles: prev / play-pause / next
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _CarButton(
                    icon: Icons.skip_previous_rounded,
                    size: 52,
                    color: hasPrev ? Colors.white : Colors.white24,
                    onTap: hasPrev ? _prev : null,
                  ),
                  StreamBuilder<bool>(
                    stream: widget.audioHandler.playingStream,
                    builder: (_, snap) {
                      final playing = snap.data ?? false;
                      return _CarButton(
                        icon: playing
                            ? Icons.pause_circle_filled_rounded
                            : Icons.play_circle_filled_rounded,
                        size: 96,
                        color: _color,
                        onTap: () => playing
                            ? widget.audioHandler.pause()
                            : widget.audioHandler.play(),
                      );
                    },
                  ),
                  _CarButton(
                    icon: Icons.skip_next_rounded,
                    size: 52,
                    color: hasNext ? Colors.white : Colors.white24,
                    onTap: hasNext ? _next : null,
                  ),
                ],
              ),
            ),

            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }
}

class _CarButton extends StatelessWidget {
  final IconData icon;
  final double size;
  final Color color;
  final VoidCallback? onTap;

  const _CarButton({
    required this.icon,
    required this.size,
    required this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Icon(icon, size: size, color: color),
  );
}

class _CarQuickGrid extends StatelessWidget {
  final Future<void> Function(_CarQuickAction) onAction;

  const _CarQuickGrid({required this.onAction});

  @override
  Widget build(BuildContext context) {
    const actions = [
      (
        action: _CarQuickAction.favorites,
        label: 'Favoritas',
        icon: Icons.favorite_border,
        color: Color(0xFFEF4444),
      ),
      (
        action: _CarQuickAction.news,
        label: 'Notícias',
        icon: Icons.article_outlined,
        color: Color(0xFF3B82F6),
      ),
      (
        action: _CarQuickAction.gospel,
        label: 'Gospel',
        icon: Icons.church_outlined,
        color: Color(0xFF6C63FF),
      ),
      (
        action: _CarQuickAction.football,
        label: 'Futebol',
        icon: Icons.sports_soccer,
        color: Color(0xFF22C55E),
      ),
      (
        action: _CarQuickAction.local,
        label: 'Local',
        icon: Icons.location_on_outlined,
        color: Color(0xFFF59E0B),
      ),
      (
        action: _CarQuickAction.stop,
        label: 'Parar',
        icon: Icons.stop_circle_outlined,
        color: Colors.white54,
      ),
    ];

    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.55,
      children: [
        for (final item in actions)
          _CarQuickTile(
            label: item.label,
            icon: item.icon,
            color: item.color,
            onTap: () => onAction(item.action),
          ),
      ],
    );
  }
}

class _CarQuickTile extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _CarQuickTile({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 26),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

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
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'A rádio para automaticamente',
            style: TextStyle(color: Colors.white54, fontSize: 13),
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
                        color: const Color(0xFF6C63FF).withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: const Color(0xFF6C63FF).withValues(alpha: 0.4),
                        ),
                      ),
                      child: Text(
                        o.label,
                        style: const TextStyle(
                          color: Colors.white,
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
                  color: Colors.red.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
                ),
                child: const Center(
                  child: Text(
                    'Cancelar timer',
                    style: TextStyle(
                      color: Colors.redAccent,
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
