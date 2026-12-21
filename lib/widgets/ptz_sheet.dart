import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/camera.dart';
import '../services/app_settings.dart';
import '../services/dvrip_client.dart';
import 'ptz_pad.dart';

/// Abre o painel de PTZ individual de uma câmera.
Future<void> showPtzSheet(BuildContext context, CameraConfig camera) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF121618),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (_) => PtzSheet(camera: camera),
  );
}

class PtzSheet extends StatefulWidget {
  const PtzSheet({super.key, required this.camera});

  final CameraConfig camera;

  @override
  State<PtzSheet> createState() => _PtzSheetState();
}

class _PtzSheetState extends State<PtzSheet> {
  DvripClient? _client;
  bool _online = false;
  late int _homePreset;

  @override
  void initState() {
    super.initState();
    _homePreset = AppSettings.instance.homePreset(widget.camera.id);
    unawaited(_connect());
  }

  @override
  void dispose() {
    _client?.close();
    super.dispose();
  }

  Future<void> _connect() async {
    final camera = widget.camera;
    final client = DvripClient(
      host: camera.host,
      port: camera.dvripPort,
      username: camera.username,
      password: camera.password,
    );
    _client = client;
    try {
      final ok = await client.login();
      if (!mounted) return;
      if (ok) setState(() => _online = true);
    } catch (_) {
      if (mounted) setState(() => _online = false);
    }
  }

  Future<void> _command(String command, bool start) async {
    final client = _client;
    if (client == null || !_online) return;
    await client.ptz(command, preset: start ? 65535 : -1);
  }

  Future<void> _goHome() async {
    final client = _client;
    if (client == null || !_online) return;
    await client.ptz('GotoPreset', preset: _homePreset);
  }

  Future<void> _setHome() async {
    final client = _client;
    if (client == null || !_online) return;
    final ok = await client.ptz('SetPreset', preset: _homePreset);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok
            ? 'Posição atual salva como início (preset $_homePreset)'
            : 'Não foi possível definir a posição'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text('PTZ · ${widget.camera.name}',
                    style: Theme.of(context).textTheme.titleSmall),
                const Spacer(),
                _statusChip(scheme),
              ],
            ),
            const SizedBox(height: 12),
            PtzPad(
              enabled: _online,
              onCommand: _command,
              onHome: _goHome,
              onSetHome: _setHome,
            ),
            const SizedBox(height: 8),
            Text(
              'Casa: voltar ao início · segurar: definir início '
              '(preset $_homePreset)',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statusChip(ColorScheme scheme) {
    final color = _online ? scheme.primary : Colors.amber;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        _online ? 'conectado' : 'conectando...',
        style: TextStyle(fontSize: 10, color: color),
      ),
    );
  }
}
