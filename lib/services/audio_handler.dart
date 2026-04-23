import 'dart:async';
import 'package:audio_session/audio_session.dart';
import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';
import '../models/radio_station.dart';

class RadioAudioHandler extends BaseAudioHandler {
  final _player = AudioPlayer();
  RadioStation? _currentStation;
  bool _wasInterrupted = false;

  final _errorController = StreamController<String>.broadcast();
  final _icyTitleController = StreamController<String?>.broadcast();

  Stream<String> get errorStream => _errorController.stream;
  Stream<String?> get icyTitleStream => _icyTitleController.stream;

  RadioAudioHandler() {
    unawaited(_configureAudioSession());

    _player.playbackEventStream.listen(
      _broadcastState,
      onError: (e, st) => _emitError(e),
    );

    _player.playerStateStream.listen(null, onError: (e, st) => _emitError(e));

    _player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) stop();
    });

    _player.icyMetadataStream.listen((meta) {
      final raw = meta?.info?.title?.trim() ?? '';
      if (!_icyTitleController.isClosed) {
        _icyTitleController.add(raw.isNotEmpty ? raw : null);
      }
      _updateMediaItemWithIcy(raw);
    });
  }

  void _updateMediaItemWithIcy(String raw) {
    if (raw.isEmpty) return;
    final current = mediaItem.value;
    if (current == null) return;
    final sep = raw.indexOf(' - ');
    final artist = sep > 0 ? raw.substring(0, sep).trim() : current.artist;
    final title = sep > 0 ? raw.substring(sep + 3).trim() : raw;
    mediaItem.add(current.copyWith(artist: artist, title: title));
  }

  Future<void> _configureAudioSession() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    session.interruptionEventStream.listen((event) {
      if (event.begin) {
        if (_player.playing) {
          _wasInterrupted = true;
          _player.pause();
        }
      } else {
        if (_wasInterrupted &&
            event.type != AudioInterruptionType.unknown) {
          _wasInterrupted = false;
          _player.play();
        }
      }
    });
  }

  void _emitError(Object e) {
    final msg = e is PlayerException
        ? 'Stream indisponível (${e.code}): ${e.message}'
        : 'Não foi possível conectar à rádio';
    if (!_errorController.isClosed) _errorController.add(msg);
    playbackState.add(playbackState.value.copyWith(
      processingState: AudioProcessingState.error,
      playing: false,
    ));
  }

  void _broadcastState(PlaybackEvent event) {
    final playing = _player.playing;
    playbackState.add(playbackState.value.copyWith(
      controls: [
        if (playing) MediaControl.pause else MediaControl.play,
        MediaControl.stop,
      ],
      systemActions: const {MediaAction.seek},
      androidCompactActionIndices: const [0],
      processingState: {
        ProcessingState.idle: AudioProcessingState.idle,
        ProcessingState.loading: AudioProcessingState.loading,
        ProcessingState.buffering: AudioProcessingState.buffering,
        ProcessingState.ready: AudioProcessingState.ready,
        ProcessingState.completed: AudioProcessingState.completed,
      }[_player.processingState]!,
      playing: playing,
    ));
  }

  /// Retorna null em sucesso ou a mensagem de erro.
  Future<String?> playStation(RadioStation station) async {
    _currentStation = station;
    if (!_icyTitleController.isClosed) _icyTitleController.add(null);
    mediaItem.add(MediaItem(
      id: station.id,
      title: station.name,
      artist: station.genre,
      album: station.description,
      artUri: station.imageUrl.isNotEmpty ? Uri.tryParse(station.imageUrl) : null,
    ));
    try {
      // preload: false → retorna imediatamente, não bloqueia aguardando buffer
      // stop() implícito ao chamar setUrl em player já ativo
      unawaited(_player.setUrl(
        station.streamUrl,
        headers: const {
          'User-Agent': 'Mozilla/5.0 (compatible; SemAntena/1.0)',
          'Icy-MetaData': '1',
        },
        preload: false,
      ).then((_) => _player.play()).catchError((e) {
        _emitError(e);
      }));
      return null;
    } on PlayerException catch (e) {
      final msg = 'Stream indisponível (${e.code}): ${e.message}';
      _emitError(e);
      return msg;
    } catch (e) {
      const msg = 'Não foi possível conectar à rádio';
      _emitError(e);
      return msg;
    }
  }

  RadioStation? get currentStation => _currentStation;
  Stream<bool> get playingStream => _player.playingStream;
  Stream<ProcessingState> get processingStateStream =>
      _player.processingStateStream;

  @override
  Future<void> play() async {
    try {
      await _player.play();
    } on PlayerException catch (e) {
      _emitError(e);
    }
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() async {
    await _player.stop();
    await super.stop();
  }

  @override
  Future<void> onTaskRemoved() async => stop();

  void dispose() {
    _errorController.close();
    _icyTitleController.close();
    _player.dispose();
  }
}
