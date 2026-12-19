import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'screens/level_select_screen.dart';
import 'services/audio_manager.dart';
import 'services/cloud_sync_service.dart';
import 'services/leaderboard_service.dart';
import 'services/promo_config_service.dart';
import 'services/storage_manager.dart';

final ValueNotifier<bool> appThemeNotifier = ValueNotifier<bool>(false);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize persistent game progress storage
  final storage = StorageManager();
  await storage.init();
  storage.onSyncableMutation = () => CloudSyncService().scheduleDebouncedPush(storage);
  appThemeNotifier.value = storage.isLightTheme;
  unawaited(CloudSyncService().pullAndMerge(storage).then((merged) {
    if (merged) {
      appThemeNotifier.value = storage.isLightTheme;
    }
  }));
  unawaited(LeaderboardService().pingAndSyncAllGames(storage));
  await PromoConfigService().loadCached();
  unawaited(PromoConfigService().fetchPromoItems());

  // Set system UI overlay style
  _updateSystemOverlay(StorageManager().isLightTheme);

  // Lock to portrait mode for optimal ergonomic touch control
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]).then((_) {
    runApp(const BentoFlexApp());
  });
}

void _updateSystemOverlay(bool isLight) {
  SystemChrome.setSystemUIOverlayStyle(
    SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isLight ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: isLight ? const Color(0xFFF4F6FB) : const Color(0xFF13151F),
      systemNavigationBarIconBrightness: isLight ? Brightness.dark : Brightness.light,
    ),
  );
}

class BentoFlexApp extends StatefulWidget {
  const BentoFlexApp({super.key});

  @override
  State<BentoFlexApp> createState() => _BentoFlexAppState();
}

class _BentoFlexAppState extends State<BentoFlexApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      AudioManager().pauseBgm();
    } else if (state == AppLifecycleState.resumed) {
      AudioManager().resumeBgm();
      final storage = StorageManager();
      unawaited(CloudSyncService().pullAndMerge(storage).then((merged) {
        if (merged) {
          appThemeNotifier.value = storage.isLightTheme;
        }
      }));
      unawaited(LeaderboardService().pingAndSyncAllGames(storage));
      unawaited(PromoConfigService().fetchPromoItems());
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: appThemeNotifier,
      builder: (context, isLight, _) {
        _updateSystemOverlay(isLight);
        return MaterialApp(
          title: 'BentoFlex: Shape & Pack',
          debugShowCheckedModeBanner: false,
          themeMode: isLight ? ThemeMode.light : ThemeMode.dark,
          theme: ThemeData(
            brightness: Brightness.light,
            scaffoldBackgroundColor: const Color(0xFFF4F6FB),
            colorScheme: const ColorScheme.light(
              primary: Color(0xFFFF0055),
              secondary: Color(0xFF06D6A0),
              surface: Colors.white,
              error: Color(0xFFFF0055),
            ),
            appBarTheme: const AppBarTheme(
              backgroundColor: Colors.white,
              elevation: 0,
              centerTitle: false,
              iconTheme: IconThemeData(color: Color(0xFF1E2130)),
            ),
            fontFamily: 'Roboto',
          ),
          darkTheme: ThemeData(
            brightness: Brightness.dark,
            scaffoldBackgroundColor: const Color(0xFF13151F), // Dark lacquer bento base
            colorScheme: const ColorScheme.dark(
              primary: Color(0xFFFF0055), // Strawberry Coral
              secondary: Color(0xFF06D6A0), // Matcha Green
              surface: Color(0xFF1E2130),
              error: Color(0xFFFF0055),
            ),
            appBarTheme: const AppBarTheme(
              backgroundColor: Color(0xFF181B28),
              elevation: 0,
              centerTitle: false,
              iconTheme: IconThemeData(color: Colors.white),
            ),
            fontFamily: 'Roboto',
          ),
          home: const LevelSelectScreen(),
        );
      },
    );
  }
}
