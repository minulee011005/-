/// 스트로크 한 자리: 내려치기, 올려치기, 안 치기(손만 지나가요).
enum Stroke { down, up, rest }

/// 한 마디의 스트로크 패턴 (오른손을 언제 내리고 올리는지).
///
/// 한 박을 둘로 나눠요 (8분음표). 박에서는 손이 내려가고 박과 박 사이에서는 올라와요.
/// 손은 계속 위아래로 움직이고, 패턴은 그 가운데 어느 자리에서 줄을 치는지예요.
/// 그래서 박 자리는 내려치기 아니면 안 치기, 사이 자리는 올려치기 아니면 안 치기예요.
///
/// 화면에 보여 주기만 해요. 패턴대로 쳤는지는 판정하지 않아요 (마이크로 친 순간을
/// 찾는 것이 스트로크 열에 일곱쯤이라, 빠진 것을 짚어 말하면 틀린 말이 많아져요).
class StrumPattern {
  const StrumPattern(this.slots, {this.name});

  /// 자리마다의 스트로크. 길이는 박 수의 두 배예요.
  final List<Stroke> slots;

  /// 고르는 창에 보여 줄 이름. 직접 만든 패턴이면 null.
  final String? name;

  /// 한 박을 몇 자리로 나누는지.
  static const perBeat = 2;

  /// 한 마디의 박 수.
  int get beats => slots.length ~/ perBeat;

  /// 글자로 적은 것: D 내려치기, U 올려치기, - 안 치기. 예: "D-DU-UDU"
  String get code => [
    for (final s in slots)
      switch (s) {
        Stroke.down => 'D',
        Stroke.up => 'U',
        Stroke.rest => '-',
      },
  ].join();

  /// 줄을 한 번도 안 치는 패턴인지.
  bool get isEmpty => slots.every((s) => s == Stroke.rest);

  /// [code]로 적은 것을 읽어요. 읽을 수 없으면 null.
  ///
  /// 박 자리에 올려치기나 사이 자리에 내려치기가 적혀 있으면 읽지 않아요
  /// (손이 움직이는 방향과 맞지 않아요).
  static StrumPattern? parse(String? code, {String? name}) {
    if (code == null || code.isEmpty || code.length.isOdd) return null;
    final slots = <Stroke>[];
    for (var i = 0; i < code.length; i++) {
      final stroke = switch (code[i]) {
        'D' => Stroke.down,
        'U' => Stroke.up,
        '-' => Stroke.rest,
        _ => null,
      };
      if (stroke == null || stroke == (i.isEven ? Stroke.up : Stroke.down)) {
        return null;
      }
      slots.add(stroke);
    }
    final pattern = StrumPattern(slots, name: name);
    return pattern.isEmpty ? null : pattern;
  }

  /// [index]번 자리를 치거나 안 치게 바꾼 패턴 (직접 만들 때).
  StrumPattern toggled(int index) => StrumPattern([
    for (var i = 0; i < slots.length; i++)
      i != index
          ? slots[i]
          : slots[i] != Stroke.rest
          ? Stroke.rest
          : (i.isEven ? Stroke.down : Stroke.up),
  ]);

  /// 아무것도 안 치는 [beats]박짜리 패턴 (직접 만들기의 시작).
  factory StrumPattern.blank(int beats) =>
      StrumPattern(List.filled(beats * perBeat, Stroke.rest));

  /// 화살표로 적은 것. 박마다 띄어 써요. 예: "↓· ↓↑ ·↑ ↓↑"
  String get arrows => [
    for (var beat = 0; beat < beats; beat++)
      [
        for (var i = 0; i < perBeat; i++)
          switch (slots[beat * perBeat + i]) {
            Stroke.down => '↓',
            Stroke.up => '↑',
            Stroke.rest => '·',
          },
      ].join(),
  ].join(' ');

  /// 말로 읽은 것 (화면을 읽어 주는 기능용). 예: "다운, 쉬고, 다운, 업, ..."
  String get spoken => [
    for (final s in slots)
      switch (s) {
        Stroke.down => '다운',
        Stroke.up => '업',
        Stroke.rest => '쉬고',
      },
  ].join(', ');

  /// 박 [beatInBar]의 [half]번째 자리(0 박, 1 사이)가 몇 번 자리인지.
  static int slotOf(int beatInBar, int half) => beatInBar * perBeat + half;

  /// [beats]박자에서 고를 수 있는 패턴들. 쉬운 것부터예요.
  static List<StrumPattern> presets(int beats) => [
    for (final (name, code) in _presets[beats] ?? const <(String, String)>[])
      parse(code, name: name)!,
  ];

  /// [code]와 같은 미리 만든 패턴의 이름. 없으면 null.
  static String? nameOf(String code) {
    for (final list in _presets.values) {
      for (final (name, c) in list) {
        if (c == code) return name;
      }
    }
    return null;
  }

  static const _presets = <int, List<(String, String)>>{
    2: [('박마다 다운', 'D-D-'), ('다운 업 고르게', 'DUDU'), ('다운, 다운 업', 'D-DU')],
    3: [
      ('박마다 다운', 'D-D-D-'),
      ('다운, 다운 업, 다운 업', 'D-DUDU'),
      ('다운 업 고르게', 'DUDUDU'),
    ],
    4: [
      ('박마다 다운', 'D-D-D-D-'),
      ('다운, 다운 업 (두 번)', 'D-DUD-DU'),
      ('다운, 다운 업, 업 다운 업', 'D-DU-UDU'),
      ('다운, 다운, 다운 업, 다운 업', 'D-D-DUDU'),
      ('다운 업 고르게', 'DUDUDUDU'),
    ],
    6: [
      ('박마다 다운', 'D-D-D-D-D-D-'),
      ('첫 박과 넷째 박만 다운', 'D-----D-----'),
      ('다운, 다운, 다운 업 (두 번)', 'D-D-DUD-D-DU'),
    ],
  };

  @override
  bool operator ==(Object other) => other is StrumPattern && other.code == code;

  @override
  int get hashCode => code.hashCode;
}
