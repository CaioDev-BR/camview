import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../services/app_settings.dart';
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
