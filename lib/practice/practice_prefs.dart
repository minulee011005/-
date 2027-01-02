import 'package:shared_preferences/shared_preferences.dart';

/// 연습 설정을 이 기기에만 기억해요 (곡마다 빠르기와 박자, 공통으로 소리·보정).
///
/// 곡 데이터(Supabase)에는 아무것도 저장하지 않아요.
class PracticePrefs {
  const PracticePrefs({
    this.bpm = 90,
    this.homeBpm,
    this.beatsPerBar = 4,
    this.beatsPerChord = 4,
    this.sound = true,
    this.latencyMs,
    this.followBySound = false,
    this.useModel = true,
    this.strum,
  });

  final double bpm;

  /// 원래 빠르기 (느리게 연습하다가 돌아갈 빠르기). 정한 적이 없으면 null.
  final double? homeBpm;
  final int beatsPerBar;
  final int beatsPerChord;
  final bool sound;

  /// 박자 판정 보정(ms). 직접 정한 적이 없으면 null.
  final int? latencyMs;

  /// 다음 코드가 들리면 넘어갈지 (아니면 정해진 박자 수로).
  final bool followBySound;

  /// 코드 판정을 학습 모델로 할지 (아니면 규칙으로).
  final bool useModel;

  /// 이 곡에 골라 둔 스트로크 패턴 ([StrumPattern.code]). 없으면 null.
  final String? strum;

  /// [songBpm]: 곡에 적힌 빠르기. 이 기기에서 빠르기를 바꾼 적이 없을 때 써요.
  static Future<PracticePrefs> load(String songId, {int? songBpm}) async {
    final fallback = songBpm?.toDouble() ?? 90;
    try {
      final p = await SharedPreferences.getInstance();
      final bar = p.getInt('practice.bar.$songId') ?? 4;
      return PracticePrefs(
        bpm: p.getDouble('practice.bpm.$songId') ?? fallback,
        // 곡에 빠르기가 적혀 있으면 그게 원래 빠르기예요.
        homeBpm: songBpm?.toDouble() ?? p.getDouble('practice.home.$songId'),
        beatsPerBar: bar,
        beatsPerChord: p.getInt('practice.chord.$songId') ?? bar,
        sound: p.getBool('practice.sound') ?? true,
        latencyMs: p.getInt('practice.latencyMs'),
        followBySound: p.getBool('practice.followBySound') ?? false,
        useModel: p.getBool('practice.useModel') ?? true,
        strum: p.getString('practice.strum.$songId'),
      );
    } catch (_) {
      return PracticePrefs(bpm: fallback, homeBpm: songBpm?.toDouble());
    }
  }

  Future<void> save(String songId) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setDouble('practice.bpm.$songId', bpm);
      if (homeBpm != null) {
        await p.setDouble('practice.home.$songId', homeBpm!);
      }
      await p.setInt('practice.bar.$songId', beatsPerBar);
      await p.setInt('practice.chord.$songId', beatsPerChord);
      await p.setBool('practice.sound', sound);
      await p.setBool('practice.followBySound', followBySound);
      await p.setBool('practice.useModel', useModel);
      if (latencyMs != null) await p.setInt('practice.latencyMs', latencyMs!);
      if (strum != null) {
        await p.setString('practice.strum.$songId', strum!);
      } else {
        await p.remove('practice.strum.$songId');
      }
    } catch (_) {
      // 저장이 안 돼도 연습은 계속할 수 있어요.
    }
  }
}
