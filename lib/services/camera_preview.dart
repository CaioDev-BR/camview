import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

/// Guarda o último frame visto de cada câmera para servir de preview
/// na lista de câmeras.
class CameraPreview extends ChangeNotifier {
  CameraPreview._();

  static final CameraPreview instance = CameraPreview._();

  Directory? _dir;

  Future<void> init() async {
    final docs = await getApplicationDocumentsDirectory();
    _dir = Directory(
      '${docs.path}${Platform.pathSeparator}CamView'
      '${Platform.pathSeparator}previews',
    );
    await _dir!.create(recursive: true);
  }

  File? fileFor(String cameraId) {
    final dir = _dir;
    if (dir == null) return null;
    final file =
        File('${dir.path}${Platform.pathSeparator}$cameraId.jpg');
    return file.existsSync() ? file : null;
  }

  /// Captura o frame atual do player e salva como preview da câmera.
  Future<void> capture(Player player, String cameraId) async {
    try {
      final bytes = await player.screenshot(format: 'image/jpeg');
      if (bytes != null) await save(cameraId, bytes);
    } catch (_) {
      // Player pode ter sido fechado; o preview antigo permanece.
    }
  }

  Future<void> save(String cameraId, List<int> bytes) async {
    final dir = _dir;
    if (dir == null) return;
    await File('${dir.path}${Platform.pathSeparator}$cameraId.jpg')
        .writeAsBytes(bytes);
    notifyListeners();
  }

  Future<void> remove(String cameraId) async {
    final file = fileFor(cameraId);
    if (file == null) return;
    await file.delete();
    notifyListeners();
  }
}
