import 'package:material_ui/material_ui.dart';

import '../chord/sheet_editing.dart';
import 'sheet_photo.dart';

/// 사진을 읽어 악보 글(`[G]가사`)로 돌려주는 함수의 모양.
typedef SheetPhotoReader = Future<String?> Function({
  void Function(SheetPhotoStage stage)? onStage,
});

/// 악보 사진을 골라 가사와 코드를 읽고, 악보에 넣을 줄들을 돌려줘요.
/// 넣지 않고 닫으면 null.
///
/// 결과는 화면에 초안으로만 넣어요. 저장은 사용자가 직접 눌러야 해요.
Future<List<EditLine>?> showSheetPhotoSheet(
  BuildContext context, {
  SheetPhotoReader read = readSheetPhoto,
}) {
  return showModalBottomSheet<List<EditLine>>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(child: _SheetPhotoSheet(read: read)),
  );
}

class _SheetPhotoSheet extends StatefulWidget {
  const _SheetPhotoSheet({required this.read});
  final SheetPhotoReader read;

  @override
  State<_SheetPhotoSheet> createState() => _SheetPhotoSheetState();
}

class _SheetPhotoSheetState extends State<_SheetPhotoSheet> {
  bool _busy = false;
  SheetPhotoStage? _stage;
  String? _error;
  String? _sheet;

  Future<void> _pickAndRead() async {
    setState(() {
      _busy = true;
      _stage = null;
      _error = null;
      _sheet = null;
    });
    String? sheet;
    String? error;
    try {
      sheet = await widget.read(
        onStage: (stage) {
          if (mounted) setState(() => _stage = stage);
        },
      );
      if (sheet != null && sheet.trim().isEmpty) {
        sheet = null;
        error = '글자를 찾지 못했어요. 더 밝고 반듯하게 찍은 사진으로 해 보세요.';
      }
    } on SheetPhotoException {
      error = '사진을 읽지 못했어요. 인터넷 연결을 확인하고 다시 해 보세요.';
    } catch (_) {
      error = '읽다가 문제가 생겼어요. 다시 해 보세요.';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _sheet = sheet;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sheet = _sheet;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '사진에서 악보 읽기',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 8),
          Text(
            '악보 사진이나 캡처 그림에서 가사와 코드를 읽어 초안을 만들어요. '
            '사진은 이 기기 안에서만 읽고 어디에도 올리지 않아요.\n'
            '인쇄된 악보를 반듯하게 찍은 사진이 잘 읽혀요. 손글씨는 읽지 못해요. '
            '틀린 글자는 넣은 뒤에 직접 고쳐 주세요.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          if (_busy) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
            const SizedBox(height: 8),
            Text(switch (_stage) {
              null => '사진을 기다리고 있어요…',
              SheetPhotoStage.preparing => '글자 읽기 도구를 준비하고 있어요… (처음에는 조금 걸려요)',
              SheetPhotoStage.reading => '글자를 읽고 있어요…',
              SheetPhotoStage.chords => '코드를 다시 확인하고 있어요…',
            }),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: scheme.error)),
          ],
          if (sheet != null) ...[
            const SizedBox(height: 12),
            Container(
              constraints: const BoxConstraints(maxHeight: 260),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SingleChildScrollView(
                child: Text(sheet, style: const TextStyle(height: 1.6)),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _pickAndRead,
                  icon: const Icon(Icons.photo_outlined),
                  label: Text(sheet == null ? '사진 고르기' : '다른 사진 고르기'),
                ),
              ),
              if (sheet != null) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () =>
                        Navigator.of(context).pop(EditLine.parse(sheet)),
                    icon: const Icon(Icons.playlist_add),
                    label: const Text('악보에 넣기'),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
