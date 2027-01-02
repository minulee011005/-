import 'package:material_ui/material_ui.dart';

import '../data/admin_auth.dart';
import '../data/cloud/cloud_store.dart';
import '../data/song_events.dart';
import '../data/song_repository.dart';
import '../models/song.dart';
import '../practice/daily_plan_sheet.dart';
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

  /// 인터넷에서 목록을 받는 저장소가 이번에 못 받았는지.
  bool get _fetchFailed {
    final Object repo = widget.repository;
    return AdminAuth.showPreview && repo is FetchStatus && repo.lastFetchFailed;
  }

  /// 연습 기록을 보고 오늘 할 연습을 알려 주는 창.
  Future<void> _showToday() async {
    final List<Song> songs;
    try {
      songs = await _songsFuture;
    } catch (_) {
      return;
    }
    if (!mounted) return;
    await showTodaySheet(
      context,
      songs: songs,
      onOpen: (song, item) async {
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => SongDetailScreen(
              song: song,
              repository: widget.repository,
              plan: item,
            ),
          ),
        );
        if (mounted) _reload();
      },
    );
  }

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
    SongEvents.changed.addListener(_onSongsChanged);
    AdminAuth.canEdit.addListener(_onAdminChanged);
  }

  // 로그인/로그아웃하면 '확인 전' 표시를 다시 그려요.
  void _onAdminChanged() {
    if (mounted) setState(() {});
  }

  void _onSongsChanged() {
    if (mounted) _reload();
  }

  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    SongEvents.changed.removeListener(_onSongsChanged);
    AdminAuth.canEdit.removeListener(_onAdminChanged);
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

  Future<void> _showSignIn() async {
    await showDialog<void>(
      context: context,
      builder: (_) => const _AdminSignInDialog(),
    );
  }

  Future<void> _confirmSignOut() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('관리자 로그아웃'),
        content: const Text('로그아웃하면 곡 등록 버튼이 사라져요.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('로그아웃'),
          ),
        ],
      ),
    );
    if (ok == true) await AdminAuth.signOut();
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
        actions: [
          // 아직 시험 중이라 관리자에게만 보여요 (연습 모드와 같이).
          if (AdminAuth.showPreview)
            IconButton(
              tooltip: '오늘의 연습',
              icon: Icon(Icons.event_available, color: scheme.primary),
              onPressed: _showToday,
            ),
          if (AdminAuth.online)
            ValueListenableBuilder<bool>(
              valueListenable: AdminAuth.canEdit,
              builder: (context, canEdit, _) => IconButton(
                tooltip: canEdit ? '관리자 로그아웃' : '관리자 로그인',
                icon: Icon(
                  canEdit ? Icons.lock_open : Icons.lock_outline,
                  color: canEdit ? scheme.primary : scheme.outline,
                ),
                onPressed: canEdit ? _confirmSignOut : _showSignIn,
              ),
            ),
          const SizedBox(width: 4),
        ],
      ),
      // 새 곡 등록은 누구나 할 수 있어요.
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
                    _fetchFailed &&
                    (snapshot.data?.isNotEmpty ?? false)
                // 인터넷이 끊겼지만 전에 받아 둔 목록이 있을 때
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
                    child: Row(
                      children: [
                        Icon(Icons.wifi_off, size: 16, color: scheme.error),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '인터넷에 연결되지 않아서, 전에 받아 둔 목록을 보여 주고 있어요.',
                            style: TextStyle(fontSize: 12, color: scheme.error),
                          ),
                        ),
                        TextButton(
                          onPressed: _reload,
                          child: const Text('다시 불러오기'),
                        ),
                      ],
                    ),
                  )
                : snapshot.connectionState == ConnectionState.done &&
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
                final repo = widget.repository;
                // 관리자에게만: 아직 확인 안 한 곡(다른 사람이 등록한 곡)을 맨 위에.
                final admin = AdminAuth.online && AdminAuth.canEdit.value;
                final filtered = _filter(snapshot.data ?? const []);
                final songs = admin
                    ? [
                        ...filtered.where((s) => repo.isUnreviewed(s.id)),
                        ...filtered.where((s) => !repo.isUnreviewed(s.id)),
                      ]
                    : filtered;
                if (songs.isEmpty) {
                  // 왜 비었는지 가려서 알려 줘요: 못 받았는지, 검색에 안 걸렸는지,
                  // 아직 곡이 없는지.
                  final none = snapshot.data?.isEmpty ?? true;
                  final failed = none && _fetchFailed;
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Opacity(opacity: 0.35, child: BrandLogo(width: 140)),
                          const SizedBox(height: 16),
                          Text(
                            failed
                                ? '곡 목록을 불러오지 못했어요.\n인터넷 연결을 확인하고 다시 불러와 주세요.'
                                : !none || !AdminAuth.showPreview
                                ? '검색 결과가 없어요.'
                                : '아직 등록된 곡이 없어요.\n아래 "새 곡"으로 첫 곡을 등록해 보세요.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: scheme.onSurfaceVariant),
                          ),
                          if (failed) ...[
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              onPressed: _reload,
                              icon: const Icon(Icons.refresh, size: 18),
                              label: const Text('다시 불러오기'),
                            ),
                          ],
                        ],
                      ),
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
                    final unreviewed = admin && repo.isUnreviewed(song.id);
                    return ListTile(
                      tileColor: unreviewed ? scheme.primaryContainer : null,
                      leading: const SoundholeBadge(),
                      title: Text(
                        song.title,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 17,
                        ),
                      ),
                      subtitle: unreviewed
                          ? Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.error,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '확인 전',
                                    style: TextStyle(
                                      color: scheme.onError,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Flexible(child: Text(song.artist)),
                              ],
                            )
                          : Text(song.artist),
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
                        // 관리자가 눌러 보면 '확인함'으로 바뀌어요.
                        if (unreviewed) repo.markReviewed(song.id);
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

/// 관리자(곡 등록하는 사람) 로그인 창.
class _AdminSignInDialog extends StatefulWidget {
  const _AdminSignInDialog();

  @override
  State<_AdminSignInDialog> createState() => _AdminSignInDialogState();
}

class _AdminSignInDialogState extends State<_AdminSignInDialog> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await AdminAuth.signIn(_email.text, _password.text);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('관리자 로그인'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('곡을 등록하는 사람만 로그인해요. 곡 보기는 로그인 없이 돼요.'),
          const SizedBox(height: 12),
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            decoration: const InputDecoration(labelText: '이메일'),
          ),
          TextField(
            controller: _password,
            obscureText: true,
            autofillHints: const [AutofillHints.password],
            decoration: const InputDecoration(labelText: '비밀번호'),
            onSubmitted: (_) => _busy ? null : _submit(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? '확인 중…' : '로그인'),
        ),
      ],
    );
  }
}
