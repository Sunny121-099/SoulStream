import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/app_preferences.dart';
import '../services/lyrics_appearance.dart';
import '../services/lyrics_service.dart';

class LyricsCredit extends StatelessWidget {
  const LyricsCredit(this.result,
      {super.key, this.showStyle = false, this.compact = false});
  final LyricsResult result;
  final bool showStyle;
  final bool compact;

  Widget _link(String title, Uri? target) {
    return TextButton(
      style: TextButton.styleFrom(
        foregroundColor: Colors.white70,
        disabledForegroundColor: Colors.white70,
        minimumSize: Size(0, compact ? 24 : 36),
        padding: const EdgeInsets.symmetric(horizontal: 5),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: target == null
          ? null
          : () async {
              try {
                await launchUrl(target, mode: LaunchMode.externalApplication);
              } catch (_) {
                // The device may have no browser.
              }
            },
      child: Text(title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              fontSize: compact ? 11 : 12,
              decoration: target == null ? null : TextDecoration.underline)),
    );
  }

  Future<void> _chooseStyle(BuildContext context) async {
    final appearance = LyricsAppearance.instance;
    final style = await showDialog<LyricsStyle>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: const Text('Lyrics Style'),
        children: [
          for (final option in LyricsStyle.values)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialog).pop(option),
              child: Row(
                children: [
                  Icon(option == appearance.value
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked),
                  const SizedBox(width: 12),
                  Expanded(child: Text(option.label)),
                ],
              ),
            ),
        ],
      ),
    );
    if (style != null) await appearance.setStyle(style);
  }

  Future<void> _chooseScript(BuildContext context) async {
    final preferences = AppPreferences.instance;
    final hinglish = await showDialog<bool>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: const Text('Lyrics script'),
        children: [
          for (final option in [false, true])
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialog).pop(option),
              child: Row(
                children: [
                  Icon(option == preferences.hinglishLyrics
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked),
                  const SizedBox(width: 12),
                  Expanded(child: Text(option ? 'Hinglish (Latin letters)' : 'Original')),
                ],
              ),
            ),
        ],
      ),
    );
    if (hinglish != null) await preferences.setHinglishLyrics(hinglish);
  }

  @override
  Widget build(BuildContext context) {
    if (!showStyle && !result.needsCredit) return const SizedBox.shrink();
    return Row(
      mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
      children: [
        if (result.needsCredit) ...[
          Flexible(child: _link(result.creditLabel, result.link)),
          if (result.credit.isNotEmpty)
            Flexible(child: _link(result.credit, result.authorLink)),
        ],
        if (showStyle) ...[
          if (!result.needsCredit) const Spacer(),
          TextButton(
            onPressed: () => _chooseScript(context),
            style: TextButton.styleFrom(foregroundColor: Colors.white70),
            child: const Text('Lyrics script', style: TextStyle(fontSize: 13)),
          ),
          TextButton.icon(
            onPressed: () => _chooseStyle(context),
            icon: const Icon(Icons.text_fields_rounded, size: 18),
            label: const Text('Lyrics Style', style: TextStyle(fontSize: 13)),
            style: TextButton.styleFrom(foregroundColor: Colors.white),
          ),
        ],
      ],
    );
  }
}
