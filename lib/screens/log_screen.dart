import 'package:material_ui/material_ui.dart';

import '../services/log_service.dart';

class LogScreen extends StatefulWidget {
  const LogScreen({super.key});

  @override
  State<LogScreen> createState() => _LogScreenState();
}

class _LogScreenState extends State<LogScreen> {
  LogKind? _filter;

  static const _labels = {
    LogKind.alarm: 'Alarmes',
    LogKind.error: 'Erros',
    LogKind.download: 'Downloads',
    LogKind.info: 'Info',
  };

  static IconData _icon(LogKind kind) => switch (kind) {
        LogKind.alarm => Icons.warning_amber_rounded,
        LogKind.error => Icons.error_outline,
        LogKind.download => Icons.download_outlined,
        LogKind.info => Icons.info_outline,
      };

  static Color _color(LogKind kind) => switch (kind) {
        LogKind.alarm => Colors.amber,
        LogKind.error => Colors.redAccent,
        LogKind.download => Colors.lightBlueAccent,
        LogKind.info => Colors.tealAccent,
      };

  static String _time(DateTime time) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(time.day)}/${two(time.month)} '
        '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Registro'),
        actions: [
          IconButton(
            tooltip: 'Limpar registro',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => LogService.instance.clear(),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListenableBuilder(
        listenable: LogService.instance,
        builder: (context, _) {
          final all = LogService.instance.entries;
          final entries =
              _filter == null ? all : all.where((e) => e.kind == _filter).toList();
          return Column(
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Row(
                  children: [
                    _chip('Tudo', null),
                    for (final kind in _labels.keys) ...[
                      const SizedBox(width: 6),
                      _chip(_labels[kind]!, kind),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: entries.isEmpty
                    ? Center(
                        child: Text(
                          'Nenhum evento registrado.',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                        itemCount: entries.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: 4),
                        itemBuilder: (context, i) {
                          final entry = entries[i];
                          final color = _color(entry.kind);
                          return Card(
                            margin: EdgeInsets.zero,
                            child: ListTile(
                              dense: true,
                              leading: Icon(_icon(entry.kind), color: color),
                              title: Text(
                                entry.message,
                                style: const TextStyle(fontSize: 13),
                              ),
                              subtitle: Text(
                                [
                                  _time(entry.time),
                                  if (entry.camera != null) entry.camera!,
                                ].join(' · '),
                                style: const TextStyle(fontSize: 11),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _chip(String label, LogKind? kind) {
    return FilterChip(
      label: Text(label),
      selected: _filter == kind,
      onSelected: (_) => setState(() => _filter = kind),
      visualDensity: VisualDensity.compact,
    );
  }
}
