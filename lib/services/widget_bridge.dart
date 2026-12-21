import 'dart:io';

import 'package:home_widget/home_widget.dart';

import '../models/camera.dart';
import 'camera_preview.dart';

/// Ponte com o widget da tela inicial do Android.
class WidgetBridge {
  static const _androidWidget = 'CamViewWidgetProvider';

  static bool get _supported => Platform.isAndroid;

  /// Envia as 4 primeiras câmeras (nome, id e último frame) ao widget.
  static Future<void> update(List<CameraConfig> cameras) async {
    if (!_supported) return;
    try {
      for (var i = 0; i < 4; i++) {
        if (i < cameras.length) {
          final camera = cameras[i];
          final image = CameraPreview.instance.fileFor(camera.id);
          await HomeWidget.saveWidgetData<String>(
              'camera_${i}_name', camera.name);
          await HomeWidget.saveWidgetData<String>('camera_${i}_id', camera.id);
          await HomeWidget.saveWidgetData<String>(
              'camera_${i}_image', image?.path ?? '');
        } else {
          await HomeWidget.saveWidgetData<String>('camera_${i}_name', '');
          await HomeWidget.saveWidgetData<String>('camera_${i}_id', '');
          await HomeWidget.saveWidgetData<String>('camera_${i}_image', '');
        }
      }
      await HomeWidget.updateWidget(androidName: _androidWidget);
    } catch (_) {
      // Widget indisponível (ex.: rodando fora do Android): ignora.
    }
  }

  /// Câmeras abertas pelo widget (inclusive o toque que iniciou o app).
  static Stream<String> cameraLaunches() {
    if (!_supported) return const Stream.empty();
    return HomeWidget.launches<String>((uri) {
      if (uri.scheme != 'camview' || uri.host != 'camera') return null;
      if (uri.pathSegments.isEmpty) return null;
      return uri.pathSegments.first;
    });
  }
}
