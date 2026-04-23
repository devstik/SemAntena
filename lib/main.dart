import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'screens/home_screen.dart';
import 'theme/app_theme.dart';
import 'services/alarm_service.dart';
import 'services/audio_handler.dart';
import 'services/bluetooth_service.dart';
import 'services/preferences_service.dart';

class _TrustAllCertificates extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..badCertificateCallback = (cert, host, port) => true;
}

late RadioAudioHandler _audioHandler;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = _TrustAllCertificates();
  tz.initializeTimeZones();
  await AlarmService.initialize();

  _audioHandler = await AudioService.init(
    builder: () => RadioAudioHandler(),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'br.com.semantena.audio',
      androidNotificationChannelName: 'SemAntena',
      androidNotificationOngoing: true,
    ),
  );

  await BluetoothService.initialize();
  final prefs = await PreferencesService.getInstance();

  runApp(RadioGratisApp(audioHandler: _audioHandler, prefs: prefs));
}

class RadioGratisApp extends StatelessWidget {
  final RadioAudioHandler audioHandler;
  final PreferencesService prefs;

  const RadioGratisApp({
    super.key,
    required this.audioHandler,
    required this.prefs,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SemAntena',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.system,
      home: HomeScreen(audioHandler: audioHandler, prefs: prefs),
    );
  }
}
