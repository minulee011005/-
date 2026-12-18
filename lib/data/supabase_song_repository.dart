import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/song.dart';
import 'song_events.dart';
import 'song_repository.dart';

/// Supabase(온라인 데이터베이스)에 곡을 저장하고 불러와요.
///
/// 누구나 로그인 없이 곡을 볼 수 있고, 저장은 관리자로 로그인했을 때만 돼요.
/// 표 구조와 권한 규칙은 supabase/setup.sql 에 있어요.
class SupabaseSongRepository implements SongRepository {
  SupabaseSongRepository() {
    _subscribe();
  }

  static const _table = 'songs';

  SupabaseClient get _db => Supabase.instance.client;

  /// 마지막으로 받은 곡들. 인터넷이 잠깐 끊겨도 목록이 사라지지 않게.
  final Map<String, Song> _cache = {};

  void _subscribe() {
    try {
      _db
          .channel('public:songs')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: _table,
            callback: (_) => SongEvents.notify(),
          )
          .subscribe();
    } catch (_) {
      // 실시간 알림이 안 돼도 목록은 다시 열 때 새로 받아요.
    }
  }

  @override
  Future<List<Song>> fetchSongs() async {
    try {
      final rows = await _db.from(_table).select('id, data');
      _cache.clear();
      for (final row in rows) {
        try {
          final data = (row['data'] as Map).cast<String, Object?>();
          final song = Song.fromJson({...data, 'id': row['id']});
          _cache[song.id] = song;
        } catch (_) {}
      }
    } catch (_) {
      // 못 받으면 마지막으로 받은 목록을 보여줘요.
    }
    // 예시 곡(아리랑 등)은 넣지 않고, 등록한 곡만 보여줘요.
    final songs = _cache.values.toList();
    songs.sort((a, b) => a.title.compareTo(b.title));
    return songs;
  }

  @override
  Future<bool> saveSong(Song song) async {
    final body = song.toJson();
    try {
      if (_cache.containsKey(song.id)) {
        // 이미 있는 곡 고치기: 관리자만 돼요 (Supabase 규칙).
        await _db.from(_table).update({'data': body}).eq('id', song.id);
      } else {
        // 새 곡: 누구나 등록할 수 있어요.
        try {
          await _db.from(_table).insert({'id': song.id, 'data': body});
        } on PostgrestException catch (e) {
          // 이미 들어간 곡(다시 시도한 경우)이면 아래에서 내용이 같은지 확인해요.
          if (e.code != '23505') rethrow;
        }
      }
      // 진짜로 들어갔는지 다시 읽어서 확인해요.
      final row = await _db
          .from(_table)
          .select('data')
          .eq('id', song.id)
          .maybeSingle();
      final got = (row?['data'] as Map?)?.cast<String, Object?>();
      final ok =
          got != null &&
          got['sheet'] == body['sheet'] &&
          got['title'] == body['title'] &&
          got['capo'] == body['capo'];
      if (ok) _cache[song.id] = song;
      return ok;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> deleteSong(String id) async {
    try {
      // 관리자만 지울 수 있어요 (Supabase 규칙).
      await _db.from(_table).delete().eq('id', id);
      final row = await _db
          .from(_table)
          .select('id')
          .eq('id', id)
          .maybeSingle();
      if (row != null) return false;
      _cache.remove(id);
      return true;
    } catch (_) {
      return false;
    }
  }
}
