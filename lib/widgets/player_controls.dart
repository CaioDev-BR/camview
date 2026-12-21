import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

/// Controles de reprodução para gravações: avançar/voltar, velocidade e
/// marcadores de eventos (ex.: detecção de movimento) na linha do tempo.
class PlayerControls extends StatefulWidget {
  const PlayerControls({
    super.key,
    required this.player,
    this.motionAt = const [],
  });

  final Player player;

  /// Posições dentro do vídeo onde houve detecção de movimento.
  final List<Duration> motionAt;

  @override
  State<PlayerControls> createState() => _PlayerControlsState();
}

class _PlayerControlsState extends State<PlayerControls> {
  final List<StreamSubscription<Object?>> _subscriptions = [];
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playing = false;
  double _rate = 1;
  double? _dragValue;

  static const _speeds = [0.5, 1.0, 1.5, 2.0, 4.0];

  @override
  void initState() {
    super.initState();
    _position = widget.player.state.position;
    _duration = widget.player.state.duration;
    _playing = widget.player.state.playing;
    _rate = widget.player.state.rate;
    _subscriptions.addAll([
      widget.player.stream.position.listen((value) {
        if (mounted && _dragValue == null) setState(() => _position = value);
      }),
      widget.player.stream.duration.listen((value) {
        if (mounted) setState(() => _duration = value);
      }),
      widget.player.stream.playing.listen((value) {
        if (mounted) setState(() => _playing = value);
      }),
      widget.player.stream.rate.listen((value) {
        if (mounted) setState(() => _rate = value);
      }),
    ]);
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    super.dispose();
  }

  Future<void> _skip(int seconds) async {
    var target = _position + Duration(seconds: seconds);
    if (target < Duration.zero) target = Duration.zero;
    if (_duration > Duration.zero && target > _duration) target = _duration;
    await widget.player.seek(target);
  }

  static String _format(Duration value) {
    String two(int v) => v.toString().padLeft(2, '0');
    final hours = value.inHours;
    final minutes = value.inMinutes.remainder(60);
    final seconds = value.inSeconds.remainder(60);
    return hours > 0
        ? '$hours:${two(minutes)}:${two(seconds)}'
        : '${two(minutes)}:${two(seconds)}';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final total = _duration.inMilliseconds;
    final fraction = total > 0
        ? (_position.inMilliseconds / total).clamp(0.0, 1.0)
        : 0.0;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 8,
            child: LayoutBuilder(
              builder: (context, constraints) {
                return Stack(
                  children: [
                    for (final marker in widget.motionAt)
                      if (total > 0)
                        Positioned(
                          left: (constraints.maxWidth *
                                  (marker.inMilliseconds / total))
                              .clamp(0.0, constraints.maxWidth - 3),
                          top: 0,
                          child: Tooltip(
                            message:
                                'Movimento em ${_format(marker)}',
                            child: Container(
                              width: 3,
                              height: 8,
                              decoration: BoxDecoration(
                                color: Colors.redAccent,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                        ),
                  ],
                );
              },
            ),
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 5,
              activeTrackColor: scheme.primary,
              inactiveTrackColor: Colors.white24,
              thumbColor: scheme.primary,
              thumbShape:
                  const RoundSliderThumbShape(enabledThumbRadius: 8),
              overlayShape:
                  const RoundSliderOverlayShape(overlayRadius: 16),
            ),
            child: Slider(
              value: _dragValue ?? fraction,
              onChanged: total > 0
                  ? (value) => setState(() => _dragValue = value)
                  : null,
              onChangeEnd: total > 0
                  ? (value) {
                      widget.player.seek(
                        Duration(milliseconds: (value * total).round()),
                      );
                      setState(() => _dragValue = null);
                    }
                  : null,
            ),
          ),
          Row(
            children: [
              IconButton(
                tooltip: 'Voltar 10s',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.replay_10, size: 22),
                onPressed: () => _skip(-10),
              ),
              IconButton(
                tooltip: _playing ? 'Pausar' : 'Reproduzir',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  _playing
                      ? Icons.pause_circle_filled
                      : Icons.play_circle_filled,
                  size: 32,
                  color: scheme.primary,
                ),
                onPressed: () => widget.player.playOrPause(),
              ),
              IconButton(
                tooltip: 'Avançar 10s',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.forward_10, size: 22),
                onPressed: () => _skip(10),
              ),
              const SizedBox(width: 6),
              Text(
                '${_format(_position)} / ${_format(_duration)}',
                style: const TextStyle(fontSize: 11),
              ),
              const Spacer(),
              PopupMenuButton<double>(
                tooltip: 'Velocidade',
                initialValue: _rate,
                onSelected: (value) => widget.player.setRate(value),
                itemBuilder: (_) => [
                  for (final speed in _speeds)
                    PopupMenuItem(
                      value: speed,
                      child: Text('${speed}x'),
                    ),
                ],
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: Text(
                    '${_rate}x',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
