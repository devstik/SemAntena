import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;
import '../models/radio_station.dart';
import 'preferences_service.dart';

class AlarmService {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static const _notifId = 77;
  static const _channelId = 'alarm';
  static const _channelName = 'Despertador';

  static String? pendingStationId;
  static void Function(String stationId)? onAlarmTriggered;

  static Future<void> initialize() async {
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(
      const InitializationSettings(android: android, iOS: darwin, macOS: darwin),
      onDidReceiveNotificationResponse: _onResponse,
    );

    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) {
      final payload = launch!.notificationResponse?.payload;
      if (payload != null && payload.isNotEmpty) {
        pendingStationId = payload;
      }
    }
  }

  static void _onResponse(NotificationResponse r) {
    final id = r.payload;
    if (id == null || id.isEmpty) return;
    if (onAlarmTriggered != null) {
      onAlarmTriggered!(id);
    } else {
      pendingStationId = id;
    }
  }

  static Future<void> schedule(
    TimeOfDay time,
    RadioStation station,
    PreferencesService prefs,
  ) async {
    await _requestPermissions();

    final now = DateTime.now();
    var dt = DateTime(now.year, now.month, now.day, time.hour, time.minute);
    if (!dt.isAfter(now)) dt = dt.add(const Duration(days: 1));

    const androidDetails = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: 'Alarme para tocar rádio',
      importance: Importance.max,
      priority: Priority.high,
      fullScreenIntent: true,
      category: AndroidNotificationCategory.alarm,
      playSound: true,
    );
    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentSound: true,
    );

    await _plugin.zonedSchedule(
      _notifId,
      '⏰ ${station.name}',
      'Toque para começar a ouvir',
      tz.TZDateTime.from(dt, tz.local),
      const NotificationDetails(android: androidDetails, iOS: iosDetails),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      matchDateTimeComponents: DateTimeComponents.time,
      payload: station.id,
    );

    await prefs.setAlarmConfig(time.hour, time.minute, station.id);
  }

  static Future<void> cancel(PreferencesService prefs) async {
    await _plugin.cancel(_notifId);
    await prefs.clearAlarmConfig();
  }

  static Future<void> _requestPermissions() async {
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await android?.requestNotificationsPermission();
    await android?.requestExactAlarmsPermission();

    final ios = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    await ios?.requestPermissions(alert: true, badge: false, sound: true);

    final macos = _plugin.resolvePlatformSpecificImplementation<
        MacOSFlutterLocalNotificationsPlugin>();
    await macos?.requestPermissions(alert: true, badge: false, sound: true);
  }
}
