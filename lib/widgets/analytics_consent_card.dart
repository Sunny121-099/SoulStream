import 'package:flutter/material.dart';
import 'glass_overlays.dart';

import '../services/analytics_consent.dart';
import '../services/analytics_transport_config.dart';
import '../services/firebase_analytics_adapter.dart';

String get _summary => AnalyticsTransportConfig.available
    ? 'Allow optional usage and performance statistics to be sent to Google Analytics for Firebase, including app feature use, errors, response times and basic device/app data. Music works the same if you decline.'
    : 'Choose whether to help improve SoulStream with optional usage and performance statistics. Music works the same if you decline. No analytics are transmitted in this preview.';

Future<void> showAnalyticsPrivacyNotice(BuildContext context) => showDialog<void>(
      context: context,
      builder: (context) => SoulGlassAlertDialog(
        title: const Text('Terms & Privacy'),
        content: SingleChildScrollView(
          child: Text(AnalyticsTransportConfig.available
            ? 'If you allow, SoulStream sends optional app usage and performance statistics to Google Analytics for Firebase: feature use, coarse session/retention information, recommendation summary counts, playback/search/download errors and timings, device model, OS and app version. Google Analytics also associates statistics with a pseudonymous installation/app-instance identifier and may infer approximate geography from network information. Advertising ID collection and ad personalization are disabled. SoulStream does not add account identifiers, passwords, tokens, exact location, search text, song names, listening history or raw diagnostic logs to analytics events.\n\n'
              'Declining does not limit music features. Change your choice at any time in Settings → Privacy & analytics. Revoking stops further collection and attempts to reset local SDK analytics data. Reset local choice also clears the device preference; it does not delete previously transmitted server data.\n\n'
              'This is the private preview notice, not final published terms. Review service retention, deletion options and Google Analytics privacy disclosures before wider distribution.'
            : 'Optional usage and performance statistics can help improve app '
            'reliability. The planned analytics categories are app feature '
            'usage, playback errors, and response times.\n\n'
            'SoulStream will not use this choice to collect passwords, OAuth '
            'tokens, private messages, exact location, song names, search text, '
            'or personal identifiers for analytics.\n\n'
            'This preview only stores your analytics preference on this device. '
            'It does not send analytics to Firebase or another server. '
            'Allow is optional; choosing Don’t allow does not limit app features. '
            'Change your choice any time in Settings → Privacy & analytics. '
            'Reset local choice clears this preference only; it cannot delete '
            'information from a server.\n\n'
            'This notice describes the preview, not a published privacy policy '
            'or final service terms. Before remote collection is enabled, '
            'the actual service disclosures, retention, deletion options and '
            'consent must be reviewed.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );

/// Presents the optional choice once after the first Home frame. The child
/// stays mounted and loads independently; dismissing is an explicit opt-out.
class AnalyticsConsentPrompt extends StatefulWidget {
  const AnalyticsConsentPrompt({super.key, required this.child, this.consent});
  final Widget child;
  final AnalyticsConsent? consent;

  static Object? _activeOwner;
  static bool get isPresenting => _activeOwner != null;

  @override
  State<AnalyticsConsentPrompt> createState() => _AnalyticsConsentPromptState();
}

class _AnalyticsConsentPromptState extends State<AnalyticsConsentPrompt> {
  late final AnalyticsConsent _choice = widget.consent ?? AnalyticsConsent.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _presentOnce());
  }

  Future<void> _presentOnce() async {
    await _choice.ready;
    if (!mounted || _choice.decision != null ||
        AnalyticsConsentPrompt.isPresenting ||
        ModalRoute.of(context)?.isCurrent != true) return;
    AnalyticsConsentPrompt._activeOwner = this;
    try {
      final allow = await showDialog<bool>(
        context: context,
        barrierDismissible: true,
        builder: (context) => SoulGlassAlertDialog(
          constraints: const BoxConstraints(maxWidth: 360),
          title: const Text('Help improve SoulStream'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_summary),
                TextButton(
                  onPressed: () => showAnalyticsPrivacyNotice(context),
                  child: const Text('Terms & Privacy'),
                ),
              ],
            ),
          ),
          actions: [
            Row(children: [
              Expanded(child: OutlinedButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Don’t allow'),
              )),
              const SizedBox(width: 8),
              Expanded(child: OutlinedButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Allow'),
              )),
            ]),
          ],
        ),
      );
      // Back or tapping outside is never consent. Persist off for either.
      await _choice.setDecision(allow == true);
    } finally {
      if (identical(AnalyticsConsentPrompt._activeOwner, this)) {
        AnalyticsConsentPrompt._activeOwner = null;
      }
    }
  }

  @override
  void dispose() {
    if (identical(AnalyticsConsentPrompt._activeOwner, this)) {
      AnalyticsConsentPrompt._activeOwner = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class AnalyticsPrivacyScreen extends StatelessWidget {
  const AnalyticsPrivacyScreen({super.key, this.consent});
  final AnalyticsConsent? consent;

  @override
  Widget build(BuildContext context) {
    final choice = consent ?? AnalyticsConsent.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy & analytics')),
      body: ListenableBuilder(
        listenable: choice,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 175),
          children: [
            Text(_summary),
            ValueListenableBuilder<String?>(
              valueListenable: FirebaseAnalyticsAdapter.status,
              builder: (context, message, _) => message == null
                  ? const SizedBox.shrink()
                  : Text(message, style: const TextStyle(color: Colors.orangeAccent)),
            ),
            SwitchListTile(
              title: const Text('Optional analytics'),
              subtitle: const Text('Control your usage and performance statistics preference.'),
              value: choice.enabled,
              onChanged: !choice.loaded || choice.busy ? null : choice.setDecision,
            ),
            if (choice.error case final error?)
              Text(error, style: const TextStyle(color: Colors.orangeAccent)),
            ListTile(
              title: const Text('Terms & Privacy'),
              subtitle: const Text('Read the preview notice'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => showAnalyticsPrivacyNotice(context),
            ),
            ListTile(
              title: const Text('Reset local choice'),
              subtitle: const Text('Disable analytics and clear this device’s preference. Does not delete server data.'),
              leading: const Icon(Icons.restart_alt_rounded),
              enabled: choice.loaded && !choice.busy,
              onTap: choice.loaded && !choice.busy ? choice.resetChoice : null,
            ),
          ],
        ),
      ),
    );
  }
}
