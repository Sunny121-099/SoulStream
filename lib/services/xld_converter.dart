import 'dart:io';

import 'package:ffmpeg_kit_flutter_new_audio/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_audio/return_code.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

enum XldFormat { alac, flac, wav, mp3, aac, opus }

extension XldFormatConfig on XldFormat {
  String get label => switch (this) {
        XldFormat.alac => 'ALAC (.m4a)',
        XldFormat.flac => 'FLAC (.flac)',
        XldFormat.wav => 'WAV 24-bit (.wav)',
        XldFormat.mp3 => 'MP3 V0 (.mp3)',
        XldFormat.aac => 'AAC 256k (.m4a)',
        XldFormat.opus => 'Opus 192k (.opus)',
      };

  String get ext => switch (this) {
        XldFormat.alac => 'm4a',
        XldFormat.flac => 'flac',
        XldFormat.wav => 'wav',
        XldFormat.mp3 => 'mp3',
        XldFormat.aac => 'm4a',
        XldFormat.opus => 'opus',
      };

  List<String> get codecArgs => switch (this) {
        XldFormat.alac => ['-c:a', 'alac'],
        XldFormat.flac => ['-c:a', 'flac', '-compression_level', '8'],
        XldFormat.wav => ['-c:a', 'pcm_s24le'],
        XldFormat.mp3 => ['-c:a', 'libmp3lame', '-q:a', '0'],
        XldFormat.aac => ['-c:a', 'aac', '-b:a', '256k'],
        XldFormat.opus => ['-c:a', 'libopus', '-b:a', '192k'],
      };
}

const List<String> kXldInputExtensions = [
  'flac',
  'm4a',
  'wav',
  'aiff',
  'ape',
  'wv',
  'mp3',
];

Future<File> convertLikeXld(File input, XldFormat format) async {
  final dir = await getApplicationDocumentsDirectory();
  final name = p.basenameWithoutExtension(input.path);
  final output = File(p.join(dir.path, '$name.${format.ext}'));

  // executeWithArguments avoids quoting problems with spaces in filenames
  final session = await FFmpegKit.executeWithArguments([
    '-y',
    '-i',
    input.path,
    '-map',
    '0:a:0', // first audio stream
    '-map_metadata',
    '0', // keep title/artist/album tags
    ...format.codecArgs,
    output.path,
  ]);

  final rc = await session.getReturnCode();
  if (ReturnCode.isSuccess(rc)) return output;

  final logs = await session.getLogsAsString();
  throw Exception('Conversion failed: $logs');
}

Future<File?> pickAndConvert({XldFormat format = XldFormat.alac}) async {
  final result = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: kXldInputExtensions,
  );
  final path = result?.files.single.path;
  if (path == null) return null;

  final input = File(path);
  final output = await convertLikeXld(input, format);
  debugPrint('Saved: ${output.path}');
  return output;
}
