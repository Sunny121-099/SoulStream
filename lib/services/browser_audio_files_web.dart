import 'dart:async';
import 'dart:js_interop';
import 'package:web/web.dart' as web;
import '../models/song.dart';

final _selected = <Song>[];

List<Song> currentBrowserAudioFiles() => List.unmodifiable(_selected);

Future<List<Song>> chooseBrowserAudioFiles() async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = 'audio/*'
    ..multiple = true;
  final result = Completer<List<Song>>();
  void complete() {
    if (!result.isCompleted) result.complete(currentBrowserAudioFiles());
    input.remove();
  }
  input.addEventListener('change', ((web.Event _) {
    final files = input.files;
    if (files != null) {
      for (var i = 0; i < files.length; i++) {
        final file = files.item(i);
        if (file == null) continue;
        if (!file.type.startsWith('audio/') &&
            !RegExp(r'\.(wav|mp3|m4a|aac|ogg|flac|opus|webm)$', caseSensitive: false)
                .hasMatch(file.name)) continue;
        final url = web.URL.createObjectURL(file);
        _selected.add(Song(
          id: 'browser_file_${_selected.length}',
          title: file.name,
          artist: 'Local Music',
          album: 'Browser files',
          imageUrl: '',
          audioUrl: url,
          duration: Duration.zero,
          sourceName: 'Browser local file',
        ));
      }
    }
    complete();
  }).toJS);
  input.addEventListener('cancel', ((web.Event _) => complete()).toJS);
  web.document.body?.appendChild(input);
  input.style.display = 'none';
  input.click();
  return result.future;
}
