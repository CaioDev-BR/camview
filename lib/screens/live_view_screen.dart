import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path_provider/path_provider.dart';

import '../models/camera.dart';
import '../services/app_settings.dart';
import '../services/camera_preview.dart';
import '../services/dvrip_client.dart';
import '../services/log_service.dart';
import '../widgets/lens_view.dart';
import '../widgets/ptz_pad.dart';
import 'sd_card_screen.dart';

class LiveViewScreen extends StatefulWidget {
  const LiveViewScreen({super.key, required this.camera, this.initialLens = -1});

  final CameraConfig camera;

  /// Lente exibida ao abrir: -1 stream completo, 0..n-1 lente específica.
  final int initialLens;

  @override
  State<LiveViewScreen> createState() => _LiveViewScreenState();
}

class _LiveViewScreenState extends State<LiveViewScreen> {
  late final Player _player;
  late final VideoController _videoController;
  late int _lens;
  final TransformationController _transform = TransformationController();

  StreamSubscription<String>? _errorSub;
  StreamSubscription<bool>? _bufferingSub;
  StreamSubscription<Map<String, dynamic>>? _alarmSub;

  DvripClient? _dvrip;
  bool _dvripOnline = false;
  final GlobalKey _videoKey = GlobalKey();

  bool _muted = false;
  bool _showPtz = false;
  bool _buffering = true;
  bool _previewScheduled = false;
  DateTime? _lastErrorAt;
  int _retryCount = 0;
  bool _retryScheduled = false;
  bool _mainStream = true;
  String? _recordingPath;
  String? _banner;
  Timer? _bannerTimer;
  Timer? _homeTimer;
  int _homePreset = 1;
  int _autoReturnSeconds = 300;

  @override
  void initState() {
    super.initState();
    _mainStream = widget.camera.mainStream;
    _lens = widget.initialLens
        .clamp(-1, widget.camera.lenses - 1)
        .toInt();
    _homePreset = AppSettings.instance.homePreset(widget.camera.id);
    _autoReturnSeconds =
        AppSettings.instance.autoReturnSeconds(widget.camera.id);
    _player = Player();
    _videoController = VideoController(_player);
    _errorSub = _player.stream.error.listen(_onPlayerError);
    _bufferingSub = _player.stream.buffering.listen((buffering) {
      if (!mounted) return;
      setState(() => _buffering = buffering);
      if (!buffering) _retryCount = 0;
      if (!buffering && !_previewScheduled) {
        _previewScheduled = true;
        Future<void>.delayed(const Duration(seconds: 3), () {
          if (mounted) {
            CameraPreview.instance.capture(_player, widget.camera.id);
          }
        });
      }
    });
    unawaited(_openStream());
    unawaited(_connectDvrip());
  }

  @override
  void dispose() {
    _bannerTimer?.cancel();
    _homeTimer?.cancel();
    _alarmSub?.cancel();
    _dvrip?.close();
    _errorSub?.cancel();
    _bufferingSub?.cancel();
    _transform.dispose();
    _player.dispose();
    super.dispose();
  }

  Future<void> _openStream() async {
    final platform = _player.platform;
    if (platform is NativePlayer) {
      // RTSP via TCP é mais estável que UDP em Wi-Fi.
      await platform.setProperty('rtsp-transport', 'tcp');
      await platform.setProperty('network-timeout', '10');
    }
    await _player.open(
      Media(widget.camera.rtspUrl(main: _mainStream)),
      play: true,
    );
    await _player.setVolume(_muted ? 0 : 100);
  }

  Future<void> _connectDvrip() async {
    final camera = widget.camera;
    final client = DvripClient(
      host: camera.host,
      port: camera.dvripPort,
      username: camera.username,
      password: camera.password,
    );
    _dvrip = client;
    try {
      if (!await client.login()) return;
      await client.subscribeAlarms();
      _alarmSub = client.alarms.listen(_onAlarm);
      if (mounted) setState(() => _dvripOnline = true);
    } catch (_) {
      // DVRIP indisponível: vídeo continua funcionando, PTZ/alarmes não.
    }
  }

  void _onAlarm(Map<String, dynamic> data) {
    final info = data['AlarmInfo'];
    if (info is! Map) return;
    final status = '${info['Status'] ?? ''}'.toLowerCase();
    if (status != 'start') return;
    final event = '${info['Event'] ?? ''}';
    if (!mounted) return;
    final label = _eventLabel(event);
    unawaited(
      LogService.instance.add(LogKind.alarm, label,
          camera: widget.camera.name),
    );
    setState(() => _banner = label);
    _bannerTimer?.cancel();
    _bannerTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _banner = null);
    });
  }

  static String _eventLabel(String event) {
    final e = event.toLowerCase();
    if (e.contains('motion')) return 'Movimento detectado';
    if (e.contains('videoloss')) return 'Perda de vídeo';
    if (e.contains('shelter')) return 'Câmera obstruída';
    if (e.contains('human')) return 'Pessoa detectada';
    return event.isEmpty ? 'Alarme' : event;
  }

  void _onPlayerError(String error) {
    if (!mounted) return;
    // Não repete a mesma mensagem em sequência (o player dispara vários erros
    // enquanto cai a conexão).
    final now = DateTime.now();
    if (_lastErrorAt == null ||
        now.difference(_lastErrorAt!) > const Duration(seconds: 10)) {
      _lastErrorAt = now;
      unawaited(
        LogService.instance.add(LogKind.error, error,
            camera: widget.camera.name),
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Falha no vídeo: $error'),
          action: SnackBarAction(label: 'Tentar de novo', onPressed: _retry),
        ),
      );
    }
    // Reconecta automaticamente, com limite para não entrar em loop.
    if (_retryCount < 5 && !_retryScheduled) {
      _retryCount++;
      _retryScheduled = true;
      Future<void>.delayed(const Duration(seconds: 4), () {
        _retryScheduled = false;
        if (mounted) _retry();
      });
    }
  }

  Future<void> _retry() async {
    setState(() => _buffering = true);
    await _openStream();
  }

  Future<void> _toggleStream() async {
    setState(() => _mainStream = !_mainStream);
    await _openStream();
  }

  Future<void> _toggleMute() async {
    setState(() => _muted = !_muted);
    await _player.setVolume(_muted ? 0 : 100);
  }

  Future<void> _snapshot() async {
    final bytes = await _player.screenshot(format: 'image/jpeg');
    if (bytes == null) {
      _snack('Não foi possível capturar a imagem');
      return;
    }
    final dir = await getApplicationDocumentsDirectory();
    final folder = Directory('${dir.path}${Platform.pathSeparator}CamView'
        '${Platform.pathSeparator}snapshots');
    await folder.create(recursive: true);
    final file = File('${folder.path}${Platform.pathSeparator}'
        '${_fileSafe(widget.camera.name)}_${_stamp()}.jpg');
    await file.writeAsBytes(bytes);
    await CameraPreview.instance.save(widget.camera.id, bytes);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Snapshot salvo'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(bytes),
            ),
            const SizedBox(height: 12),
            SelectableText(
              file.path,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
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

  Future<void> _toggleRecording() async {
    final platform = _player.platform;
    if (platform is! NativePlayer) {
      _snack('Gravação não disponível nesta plataforma');
      return;
    }
    try {
      if (_recordingPath != null) {
        await platform.setProperty('stream-record', '');
        final saved = _recordingPath;
        setState(() => _recordingPath = null);
        _snack('Gravação salva em $saved');
      } else {
        final dir = await getApplicationDocumentsDirectory();
        final folder = Directory('${dir.path}${Platform.pathSeparator}CamView'
            '${Platform.pathSeparator}gravacoes');
        await folder.create(recursive: true);
        final path = '${folder.path}${Platform.pathSeparator}'
            '${_fileSafe(widget.camera.name)}_${_stamp()}.mkv';
        await platform.setProperty('stream-record', path);
        setState(() => _recordingPath = path);
      }
    } catch (e) {
      _snack('Falha ao gravar: $e');
    }
  }

  Future<void> _ptz(String command, bool start) async {
    if (command == 'ZoomTile' || command == 'ZoomWide') {
      if (start) _zoomBy(command == 'ZoomTile' ? 1.5 : 1 / 1.5);
      return;
    }
    final client = _dvrip;
    if (client == null || !_dvripOnline) {
      _snack('Controle PTZ indisponível: câmera não respondeu ao DVRIP');
      return;
    }
    _resetHomeTimer();
    await client.ptz(command, preset: start ? 65535 : -1);
  }

  /// Reinicia a contagem que devolve a câmera ao ponto inicial após
  /// [autoReturnSeconds] sem comandos PTZ.
  void _resetHomeTimer() {
    _homeTimer?.cancel();
    if (_autoReturnSeconds <= 0) return;
    _homeTimer = Timer(Duration(seconds: _autoReturnSeconds), () {
      if (!mounted || !_dvripOnline) return;
      _dvrip?.ptz('GotoPreset', preset: _homePreset);
    });
  }

  Future<void> _openPtzSettings() async {
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text('Posição inicial'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<int>(
                  initialValue: _homePreset,
                  decoration:
                      const InputDecoration(labelText: 'Preset inicial'),
                  items: [
                    for (var i = 1; i <= 8; i++)
                      DropdownMenuItem(value: i, child: Text('Preset $i')),
                  ],
                  onChanged: (value) async {
                    if (value == null) return;
                    setDialogState(() => _homePreset = value);
                    setState(() {});
                    await AppSettings.instance.setValue(
                      'homePreset_${widget.camera.id}',
                      value,
                    );
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: _autoReturnSeconds,
                  decoration: const InputDecoration(
                    labelText: 'Voltar automaticamente',
                  ),
                  items: const [
                    DropdownMenuItem(value: 0, child: Text('Desligado')),
                    DropdownMenuItem(value: 30, child: Text('30 segundos')),
                    DropdownMenuItem(value: 60, child: Text('1 minuto')),
                    DropdownMenuItem(value: 300, child: Text('5 minutos')),
                    DropdownMenuItem(value: 600, child: Text('10 minutos')),
                    DropdownMenuItem(value: 1800, child: Text('30 minutos')),
                  ],
                  onChanged: (value) async {
                    if (value == null) return;
                    setDialogState(() => _autoReturnSeconds = value);
                    setState(() {});
                    await AppSettings.instance.setValue(
                      'autoReturn_${widget.camera.id}',
                      value,
                    );
                  },
                ),
                const SizedBox(height: 8),
                Text(
                  'A câmera volta ao preset inicial após esse tempo sem '
                  'comandos de PTZ.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(context);
                  _goHome();
                },
                child: const Text('Ir para início'),
              ),
              FilledButton(
                onPressed: () {
                  Navigator.pop(context);
                  _setHome();
                },
                child: const Text('Definir atual'),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Volta para a posição inicial configurada.
  Future<void> _goHome() async {
    final client = _dvrip;
    if (client == null || !_dvripOnline) {
      _snack('Controle PTZ indisponível: câmera não respondeu ao DVRIP');
      return;
    }
    _homeTimer?.cancel();
    final ok = await client.ptz('GotoPreset', preset: _homePreset);
    if (!ok) _snack('A câmera não aceitou voltar à posição inicial');
  }

  /// Define a posição atual como inicial.
  Future<void> _setHome() async {
    final client = _dvrip;
    if (client == null || !_dvripOnline) {
      _snack('Controle PTZ indisponível: câmera não respondeu ao DVRIP');
      return;
    }
    final ok = await client.ptz('SetPreset', preset: _homePreset);
    _snack(ok
        ? 'Posição atual definida como início (preset $_homePreset)'
        : 'Não foi possível definir a posição');
  }

  /// Zoom digital centralizado. Também pode ser feito com pinça (celular)
  /// ou scroll do mouse sobre o vídeo.
  void _zoomBy(double factor) {
    final scale = _transform.value.getMaxScaleOnAxis();
    final next = (scale * factor).clamp(1.0, 6.0);
    if (next == scale) return;
    final box =
        _videoKey.currentContext?.findRenderObject() as RenderBox?;
    final center = box == null ? Offset.zero : box.size.center(Offset.zero);
    _transform.value = Matrix4.identity()
      ..setEntry(0, 0, next)
      ..setEntry(1, 1, next)
      ..setEntry(0, 3, center.dx * (1 - next))
      ..setEntry(1, 3, center.dy * (1 - next));
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  static String _fileSafe(String value) =>
      value.replaceAll(RegExp(r'[^\w\-.]+'), '_');

  static String _stamp() {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${now.year}${two(now.month)}${two(now.day)}_'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final recording = _recordingPath != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.camera.name),
        actions: [
          IconButton(
            tooltip: 'Reconectar',
            icon: const Icon(Icons.refresh),
            onPressed: _retry,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Container(
              color: Colors.black,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: InteractiveViewer(
                      key: _videoKey,
                      transformationController: _transform,
                      minScale: 1,
                      maxScale: 6,
                      child: LensView(
                        controller: _videoController,
                        lens: _lens,
                        lenses: widget.camera.lenses.clamp(1, 2),
                      ),
                    ),
                  ),
                  if (_buffering)
                    const Center(child: CircularProgressIndicator()),
                  Positioned(
                    top: 12,
                    left: 12,
                    child: Row(
                      children: [
                        _liveChip(),
                        if (_dvripOnline) ...[
                          const SizedBox(width: 8),
                          _chip(
                            label: 'DVRIP',
                            color: scheme.primary,
                            icon: Icons.settings_remote,
                          ),
                        ],
                        if (recording) ...[
                          const SizedBox(width: 8),
                          _chip(
                            label: 'REC',
                            color: Colors.redAccent,
                            icon: Icons.fiber_manual_record,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (_banner != null)
                    Positioned(
                      top: 12,
                      right: 12,
                      child: _chip(
                        label: _banner!,
                        color: Colors.amber,
                        icon: Icons.warning_amber_rounded,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (widget.camera.lenses > 1) _lensSelector(),
          _controlBar(),
          if (_showPtz) _ptzPanel(scheme),
        ],
      ),
    );
  }

  Widget _liveChip() {
    return _chip(
      label: _buffering ? 'CONECTANDO' : 'AO VIVO',
      color: _buffering ? Colors.amber : Colors.redAccent,
      icon: _buffering ? Icons.hourglass_top : Icons.circle,
    );
  }

  Widget _lensSelector() {
    final lenses = widget.camera.lenses.clamp(1, 2);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: const Color(0xFF121618),
      child: Row(
        children: [
          Text('Visão:', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(width: 10),
          _lensChip('Completa', -1),
          for (var i = 0; i < lenses; i++) ...[
            const SizedBox(width: 6),
            _lensChip('Lente ${i + 1}', i),
          ],
        ],
      ),
    );
  }

  Widget _lensChip(String label, int value) {
    return ChoiceChip(
      label: Text(label),
      selected: _lens == value,
      onSelected: (_) => setState(() => _lens = value),
      visualDensity: VisualDensity.compact,
      labelStyle: const TextStyle(fontSize: 12),
    );
  }

  Widget _chip({
    required String label,
    required Color color,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _controlBar() {
    final recording = _recordingPath != null;
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF121618),
        border: Border(top: BorderSide(color: Color(0xFF21272B))),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _controlButton(
              icon: _muted ? Icons.volume_off : Icons.volume_up,
              label: _muted ? 'Mudo' : 'Som',
              onTap: _toggleMute,
            ),
            _controlButton(
              icon: Icons.high_quality_outlined,
              label: _mainStream ? 'HD' : 'SD',
              onTap: _toggleStream,
            ),
            _controlButton(
              icon: Icons.photo_camera_outlined,
              label: 'Foto',
              onTap: _snapshot,
            ),
            _controlButton(
              icon: recording ? Icons.stop_circle : Icons.fiber_manual_record,
              label: recording ? 'Parar' : 'Gravar',
              color: recording ? Colors.redAccent : null,
              onTap: _toggleRecording,
            ),
            _controlButton(
              icon: Icons.tune,
              label: 'PTZ',
              selected: _showPtz,
              onTap: () => setState(() => _showPtz = !_showPtz),
            ),
            _controlButton(
              icon: Icons.sd_card_outlined,
              label: 'Cartão SD',
              onTap: _openSd,
            ),
          ],
        ),
      ),
    );
  }

  Widget _controlButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Color? color,
    bool selected = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final tint = color ?? (selected ? scheme.primary : scheme.onSurfaceVariant);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 72,
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 22, color: tint),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(fontSize: 10, color: tint),
            ),
          ],
        ),
      ),
    );
  }

  void _openSd() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SdCardScreen(camera: widget.camera),
      ),
    );
  }

  Widget _ptzPanel(ColorScheme scheme) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
      decoration: const BoxDecoration(
        color: Color(0xFF121618),
        border: Border(top: BorderSide(color: Color(0xFF23292D))),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text('Controle PTZ',
                  style: Theme.of(context).textTheme.titleSmall),
              const Spacer(),
              if (!_dvripOnline)
                Text(
                  'câmera não respondeu ao DVRIP',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              IconButton(
                tooltip: 'Posição inicial e retorno automático',
                icon: const Icon(Icons.settings_outlined, size: 18),
                onPressed: _openPtzSettings,
              ),
            ],
          ),
          const SizedBox(height: 10),
          PtzPad(
            enabled: _dvripOnline,
            onCommand: _ptz,
            onHome: _goHome,
            onSetHome: _setHome,
          ),
        ],
      ),
    );
  }
}
