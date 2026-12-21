import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../services/app_settings.dart';
import '../services/update_service.dart';
import 'log_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Configurações')),
      body: ListenableBuilder(
        listenable: AppSettings.instance,
        builder: (context, _) {
          final settings = AppSettings.instance;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  _section(context, 'Reprodução'),
                  SwitchListTile(
                    title: const Text('Grade em HD por padrão'),
                    subtitle: const Text(
                        'No celular, desligado usa o stream leve das câmeras'),
                    value: settings.gridHd,
                    onChanged: (v) => settings.setValue('gridHd', v),
                  ),
                  SwitchListTile(
                    title: const Text('Conectar câmeras ao abrir o app'),
                    subtitle: const Text(
                        'Se desligado, os quadros só conectam quando tocados'),
                    value: settings.autoConnect,
                    onChanged: (v) => settings.setValue('autoConnect', v),
                  ),
                  const Divider(),
                  _section(context, 'Inicialização'),
                  if (Platform.isWindows)
                    SwitchListTile(
                      title: const Text('Iniciar com o Windows'),
                      subtitle:
                          const Text('Abre o CamView ao entrar no sistema'),
                      value: settings.startWithWindows,
                      onChanged: (v) =>
                          settings.setValue('startWithWindows', v),
                    )
                  else
                    const ListTile(
                      leading: Icon(Icons.info_outline),
                      title: Text('Iniciar com o sistema'),
                      subtitle: Text('Disponível apenas na versão Windows'),
                    ),
                  const Divider(),
                  _section(context, 'Atualizações'),
                  if (Platform.isAndroid)
                    const UpdateSection()
                  else
                    const ListTile(
                      leading: Icon(Icons.info_outline),
                      title: Text('Atualização pelo app'),
                      subtitle: Text('Disponível apenas na versão Android'),
                    ),
                  const Divider(),
                  _section(context, 'Arquivos'),
                  FutureBuilder<Directory>(
                    future: getApplicationDocumentsDirectory(),
                    builder: (context, snapshot) {
                      final dir = snapshot.data;
                      if (dir == null) {
                        return const ListTile(title: Text('Carregando...'));
                      }
                      return Column(
                        children: [
                          ListTile(
                            leading: const Icon(Icons.folder_outlined),
                            title: const Text('Pasta de dados do CamView'),
                            subtitle: Text(
                              '${dir.path}${Platform.pathSeparator}CamView',
                              style: const TextStyle(fontSize: 12),
                            ),
                            trailing: Platform.isWindows
                                ? IconButton(
                                    tooltip: 'Abrir pasta',
                                    icon: const Icon(Icons.folder_open),
                                    onPressed: () => Process.run(
                                      'explorer',
                                      [
                                        '${dir.path}'
                                            '${Platform.pathSeparator}CamView'
                                      ],
                                    ),
                                  )
                                : null,
                          ),
                          const ListTile(
                            leading: Icon(Icons.info_outline),
                            title: Text(
                              'Fotos, gravações e arquivos do cartão SD '
                              'são salvos nessa pasta.',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const Divider(),
                  _section(context, 'Eventos'),
                  ListTile(
                    leading: const Icon(Icons.receipt_long_outlined),
                    title: const Text('Registro de eventos'),
                    subtitle: const Text('Alarmes, erros e downloads'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const LogScreen()),
                    ),
                  ),
                  const Divider(),
                  _section(context, 'Sobre'),
                  ListTile(
                    leading: Icon(Icons.videocam, color: scheme.primary),
                    title: const Text('CamView'),
                    subtitle: const Text(
                        'Acesso direto a câmeras iCSee/Xiongmai · uso pessoal'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _section(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
      child: Text(
        title.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              letterSpacing: 1.2,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

class UpdateSection extends StatefulWidget {
  const UpdateSection({super.key});

  @override
  State<UpdateSection> createState() => _UpdateSectionState();
}

class _UpdateSectionState extends State<UpdateSection> {
  late final TextEditingController _token =
      TextEditingController(text: AppSettings.instance.githubToken);
  bool _checking = false;
  bool _downloading = false;
  int _received = 0;
  int _total = 0;
  UpdateInfo? _info;
  String? _message;
  String? _error;

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final token = _token.text.trim();
    await AppSettings.instance.setValue('githubToken', token);
    setState(() {
      _checking = true;
      _error = null;
      _message = null;
      _info = null;
    });
    try {
      final info = await UpdateService.check(token: token);
      if (!mounted) return;
      setState(() {
        _info = info;
        _message =
            info == null ? 'Você já está na versão mais recente.' : null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _downloadAndInstall() async {
    final info = _info;
    if (info == null) return;
    setState(() {
      _downloading = true;
      _error = null;
      _received = 0;
      _total = 0;
    });
    try {
      final file = await UpdateService.download(
        info,
        token: _token.text.trim(),
        onProgress: (received, total) {
          if (mounted) {
            setState(() {
              _received = received;
              _total = total;
            });
          }
        },
      );
      await UpdateService.install(file);
      if (mounted) {
        setState(() => _message =
            'Instalador aberto. Confirme a atualização no sistema.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  static String _size(int bytes) {
    if (bytes <= 0) return '';
    const units = ['B', 'KB', 'MB', 'GB'];
    var size = bytes.toDouble();
    var unit = 0;
    while (size >= 1024 && unit < units.length - 1) {
      size /= 1024;
      unit++;
    }
    return '${size.toStringAsFixed(unit == 0 ? 0 : 1)} ${units[unit]}';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FutureBuilder<String>(
            future: UpdateService.currentVersion(),
            builder: (context, snapshot) => Text(
              'Versão instalada: ${snapshot.data ?? '...'}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _token,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Token do GitHub (opcional)',
              helperText: 'Necessário enquanto o repositório for privado',
              prefixIcon: Icon(Icons.key_outlined),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _checking || _downloading ? null : _check,
            icon: _checking
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.system_update_alt),
            label: const Text('Verificar atualizações'),
          ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_message!, style: const TextStyle(fontSize: 12)),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: TextStyle(fontSize: 12, color: scheme.error),
              ),
            ),
          if (_info != null) ...[
            const SizedBox(height: 10),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Versão ${_info!.version} disponível',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    if (_info!.notes.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        _info!.notes,
                        maxLines: 5,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11),
                      ),
                    ],
                    const SizedBox(height: 10),
                    if (_downloading) ...[
                      LinearProgressIndicator(
                        value: _total > 0 ? _received / _total : null,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${_size(_received)}'
                        '${_total > 0 ? ' de ${_size(_total)}' : ''}',
                        style: const TextStyle(fontSize: 11),
                      ),
                      const SizedBox(height: 8),
                    ],
                    FilledButton.icon(
                      onPressed: _downloading ? null : _downloadAndInstall,
                      icon: const Icon(Icons.download),
                      label: const Text('Baixar e instalar'),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            'O Android vai pedir para permitir a instalação de apps de '
            'fontes desconhecidas para o CamView.',
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
