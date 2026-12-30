import 'sheet_photo_base.dart';

/// 웹이 아닌 곳에서는 아직 사진을 읽지 못해요.
bool get canReadSheetPhoto => false;

Future<String?> readSheetPhoto({
  void Function(SheetPhotoStage stage)? onStage,
}) async => null;
