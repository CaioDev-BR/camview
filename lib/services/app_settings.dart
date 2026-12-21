import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Preferências do app persistidas em JSON no SharedPreferences.
class AppSettings extends ChangeNotifier {
  AppSettings._();

  static final AppSettings instance = AppSettings._();

  static const _key = 'settings_v1';
  Map<String, Object?> _values = {};

  bool get autoConnect => _bool('autoConnect', true);

  bool get gridHd => _bool('gridHd', Platform.isWindows);

  bool get startWithWindows => _bool('startWithWindows', false);

  int get gridLayout => (_values['gridLayout'] as num?)?.toInt() ?? 4;

  /// Enquanto verdadeiro, o Monitor escolhe o layout conforme a quantidade
  /// de câmeras visíveis (2 câmeras = 2x1 etc).
  bool get gridLayoutAuto => _bool('gridLayoutAuto', true);

  List<String> get gridCameraIds =>
      (_values['gridCameraIds'] as List?)?.cast<String>() ?? const [];

  bool _bool(String key, bool fallback) =>
      _values[key] as bool? ?? fallback;

  /// Preset usado como "posição inicial" de cada câmera.
  int homePreset(String cameraId) =>
      (_values['homePreset_$cameraId'] as num?)?.toInt() ?? 1;

  /// Segundos sem comandos PTZ até a câmera voltar ao início (0 = desligado).
  int autoReturnSeconds(String cameraId) =>
      (_values['autoReturn_$cameraId'] as num?)?.toInt() ?? 300;

  /// Token do GitHub usado para consultar as releases do repositório.
  String get githubToken => _values['githubToken'] as String? ?? '';

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return;
    try {
      _values = (jsonDecode(raw) as Map).cast<String, Object?>();
    } catch (_) {
      _values = {};
    }
    notifyListeners();
  }

  Future<void> setValue(String key, Object? value) async {
    _values[key] = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(_values));
    if (key == 'startWithWindows') {
      await _applyStartup(value == true);
    }
  }

  /// Registra/remove o app na inicialização do Windows (chave Run do usuário).
  Future<void> _applyStartup(bool enabled) async {
    if (!Platform.isWindows) return;
    const runKey =
        r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
    if (enabled) {
      await Process.run('reg', [
        'add',
        runKey,
        '/v',
        'CamView',
        '/t',
        'REG_SZ',
        '/d',
        '"${Platform.resolvedExecutable}"',
        '/f',
      ]);
    } else {
      await Process.run(
        'reg',
        ['delete', runKey, '/v', 'CamView', '/f'],
      );
    }
  }
}
