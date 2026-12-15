import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/app_update.dart';

class AppUpdateTile extends StatelessWidget {
  const AppUpdateTile({super.key});

  static bool get available =>
      !kIsWeb &&
      !const bool.fromEnvironment('SOULSTREAM_PREVIEW') &&
      defaultTargetPlatform == TargetPlatform.android;

  static bool _dialogOpen = false;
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

  static Future<void> _show(BuildContext context, {AppUpdate? update}) async {
    if (_dialogOpen) return;
    _dialogOpen = true;
    try {
      await showDialog<void>(
        context: context,
        builder: (_) => _AppUpdateDialog(initialUpdate: update),
      );
    } finally {
      _dialogOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) => ListTile(
        leading: const Icon(Icons.system_update_alt_rounded),
        title: const Text('App updates'),
        subtitle: const Text('Check GitHub for a newer version'),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => _show(context),
      );
}

class _AppUpdateDialog extends StatefulWidget {
  const _AppUpdateDialog({this.initialUpdate});
  final AppUpdate? initialUpdate;

  @override
  State<_AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<_AppUpdateDialog> {
  static const _channel = MethodChannel('com.soulstream.app/local_audio');
  AppUpdate? _update;
  String? _installed;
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
    _checking = _update == null;
    unawaited(_readStatus());
    if (_checking) unawaited(_check());
  }

  Future<void> _check() async {
    try {
      final version = await AppUpdate.installedVersion();
      final update = await AppUpdate.check(version);
      if (mounted) {
        setState(() {
          _installed = version;
          _update = update;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() =>
            _error = 'Couldn’t check the installed version against GitHub.');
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

  Future<void> _action() async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      if (_state == 'ready') {
        await _channel.invokeMethod<void>('installAppUpdate');
      } else {
        await _channel.invokeMethod<void>('startAppUpdate', {
          'url': (_update?.apk ?? AppUpdate.latestApk).toString(),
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

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final downloading = _state == 'downloading';
    final showAction = _state == 'ready' ||
        _state == 'failed' ||
        (!_checking && (_update != null || _installed == null));
    final version = _update?.version;
    return AlertDialog(
      title: Text(version == null ? 'App updates' : 'Update available'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(switch (_state) {
            'downloading' => 'Downloading the SoulStream update…',
            'ready' =>
              'Update downloaded. Android will ask you to confirm installation.',
            'failed' => 'The download didn’t finish. Try again.',
            _ when _checking => 'Checking GitHub…',
            _ when version != null => 'SoulStream $version is available.',
            _ when _installed != null =>
              'You’re up to date on version $_installed.',
            _ => 'You can download the latest APK here.',
          }),
          if (_error case final message?) ...[
            const SizedBox(height: 10),
            Text(message),
          ],
          if (_checking || downloading) ...[
            const SizedBox(height: 14),
            LinearProgressIndicator(value: downloading ? _progress : null),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(widget.initialUpdate == null ? 'Close' : 'Later'),
        ),
        if (showAction && !downloading)
          FilledButton(
            onPressed: _working ? null : _action,
            child: Text(_state == 'ready' ? 'Install update' : 'Download APK'),
          ),
      ],
    );
  }
}
