import 'package:flutter/material.dart';
import 'package:lumberdash/lumberdash.dart';
import 'package:colorize_lumberdash/colorize_lumberdash.dart';
import 'package:signals/signals.dart';
import 'package:sparring/sparring.dart';
import 'package:ata_sparring/router/app_router.dart';
import 'package:ata_sparring/signals/tournament_signal.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  SignalsObserver.instance = null;
  // Initialize logging
  putLumberdashToWork(withClients: [ColorizeLumberdash()]);

  // Initialize sparring package's match system (loads matches, sets up persistence & remote control)
  await initMatchSystem();
  logMessage(
    'main: initMatchSystem complete, matchesSignal has ${matchesSignal.value.length} matches',
  );

  // Load tournament-specific data (competitors)
  await loadTournamentData();
  logMessage(
    'main: loadTournamentData complete, loaded ${competitorsSignal.value.length} competitors',
  );

  runApp(const MyApp());
}

@pragma('vm:entry-point')
void secondaryMain() {
  WidgetsFlutterBinding.ensureInitialized();
  SignalsObserver.instance = null;
  putLumberdashToWork(withClients: [ColorizeLumberdash()]);

  runApp(const MaterialApp(debugShowCheckedModeBanner: false, home: PresentationScreen()));
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  final _appRouter = AppRouter();

  @override
  Widget build(BuildContext context) {
    final initialRoute = WidgetsBinding.instance.platformDispatcher.defaultRouteName;

    if (initialRoute == '/presentation') {
      return const MaterialApp(debugShowCheckedModeBanner: false, home: PresentationScreen());
    }

    return MaterialApp.router(
      title: 'ATA Sparring',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      routerConfig: _appRouter.config(),
    );
  }
}
