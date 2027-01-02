import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'practice_controller.dart';
import 'strum_pattern.dart';

/// 연습 막대에 스트로크 패턴을 화살표로 보여 줘요. 메트로놈이 돌면 지금 칠 자리가
/// 박에 맞춰 움직여요 (박에서 내려치는 자리, 반 박 뒤에 올려치는 자리).
class StrumRow extends StatefulWidget {
  const StrumRow({super.key, required this.controller, this.onTap});

  final PracticeController controller;

  /// 누르면 할 일 (패턴 고르는 창 열기). 비우면 눌러도 아무 일도 없어요.
  final VoidCallback? onTap;

  @override
  State<StrumRow> createState() => _StrumRowState();
}

class _StrumRowState extends State<StrumRow> {
  Timer? _timer;
  int _beat = -1;

  /// 지금 박의 뒤쪽 절반(올려치는 자리)에 와 있는지.
  bool _half = false;

  @override
  void initState() {
    super.initState();
    _beat = widget.controller.beat;
    widget.controller.addListener(_onChange);
  }

  @override
  void didUpdateWidget(StrumRow old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onChange);
      widget.controller.addListener(_onChange);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChange);
    _timer?.cancel();
    super.dispose();
  }

  void _onChange() {
    final c = widget.controller;
    if (c.beat == _beat) return;
    _timer?.cancel();
    _timer = null;
    setState(() {
      _beat = c.beat;
      _half = false;
    });
    if (_beat < 0) return;
    // 반 박 뒤에 올려치는 자리로 옮겨요.
    _timer = Timer(Duration(microseconds: (30e6 / c.bpm).round()), () {
      if (mounted) setState(() => _half = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final pattern = c.strum;
    if (pattern == null) return const SizedBox.shrink();
    final active = c.running && c.beat >= 0
        ? StrumPattern.slotOf(c.beatInBar, _half ? 1 : 0)
        : -1;
    return Semantics(
      label: '스트로크 패턴: ${pattern.spoken}',
      button: widget.onTap != null,
      onTap: widget.onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: StrumSlots(pattern: pattern, active: active),
          ),
        ),
      ),
    );
  }
}

/// 패턴의 자리들을 화살표로 그려요. 박마다 조금 띄워요.
class StrumSlots extends StatelessWidget {
  const StrumSlots({
    super.key,
    required this.pattern,
    this.active = -1,
    this.size = 22,
    this.onSlot,
  });

  final StrumPattern pattern;

  /// 지금 칠 자리 (없으면 -1).
  final int active;

  /// 한 자리의 크기.
  final double size;

  /// 자리를 눌렀을 때 (패턴을 직접 만들 때). 비우면 누를 수 없어요.
  final ValueChanged<int>? onSlot;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget slot(int i) {
      final stroke = pattern.slots[i];
      final on = i == active;
      final hit = stroke != Stroke.rest;
      final box = Container(
        key: ValueKey('strum-slot-$i'),
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: on
              ? (hit ? scheme.primary : scheme.surfaceContainerHighest)
              : Colors.transparent,
          // 누를 수 있는 자리는 테두리를 그려서 단추처럼 보이게 해요.
          border: onSlot == null
              ? null
              : Border.all(color: scheme.outlineVariant),
        ),
        child: hit
            ? Icon(
                stroke == Stroke.down
                    ? Icons.arrow_downward
                    : Icons.arrow_upward,
                size: size * 0.8,
                color: on ? scheme.onPrimary : scheme.onSurface,
              )
            : Container(
                width: size * 0.2,
                height: size * 0.2,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: scheme.outlineVariant,
                ),
              ),
      );
      if (onSlot == null) return box;
      final where = i.isEven ? '${i ~/ 2 + 1}박' : '${i ~/ 2 + 1}박과 다음 박 사이';
      return Semantics(
        button: true,
        label:
            '$where: ${switch (stroke) {
              Stroke.down => '다운',
              Stroke.up => '업',
              Stroke.rest => '안 침',
            }}',
        onTap: () => onSlot!(i),
        excludeSemantics: true,
        child: InkWell(
          onTap: () => onSlot!(i),
          customBorder: const CircleBorder(),
          child: Padding(padding: const EdgeInsets.all(4), child: box),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var beat = 0; beat < pattern.beats; beat++)
          Padding(
            padding: EdgeInsets.only(right: size * 0.4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < StrumPattern.perBeat; i++)
                      slot(beat * StrumPattern.perBeat + i),
                  ],
                ),
                if (onSlot != null)
                  Text(
                    '${beat + 1}',
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 연습 설정 창의 "스트로크 패턴" 부분: 미리 만든 패턴에서 고르거나, 자리를 눌러서
/// 직접 만들어요.
class StrumPicker extends StatelessWidget {
  const StrumPicker({super.key, required this.controller});

  final PracticeController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final scheme = Theme.of(context).colorScheme;
    final current = c.strum;
    final presets = StrumPattern.presets(c.beatsPerBar);
    // 고칠 수 있게 보여 주는 패턴: 고른 것이 없으면 빈 패턴.
    final shown = current ?? StrumPattern.blank(c.beatsPerBar);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('안 보기'),
              selected: current == null,
              onSelected: (_) => c.setStrum(null),
            ),
            for (final p in presets)
              Tooltip(
                message: p.name!,
                child: ChoiceChip(
                  label: Semantics(
                    label: p.name,
                    excludeSemantics: true,
                    child: Text(p.arrows),
                  ),
                  selected: current == p,
                  onSelected: (_) => c.setStrum(p),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: StrumSlots(
            pattern: shown,
            size: 28,
            onSlot: (i) {
              final next = shown.toggled(i);
              c.setStrum(next.isEmpty ? null : next);
            },
          ),
        ),
        const SizedBox(height: 4),
        Text(
          current == null
              ? '고르면 연습 막대에 화살표로 보여요. 자리를 눌러서 직접 만들 수도 있어요.'
              : '${StrumPattern.nameOf(current.code) ?? '직접 만든 패턴'}. '
                    '자리를 누르면 치거나 안 치게 바뀌어요. 손은 박마다 내려가고 '
                    '박 사이에 올라오니까, 안 치는 자리에서도 손은 계속 움직여요.',
          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 2),
        Text(
          '패턴은 보여 주기만 해요. 패턴대로 쳤는지는 판정하지 않아요.',
          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
