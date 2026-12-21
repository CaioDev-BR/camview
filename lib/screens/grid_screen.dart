import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path_provider/path_provider.dart';

import '../models/camera.dart';
import '../services/app_settings.dart';
import '../services/camera_preview.dart';
import '../services/camera_store.dart';
import '../services/player_tuning.dart';
import '../widgets/lens_view.dart';
import '../widgets/ptz_sheet.dart';
import 'camera_form_screen.dart';
import 'home_screen.dart';
import 'live_view_screen.dart';
import 'sd_card_screen.dart';
import 'settings_screen.dart';

/// Monitor ao vivo: grade configurável (1, 4 ou 9 quadros) com lista de
/// dispositivos. É a tela inicial do app.
class GridScreen extends StatefulWidget {
  const GridScreen({super.key, required this.store, this.activeTab});

  final CameraStore store;

  /// Aba ativa do app: a grade pausa os streams quando sai de cena.
  final ValueNotifier<int>? activeTab;

  @override
  State<GridScreen> createState() => _GridScreenState();
}

class _GridSlot {
  _GridSlot({required this.camera, required this.lens});

  final CameraConfig camera;
  final int lens;
  final Player player = Player();
  late final VideoController controller = VideoController(player);
  bool started = false;
  String? recordingPath;
}

class _GridScreenState extends State<GridScreen> {
  static const _maxTiles = 9;

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  /// Posições da grade (ordem linha a linha); nulo = quadro vazio.
  final List<_GridSlot?> _slots = [];
  final Set<String> _captured = {};

  late int _layout;
  late bool _autoLayout;
  late bool _hd;

  /// Câmeras visíveis no monitor; `null` significa todas.
  Set<String>? _selected;

  @override
  void initState() {
    super.initState();
    final settings = AppSettings.instance;
    _hd = settings.gridHd;
    final ids = settings.gridCameraIds;
    _selected = ids.isEmpty ? null : ids.toSet();
    _autoLayout = settings.gridLayoutAuto;
    _layout = _autoLayout
        ? _autoLayoutFor(_visibleCameraCount)
        : settings.gridLayout.clamp(1, _maxTiles);
    _fillSlots();
    _startSlots();
    widget.activeTab?.addListener(_onTabChanged);
  }

  void _onTabChanged() {
    final active = (widget.activeTab?.value ?? 0) == 0;
    for (final slot in _slots.whereType<_GridSlot>()) {
      if (active) {
        unawaited(slot.player.play());
      } else {
        unawaited(slot.player.pause());
      }
    }
  }

  int get _visibleCameraCount =>
      widget.store.cameras.where((c) => _isSelected(c.id)).length;

  static int _autoLayoutFor(int count) {
    if (count <= 1) return 1;
    if (count == 2) return 2;
    if (count <= 4) return 4;
    return 9;
  }

  bool _isSelected(String id) => _selected == null || _selected!.contains(id);

  /// Uma sessão por câmera: exibe o par de lentes completo (como o hardware
  /// entrega). Abrir duas conexões por câmera estourava o limite de sessões
  /// RTSP do dispositivo e derrubava os quadros seguintes.
  void _fillSlots() {
    _slots.clear();
    final cameras = widget.store.cameras
        .where((camera) => _isSelected(camera.id))
        .toList();
    final slots = List<_GridSlot?>.filled(_layout, null);
    for (var i = 0; i < cameras.length && i < slots.length; i++) {
      slots[i] = _GridSlot(camera: cameras[i], lens: -1);
    }
    _slots.addAll(slots);
  }

  void _startSlots() {
    if (!AppSettings.instance.autoConnect) return;
    for (final slot in _slots.whereType<_GridSlot>()) {
      slot.started = true;
      unawaited(_open(slot));
    }
  }

  Future<void> _rebuildSlots() async {
    for (final slot in _slots.whereType<_GridSlot>()) {
      await slot.player.dispose();
    }
    _slots.clear();
    _captured.clear();
    _fillSlots();
    _startSlots();
    if (mounted) setState(() {});
  }

  Future<void> _open(_GridSlot slot) async {
    await applyLiveTuning(slot.player);
    await slot.player.setVolume(0);
    await slot.player.open(
      Media(slot.camera.rtspUrl(main: _hd)),
      play: true,
    );
    Future<void>.delayed(const Duration(seconds: 6), () {
      if (!mounted) return;
      if (_captured.add(slot.camera.id)) {
        CameraPreview.instance.capture(slot.player, slot.camera.id);
      }
    });
  }

  Future<void> _reconnectAll() async {
    for (final slot in _slots.whereType<_GridSlot>()) {
      await _open(slot);
    }
  }

  Future<void> _toggleQuality() async {
    setState(() => _hd = !_hd);
    await AppSettings.instance.setValue('gridHd', _hd);
    await _reconnectAll();
  }

  Future<void> _setLayout(int value) async {
    if (_layout == value && !_autoLayout) return;
    setState(() {
      _autoLayout = false;
      _layout = value;
    });
    await AppSettings.instance.setValue('gridLayoutAuto', false);
    await AppSettings.instance.setValue('gridLayout', value);
    await _rebuildSlots();
  }

  Future<void> _toggleCamera(String id, bool selected) async {
    final all = widget.store.cameras.map((c) => c.id).toSet();
    final next = Set<String>.from(_selected ?? all);
    if (selected) {
      next.add(id);
    } else {
      next.remove(id);
    }
    _selected = next.length == all.length ? null : next;
    await AppSettings.instance.setValue(
      'gridCameraIds',
      _selected?.toList() ?? <String>[],
    );
    // Se não há espaço para todas as câmeras marcadas, aumenta o layout.
    if (_visibleCameraCount > _layout) {
      _autoLayout = true;
      _layout = _autoLayoutFor(_visibleCameraCount);
      await AppSettings.instance.setValue('gridLayoutAuto', true);
      await AppSettings.instance.setValue('gridLayout', _layout);
    }
    await _rebuildSlots();
  }

  Future<void> _openManager() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => HomeScreen(store: widget.store)),
    );
    if (!mounted) return;
    await _rebuildSlots();
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => SettingsScreen()),
    );
    if (!mounted) return;
    _hd = AppSettings.instance.gridHd;
    await _rebuildSlots();
  }

  Future<void> _addCamera() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CameraFormScreen(store: widget.store),
      ),
    );
    if (!mounted) return;
    await _rebuildSlots();
  }

  void _openLive(_GridSlot slot) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => LiveViewScreen(
          camera: slot.camera,
          initialLens: slot.lens,
        ),
      ),
    );
  }

  void _openSd(_GridSlot slot) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SdCardScreen(camera: slot.camera),
      ),
    );
  }

  Future<void> _snapshotSlot(_GridSlot slot) async {
    final bytes = await slot.player.screenshot(format: 'image/jpeg');
    if (bytes == null) return;
    final dir = await getApplicationDocumentsDirectory();
    final folder = Directory(
      '${dir.path}${Platform.pathSeparator}CamView'
      '${Platform.pathSeparator}snapshots',
    );
    await folder.create(recursive: true);
    final file = File(
      '${folder.path}${Platform.pathSeparator}'
      '${_safe(slot.camera.name)}_${_stamp()}.jpg',
    );
    await file.writeAsBytes(bytes);
    await CameraPreview.instance.save(slot.camera.id, bytes);
    _snack('Foto salva: ${file.path}');
  }

  Future<void> _recordSlot(_GridSlot slot) async {
    final platform = slot.player.platform;
    if (platform is! NativePlayer) {
      _snack('Gravação não disponível nesta plataforma');
      return;
    }
    try {
      if (slot.recordingPath != null) {
        await platform.setProperty('stream-record', '');
        final saved = slot.recordingPath;
        setState(() => slot.recordingPath = null);
        _snack('Gravação salva: $saved');
      } else {
        final dir = await getApplicationDocumentsDirectory();
        final folder = Directory(
          '${dir.path}${Platform.pathSeparator}CamView'
          '${Platform.pathSeparator}gravacoes',
        );
        await folder.create(recursive: true);
        final path = '${folder.path}${Platform.pathSeparator}'
            '${_safe(slot.camera.name)}_lente${slot.lens + 1}_${_stamp()}.mkv';
        await platform.setProperty('stream-record', path);
        setState(() => slot.recordingPath = path);
      }
    } catch (e) {
      _snack('Falha ao gravar: $e');
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  static String _safe(String value) =>
      value.replaceAll(RegExp(r'[^\w\-.]+'), '_');

  static String _stamp() {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${now.year}${two(now.month)}${two(now.day)}_'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}';
  }

  @override
  void dispose() {
    widget.activeTab?.removeListener(_onTabChanged);
    for (final slot in _slots.whereType<_GridSlot>()) {
      slot.player.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasCameras = widget.store.cameras.isNotEmpty;
    final narrow = MediaQuery.sizeOf(context).width < 900;
    return Scaffold(
      key: _scaffoldKey,
      appBar: AppBar(
        title: const Text('Monitor'),
        actions: [
          IconButton(
            tooltip: _hd
                ? 'Qualidade HD (toque para SD)'
                : 'Qualidade SD (toque para HD)',
            icon: Icon(
              Icons.high_quality,
              color: _hd ? Theme.of(context).colorScheme.primary : null,
            ),
            onPressed: _toggleQuality,
          ),
          IconButton(
            tooltip: 'Reconectar',
            icon: const Icon(Icons.refresh),
            onPressed: _reconnectAll,
          ),
          IconButton(
            tooltip: 'Gerenciar câmeras',
            icon: const Icon(Icons.video_library_outlined),
            onPressed: _openManager,
          ),
          IconButton(
            tooltip: 'Configurações',
            icon: const Icon(Icons.settings_outlined),
            onPressed: _openSettings,
          ),
          if (narrow)
            IconButton(
              tooltip: 'Dispositivos',
              icon: const Icon(Icons.devices_other),
              onPressed: () => _scaffoldKey.currentState?.openEndDrawer(),
            ),
          const SizedBox(width: 4),
        ],
      ),
      endDrawer: narrow
          ? Drawer(
              child: SafeArea(child: _deviceList()),
            )
          : null,
      body: hasCameras
          ? Row(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      _cameraChips(),
                      Expanded(child: _gridArea()),
                      _layoutBar(),
                    ],
                  ),
                ),
                if (!narrow)
                  SizedBox(
                    width: 250,
                    child: _deviceList(),
                  ),
              ],
            )
          : _emptyState(),
    );
  }

  /// Alternância rápida entre as câmeras direto no Monitor.
  Widget _cameraChips() {
    final cameras = widget.store.cameras;
    if (cameras.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      width: double.infinity,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
        child: Row(
          children: [
            for (final camera in cameras) ...[
              FilterChip(
                avatar: Icon(
                  _isSelected(camera.id)
                      ? Icons.videocam
                      : Icons.videocam_off_outlined,
                  size: 16,
                ),
                label: Text(camera.name),
                selected: _isSelected(camera.id),
                onSelected: (value) => _toggleCamera(camera.id, value),
              ),
              const SizedBox(width: 6),
            ],
          ],
        ),
      ),
    );
  }

  Widget _gridArea() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final int columns;
        final int rows;
        if (_layout == 1) {
          columns = 1;
          rows = 1;
        } else if (_layout == 2) {
          // Em retrato (celular em pé) empilha; em paisagem fica lado a lado.
          final wide = constraints.maxWidth >= constraints.maxHeight;
          columns = wide ? 2 : 1;
          rows = wide ? 1 : 2;
        } else if (_layout <= 4) {
          columns = 2;
          rows = 2;
        } else {
          columns = 3;
          rows = 3;
        }
        return Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            children: [
              for (var r = 0; r < rows; r++) ...[
                if (r > 0) const SizedBox(height: 10),
                Expanded(
                  child: Row(
                    children: [
                      for (var c = 0; c < columns; c++) ...[
                        if (c > 0) const SizedBox(width: 10),
                        Expanded(child: _tile(r * columns + c)),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _layoutBar() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: const BoxDecoration(
        color: Color(0xFF121618),
        border: Border(top: BorderSide(color: Color(0xFF21272B))),
      ),
      child: Row(
        children: [
          for (final option in const [1, 2, 4, 9]) _layoutButton(option),
          const Spacer(),
          Text(
            '${_slots.whereType<_GridSlot>().length} de $_layout visões',
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _layoutButton(int option) {
    final scheme = Theme.of(context).colorScheme;
    final selected = _layout == option;
    final icon = option == 1
        ? Icons.crop_square
        : option == 2
            ? Icons.splitscreen
            : option == 4
                ? Icons.grid_view
                : Icons.apps;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        onTap: () => _setLayout(option),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? scheme.primary.withValues(alpha: 0.15) : null,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected
                  ? scheme.primary.withValues(alpha: 0.5)
                  : const Color(0xFF262D31),
            ),
          ),
          child: Icon(
            icon,
            size: 18,
            color: selected ? scheme.primary : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  Widget _deviceList() {
    final scheme = Theme.of(context).colorScheme;
    final cameras = widget.store.cameras;
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0F1315),
        border: Border(left: BorderSide(color: const Color(0xFF21272B))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 10),
            child: Row(
              children: [
                Text('Dispositivos',
                    style: Theme.of(context).textTheme.titleSmall),
                const Spacer(),
                IconButton(
                  tooltip: 'Adicionar câmera',
                  icon: const Icon(Icons.add, size: 20),
                  onPressed: _addCamera,
                ),
              ],
            ),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
          Expanded(
            child: ListView(
              children: [
                for (final camera in cameras)
                  CheckboxListTile(
                    dense: true,
                    value: _isSelected(camera.id),
                    title: Text(camera.name,
                        style: const TextStyle(fontSize: 14)),
                    subtitle: Text(
                      '${camera.host} · ${camera.lenses} lente(s)',
                      style: const TextStyle(fontSize: 11),
                    ),
                    onChanged: (value) =>
                        _toggleCamera(camera.id, value ?? false),
                  ),
                if (cameras.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Nenhuma câmera cadastrada.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyState() {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.08),
              shape: BoxShape.circle,
              border: Border.all(color: scheme.primary.withValues(alpha: 0.2)),
            ),
            child:
                Icon(Icons.videocam_outlined, size: 42, color: scheme.primary),
          ),
          const SizedBox(height: 18),
          Text(
            'Nenhuma câmera configurada',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'Adicione uma câmera para vê-la aqui em grade.',
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _addCamera,
            icon: const Icon(Icons.add),
            label: const Text('Adicionar câmera'),
          ),
        ],
      ),
    );
  }

  Widget _tile(int index) {
    final slot = index < _slots.length ? _slots[index] : null;
    if (slot == null) return _emptyTile();
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              onTap: () => _openLive(slot),
              child: LensView(
                controller: slot.controller,
                lens: slot.lens,
                lenses: slot.camera.lenses.clamp(1, 2),
              ),
            ),
            if (!slot.started) _bigPlay(slot),
            Positioned(
              bottom: 8,
              left: 8,
              child: _label(
                slot.lens < 0
                    ? slot.camera.name
                    : '${slot.camera.name} · Lente ${slot.lens + 1}',
              ),
            ),
            Positioned(
              top: 6,
              right: 6,
              child: Row(
                children: [
                  _tileButton(
                    Icons.tune,
                    'PTZ desta câmera',
                    () => showPtzSheet(context, slot.camera),
                  ),
                  _tileButton(Icons.photo_camera_outlined, 'Foto',
                      () => _snapshotSlot(slot)),
                  _tileButton(
                    slot.recordingPath != null
                        ? Icons.stop_circle
                        : Icons.fiber_manual_record,
                    slot.recordingPath != null ? 'Parar gravação' : 'Gravar',
                    () => _recordSlot(slot),
                    color: slot.recordingPath != null
                        ? Colors.redAccent
                        : null,
                  ),
                  _tileButton(Icons.sd_card_outlined, 'Cartão SD',
                      () => _openSd(slot)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bigPlay(_GridSlot slot) {
    return Center(
      child: InkWell(
        onTap: () {
          setState(() => slot.started = true);
          unawaited(_open(slot));
        },
        child: Container(
          width: 54,
          height: 54,
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.55),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white24),
          ),
          child: const Icon(Icons.play_arrow_rounded,
              size: 32, color: Colors.white),
        ),
      ),
    );
  }

  Widget _tileButton(
    IconData icon,
    String tooltip,
    VoidCallback onTap, {
    Color? color,
  }) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.5),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 15, color: color ?? Colors.white70),
          ),
        ),
      ),
    );
  }

  Widget _emptyTile() {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: _addCamera,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF121618),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFF23292D)),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.add_circle_outline,
                  color: scheme.onSurfaceVariant),
              const SizedBox(height: 6),
              Text(
                'Adicionar câmera',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _label(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
