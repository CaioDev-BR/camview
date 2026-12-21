import 'package:camview/app.dart';
import 'package:camview/services/camera_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('mostra o estado vazio quando não há câmeras', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = CameraStore();
    await store.load();

    await tester.pumpWidget(CamViewApp(store: store));

    expect(find.text('Nenhuma câmera configurada'), findsOneWidget);
    expect(find.text('Adicionar câmera'), findsOneWidget);
  });
}
