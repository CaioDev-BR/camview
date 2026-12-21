import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'app.dart';
import 'services/app_settings.dart';
import 'services/camera_preview.dart';
import 'services/camera_store.dart';
import 'services/log_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  final store = CameraStore();
  await store.load();
  await AppSettings.instance.load();
  await CameraPreview.instance.init();
  await LogService.instance.init();
  runApp(CamViewApp(store: store));
}
