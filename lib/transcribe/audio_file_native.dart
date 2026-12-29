import 'dart:io';
import 'dart:typed_data';

import 'package:audio_decoder/audio_decoder.dart';
import 'package:file_selector/file_selector.dart';

import 'audio_file_base.dart';

const _rate = 44100;
const _maxSeconds = 600; // 너무 긴 파일은 앞 10분만 (웹과 같아요)
const _formats = ['mp3', 'm4a', 'wav', 'aac', 'ogg', 'flac'];

/// 휴대폰 앱(안드로이드/iOS)에서만 음원 파일을 골라요.
bool get canPickAudioFile => Platform.isAndroid || Platform.isIOS;

/// 파일 고르는 창을 띄워요. 고르지 않으면 null,
/// 소리로 풀 수 없는 파일이면 [AudioFileException].
///
/// 파일은 이 기기 안에서만 읽고, 어디에도 올리지 않아요.
Future<PickedAudio?> pickAudioFile() async {
  final file = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: '음원',
        extensions: _formats,
        mimeTypes: ['audio/*'],
        uniformTypeIdentifiers: ['public.audio'],
      ),
    ],
  );
  if (file == null) return null;
  try {
    final pcm = await AudioDecoder.convertToWavBytes(
      await file.readAsBytes(),
      formatHint: audioFormatHint(file.name, file.mimeType),
      sampleRate: _rate,
      channels: 1,
      bitDepth: 16,
      includeHeader: false,
    );
    return PickedAudio(pcm16ToSamples(pcm), _rate.toDouble(), file.name);
  } catch (_) {
    throw const AudioFileException();
  }
}

/// 파일 이름의 확장자나 종류 표시(MIME)를 보고 어떤 형식인지 알려 줘요.
/// 안드로이드는 고른 파일의 이름에 확장자가 없을 때가 있어요.
String audioFormatHint(String name, String? mimeType) {
  final dot = name.lastIndexOf('.');
  final extension = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  if (_formats.contains(extension)) return extension;
  final mime = (mimeType ?? '').toLowerCase();
  if (mime.contains('mpeg') || mime.contains('mp3')) return 'mp3';
  if (mime.contains('wav')) return 'wav';
  if (mime.contains('ogg')) return 'ogg';
  if (mime.contains('flac')) return 'flac';
  return 'm4a';
}

/// 16비트(작은 쪽 바이트 먼저) 한 채널 소리를 -1 ~ 1 값으로 바꿔요.
Float32List pcm16ToSamples(
  Uint8List pcm, {
  int maxSamples = _rate * _maxSeconds,
}) {
  final count = pcm.length ~/ 2;
  final length = count < maxSamples ? count : maxSamples;
  final data = ByteData.sublistView(pcm);
  final out = Float32List(length);
  for (var i = 0; i < length; i++) {
    out[i] = data.getInt16(i * 2, Endian.little) / 32768;
  }
  return out;
}
