import 'package:material_ui/material_ui.dart';

import 'screens/grid_screen.dart';
import 'services/camera_store.dart';

class CamViewApp extends StatelessWidget {
  const CamViewApp({super.key, required this.store});

  final CameraStore store;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF00C2A8),
      brightness: Brightness.dark,
    ).copyWith(
      surface: const Color(0xFF0B0E10),
      onSurface: const Color(0xFFE6ECEF),
      surfaceContainerHighest: const Color(0xFF1E2428),
    );
    return MaterialApp(
      title: 'CamView',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: scheme,
        scaffoldBackgroundColor: const Color(0xFF0B0E10),
        splashFactory: InkSparkle.splashFactory,
        appBarTheme: AppBarTheme(
          backgroundColor: const Color(0xFF0B0E10),
          surfaceTintColor: Colors.transparent,
          centerTitle: false,
          titleTextStyle: TextStyle(
            color: scheme.onSurface,
            fontSize: 19,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
          ),
        ),
        cardTheme: CardThemeData(
          color: const Color(0xFF14181B),
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: Color(0xFF21272B)),
          ),
        ),
        chipTheme: ChipThemeData(
          backgroundColor: const Color(0xFF171C1F),
          side: const BorderSide(color: Color(0xFF262D31)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          labelStyle: const TextStyle(fontSize: 12),
        ),
        dividerTheme: const DividerThemeData(
          color: Color(0xFF1E2428),
          thickness: 1,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFF14181B),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFF262D31)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFF262D31)),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          ),
        ),
        snackBarTheme: const SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: Color(0xFF1E2428),
        ),
      ),
      home: GridScreen(store: store),
    );
  }
}
