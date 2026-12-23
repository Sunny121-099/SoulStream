import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'glass_overlays.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/app_logo_service.dart';
import '../services/app_update.dart';

class AppUpdateTile extends StatelessWidget {
  const AppUpdateTile({
    super.key,
    this.checkRelease = AppUpdate.checkRelease,
  });

  final Future<AppReleaseCheck> Function(String) checkRelease;

  static bool get available =>
      !kIsWeb &&
      !const bool.fromEnvironment('SOULSTREAM_PREVIEW') &&
      defaultTargetPlatform == TargetPlatform.android;

  static Object? _dialogToken;
  static bool get _dialogOpen => _dialogToken != null;
  static bool _checking = false;
  static AppUpdate? _pending;
  static bool get hasPendingPrompt => _pending != null && !_checking;

  static Future<void> promptIfAvailable(
    BuildContext context, {
    required bool Function() canPrompt,
  }) async {
    if (!kReleaseMode || !available || _checking || _dialogOpen) return;
    _checking = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      const checked = 'app_update_checked_at';
      const prompted = 'app_update_prompted_version';
      final now = DateTime.now();
      final last = prefs.getInt(checked);
      if (_pending == null &&
          last != null &&
          now.millisecondsSinceEpoch >= last &&
          now.difference(DateTime.fromMillisecondsSinceEpoch(last)) <
              const Duration(hours: 12)) {
        return;
      }
      final update =
          _pending ?? await AppUpdate.check(await AppUpdate.installedVersion());
      if (update == null || prefs.getString(prompted) == update.version) {
        _pending = null;
        await prefs.setInt(checked, now.millisecondsSinceEpoch);
        return;
      }
      _pending = update;
      if (!context.mounted || !canPrompt() || _dialogOpen) return;
      final dialog = _show(context, update: update);
      _pending = null;
      await prefs.setString(prompted, update.version);
      await prefs.setInt(checked, now.millisecondsSinceEpoch);
      await dialog;
    } catch (_) {
      // A failed background check is retried on the next launch.
    } finally {
      _checking = false;
    }
  }

  static Future<void> _show(
    BuildContext context, {
    AppUpdate? update,
    Future<AppReleaseCheck> Function(String) checkRelease =
        AppUpdate.checkRelease,
  }) async {
    if (_dialogOpen) return;
    final token = Object();
    _dialogToken = token;
    void releaseDialog() {
      // A navigator can dispose its dialog without resolving showDialog's
      // Future (for example when the containing route tree is replaced).
      // Only the owner of this guard may clear it.
      if (identical(_dialogToken, token)) _dialogToken = null;
    }
    try {
      await showDialog<void>(
        context: context,
        animationStyle: MediaQuery.disableAnimationsOf(context)
            ? AnimationStyle.noAnimation
            : null,
        builder: (_) => _AppUpdateDialog(
          initialUpdate: update,
          checkRelease: checkRelease,
          onDisposed: releaseDialog,
        ),
      );
    } finally {
      releaseDialog();
    }
  }

  @override
  Widget build(BuildContext context) => ListTile(
        leading: const Icon(Icons.system_update_alt_rounded),
        title: const Text('App updates'),
        subtitle: const Text('Check GitHub for a newer version'),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => _show(context, checkRelease: checkRelease),
      );
}

class _AppUpdateDialog extends StatefulWidget {
  const _AppUpdateDialog({
    this.initialUpdate,
    required this.checkRelease,
    required this.onDisposed,
  });
  final AppUpdate? initialUpdate;
  final Future<AppReleaseCheck> Function(String) checkRelease;
  final VoidCallback onDisposed;

  @override
  State<_AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<_AppUpdateDialog> {
  static const _channel = MethodChannel('com.soulstream.app/local_audio');
  AppUpdate? _update;
  String? _installed;
  String? _latestVersion;
  String? _checkError;
  String? _downloadedUrl;
  bool _checking = true;
  bool _working = false;
  String _state = 'idle';
  String? _error;
  double? _progress;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _update = widget.initialUpdate;
    _latestVersion = _update?.version;
    _checking = _update == null;
    unawaited(_readStatus());
    unawaited(_check(initialUpdate: widget.initialUpdate));
  }

  Future<void> _check({AppUpdate? initialUpdate}) async {
    setState(() {
      _checking = initialUpdate == null;
      _checkError = null;
      if (initialUpdate == null) {
        _latestVersion = null;
        _update = null;
      }
    });
    try {
      final version = await AppUpdate.installedVersion();
      if (!mounted) return;
      setState(() => _installed = version);
      if (initialUpdate != null) return;
      final release = await widget.checkRelease(version);
      if (mounted) {
        setState(() {
          _latestVersion = release.latestVersion;
          _update = release.update;
        });
      }
    } on AppReleaseUnavailable catch (failure) {
      if (mounted) setState(() => _checkError = failure.message);
    } catch (_) {
      if (mounted) {
        setState(() => _checkError = _installed == null
            ? 'Couldn’t read the installed version.'
            : 'Couldn’t check GitHub. Try again.');
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _readStatus() async {
    try {
      final status =
          await _channel.invokeMapMethod<String, Object?>('appUpdateStatus');
      if (!mounted || status == null) return;
      final received = status['received'] as int?;
      final total = status['total'] as int?;
      setState(() {
        _state = status['state'] as String? ?? 'idle';
        _downloadedUrl = status['url'] as String?;
        _progress = total != null && total > 0 && received != null
            ? (received / total).clamp(0.0, 1.0)
            : null;
      });
      _poll?.cancel();
      if (_state == 'downloading') {
        _poll = Timer(const Duration(milliseconds: 700), _readStatus);
      }
    } on PlatformException {
      if (mounted) {
        setState(() => _error = 'Couldn’t read the download status.');
      }
    }
  }

  bool get _readyToInstall =>
      _state == 'ready' &&
      _update != null &&
      _downloadedUrl == _update!.apk.toString();

  Future<void> _action() async {
    final verifiedUpdate = _update;
    if (verifiedUpdate == null || _checking) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      if (_readyToInstall) {
        await _channel.invokeMethod<void>('installAppUpdate');
      } else {
        await _channel.invokeMethod<void>('startAppUpdate', {
          'url': verifiedUpdate.apk.toString(),
        });
        await _readStatus();
      }
    } on PlatformException {
      if (mounted) {
        setState(
            () => _error = 'Android couldn’t complete that action. Try again.');
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _openReleaseNotes(Uri page) async {
    try {
      if (await launchUrl(page, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // A missing browser must not block updating or closing the dialog.
    }
    if (mounted) {
      setState(() => _error = 'Couldn’t open the release notes.');
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    widget.onDisposed();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final downloading = _state == 'downloading';
    final showAction = !_checking && _update != null;
    final version = _update?.version;
    final update = showAction ? _update : null;
    final title = update == null
        ? const Text('App updates')
        : _UpdateHeader(version: update.version);
    final media = MediaQuery.of(context);
    // On short displays or large accessibility text, do not reserve a tall
    // non-scrollable title above the fixed actions. Include it in the body
    // scroll region instead, so all text is readable and actions stay pinned.
    final scrollTitle = media.size.height - media.viewInsets.vertical -
            media.padding.vertical < 560 ||
        media.textScaler.scale(16) > 20;
    return SoulGlassAlertDialog(
      title: scrollTitle ? null : title,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (scrollTitle) ...[
            Semantics(
              header: true,
              child: DefaultTextStyle(
                style: Theme.of(context).textTheme.titleLarge!.copyWith(color: Colors.white),
                child: title,
              ),
            ),
            const SizedBox(height: 14),
          ],
          if (update != null) ...[
            _UpdateKindBadge(kind: update.releaseKind),
            if (update.releaseSummary case final summary?) ...[
              const SizedBox(height: 10),
              const Text('Why update?',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(height: 3),
              Text(summary,
                  key: const ValueKey('app-update-summary'),
                  style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: Colors.white)),
            ],
            if (!downloading && !_readyToInstall) ...[
              const SizedBox(height: 14),
              const _UpdatePoster(),
            ],
            const SizedBox(height: 14),
          ],
          Text('Installed version: ${_installed ?? 'Unavailable'}'),
          const SizedBox(height: 4),
          Text('GitHub Latest: ${_latestVersion ??
              (_checking ? 'Checking…' : 'Unavailable')}'),
          const SizedBox(height: 10),
          Text(switch (_state) {
            'downloading' => 'Downloading the SoulStream update…',
            _ when _readyToInstall =>
              'Update downloaded. Android will ask you to confirm installation.',
            'failed' when showAction => 'The download didn’t finish. Try again.',
            _ when _checking => 'Checking GitHub…',
            _ when _checkError != null => _checkError!,
            _ when version != null => 'SoulStream $version is available.',
            _ => 'No newer regular release is available.',
          }),
          if (_error case final message?) ...[
            const SizedBox(height: 10),
            Text(message),
          ],
          if (_checking || downloading) ...[
            const SizedBox(height: 14),
            LinearProgressIndicator(value: downloading ? _progress : null),
          ],
          if (update != null) ...[
            const SizedBox(height: 16),
            _UpdateNotesCard(
              notes: update.releaseNotes,
              releasePage: update.releasePage,
              onOpenReleaseNotes: _openReleaseNotes,
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(update == null && widget.initialUpdate == null ? 'Close' : 'Later'),
        ),
        if (_checkError != null && !_checking && !downloading)
          TextButton(
            onPressed: () => unawaited(_check()),
            child: const Text('Check again'),
          ),
        if (showAction && !downloading)
          FilledButton.icon(
            onPressed: _working ? null : _action,
            icon: Icon(_readyToInstall
                ? Icons.install_mobile_rounded
                : Icons.system_update_alt_rounded),
            label: Text(_readyToInstall ? 'Install update' : 'Update Now'),
          ),
      ],
    );
  }
}

class _UpdateHeader extends StatelessWidget {
  const _UpdateHeader({required this.version});
  final String version;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          SoulStreamLogoIcon(
            option: AppLogoService.options.first,
            size: 44,
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Update available',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                Text('SoulStream $version',
                    style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                          color: Colors.white70,
                        )),
              ],
            ),
          ),
        ],
      );
}

class _UpdateKindBadge extends StatelessWidget {
  const _UpdateKindBadge({required this.kind});
  final AppReleaseKind kind;

  @override
  Widget build(BuildContext context) {
    final (label, color, icon) = switch (kind) {
      AppReleaseKind.important =>
        ('Important update', const Color(0xFFFF9B92), Icons.info_outline_rounded),
      AppReleaseKind.feature =>
        ('Feature update', const Color(0xFF83E4AD), Icons.auto_awesome_rounded),
      AppReleaseKind.recommended =>
        ('Recommended update', const Color(0xFFFFD397), Icons.star_outline_rounded),
    };
    return Align(
      alignment: Alignment.centerLeft,
      child: DecoratedBox(
        key: ValueKey('app-update-kind-${kind.name}'),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: .50)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: 17),
              const SizedBox(width: 6),
              Flexible(
                child: Text(label,
                    style: TextStyle(
                        color: color, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bundled promotional image, never a remote image from arbitrary notes.
class _UpdatePoster extends StatelessWidget {
  const _UpdatePoster();

  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 300),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(13),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Image.asset(
                'assets/update/soulstream-pearl-white.webp',
                key: const ValueKey('app-update-pearl-poster'),
                semanticLabel: 'SoulStream promotional artwork',
                fit: BoxFit.contain,
                cacheWidth: 960,
                errorBuilder: (_, __, ___) => ColoredBox(
                  color: const Color(0xFF24262D),
                  child: Center(
                    child: SoulStreamLogoIcon(
                      option: AppLogoService.options.first,
                      size: 56,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

class _UpdateNotesCard extends StatelessWidget {
  const _UpdateNotesCard({
    required this.notes,
    required this.releasePage,
    required this.onOpenReleaseNotes,
  });
  final String? notes;
  final Uri? releasePage;
  final Future<void> Function(Uri) onOpenReleaseNotes;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .055),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: .10)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text("What's new",
                style: TextStyle(
                    fontWeight: FontWeight.w700, color: Colors.white)),
            const SizedBox(height: 7),
            if (notes != null && notes!.isNotEmpty)
              Text(notes!,
                  key: const ValueKey('app-update-release-notes'),
                  style: const TextStyle(height: 1.45))
            else ...[
              const Text('Release notes are unavailable in this check.'),
              if (releasePage case final page?)
                TextButton.icon(
                  onPressed: () => unawaited(onOpenReleaseNotes(page)),
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: const Text('View release notes'),
                ),
            ],
          ],
        ),
      );
}
