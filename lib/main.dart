import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config/supabase_config.dart';
import 'data/admin_auth.dart';
import 'data/song_repository.dart';
import 'data/supabase_song_repository.dart';
import 'screens/splash_screen.dart';
import 'theme/brand.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SongRepository repository = const LocalSongRepository();
  if (SupabaseConfig.enabled) {
    try {
      await Supabase.initialize(
        url: SupabaseConfig.url,
        publishableKey: SupabaseConfig.publishableKey,
      );
      AdminAuth.attach();
      repository = SupabaseSongRepository();
    } catch (_) {
      // 연결이 안 되면 앱 안의 곡만으로 열어요.
      AdminAuth.connectFailed = true;
    }
  }
  runApp(ChordApp(repository: repository));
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
