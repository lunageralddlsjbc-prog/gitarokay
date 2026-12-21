import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'models/song.dart';
import 'screens/home_screen.dart';
import 'services/song_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();
  Hive.registerAdapter(SongAdapter());
  final repository = HiveSongRepository();
  await repository.getAll(); // ensure box is opened

  runApp(GitaraOkayApp(repository: repository));
}

class GitaraOkayApp extends StatelessWidget {
  final SongRepository repository;

  const GitaraOkayApp({super.key, required this.repository});

  @override
  Widget build(BuildContext context) {
    final darkTheme = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: ColorScheme.fromSeed(
        seedColor: Colors.green,
        brightness: Brightness.dark,
      ),
    );

    return MaterialApp(
      title: 'GitaraOkay',
      debugShowCheckedModeBanner: false,
      theme: darkTheme,
      home: HomeScreen(repository: repository),
    );
  }
}
