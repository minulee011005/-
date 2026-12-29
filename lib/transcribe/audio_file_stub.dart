import 'audio_file_base.dart';

/// 웹도 휴대폰 앱도 아닌 곳에서는 음원 파일을 못 골라요.
bool get canPickAudioFile => false;

Future<PickedAudio?> pickAudioFile() async => null;
