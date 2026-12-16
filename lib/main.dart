import 'package:material_ui/material_ui.dart';

import 'data/song_repository.dart';
import 'screens/splash_screen.dart';
import 'theme/brand.dart';

void main() {
  runApp(const ChordApp());
}

class ChordApp extends StatelessWidget {
  const ChordApp({super.key, this.repository = const LocalSongRepository()});

  final SongRepository repository;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '여주린노',
      debugShowCheckedModeBanner: false,
      theme: Brand.theme(),
      home: SplashScreen(repository: repository),
    );
  }
}
