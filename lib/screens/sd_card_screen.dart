import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../models/camera.dart';
import '../services/dvrip_client.dart';
import '../services/log_service.dart';
import '../services/xm_media.dart';
import '../widgets/player_controls.dart';
import 'local_playback_screen.dart';

/// Navega pelas gravações e fotos do cartão SD da câmera.
///
/// Ao tocar em um arquivo ele é buscado em cache temporário (descartado ao
/// sair) e exibido grande no próprio app, sem etapa de download manual.
class SdCardScreen extends StatefulWidget {
  const SdCardScreen({
    super.key,
    required this.camera,
    this.embedded = false,
  });

  final CameraConfig camera;

  /// Sem Scaffold/AppBar próprio, para exibir dentro de outra tela.
  final bool embedded;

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
  bool _videosOnly = false;

  Directory? _cacheDir;
  DateTime _lastProgressAt = DateTime.fromMillisecondsSinceEpoch(0);
  String? _selectedName;
  File? _previewPhoto;
  Player? _previewPlayer;
  VideoController? _previewController;
  File? _previewVideoFile;
  String? _previewError;
  bool _previewIsMotion = false;
  String _stage = '';

  @override
  void initState() {
    super.initState();
    unawaited(_connect());
  }

  @override
  void dispose() {
    _previewPlayer?.dispose();
    _client?.close();
    try {
      _cacheDir?.deleteSync(recursive: true);
    } catch (_) {
      // Arquivos ainda em uso pelo player: fica no cache temporário.
    }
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

  void _resetPreview() {
    _previewPlayer?.dispose();
    _previewPlayer = null;
    _previewController = null;
    _previewPhoto = null;
    _previewVideoFile = null;
    _previewError = null;
  }

  int _generation = 0;

  Future<void> _selectFile(Map<String, dynamic> file) async {
    final fileName = file['FileName'] as String;
    final begin = DateTime.tryParse('${file['BeginTime']}');
    final end = DateTime.tryParse('${file['EndTime']}');
    if (begin == null || end == null) return;
    final client = _client;
    if (client == null) return;

    final generation = ++_generation;
    // Interrompe o carregamento anterior em vez de travar a lista.
    client.cancelDownload();
    bool stale() => !mounted || generation != _generation;

    final isVideo = fileName.toLowerCase().endsWith('.h264');
    if (!isVideo) {
      // O firmware destas câmeras não entrega os JPEG do cartão SD pelo
      // protocolo local (o pedido é aceito, mas nenhum byte chega).
      setState(() {
        _selectedName = fileName;
        _previewError =
            'Esta câmera não envia fotos do cartão SD pelo protocolo local.';
      });
      return;
    }
    final cache = _cacheDir ??= Directory(
      '${Directory.systemTemp.path}${Platform.pathSeparator}CamView'
      '${Platform.pathSeparator}sd'
      '${Platform.pathSeparator}${_safe(widget.camera.name)}',
    );
    await cache.create(recursive: true);
    final baseName = _safe(fileName.split('/').last);
    final raw = File('${cache.path}${Platform.pathSeparator}$baseName');

    _resetPreview();
    setState(() {
      _selectedName = fileName;
      _downloading = fileName;
      _downloadedBytes = 0;
      _previewIsMotion = fileName.contains('[M]');
      _stage = 'Baixando';
    });

    try {
      if (!await raw.exists() || await raw.length() == 0) {
        await client.downloadFile(
          fileName: fileName,
          begin: begin,
          end: end,
          targetPath: raw.path,
          inactivityTimeout:
              isVideo ? const Duration(seconds: 30) : const Duration(seconds: 10),
          onProgress: (bytes) {
            // Rebuild no máximo ~3x por segundo: um por pacote trava a UI.
            final now = DateTime.now();
            if (!stale() &&
                now.difference(_lastProgressAt).inMilliseconds > 300) {
              _lastProgressAt = now;
              setState(() => _downloadedBytes = bytes);
            }
          },
        );
      }
      if (stale()) return;
      unawaited(
        LogService.instance.add(
          LogKind.download,
          fileName.split('/').last,
          camera: widget.camera.name,
        ),
      );
      if (isVideo) {
        final converted = File(
          '${cache.path}${Platform.pathSeparator}'
          '${_safe(fileName.split('/').last.replaceAll('.h264', ''))}.hevc',
        );
        if (!await converted.exists() || await converted.length() == 0) {
          if (mounted && !stale()) {
            setState(() => _stage = 'Convertendo vídeo');
          }
          // Converte fora do isolate da interface para não travar o app.
          final rawPath = raw.path;
          final convertedPath = converted.path;
          await Isolate.run(() {
            final video = XmMediaConverter.convertBytes(
              File(rawPath).readAsBytesSync(),
            );
            File(convertedPath).writeAsBytesSync(video);
            return video.length;
          });
        }
        if (stale()) return;
        setState(() => _stage = 'Abrindo player');
        final player = Player();
        final controller = VideoController(player);
        setState(() {
          _previewVideoFile = converted;
          _previewPlayer = player;
          _previewController = controller;
        });
        await player.open(Media(converted.path), play: true);
      } else {
        if (stale()) return;
        setState(() => _previewPhoto = raw);
      }
    } catch (e) {
      if (stale()) return;
      unawaited(
        LogService.instance.add(LogKind.error, 'SD: $e',
            camera: widget.camera.name),
      );
      setState(() => _previewError = isVideo
          ? 'Falha ao carregar: $e'
          : 'Esta câmera não envia fotos do cartão SD pelo protocolo local.');
    } finally {
      if (!stale()) setState(() => _downloading = null);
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
    final content = _connecting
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
            : _buildContent(scheme);
    if (widget.embedded) return content;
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
      body: content,
    );
  }

  Widget _buildContent(ColorScheme scheme) {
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
              const SizedBox(width: 6),
              IconButton(
                tooltip: 'Atualizar',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.refresh, size: 18),
                onPressed: _loadingFiles ? null : _loadDay,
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
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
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
        Expanded(flex: 3, child: _previewArea(scheme)),
        const SizedBox(height: 8),
        Expanded(
          flex: 2,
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
                      separatorBuilder: (_, _) => const SizedBox(height: 4),
                      itemBuilder: (context, i) => _fileTile(visible[i]),
                    ),
        ),
      ],
    );
  }

  Widget _previewArea(ColorScheme scheme) {
    Widget content;
    if (_downloading != null) {
      content = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 12),
            Text(
              '$_stage ${_bytes(_downloadedBytes)}',
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => _client?.cancelDownload(),
              child: const Text('Cancelar'),
            ),
          ],
        ),
      );
    } else if (_previewError != null) {
      content = Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            _previewError!,
            textAlign: TextAlign.center,
            style: TextStyle(color: scheme.error),
          ),
        ),
      );
    } else if (_previewController != null) {
      content = Stack(
        fit: StackFit.expand,
        children: [
          Video(
            controller: _previewController!,
            controls: NoVideoControls,
          ),
          Positioned(
            left: 8,
            right: 8,
            bottom: 8,
            child: PlayerControls(
              player: _previewPlayer!,
              motionAt: _previewIsMotion
                  ? const [Duration.zero]
                  : const [],
            ),
          ),
        ],
      );
    } else if (_previewPhoto != null) {
      content = InteractiveViewer(
        maxScale: 6,
        child: Center(
          child: Image.file(
            _previewPhoto!,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const Center(
              child: Text('Não foi possível abrir a imagem'),
            ),
          ),
        ),
      );
    } else {
      content = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.photo_library_outlined,
                size: 40, color: scheme.onSurfaceVariant),
            const SizedBox(height: 8),
            Text(
              'Toque em uma gravação para ver aqui',
              style: TextStyle(
                color: scheme.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Container(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              content,
              if (_previewVideoFile != null && _downloading == null)
                Positioned(
                  top: 8,
                  right: 8,
                  child: IconButton(
                    tooltip: 'Tela cheia',
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black54,
                    ),
                    icon: const Icon(Icons.fullscreen, size: 20),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => LocalPlaybackScreen(
                          file: _previewVideoFile!,
                          title: widget.camera.name,
                          motionAt: _previewIsMotion
                              ? const [Duration.zero]
                              : const [],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fileTile(Map<String, dynamic> file) {
    final fileName = '${file['FileName']}';
    final isVideo = fileName.toLowerCase().endsWith('.h264');
    final isMotion = fileName.contains('[M]');
    final downloading = _downloading == fileName;
    final selected = _selectedName == fileName;
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected
              ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.6)
              : const Color(0xFF21272B),
        ),
      ),
      child: ListTile(
        dense: true,
        selected: selected,
        onTap: () {
          if (_downloading == fileName) {
            _client?.cancelDownload();
          } else {
            unawaited(_selectFile(file));
          }
        },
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
                child: LinearProgressIndicator(
                  value: null,
                ),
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
            : Icon(selected ? Icons.play_arrow : Icons.visibility_outlined),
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
