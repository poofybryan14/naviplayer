import 'dart:async';
import 'dart:io' show exit;
import 'dart:ui' show PlatformDispatcher;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'screens/home_screen.dart';
import 'screens/settings_screen.dart';
import 'services/audio_handler.dart';
import 'services/cover_cache.dart';
import 'services/crash_log.dart';
import 'state/app_state.dart';

void main() {
  runZonedGuarded(() {
    WidgetsFlutterBinding.ensureInitialized();

    // Toute erreur non gérée est journalisée au lieu de passer inaperçue
    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      CrashLog.write('Flutter', details.exception, details.stack);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      CrashLog.write('Plateforme', error, stack);
      return true;
    };

    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarIconBrightness: Brightness.light,
    ));

    // Plafonne les images décodées gardées en RAM
    PaintingBinding.instance.imageCache
      ..maximumSize = 150
      ..maximumSizeBytes = 80 << 20; // 80 Mo

    // L'interface s'affiche tout de suite ; les services démarrent ensuite
    runApp(const Bootstrap());
  }, (error, stack) => CrashLog.write('Zone', error, stack));
}

class Bootstrap extends StatefulWidget {
  const Bootstrap({super.key});

  @override
  State<Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends State<Bootstrap> {
  MusicHandler? _handler;
  String _step = 'Démarrage…';
  Object? _error;
  bool _slow = false;
  Timer? _slowTimer;

  @override
  void initState() {
    super.initState();
    _slowTimer = Timer(const Duration(seconds: 8), () {
      if (mounted && _handler == null) setState(() => _slow = true);
    });
    _boot();
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    super.dispose();
  }

  void _setStep(String s) {
    if (mounted) setState(() => _step = s);
  }

  Future<void> _boot() async {
    try {
      _setStep('Pochettes…');
      await CoverCache.init();

      _setStep('Service audio…');
      final handler = await AudioService.init<MusicHandler>(
        builder: () => MusicHandler(),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.example.navidrome_player.audio',
          androidNotificationChannelName: 'Lecture audio',
          androidNotificationOngoing: true,
          artDownscaleWidth: 512,
          artDownscaleHeight: 512,
        ),
      );
      if (!mounted) return;
      setState(() => _handler = handler);
    } catch (e, st) {
      CrashLog.write('Démarrage ($_step)', e, st);
      if (mounted) setState(() => _error = e);
    } finally {
      _slowTimer?.cancel();
    }
  }

  @override
  Widget build(BuildContext context) {
    final handler = _handler;
    if (handler != null) {
      return ChangeNotifierProvider(
        create: (_) => AppState(handler)..init(),
        child: const NaviApp(),
      );
    }

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: Colors.deepPurple,
        scaffoldBackgroundColor: Colors.black,
      ),
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_error == null)
                  const CircularProgressIndicator()
                else
                  const Icon(Icons.error_outline, size: 48),
                const SizedBox(height: 16),
                Text(
                  _error == null ? _step : 'Échec au démarrage ($_step)\n$_error',
                  textAlign: TextAlign.center,
                ),
                if (_error != null || _slow) ...[
                  const SizedBox(height: 16),
                  Text(
                    _error == null
                        ? 'Le démarrage est plus long que prévu. Si rien ne se passe, '
                        'fermez complètement l’application puis relancez-la.'
                        : 'Fermez complètement l’application puis relancez-la.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => exit(0),
                    child: const Text('Fermer l’application'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class NaviApp extends StatelessWidget {
  const NaviApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NaviPlayer',
      debugShowCheckedModeBanner: false,
      locale: const Locale('fr'),
      supportedLocales: const [Locale('fr'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: Colors.deepPurple,
        scaffoldBackgroundColor: Colors.black,
      ),
      home: Consumer<AppState>(
        builder: (context, app, _) {
          if (!app.loaded) {
            return const Scaffold(body: Center(child: CircularProgressIndicator()));
          }
          if (app.api == null || app.library == null) {
            return const SettingsScreen(firstRun: true);
          }
          return HomeScreen(key: ValueKey(app.api.hashCode));
        },
      ),
    );
  }
}