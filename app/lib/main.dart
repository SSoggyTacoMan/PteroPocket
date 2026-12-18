import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import 'app_state.dart';
import 'screens/connect_screen.dart';
import 'screens/servers_screen.dart';
import 'theme.dart';
import 'widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.light,
      systemNavigationBarContrastEnforced: false,
    ),
  );
  await SentryFlutter.init(
    (options) {
      options.dsn = const String.fromEnvironment(
        'SENTRY_DSN',
        defaultValue:
            'https://6449efe71422f448ea1a429252efc3af@o4512544192856064.ingest.de.sentry.io/4512621609025616',
      );
      options.environment = const String.fromEnvironment(
        'SENTRY_ENVIRONMENT',
        defaultValue: kReleaseMode ? 'production' : 'development',
      );
      options.release = 'pteropocket@1.0.0+1';
      options.sendDefaultPii = false;
      options.tracesSampleRate = kReleaseMode ? 0.1 : 1.0;
    },
    appRunner: () => runApp(SentryWidget(child: const PteropocketApp())),
  );
}

class PteropocketApp extends StatefulWidget {
  const PteropocketApp({super.key});

  @override
  State<PteropocketApp> createState() => _PteropocketAppState();
}

class _PteropocketAppState extends State<PteropocketApp>
    with WidgetsBindingObserver {
  final AppState app = AppState();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    app.bootstrap();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    app.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      app.startPolling();
      app.refreshStats();
    } else if (state == AppLifecycleState.paused) {
      app.stopPolling();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Pteropocket',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: AnimatedBuilder(
        animation: app,
        builder: (context, _) {
          if (app.booting) return const SplashScreen();
          if (app.account == null) return ConnectScreen(app: app);
          return ServersScreen(app: app);
        },
      ),
    );
  }
}

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Palette.bg,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            BrandMark(size: 66),
            SizedBox(height: 18),
            Text('Pteropocket', style: T.title),
          ],
        ),
      ),
    );
  }
}
