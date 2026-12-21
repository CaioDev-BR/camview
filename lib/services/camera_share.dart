import 'dart:convert';

import '../models/camera.dart';

/// Serializa as câmeras em um texto que pode virar QR Code.
///
/// Formato: `CAMVIEW1:` + JSON da lista de câmeras.
class CameraShare {
  static const _prefix = 'CAMVIEW1:';

  static String encode(List<CameraConfig> cameras) =>
      _prefix + jsonEncode(cameras.map((camera) => camera.toJson()).toList());

  static List<CameraConfig> decode(String raw) {
    final text = raw.trim();
    if (!text.startsWith(_prefix)) {
      throw const FormatException('Este QR Code não é do CamView.');
    }
    final json = jsonDecode(text.substring(_prefix.length));
    if (json is! List) {
      throw const FormatException('Conteúdo do QR Code inválido.');
    }
    return json
        .whereType<Map<String, dynamic>>()
        .map(CameraConfig.fromJson)
        .toList();
  }
}
