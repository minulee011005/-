import '../models/song.dart';
import 'sample_songs.dart';

/// 곡 목록을 가져오는 곳.
///
/// 지금은 앱 안에 들어 있는 예시 곡을 쓰고,
/// 다음 단계에서 Supabase(온라인 데이터베이스)에서 가져오는 버전으로 바꿀 예정이에요.
abstract class SongRepository {
  Future<List<Song>> fetchSongs();
}

class LocalSongRepository implements SongRepository {
  const LocalSongRepository();

  @override
  Future<List<Song>> fetchSongs() async {
    final songs = [...sampleSongs];
    songs.sort((a, b) => a.title.compareTo(b.title));
    return songs;
  }
}
