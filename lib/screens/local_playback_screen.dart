import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../widgets/player_controls.dart';

/// Reproduz um arquivo baixado do cartão SD da câmera.
class LocalPlaybackScreen extends StatefulWidget {
  const LocalPlaybackScreen({
    super.key,
    required this.file,
    required this.title,
    this.motionAt = const [],
  });

  final File file;
  final String title;

  /// Momentos de detecção de movimento marcados na linha do tempo.
  final List<Duration> motionAt;

  @override
  State<LocalPlaybackScreen> createState() => _LocalPlaybackScreenState();
}

class _LocalPlaybackScreenState extends State<LocalPlaybackScreen> {
  late final Player _player;
  late final VideoController _controller;

  @override
  void initState() {
    super.initState();
    _player = Player();
    _controller = VideoController(_player);
    unawaited(
      _player.open(Media(widget.file.path), play: true),
    );
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          if (Platform.isWindows)
            IconButton(
              tooltip: 'Mostrar na pasta',
              icon: const Icon(Icons.folder_open),
              onPressed: () {
                Process.run('explorer', [widget.file.parent.path]);
              },
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Video(controller: _controller, controls: NoVideoControls),
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: PlayerControls(
              player: _player,
              motionAt: widget.motionAt,
            ),
          ),
        ],
      ),
    );
  }
}
