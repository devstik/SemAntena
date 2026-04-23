import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';

class WidgetService {
  static const _appGroupId = 'br.com.semantena.app';
  static const _androidWidgetName = 'RadioWidget';

  static bool get _supported => defaultTargetPlatform == TargetPlatform.android;

  static Future<void> init() async {
    if (!_supported) return;
    try {
      await HomeWidget.setAppGroupId(_appGroupId);
    } on MissingPluginException {
      // plugin não disponível nesta plataforma
    } catch (_) {}
  }

  static Future<void> update({
    required String stationName,
    required String genre,
    required bool isPlaying,
  }) async {
    if (!_supported) return;
    try {
      await HomeWidget.saveWidgetData<String>('station_name', stationName);
      await HomeWidget.saveWidgetData<String>('genre', genre);
      await HomeWidget.saveWidgetData<bool>('is_playing', isPlaying);
      await HomeWidget.updateWidget(androidName: _androidWidgetName);
    } on MissingPluginException {
      // widget não instalado ainda — sem efeito
    } catch (_) {}
  }

  static Future<void> clear() async {
    if (!_supported) return;
    try {
      await HomeWidget.saveWidgetData<String>('station_name', 'SemAntena');
      await HomeWidget.saveWidgetData<String>('genre', 'Toque para ouvir');
      await HomeWidget.saveWidgetData<bool>('is_playing', false);
      await HomeWidget.updateWidget(androidName: _androidWidgetName);
    } on MissingPluginException {
      // sem efeito
    } catch (_) {}
  }
}
