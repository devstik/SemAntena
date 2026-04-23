import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class BluetoothService {
  static const _channel = MethodChannel('br.com.semantena/bluetooth');
  static const _eventChannel = EventChannel('br.com.semantena/bluetooth_events');

  Stream<bool> get bluetoothA2dpStream {
    if (!_isAndroid) return const Stream.empty();
    return _eventChannel
        .receiveBroadcastStream()
        .map((event) => event as bool)
        .handleError((_) {});
  }

  static bool get _isAndroid =>
      defaultTargetPlatform == TargetPlatform.android;

  static Future<void> initialize() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod('initialize');
    } on MissingPluginException {
      // canal ainda não registrado (hot restart)
    } catch (_) {}
  }
}
