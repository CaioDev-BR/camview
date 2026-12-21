import 'package:camview/models/camera.dart';
import 'package:camview/services/camera_share.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CameraShare', () {
    final cameras = [
      CameraConfig(
        id: 'a',
        name: 'Garagem',
        host: '192.168.1.28',
        username: 'u',
        password: 'p',
        lenses: 2,
      ),
      CameraConfig(
        id: 'b',
        name: 'Fora',
        host: '192.168.1.151',
        username: 'u2',
        password: 'p2',
      ),
    ];

    test('faz round-trip das câmeras', () {
      final decoded = CameraShare.decode(CameraShare.encode(cameras));
      expect(decoded, hasLength(2));
      expect(decoded.first.name, 'Garagem');
      expect(decoded.first.lenses, 2);
      expect(decoded.last.host, '192.168.1.151');
      expect(decoded.last.password, 'p2');
    });

    test('rejeita código que não é do CamView', () {
      expect(() => CameraShare.decode('OUTRA COISA'), throwsFormatException);
    });

    test('rejeita JSON inválido', () {
      expect(
        () => CameraShare.decode('CAMVIEW1:{nao é json'),
        throwsFormatException,
      );
    });
  });
}
