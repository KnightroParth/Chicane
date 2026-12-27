import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/map_screen.dart';
import 'services/app_logger.dart';
import 'services/ride_store.dart';
import 'src/rust/frb_generated.dart';
import 'theme/chicane_glass.dart';
import 'theme/chicane_theme.dart';

Future<void> main() async {
  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      await AppLogger.instance.init();

      FlutterError.onError = (details) {
        AppLogger.instance.error(
          'flutter',
          details.exceptionAsString(),
          details.stack,
        );
        FlutterError.presentError(details);
      };

      PlatformDispatcher.instance.onError = (error, stack) {
        AppLogger.instance.error('platform', error, stack);
        return true;
      };

      await LiquidGlassShader.warmUp();
      AppLogger.instance.info(
        'glass',
        LiquidGlassShader.isAvailable
            ? 'Liquid Glass GLSL shader active (Impeller)'
            : 'Liquid Glass shader unavailable, using blur fallback',
      );

      try {
        await RustLib.init();
        AppLogger.instance.info('rust', 'RustLib initialized');
      } catch (err, stack) {
        AppLogger.instance.error('rust', err, stack);
      }

      await RideStore.instance.init();

      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]);
      runApp(const ChicaneApp());
    },
    (error, stack) {
      AppLogger.instance.error('zone', error, stack);
    },
  );
}

class ChicaneApp extends StatefulWidget {
  const ChicaneApp({super.key});

  @override
  State<ChicaneApp> createState() => _ChicaneAppState();
}

class _ChicaneAppState extends State<ChicaneApp> {
  bool _isDark = true;

  void _toggleTheme() {
    setState(() {
      _isDark = !_isDark;
    });
    AppLogger.instance.info('ui', 'Map theme switched to ${_isDark ? "dark" : "daylight"}');
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Chicane',
      debugShowCheckedModeBanner: false,
      theme: ChicaneTheme.daylight(),
      darkTheme: ChicaneTheme.dark(),
      themeMode: _isDark ? ThemeMode.dark : ThemeMode.light,
      home: MapScreen(
        isDark: _isDark,
        onToggleTheme: _toggleTheme,
      ),
    );
  }
}
