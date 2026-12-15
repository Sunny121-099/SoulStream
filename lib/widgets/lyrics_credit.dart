import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/lyrics_appearance.dart';
import '../services/lyrics_service.dart';

class LyricsCredit extends StatelessWidget {
  const LyricsCredit(this.result, {super.key, this.onSelect, this.compact = false});
  final LyricsResult result;
  final ValueChanged<LyricsProvider?>? onSelect;
  final bool compact;

  Widget _link(String title, Uri? target) {
    return TextButton(
      style: TextButton.styleFrom(
        foregroundColor: Colors.white70, disabledForegroundColor: Colors.white70,
        minimumSize: Size(0, compact ? 24 : 36),
        padding: const EdgeInsets.symmetric(horizontal: 5),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: target == null ? null : () async {
        try {
          await launchUrl(target, mode: LaunchMode.externalApplication);
        } catch (_) {
          // The device may have no browser.
        }
      },
      child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: compact ? 11 : 12,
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
                  Text(option.label),
                ],
              ),
            ),
        ],
      ),
    );
    if (style != null) await appearance.setStyle(style);
  }

  @override
  Widget build(BuildContext context) {
    final label = result.provider?.label;
    final config = LyricsSourcesConfig.instance;
    return Row(children: [
      if (label != null)
        Flexible(child: _link(compact ? label : 'Lyrics from $label', result.link)),
      if (result.credit.isNotEmpty)
        Flexible(child: _link(result.credit, result.authorLink)),
      if (onSelect != null) ...[
        const Spacer(),
        PopupMenuButton<String>(
          tooltip: 'Choose lyrics source',
          onSelected: (choice) async {
            if (choice == 'style') {
              await _chooseStyle(context);
              return;
            }
            onSelect!(choice == 'auto' ? null : LyricsProvider.values.byName(choice));
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              value: 'style',
              child: Text('Lyrics Style · ${LyricsAppearance.instance.value.label}'),
            ),
            const PopupMenuDivider(),
            const PopupMenuItem(value: 'auto', child: Text('Retry automatically')),
            for (final source in config.order.where(config.isEnabled))
              CheckedPopupMenuItem(value: source.name, checked: result.provider == source,
                  child: Text(source.label)),
          ],
          child: const Padding(
            padding: EdgeInsets.symmetric(vertical: 9),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text('Sources', style: TextStyle(fontSize: 12, color: Colors.white)),
              Icon(Icons.expand_more, size: 17),
            ]),
          ),
        ),
      ],
    ]);
  }
}
