import 'package:camview/models/camera.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CameraConfig', () {
    final camera = CameraConfig(
      id: '1',
      name: 'Garagem',
      host: '192.168.1.28',
      username: 'admin',
      password: 'segredo',
      channel: 0,
    );

    test('monta a URL RTSP do stream principal no formato Xiongmai', () {
      expect(
        camera.rtspUrl(main: true),
        'rtsp://192.168.1.28:554/user=admin_password=segredo'
        '_channel=0_stream=0.sdp?real_stream',
      );
    });

    test('monta a URL RTSP do stream secundário', () {
      expect(
        camera.rtspUrl(main: false),
        'rtsp://192.168.1.28:554/user=admin_password=segredo'
        '_channel=0_stream=1.sdp?real_stream',
      );
    });

    test('sobrevive ao round-trip de JSON', () {
      final restored = CameraConfig.fromJson(camera.toJson());
      expect(restored.name, camera.name);
      expect(restored.host, camera.host);
      expect(restored.password, camera.password);
      expect(restored.rtspPort, 554);
      expect(restored.dvripPort, 34567);
    });
  });
}
