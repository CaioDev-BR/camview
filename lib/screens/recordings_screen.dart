import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'local_playback_screen.dart';

/// Arquivos salvos pelo app: fotos, gravações e vídeos do cartão SD.
class RecordingsScreen extends StatefulWidget {
  const RecordingsScreen({super.key});

  @override
  State<RecordingsScreen> createState() => _RecordingsScreenState();
}

class _RecordingsScreenState extends State<RecordingsScreen> {
  bool _loading = true;
  List<File> _files = [];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    final docs = await getApplicationDocumentsDirectory();
    final root = Directory('${docs.path}${Platform.pathSeparator}CamView');
    final files = <File>[];
    if (await root.exists()) {
      await for (final entity in root.list(recursive: true)) {
        if (entity is! File) continue;
        final lower = entity.path.toLowerCase();
        if (lower.endsWith('.jpg') ||
            lower.endsWith('.mkv') ||
            lower.endsWith('.hevc') ||
            lower.endsWith('.mp4')) {
          files.add(entity);
        }
      }
    }
    files.sort(
      (a, b) => b.statSync().modified.compareTo(a.statSync().modified),
    );
    if (!mounted) return;
    setState(() {
      _files = files;
      _loading = false;
    });
  }

  static bool _isVideo(File file) {
    final lower = file.path.toLowerCase();
    return lower.endsWith('.mkv') ||
        lower.endsWith('.hevc') ||
        lower.endsWith('.mp4');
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

  static String _date(DateTime time) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(time.day)}/${two(time.month)}/${time.year} '
        '${two(time.hour)}:${two(time.minute)}';
  }

  Future<void> _open(File file) async {
    if (_isVideo(file)) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => LocalPlaybackScreen(
            file: file,
            title: file.parent.uri.pathSegments
                .where((s) => s.isNotEmpty)
                .last,
          ),
        ),
      );
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(file.uri.pathSegments.last),
        content: Image.file(
          file,
          errorBuilder: (_, _, _) =>
              const Text('Não foi possível abrir a imagem'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }

  Future<void> _delete(File file) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Excluir arquivo'),
        content: Text('Apagar "${file.uri.pathSegments.last}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await file.delete();
    } catch (_) {}
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Gravações'),
        actions: [
          IconButton(
            tooltip: 'Atualizar',
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _load,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _files.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.video_library_outlined,
                          size: 56, color: scheme.onSurfaceVariant),
                      const SizedBox(height: 12),
                      Text(
                        'Nenhum arquivo salvo ainda.',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Fotos, gravações e vídeos do cartão SD aparecem aqui.',
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: _files.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 4),
                  itemBuilder: (context, i) {
                    final file = _files[i];
                    final video = _isVideo(file);
                    final stat = file.statSync();
                    return Card(
                      margin: EdgeInsets.zero,
                      child: ListTile(
                        dense: true,
                        onTap: () => _open(file),
                        leading: Icon(
                          video
                              ? Icons.play_circle_outline
                              : Icons.image_outlined,
                          color:
                              video ? Colors.redAccent : Colors.lightBlueAccent,
                        ),
                        title: Text(
                          file.uri.pathSegments.last,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13),
                        ),
                        subtitle: Text(
                          '${_date(stat.modified)} · ${_size(stat.size)} · '
                          '${file.parent.uri.pathSegments.where((s) => s.isNotEmpty).last}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11),
                        ),
                        trailing: IconButton(
                          tooltip: 'Excluir',
                          icon: const Icon(Icons.delete_outline, size: 20),
                          onPressed: () => _delete(file),
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}
