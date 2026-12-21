import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../models/camera.dart';
import '../services/camera_store.dart';
import '../widgets/lens_view.dart';
import 'live_view_screen.dart';

/// Grade 2x2 ao vivo: até 4 visões (câmera x lente) simultâneas.
class GridScreen extends StatefulWidget {
  const GridScreen({super.key, required this.store});

  final CameraStore store;

  @override
  State<GridScreen> createState() => _GridScreenState();
}

class _GridSlot {
  _GridSlot({required this.camera, required this.lens});

  final CameraConfig camera;
  final int lens;
  final Player player = Player();
  late final VideoController controller = VideoController(player);
}

class _GridScreenState extends State<GridScreen> {
  static const _maxTiles = 4;

  final List<_GridSlot> _slots = [];

  /// No computador usamos o stream principal (HD); no celular, o leve.
  bool _hd = Platform.isWindows;

  @override
  void initState() {
    super.initState();
    for (final camera in widget.store.cameras) {
      final lenses = camera.lenses.clamp(1, 2);
      for (var lens = 0; lens < lenses && _slots.length < _maxTiles; lens++) {
        _slots.add(_GridSlot(camera: camera, lens: lens));
      }
    }
    for (final slot in _slots) {
      unawaited(_open(slot));
    }
  }

  Future<void> _open(_GridSlot slot) async {
    final platform = slot.player.platform;
    if (platform is NativePlayer) {
      await platform.setProperty('rtsp-transport', 'tcp');
    }
    await slot.player.setVolume(0);
    await slot.player.open(
      Media(slot.camera.rtspUrl(main: _hd)),
      play: true,
    );
  }

  Future<void> _toggleQuality() async {
    setState(() => _hd = !_hd);
    await _reconnectAll();
  }

  Future<void> _reconnectAll() async {
    for (final slot in _slots) {
      await _open(slot);
    }
  }

  @override
  void dispose() {
    for (final slot in _slots) {
      slot.player.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Grade'),
        actions: [
          IconButton(
            tooltip: _hd ? 'Qualidade HD (toque para SD)' : 'Qualidade SD (toque para HD)',
            icon: Icon(
              Icons.high_quality,
              color: _hd ? Theme.of(context).colorScheme.primary : null,
            ),
            onPressed: _toggleQuality,
          ),
          IconButton(
            tooltip: 'Reconectar',
            icon: const Icon(Icons.refresh),
            onPressed: _reconnectAll,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          children: [
            Expanded(
              child: Row(
                children: [
                  Expanded(child: _tile(0)),
                  const SizedBox(width: 10),
                  Expanded(child: _tile(1)),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: Row(
                children: [
                  Expanded(child: _tile(2)),
                  const SizedBox(width: 10),
                  Expanded(child: _tile(3)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tile(int index) {
    if (index >= _slots.length) return _emptyTile();
    final slot = _slots[index];
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: GestureDetector(
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => LiveViewScreen(
                camera: slot.camera,
                initialLens: slot.lens,
              ),
            ),
          );
        },
        child: Container(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              LensView(
                controller: slot.controller,
                lens: slot.lens,
                lenses: slot.camera.lenses.clamp(1, 2),
              ),
              Positioned(
                top: 8,
                left: 8,
                child: _label(
                  '${slot.camera.name} · Lente ${slot.lens + 1}',
                ),
              ),
              const Positioned(
                bottom: 8,
                right: 8,
                child: Icon(Icons.fullscreen, size: 18, color: Colors.white70),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _emptyTile() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF121618),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF23292D)),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.videocam_off_outlined,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 6),
            Text(
              'Sem câmera',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _label(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
