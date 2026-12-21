import 'package:material_ui/material_ui.dart';

import '../models/camera.dart';
import '../services/camera_store.dart';
import 'camera_form_screen.dart';
import 'sd_card_screen.dart';

/// Aba do cartão SD no menu principal, com alternância entre as câmeras.
class SdHubScreen extends StatefulWidget {
  const SdHubScreen({super.key, required this.store});

  final CameraStore store;

  @override
  State<SdHubScreen> createState() => _SdHubScreenState();
}

class _SdHubScreenState extends State<SdHubScreen> {
  String? _cameraId;

  CameraConfig _cameraFor(List<CameraConfig> cameras) {
    for (final camera in cameras) {
      if (camera.id == _cameraId) return camera;
    }
    return cameras.first;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Cartão SD')),
      body: ListenableBuilder(
        listenable: widget.store,
        builder: (context, _) {
          final cameras = widget.store.cameras;
          if (cameras.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.sd_card_outlined,
                      size: 56, color: scheme.onSurfaceVariant),
                  const SizedBox(height: 12),
                  const Text('Nenhuma câmera cadastrada'),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('Adicionar câmera'),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            CameraFormScreen(store: widget.store),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }
          final camera = _cameraFor(cameras);
          return Column(
            children: [
              SizedBox(
                width: double.infinity,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                  child: Row(
                    children: [
                      for (final item in cameras) ...[
                        ChoiceChip(
                          avatar: const Icon(Icons.videocam_outlined, size: 16),
                          label: Text(item.name),
                          selected: item.id == camera.id,
                          onSelected: (_) =>
                              setState(() => _cameraId = item.id),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
              ),
              Expanded(
                child: SdCardScreen(
                  key: ValueKey(camera.id),
                  camera: camera,
                  embedded: true,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
