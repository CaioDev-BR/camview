import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/camera.dart';

/// Persistência simples das câmeras configuradas (JSON no SharedPreferences).
class CameraStore extends ChangeNotifier {
  static const _key = 'cameras_v1';

  final List<CameraConfig> _cameras = [];

  List<CameraConfig> get cameras => List.unmodifiable(_cameras);

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return;
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      _cameras
        ..clear()
        ..addAll(list.map((e) => CameraConfig.fromJson(e as Map<String, dynamic>)));
    } catch (_) {
      // Configuração corrompida: começa vazio em vez de travar o app.
    }
    notifyListeners();
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode(_cameras.map((c) => c.toJson()).toList()),
    );
    notifyListeners();
  }

  Future<void> add(CameraConfig camera) async {
    _cameras.add(camera);
    await _persist();
  }

  Future<void> update(CameraConfig camera) async {
    final i = _cameras.indexWhere((c) => c.id == camera.id);
    if (i < 0) return;
    _cameras[i] = camera;
    await _persist();
  }

  Future<void> remove(String id) async {
    _cameras.removeWhere((c) => c.id == id);
    await _persist();
  }
}
