import 'dart:async';
import 'package:flutter/foundation.dart';

class SleepTimerService {
  static final SleepTimerService _instance = SleepTimerService._();
  factory SleepTimerService() => _instance;
  SleepTimerService._();

  Timer? _ticker;
  final remaining = ValueNotifier<Duration?>(null);

  bool get isActive => _ticker != null;

  void start(Duration duration, VoidCallback onExpire) {
    cancel();
    remaining.value = duration;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      final cur = remaining.value;
      if (cur == null || cur.inSeconds <= 1) {
        cancel();
        onExpire();
      } else {
        remaining.value = cur - const Duration(seconds: 1);
      }
    });
  }

  void cancel() {
    _ticker?.cancel();
    _ticker = null;
    remaining.value = null;
  }

  String get formattedRemaining {
    final d = remaining.value;
    if (d == null) return '';
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}
