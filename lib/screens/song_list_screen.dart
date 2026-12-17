import 'package:material_ui/material_ui.dart';

import '../data/cloud/cloud_store.dart';
import '../data/song_repository.dart';
import '../models/song.dart';
import '../theme/brand.dart';
import '../utils/hangul_search.dart';
import 'song_detail_screen.dart';
import 'song_editor_screen.dart';

/// 첫 화면: 곡 목록 + 검색.
class SongListScreen extends StatefulWidget {
  const SongListScreen({super.key, required this.repository});

  final SongRepository repository;

  @override
  State<SongListScreen> createState() => _SongListScreenState();
}

class _SongListScreenState extends State<SongListScreen> {
  late Future<List<Song>> _songsFuture = widget.repository.fetchSongs();

  void _reload() {
    final next = widget.repository.fetchSongs();
    setState(() {
      _songsFuture = next;
    });
  }

  @override
  void initState() {
    super.initState();
    // 온라인 목록이 늦게 도착하거나 바뀌면 다시 불러와요.
    CloudStore.listen(() {
      if (mounted) _reload();
    });
  }

  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<Song> _filter(List<Song> songs) {
    if (_query.trim().isEmpty) return songs;
    return songs
        .where(
          (s) =>
              HangulSearch.matches(s.title, _query) ||
              HangulSearch.matches(s.artist, _query),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        titleSpacing: 12,
        title: Row(
          children: [
            const BrandLogo(width: 58),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '여주린노',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 22),
                  ),
                  const Slogan(),
                ],
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final added = await Navigator.of(context).push<Song>(
            MaterialPageRoute(
              builder: (_) => SongEditorScreen(repository: widget.repository),
            ),
          );
          if (added != null) _reload();
        },
        icon: const Icon(Icons.add),
        label: const Text('새 곡'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: SearchBar(
              controller: _searchController,
              hintText: '곡 제목, 가수 검색',
              leading: const Icon(Icons.search),
              trailing: [
                if (_query.isNotEmpty)
                  IconButton(
                    tooltip: '지우기',
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      _searchController.clear();
                      setState(() => _query = '');
                    },
                  ),
              ],
              elevation: const WidgetStatePropertyAll(0),
              backgroundColor: const WidgetStatePropertyAll(Color(0xFFFBEBDD)),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          FutureBuilder<List<Song>>(
            future: _songsFuture,
            builder: (context, snapshot) =>
                snapshot.connectionState == ConnectionState.done &&
                    LocalSongRepository.cloudUnavailable
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Row(
                      children: [
                        const Icon(Icons.cloud_off, size: 16),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '직접 등록한 곡을 불러오지 못했어요. Claude에 로그인한 상태로 열어 주세요.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          Expanded(
            child: FutureBuilder<List<Song>>(
              future: _songsFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: BrandLogo(width: 120));
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Text('곡을 불러오지 못했어요.\n${snapshot.error}'),
                  );
                }
                final songs = _filter(snapshot.data ?? const []);
                if (songs.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Opacity(opacity: 0.35, child: BrandLogo(width: 140)),
                        const SizedBox(height: 16),
                        Text(
                          '검색 결과가 없어요.',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.only(bottom: 88),
                  itemCount: songs.length,
                  separatorBuilder: (_, _) =>
                      const Divider(height: 1, indent: 16, endIndent: 16),
                  itemBuilder: (context, i) {
                    final song = songs[i];
                    return ListTile(
                      leading: const SoundholeBadge(),
                      title: Text(
                        song.title,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 17,
                        ),
                      ),
                      subtitle: Text(song.artist),
                      trailing: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          'Key ${song.soundingKey}',
                          style: TextStyle(
                            color: scheme.onPrimaryContainer,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      onTap: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => SongDetailScreen(
                              song: song,
                              repository: widget.repository,
                            ),
                          ),
                        );
                        _reload();
                      },
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
