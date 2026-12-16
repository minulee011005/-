import 'package:material_ui/material_ui.dart';

import 'data/song_repository.dart';
import 'screens/song_list_screen.dart';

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
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFE0703A)),
        fontFamily: 'Pretendard',
        useMaterial3: true,
      ),
      home: SongListScreen(repository: repository),
    );
  }
}
