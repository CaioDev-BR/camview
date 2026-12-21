import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services/camera_preview.dart';
import '../services/camera_store.dart';
import '../services/widget_bridge.dart';
import 'grid_screen.dart';
import 'live_view_screen.dart';
import 'log_screen.dart';
import 'recordings_screen.dart';
import 'sd_hub_screen.dart';
import 'settings_screen.dart';

/// Estrutura principal do app: Monitor, Gravações, Registro e Ajustes.
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.store});

  final CameraStore store;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;
  final ValueNotifier<int> _activeTab = ValueNotifier<int>(0);

  StreamSubscription<String>? _widgetLaunches;
  Timer? _widgetUpdateDebounce;

  /// Abas só são construídas quando visitadas pela primeira vez (e ficam
  /// vivas depois, para a grade não reconectar a cada troca).
  final List<bool> _built = [true, false, false, false, false];

  late final List<Widget> _pages = [
    GridScreen(store: widget.store, activeTab: _activeTab),
    SdHubScreen(store: widget.store),
    const RecordingsScreen(),
    const LogScreen(),
    const SettingsScreen(),
  ];

  static const _destinations = [
    (icon: Icons.videocam_outlined, selected: Icons.videocam, label: 'Monitor'),
    (
      icon: Icons.sd_card_outlined,
      selected: Icons.sd_card,
      label: 'Cartão SD'
    ),
    (
      icon: Icons.video_library_outlined,
      selected: Icons.video_library,
      label: 'Gravações'
    ),
    (
      icon: Icons.receipt_long_outlined,
      selected: Icons.receipt_long,
      label: 'Registro'
    ),
    (
      icon: Icons.settings_outlined,
      selected: Icons.settings,
      label: 'Ajustes'
    ),
  ];

  void _select(int index) {
    _activeTab.value = index;
    setState(() {
      _index = index;
      _built[index] = true;
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetBridge.update(widget.store.cameras);
    CameraPreview.instance.addListener(_scheduleWidgetUpdate);
    widget.store.addListener(_scheduleWidgetUpdate);
    _widgetLaunches =
        WidgetBridge.cameraLaunches().listen(_openCameraFromWidget);
  }

  @override
  void dispose() {
    _widgetLaunches?.cancel();
    _widgetUpdateDebounce?.cancel();
    _activeTab.dispose();
    CameraPreview.instance.removeListener(_scheduleWidgetUpdate);
    widget.store.removeListener(_scheduleWidgetUpdate);
    super.dispose();
  }

  void _scheduleWidgetUpdate() {
    _widgetUpdateDebounce?.cancel();
    _widgetUpdateDebounce = Timer(const Duration(seconds: 2), () {
      WidgetBridge.update(widget.store.cameras);
    });
  }

  void _openCameraFromWidget(String cameraId) {
    final cameras = widget.store.cameras;
    final index = cameras.indexWhere((c) => c.id == cameraId);
    if (index < 0) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => LiveViewScreen(camera: cameras[index]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final pages = IndexedStack(
      index: _index,
      children: [
        for (var i = 0; i < _pages.length; i++)
          _built[i] ? _pages[i] : const SizedBox.shrink(),
      ],
    );
    if (wide) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: _index,
              onDestinationSelected: _select,
              labelType: NavigationRailLabelType.all,
              destinations: [
                for (final destination in _destinations)
                  NavigationRailDestination(
                    icon: Icon(destination.icon),
                    selectedIcon: Icon(destination.selected),
                    label: Text(destination.label),
                  ),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: pages),
          ],
        ),
      );
    }
    return Scaffold(
      body: pages,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: _select,
        destinations: [
          for (final destination in _destinations)
            NavigationDestination(
              icon: Icon(destination.icon),
              selectedIcon: Icon(destination.selected),
              label: destination.label,
            ),
        ],
      ),
    );
  }
}
