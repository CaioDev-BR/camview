import 'package:material_ui/material_ui.dart';

/// Direcional PTZ: pressionar inicia o movimento, soltar para.
class PtzPad extends StatelessWidget {
  const PtzPad({
    super.key,
    required this.enabled,
    required this.onCommand,
    this.onHome,
    this.onSetHome,
  });

  final bool enabled;
  final void Function(String command, bool start) onCommand;
  final VoidCallback? onHome;
  final VoidCallback? onSetHome;

  static const _size = 52.0;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _row([
          _button(Icons.north_west, 'DirectionLeftUp'),
          _button(Icons.north, 'DirectionUp'),
          _button(Icons.north_east, 'DirectionRightUp'),
        ]),
        const SizedBox(height: 6),
        _row([
          _button(Icons.west, 'DirectionLeft'),
          _home(context),
          _button(Icons.east, 'DirectionRight'),
        ]),
        const SizedBox(height: 6),
        _row([
          _button(Icons.south_west, 'DirectionLeftDown'),
          _button(Icons.south, 'DirectionDown'),
          _button(Icons.south_east, 'DirectionRightDown'),
        ]),
        const SizedBox(height: 10),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _button(Icons.zoom_out, 'ZoomWide', round: true),
            const SizedBox(width: 6),
            _button(Icons.zoom_in, 'ZoomTile', round: true),
          ],
        ),
      ],
    );
  }

  Widget _row(List<Widget> children) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          children[i],
        ],
      ],
    );
  }

  Widget _home(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: enabled ? onHome : null,
      onLongPress: enabled ? onSetHome : null,
      child: Tooltip(
        message: 'Voltar à posição inicial\n(segure para definir a posição atual)',
        child: Container(
          width: _size,
          height: _size,
          decoration: BoxDecoration(
            color: scheme.primary.withValues(alpha: enabled ? 0.14 : 0.05),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: scheme.primary.withValues(alpha: enabled ? 0.4 : 0.15),
            ),
          ),
          child: Icon(
            Icons.home_outlined,
            color: enabled ? scheme.primary : scheme.onSurfaceVariant,
            size: 22,
          ),
        ),
      ),
    );
  }

  Widget _button(IconData icon, String command, {bool round = false}) {
    return GestureDetector(
      onTapDown: enabled ? (_) => onCommand(command, true) : null,
      onTapUp: enabled ? (_) => onCommand(command, false) : null,
      onTapCancel: enabled ? () => onCommand(command, false) : null,
      child: Opacity(
        opacity: enabled ? 1 : 0.35,
        child: Container(
          width: _size,
          height: _size,
          decoration: BoxDecoration(
            color: const Color(0xFF22282C),
            shape: round ? BoxShape.circle : BoxShape.rectangle,
            borderRadius: round ? null : BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF30383D)),
          ),
          child: Icon(icon, size: 24),
        ),
      ),
    );
  }
}
