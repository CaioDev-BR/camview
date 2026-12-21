import 'package:material_ui/material_ui.dart';

import '../models/camera.dart';
import '../services/camera_preview.dart';
import '../services/camera_store.dart';
import 'camera_form_screen.dart';
import 'grid_screen.dart';
import 'live_view_screen.dart';
import 'share_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.store});

  final CameraStore store;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Minhas câmeras'),
        actions: [
          IconButton(
            tooltip: 'Grade 2x2',
            icon: const Icon(Icons.grid_view),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => GridScreen(store: store),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Compartilhar câmeras (QR Code)',
            icon: const Icon(Icons.qr_code_2),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => ShareScreen(store: store),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Adicionar câmera',
            icon: const Icon(Icons.add),
            onPressed: () => _openForm(context),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final cameras = store.cameras;
          if (cameras.isEmpty) {
            return _EmptyState(onAdd: () => _openForm(context));
          }
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1040),
              child: GridView.builder(
                padding: const EdgeInsets.all(16),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 480,
                  mainAxisExtent: 210,
                  crossAxisSpacing: 14,
                  mainAxisSpacing: 14,
                ),
                itemCount: cameras.length,
                itemBuilder: (context, i) {
                  final camera = cameras[i];
                  return _CameraCard(
                    camera: camera,
                    onOpen: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => LiveViewScreen(camera: camera),
                      ),
                    ),
                    onEdit: () => _openForm(context, camera: camera),
                    onDelete: () => _confirmDelete(context, camera),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openForm(BuildContext context, {CameraConfig? camera}) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CameraFormScreen(store: store, camera: camera),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, CameraConfig camera) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Excluir câmera'),
        content: Text('Remover "${camera.name}" da lista?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await store.remove(camera.id);
      await CameraPreview.instance.remove(camera.id);
    }
  }
}

class _CameraCard extends StatelessWidget {
  const _CameraCard({
    required this.camera,
    required this.onOpen,
    required this.onEdit,
    required this.onDelete,
  });

  final CameraConfig camera;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xFF0E2A26), Color(0xFF11181B)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                  ),
                  ListenableBuilder(
                    listenable: CameraPreview.instance,
                    builder: (context, _) {
                      final file = CameraPreview.instance.fileFor(camera.id);
                      if (file == null) {
                        return Center(
                          child: Icon(
                            Icons.videocam_rounded,
                            size: 58,
                            color: scheme.primary.withValues(alpha: 0.30),
                          ),
                        );
                      }
                      return Image.file(
                        file,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) => Center(
                          child: Icon(
                            Icons.videocam_rounded,
                            size: 58,
                            color: scheme.primary.withValues(alpha: 0.30),
                          ),
                        ),
                      );
                    },
                  ),
                  Positioned(
                    top: 10,
                    left: 10,
                    child: _pill(context, 'LAN', Icons.lan_outlined),
                  ),
                  if (camera.lenses > 1)
                    Positioned(
                      top: 10,
                      right: 10,
                      child: _pill(
                        context,
                        '${camera.lenses} lentes',
                        Icons.camera_outlined,
                      ),
                    ),
                  Positioned(
                    bottom: 10,
                    right: 10,
                    child: Icon(
                      Icons.play_circle_fill_rounded,
                      size: 36,
                      color: scheme.primary,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          camera.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${camera.host}:${camera.rtspPort}'
                          ' · canal ${camera.channel}'
                          ' · ${camera.mainStream ? 'HD' : 'SD'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Opções',
                    onSelected: (value) {
                      if (value == 'edit') onEdit();
                      if (value == 'delete') onDelete();
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Editar')),
                      PopupMenuItem(value: 'delete', child: Text('Excluir')),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pill(BuildContext context, String text, IconData icon) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: scheme.primary),
          const SizedBox(width: 4),
          Text(
            text,
            style: TextStyle(
              fontSize: 10,
              color: scheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.08),
              shape: BoxShape.circle,
              border: Border.all(
                color: scheme.primary.withValues(alpha: 0.2),
              ),
            ),
            child: Icon(
              Icons.videocam_off_outlined,
              size: 42,
              color: scheme.primary,
            ),
          ),
          const SizedBox(height: 18),
          Text(
            'Nenhuma câmera configurada',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'Adicione a primeira câmera pelo IP dela na rede local.',
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add),
            label: const Text('Adicionar câmera'),
          ),
        ],
      ),
    );
  }
}
