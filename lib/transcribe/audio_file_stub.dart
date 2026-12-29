import 'audio_file_base.dart';

/// 웹이 아닌 곳에서는 아직 음원 파일을 못 골라요.
bool get canPickAudioFile => false;

Future<PickedAudio?> pickAudioFile() async => null;
