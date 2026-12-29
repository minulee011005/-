import 'package:shared_preferences/shared_preferences.dart';

/// 연습 설정을 이 기기에만 기억해요 (곡마다 빠르기와 박자, 공통으로 소리·보정).
///
/// 곡 데이터(Supabase)에는 아무것도 저장하지 않아요.
class PracticePrefs {
  const PracticePrefs({
    this.bpm = 90,
    this.beatsPerBar = 4,
    this.beatsPerChord = 4,
    this.sound = true,
    this.latencyMs,
    this.followBySound = false,
    this.useModel = true,
  });

  final double bpm;
  final int beatsPerBar;
  final int beatsPerChord;
  final bool sound;

  /// 박자 판정 보정(ms). 직접 정한 적이 없으면 null.
  final int? latencyMs;

  /// 다음 코드가 들리면 넘어갈지 (아니면 정해진 박자 수로).
  final bool followBySound;

  /// 코드 판정을 학습 모델로 할지 (아니면 규칙으로).
  final bool useModel;

  static Future<PracticePrefs> load(String songId) async {
    try {
      final p = await SharedPreferences.getInstance();
      final bar = p.getInt('practice.bar.$songId') ?? 4;
      return PracticePrefs(
        bpm: p.getDouble('practice.bpm.$songId') ?? 90,
        beatsPerBar: bar,
        beatsPerChord: p.getInt('practice.chord.$songId') ?? bar,
        sound: p.getBool('practice.sound') ?? true,
        latencyMs: p.getInt('practice.latencyMs'),
        followBySound: p.getBool('practice.followBySound') ?? false,
        useModel: p.getBool('practice.useModel') ?? true,
      );
    } catch (_) {
      return const PracticePrefs();
    }
  }

  Future<void> save(String songId) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setDouble('practice.bpm.$songId', bpm);
      await p.setInt('practice.bar.$songId', beatsPerBar);
      await p.setInt('practice.chord.$songId', beatsPerChord);
      await p.setBool('practice.sound', sound);
      await p.setBool('practice.followBySound', followBySound);
      await p.setBool('practice.useModel', useModel);
      if (latencyMs != null) await p.setInt('practice.latencyMs', latencyMs!);
    } catch (_) {
      // 저장이 안 돼도 연습은 계속할 수 있어요.
    }
  }
}
