import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../models/camera.dart';
import '../services/dvrip_client.dart';
import '../services/log_service.dart';
import '../services/xm_media.dart';
import 'local_playback_screen.dart';

/// Navega pelas gravações e fotos do cartão SD da câmera.
class SdCardScreen extends StatefulWidget {
  const SdCardScreen({super.key, required this.camera});

  final CameraConfig camera;

  @override
  State<SdCardScreen> createState() => _SdCardScreenState();
}

class _SdCardScreenState extends State<SdCardScreen> {
  DvripClient? _client;
  bool _connecting = true;
  String? _error;
  DateTime _day = DateTime.now();
  List<Map<String, dynamic>> _files = [];
  bool _loadingFiles = false;
  String? _downloading;
  int _downloadedBytes = 0;
  int _totalBytes = 0;
  bool _videosOnly = false;

  @override
  void initState() {
    super.initState();
    unawaited(_connect());
  }

  @override
  void dispose() {
    _client?.close();
    super.dispose();
  }

  Future<void> _connect() async {
    final client = DvripClient(
      host: widget.camera.host,
      port: widget.camera.dvripPort,
      username: widget.camera.username,
      password: widget.camera.password,
    );
    _client = client;
    try {
      final ok = await client.login();
      if (!mounted) return;
      if (!ok) {
        setState(() {
          _connecting = false;
          _error = 'A câmera recusou o login DVRIP.';
        });
        return;
      }
      setState(() => _connecting = false);
      await _loadDay();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _error = 'Não foi possível conectar à câmera.';
      });
    }
  }

  Future<void> _loadDay() async {
    final client = _client;
    if (client == null) return;
    setState(() {
      _loadingFiles = true;
      _error = null;
    });
    final begin = DateTime(_day.year, _day.month, _day.day);
    final endOfDay = begin.add(const Duration(days: 1));
    final now = DateTime.now();
    final end = endOfDay.isAfter(now) ? now : endOfDay;
    try {
      final result = <String, Map<String, dynamic>>{};
      for (final type in ['h264', 'jpg']) {
        final files = await client.queryFiles(
          begin: begin,
          end: end,
          type: type,
          channel: widget.camera.channel,
        );
        for (final file in files) {
          final name = file['FileName'];
          if (name is! String) continue;
          // Algumas câmeras ignoram o tipo pedido e devolvem tudo.
          final matches = type == 'jpg'
              ? name.toLowerCase().endsWith('.jpg')
              : name.toLowerCase().endsWith('.h264');
          if (matches) result[name] = file;
        }
      }
      final list = result.values.toList()
        ..sort((a, b) => '${b['BeginTime']}'.compareTo('${a['BeginTime']}'));
      if (!mounted) return;
      setState(() {
        _files = list;
        _loadingFiles = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingFiles = false;
        _error = 'Falha ao listar os arquivos do cartão SD.';
      });
    }
  }

  Future<void> _pickDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (picked == null) return;
    setState(() => _day = picked);
    await _loadDay();
  }

  Future<void> _openFile(Map<String, dynamic> file) async {
    if (_downloading != null) return;
    final fileName = file['FileName'] as String;
    final begin = DateTime.tryParse('${file['BeginTime']}');
    final end = DateTime.tryParse('${file['EndTime']}');
    if (begin == null || end == null) return;
    final client = _client;
    if (client == null) return;

    final isVideo = fileName.toLowerCase().endsWith('.h264');
    final dir = await getApplicationDocumentsDirectory();
    final folder = Directory(
      '${dir.path}${Platform.pathSeparator}CamView'
      '${Platform.pathSeparator}sd'
      '${Platform.pathSeparator}${_safe(widget.camera.name)}',
    );
    await folder.create(recursive: true);
    final baseName = _safe(fileName.split('/').last);
    final rawPath = '${folder.path}${Platform.pathSeparator}$baseName';
    final raw = File(rawPath);

    setState(() {
      _downloading = fileName;
      _downloadedBytes = 0;
      _totalBytes = 0;
    });

    try {
      if (!await raw.exists() || await raw.length() == 0) {
        await client.downloadFile(
          fileName: fileName,
          begin: begin,
          end: end,
          targetPath: rawPath,
          onProgress: (bytes) {
            if (mounted) setState(() => _downloadedBytes = bytes);
          },
        );
      }
      if (!mounted) return;
      unawaited(
        LogService.instance.add(
          LogKind.download,
          fileName.split('/').last,
          camera: widget.camera.name,
        ),
      );
      if (isVideo) {
        final converted = File(
          '${folder.path}${Platform.pathSeparator}'
          '${_safe(fileName.split('/').last.replaceAll('.h264', ''))}.hevc',
        );
        if (!await converted.exists() || await converted.length() == 0) {
          await XmMediaConverter.convertToAnnexB(raw, converted);
        }
        if (!mounted) return;
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => LocalPlaybackScreen(
              file: converted,
              title: widget.camera.name,
            ),
          ),
        );
      } else {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Foto do cartão SD'),
            content: Image.file(raw),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Fechar'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Falha ao baixar arquivo: $e')),
      );
    } finally {
      if (mounted) setState(() => _downloading = null);
    }
  }

  static String _safe(String value) =>
      value.replaceAll(RegExp(r'[^\w\-.]+'), '_');

  static String _bytes(int value) {
    if (value <= 0) return '';
    const units = ['B', 'KB', 'MB', 'GB'];
    var size = value.toDouble();
    var unit = 0;
    while (size >= 1024 && unit < units.length - 1) {
      size /= 1024;
      unit++;
    }
    return '${size.toStringAsFixed(unit == 0 ? 0 : 1)} ${units[unit]}';
  }

  String _time(String value) {
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return value;
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(parsed.hour)}:${two(parsed.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text('Cartão SD · ${widget.camera.name}'),
        actions: [
          IconButton(
            tooltip: 'Escolher dia',
            icon: const Icon(Icons.event),
            onPressed: _connecting ? null : _pickDay,
          ),
          IconButton(
            tooltip: 'Atualizar',
            icon: const Icon(Icons.refresh),
            onPressed: _connecting || _loadingFiles ? null : _loadDay,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _connecting
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.sd_card_alert_outlined,
                          size: 56, color: scheme.onSurfaceVariant),
                      const SizedBox(height: 12),
                      Text(_error!),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () {
                          _client?.close();
                          setState(() {
                            _connecting = true;
                            _error = null;
                          });
                          unawaited(_connect());
                        },
                        child: const Text('Tentar de novo'),
                      ),
                    ],
                  ),
                )
              : _buildList(scheme),
    );
  }

  Widget _buildList(ColorScheme scheme) {
    final dayText = '${_day.day.toString().padLeft(2, '0')}/'
        '${_day.month.toString().padLeft(2, '0')}/${_day.year}';
    final visible = _videosOnly
        ? _files
            .where((f) => '${f['FileName']}'.toLowerCase().endsWith('.h264'))
            .toList()
        : _files;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Row(
            children: [
              ActionChip(
                avatar: const Icon(Icons.event, size: 16),
                label: Text(dayText),
                onPressed: _pickDay,
              ),
              const Spacer(),
              FilterChip(
                label: const Text('Só vídeos'),
                selected: _videosOnly,
                onSelected: (v) => setState(() => _videosOnly = v),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              Text(
                _loadingFiles
                    ? 'Carregando...'
                    : '${visible.length} arquivo(s) em $dayText',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loadingFiles
              ? const Center(child: CircularProgressIndicator())
              : visible.isEmpty
                  ? Center(
                      child: Text(
                        'Nenhuma gravação neste dia.',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                      itemCount: visible.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (context, i) => _fileTile(visible[i]),
                    ),
        ),
      ],
    );
  }

  Widget _fileTile(Map<String, dynamic> file) {
    final fileName = '${file['FileName']}';
    final isVideo = fileName.toLowerCase().endsWith('.h264');
    final isMotion = fileName.contains('[M]');
    final downloading = _downloading == fileName;
    final progress = downloading && _totalBytes > 0
        ? (_downloadedBytes / _totalBytes).clamp(0.0, 1.0)
        : null;
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        onTap: _downloading == null ? () => _openFile(file) : null,
        leading: Icon(
          isVideo ? Icons.play_circle_outline : Icons.image_outlined,
          color: isVideo ? Colors.redAccent : Colors.lightBlueAccent,
        ),
        title: Text(
          '${_time('${file['BeginTime']}')} - ${_time('${file['EndTime']}')}'
          '${isMotion ? ' · movimento' : ''}',
          style: const TextStyle(fontSize: 14),
        ),
        subtitle: downloading
            ? Padding(
                padding: const EdgeInsets.only(top: 6),
                child: LinearProgressIndicator(value: progress),
              )
            : Text(
                [
                  _duration(file),
                  fileName.split('/').last,
                ].where((e) => e.isNotEmpty).join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11),
              ),
        trailing: downloading
            ? Text(
                _bytes(_downloadedBytes),
                style: const TextStyle(fontSize: 12),
              )
            : Icon(isVideo ? Icons.download : Icons.visibility_outlined),
      ),
    );
  }

  String _duration(Map<String, dynamic> file) {
    final begin = DateTime.tryParse('${file['BeginTime']}');
    final end = DateTime.tryParse('${file['EndTime']}');
    if (begin == null || end == null) return '';
    final seconds = end.difference(begin).inSeconds;
    if (seconds <= 0) return '';
    final minutes = seconds ~/ 60;
    return minutes > 0 ? '${minutes}min' : '${seconds}s';
  }
}
