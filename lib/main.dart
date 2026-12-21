import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:provider/provider.dart';
import 'models/song.dart';
import 'providers/settings_provider.dart';
import 'screens/home_screen.dart';
import 'services/song_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();
  Hive.registerAdapter(SongAdapter());

  final settingsProvider = SettingsProvider();
  await settingsProvider.init();

  final repository = HiveSongRepository();
  await repository.getAll();

  runApp(GitaraOkayApp(
    repository: repository,
    settingsProvider: settingsProvider,
  ));
}

class GitaraOkayApp extends StatelessWidget {
  final SongRepository repository;
  final SettingsProvider settingsProvider;

  const GitaraOkayApp({
    super.key,
    required this.repository,
    required this.settingsProvider,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<SettingsProvider>.value(
          value: settingsProvider,
        ),
      ],
      child: Consumer<SettingsProvider>(
        builder: (context, settings, _) {
          return MaterialApp(
            title: 'GitaraOkay',
            debugShowCheckedModeBanner: false,
            theme: settings.themeData,
            home: HomeScreen(repository: repository),
          );
        },
      ),
    );
  }
}
