import 'package:material_ui/material_ui.dart';

import '../services/app_settings.dart';

/// Configuração da âncora (ponto fixo) e do retorno automático de uma câmera.
///
/// A câmera volta para o preset âncora após ficar um tempo sem comandar o
/// PTZ e sem eventos de detecção em andamento.
class AnchorSettings extends StatefulWidget {
  const AnchorSettings({
    super.key,
    required this.cameraId,
    required this.onGoto,
    required this.onSet,
  });

  final String cameraId;
  final Future<void> Function(int preset) onGoto;
  final Future<void> Function(int preset) onSet;

  @override
  State<AnchorSettings> createState() => _AnchorSettingsState();
}

class _AnchorSettingsState extends State<AnchorSettings> {
  late int _preset;
  late int _seconds;

  @override
  void initState() {
    super.initState();
    _preset = AppSettings.instance.homePreset(widget.cameraId);
    _seconds = AppSettings.instance.autoReturnSeconds(widget.cameraId);
  }

  Future<void> _savePreset(int value) async {
    setState(() => _preset = value);
    await AppSettings.instance
        .setValue('homePreset_${widget.cameraId}', value);
  }

  Future<void> _saveSeconds(int value) async {
    setState(() => _seconds = value);
    await AppSettings.instance
        .setValue('autoReturn_${widget.cameraId}', value);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<int>(
          initialValue: _preset,
          decoration: const InputDecoration(labelText: 'Preset da âncora'),
          items: [
            for (var i = 1; i <= 8; i++)
              DropdownMenuItem(value: i, child: Text('Preset $i')),
          ],
          onChanged: (value) {
            if (value != null) _savePreset(value);
          },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          initialValue: _seconds,
          decoration: const InputDecoration(
            labelText: 'Voltar à âncora após',
          ),
          items: const [
            DropdownMenuItem(value: 0, child: Text('Desligado')),
            DropdownMenuItem(value: 30, child: Text('30 segundos')),
            DropdownMenuItem(value: 60, child: Text('1 minuto')),
            DropdownMenuItem(value: 300, child: Text('5 minutos')),
            DropdownMenuItem(value: 600, child: Text('10 minutos')),
            DropdownMenuItem(value: 1800, child: Text('30 minutos')),
          ],
          onChanged: (value) {
            if (value != null) _saveSeconds(value);
          },
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.place_outlined, size: 18),
                label: const Text('Gerar âncora'),
                onPressed: () => widget.onSet(_preset),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                icon: const Icon(Icons.my_location, size: 18),
                label: const Text('Ir para âncora'),
                onPressed: () => widget.onGoto(_preset),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'A âncora guarda a posição atual da câmera. Ela volta sozinha '
          'para lá após o tempo escolhido, sem comandos PTZ e sem '
          'detecção em andamento.',
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
