import 'dart:io';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../services/camera_share.dart';
import '../services/camera_store.dart';

/// Gera um QR Code com as câmeras configuradas e importa em outros aparelhos.
class ShareScreen extends StatefulWidget {
  const ShareScreen({super.key, required this.store});

  final CameraStore store;

  @override
  State<ShareScreen> createState() => _ShareScreenState();
}

class _ShareScreenState extends State<ShareScreen> {
  final TextEditingController _paste = TextEditingController();

  @override
  void dispose() {
    _paste.dispose();
    super.dispose();
  }

  Future<void> _import(String raw) async {
    try {
      final cameras = CameraShare.decode(raw);
      if (cameras.isEmpty) {
        _snack('Nenhuma câmera no código.');
        return;
      }
      for (final camera in cameras) {
        final index =
            widget.store.cameras.indexWhere((c) => c.id == camera.id);
        if (index >= 0) {
          await widget.store.update(camera);
        } else {
          await widget.store.add(camera);
        }
      }
      _snack('${cameras.length} câmera(s) importada(s).');
      if (mounted) setState(() {});
    } on FormatException catch (e) {
      _snack(e.message);
    } catch (_) {
      _snack('Código inválido.');
    }
  }

  Future<void> _scan() async {
    final raw = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const _ScanScreen()),
    );
    if (raw != null) await _import(raw);
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final cameras = widget.store.cameras;
    final encoded = CameraShare.encode(cameras);
    return Scaffold(
      appBar: AppBar(title: const Text('Compartilhar câmeras')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (cameras.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'Cadastre ao menos uma câmera para gerar o QR Code.',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ),
                )
              else
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        Text(
                          'Escaneie no outro celular',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: QrImageView(
                            data: encoded,
                            size: 260,
                            backgroundColor: Colors.white,
                            errorStateBuilder: (context, error) => SizedBox(
                              width: 260,
                              height: 260,
                              child: Center(
                                child: Text(
                                  'Muitas câmeras para um único QR Code.\n'
                                  'Use o código de texto abaixo.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: Colors.black87),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            TextButton.icon(
                              icon: const Icon(Icons.copy, size: 18),
                              label: const Text('Copiar código'),
                              onPressed: () async {
                                await Clipboard.setData(
                                  ClipboardData(text: encoded),
                                );
                                _snack('Código copiado.');
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.amber.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded,
                        color: Colors.amber, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'O QR Code contém IP, usuário e senha das câmeras. '
                        'Não compartilhe fora dos seus aparelhos.',
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('Ler QR Code'),
                onPressed: Platform.isAndroid ? _scan : null,
              ),
              if (!Platform.isAndroid)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'A leitura pela câmera está disponível apenas no Android. '
                    'No computador, cole o código abaixo.',
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              const SizedBox(height: 16),
              TextField(
                controller: _paste,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Colar código de outro aparelho',
                  hintText: 'CAMVIEW1:...',
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                icon: const Icon(Icons.download),
                label: const Text('Importar câmeras'),
                onPressed: () => _import(_paste.text),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScanScreen extends StatefulWidget {
  const _ScanScreen();

  @override
  State<_ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<_ScanScreen> {
  bool _handled = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: const Text('Ler QR Code')),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            onDetect: (capture) {
              if (_handled || capture.barcodes.isEmpty) return;
              final raw = capture.barcodes.first.rawValue;
              if (raw == null) return;
              _handled = true;
              Navigator.of(context).pop(raw);
            },
          ),
          IgnorePointer(
            child: Center(
              child: Container(
                width: 260,
                height: 260,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white70, width: 2),
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ),
          const Positioned(
            left: 0,
            right: 0,
            bottom: 40,
            child: Text(
              'Aponte para o QR Code do outro celular',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}
