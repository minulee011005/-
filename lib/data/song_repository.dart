import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/song.dart';
import 'cloud/cloud_store.dart';
import 'sample_songs.dart';

/// 곡 목록을 가져오고 저장하는 곳.
///
/// 지금은 앱 안에 들어 있는 곡 + 휴대폰에 저장한 곡(직접 편집/추가한 곡)을 써요.
/// 나중에 Supabase(온라인 데이터베이스) 버전으로 바꿀 수 있어요.
abstract class SongRepository {
  Future<List<Song>> fetchSongs();

  /// 곡을 저장해요. 같은 id가 있으면 덮어써요.
  /// 앱을 다시 켜도 남도록 저장됐으면 true.
  Future<bool> saveSong(Song song);

  /// 곡을 지워요. 지웠으면 true.
  Future<bool> deleteSong(String id);

  /// 관리자가 아직 확인하지 않은 곡(다른 사람이 등록한 곡)인지.
  bool isUnreviewed(String id) => false;

  /// 관리자가 곡을 확인했다고 표시해요.
  Future<void> markReviewed(String id) async {}
}

/// 곡 목록을 인터넷에서 받아 오는 저장소가 "이번에는 못 받았다"고 알려 주는 길.
///
/// 목록이 비어 보일 때, 곡이 정말 없는 것인지 인터넷이 안 돼서 못 받은 것인지
/// 화면이 가려서 보여 주려고 써요.
abstract interface class FetchStatus {
  /// 마지막 [SongRepository.fetchSongs]가 실패했으면 true
  /// (그때 돌려준 목록은 그 전에 받아 둔 것이거나 빈 목록이에요).
  bool get lastFetchFailed;
}

class LocalSongRepository implements SongRepository {
  const LocalSongRepository();

  static const _key = 'user_songs_v1';

  /// 저장소를 못 쓰는 환경(테스트 등)에서도 앱을 켜 둔 동안은 유지되게.
  static final Map<String, Song> _memory = {};
  static bool _loaded = false;

  /// 웹에서 온라인 저장 공간을 읽지 못했으면 true (로그아웃 상태 등).
  static bool cloudUnavailable = false;

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null) return;
      for (final j in jsonDecode(raw) as List) {
        final song = Song.fromJson((j as Map).cast<String, Object?>());
        _memory.putIfAbsent(song.id, () => song);
      }
    } catch (_) {
      // 저장소를 못 쓰면 앱 안의 곡만 보여줘요.
    }
  }

  /// 웹 미리보기: 온라인에 저장된 곡을 매번 다시 확인해요 (온라인 쪽이 우선).
  Future<void> _mergeCloud() async {
    final cloud = await CloudStore.load();
    cloudUnavailable = kIsWeb && cloud == null;
    for (final j in cloud ?? const []) {
      try {
        final song = Song.fromJson((j as Map).cast<String, Object?>());
        _memory[song.id] = song;
      } catch (_) {}
    }
  }

  @override
  Future<List<Song>> fetchSongs() async {
    await _load();
    await _mergeCloud();
    final byId = {for (final s in sampleSongs) s.id: s, ..._memory};
    final songs = byId.values.toList();
    songs.sort((a, b) => a.title.compareTo(b.title));
    return songs;
  }

  @override
  Future<bool> saveSong(Song song) async {
    await _load();
    _memory[song.id] = song;
    // 웹 미리보기에서는 온라인 저장 공간에 들어가야만 저장 성공이에요.
    if (kIsWeb) return CloudStore.save(song.id, song.toJson());
    try {
      final prefs = await SharedPreferences.getInstance();
      return await prefs.setString(
        _key,
        jsonEncode([for (final s in _memory.values) s.toJson()]),
      );
    } catch (_) {
      return false;
    }
  }

  // 휴대폰에만 저장하는 경우는 '확인 전' 곡이 없어요.
  @override
  bool isUnreviewed(String id) => false;

  @override
  Future<void> markReviewed(String id) async {}

  @override
  Future<bool> deleteSong(String id) async {
    await _load();
    if (_memory.remove(id) == null) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      return await prefs.setString(
        _key,
        jsonEncode([for (final s in _memory.values) s.toJson()]),
      );
    } catch (_) {
      return false;
    }
  }
}
