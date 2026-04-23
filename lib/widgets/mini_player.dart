import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:share_plus/share_plus.dart';
import '../models/radio_station.dart';
import '../services/audio_handler.dart';
import '../services/sleep_timer_service.dart';
import '../utils/share_helper.dart';

class MiniPlayer extends StatelessWidget {
  final RadioStation station;
  final RadioAudioHandler audioHandler;
  final SleepTimerService sleepTimer;
  final VoidCallback onCarMode;

  const MiniPlayer({
    super.key,
    required this.station,
    required this.audioHandler,
    required this.sleepTimer,
    required this.onCarMode,
  });

  Color get _color {
    try { return Color(int.parse(station.color, radix: 16)); }
    catch (_) { return Colors.blueGrey; }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onCarMode,
      child: Container(
        height: 72,
        decoration: BoxDecoration(
          color: _color,
          boxShadow: [
            BoxShadow(color: _color.withValues(alpha: 0.4), blurRadius: 16, offset: const Offset(0, -4)),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              // Avatar
              Container(
                width: 44, height: 44,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Center(
                  child: Text(station.name[0].toUpperCase(),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 20)),
                ),
              ),
              const SizedBox(width: 12),

              // Nome + timer
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(station.name,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                        overflow: TextOverflow.ellipsis),
                    StreamBuilder<String?>(
                      stream: audioHandler.icyTitleStream,
                      builder: (_, icySnap) {
                        final icy = icySnap.data;
                        return ValueListenableBuilder<Duration?>(
                          valueListenable: sleepTimer.remaining,
                          builder: (_, dur, __) {
                            final String label;
                            final Color color;
                            if (dur != null) {
                              label = '⏱ ${sleepTimer.formattedRemaining}';
                              color = Colors.orange[200]!;
                            } else if (icy != null) {
                              label = '♪ $icy';
                              color = Colors.white.withValues(alpha: 0.9);
                            } else {
                              label = station.genre;
                              color = Colors.white.withValues(alpha: 0.8);
                            }
                            return Text(
                              label,
                              style: TextStyle(color: color, fontSize: 12),
                              overflow: TextOverflow.ellipsis,
                            );
                          },
                        );
                      },
                    ),
                  ],
                ),
              ),

              // Buffering / Play-Pause
              StreamBuilder<ProcessingState>(
                stream: audioHandler.processingStateStream,
                builder: (_, snap) {
                  final state = snap.data ?? ProcessingState.idle;
                  if (state == ProcessingState.loading || state == ProcessingState.buffering) {
                    return const SizedBox(
                      width: 44, height: 44,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                    );
                  }
                  return StreamBuilder<bool>(
                    stream: audioHandler.playingStream,
                    builder: (_, snap) {
                      final playing = snap.data ?? false;
                      return IconButton(
                        iconSize: 44,
                        icon: Icon(
                          playing ? Icons.pause_circle_filled : Icons.play_circle_filled,
                          color: Colors.white,
                        ),
                        onPressed: () {
                          if (playing) { audioHandler.pause(); } else { audioHandler.play(); }
                        },
                      );
                    },
                  );
                },
              ),

              // Compartilhar música atual
              StreamBuilder<String?>(
                stream: audioHandler.icyTitleStream,
                builder: (_, snap) => IconButton(
                  icon: const Icon(Icons.share_outlined, color: Colors.white70, size: 20),
                  onPressed: () => Share.share(
                    ShareHelper.buildText(
                      stationName: station.name,
                      streamUrl: station.streamUrl,
                      icyTitle: snap.data,
                    ),
                  ),
                ),
              ),

              // Botão modo carro
              IconButton(
                icon: const Icon(Icons.directions_car, color: Colors.white70, size: 22),
                onPressed: onCarMode,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
