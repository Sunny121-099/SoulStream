import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'analytics_transport_config.dart';

/// No collection or transport lives here. A future analytics implementation
/// must check [enabled] before every collection operation.
class AnalyticsConsent extends ChangeNotifier {
  AnalyticsConsent({Future<SharedPreferences> Function()? preferences})
      : _preferences = preferences ?? SharedPreferences.getInstance {
    ready = _load();
  }

  static final AnalyticsConsent instance = AnalyticsConsent();
  // A prior local-preview opt-in did not authorize Firebase transmission.
  static const storageKey = AnalyticsTransportConfig.requested
      ? 'analytics_firebase_consent_v2'
      : 'analytics_usage_performance_consent_v1';

  // This is a local preference for a future user-submitted private bug report.
  // It is NEVER a Google Analytics consent or authorization to send a name.
  static const reportNameStorageKey = 'private_bug_report_name_preference_v1';

  final Future<SharedPreferences> Function() _preferences;
  late final Future<void> ready;
  SharedPreferences? _prefs;
  bool? _decision;
  bool _loaded = false;
  bool _busy = false;
  bool? _reportNameDecision;
  bool _reportNameBusy = false;
  String? _reportNameError;
  String? _error;

  bool? get decision => _decision;
  bool get enabled => _loaded && _decision == true && !_busy;
  bool get loaded => _loaded;
  bool get busy => _busy;
  String? get error => _error;
  bool get reportNameEnabled =>
      _loaded && _reportNameDecision == true && !_reportNameBusy;
  bool get reportNameBusy => _reportNameBusy;
  String? get reportNameError => _reportNameError;

  Future<void> _load() async {
    try {
      _prefs = await _preferences();
      _decision = _prefs?.getBool(storageKey);
      try {
        _reportNameDecision = _prefs?.getBool(reportNameStorageKey);
      } catch (_) {
        _reportNameDecision = null;
      }
    } catch (_) {
      // Fail closed if preferences cannot be read.
      _decision = null;
    } finally {
      _loaded = true;
      notifyListeners();
    }
  }

  /// Enabling is effective only after a successful persisted opt-in.
  /// Revoking is effective immediately, including while persistence is pending.
  Future<void> setDecision(bool allow) => _save(allow);

  /// Clears only the on-device consent choice, not a server-side account or
  /// historical analytics. Collection is disabled until a new affirmative opt-in.
  Future<void> resetChoice() => _save(null);

  /// Does not read an account, attach a name, authorize a report, or send data.
  /// Any future private report still requires an explicit submission confirmation.
  Future<void> setReportNameDecision(bool allow) => _saveReportName(allow);

  Future<void> resetReportNameChoice() => _saveReportName(null);

  Future<void> _saveReportName(bool? choice) async {
    await ready;
    if (_reportNameBusy) return;
    _reportNameBusy = true;
    _reportNameError = null;
    if (choice != true) _reportNameDecision = choice;
    notifyListeners();
    try {
      final prefs = _prefs ??= await _preferences();
      final saved = choice == null
          ? await prefs.remove(reportNameStorageKey)
          : await prefs.setBool(reportNameStorageKey, choice);
      if (!saved) throw StateError('Report preference not saved');
      _reportNameDecision = choice;
    } catch (_) {
      _reportNameDecision = false;
      var cleared = false;
      try {
        cleared = await _prefs?.remove(reportNameStorageKey) ?? false;
      } catch (_) {}
      _reportNameError = cleared
          ? 'Could not save this choice. Name attachment preference is off.'
          : 'Could not save this choice. Name attachment preference is off for this session. Try again before restarting.';
    } finally {
      _reportNameBusy = false;
      notifyListeners();
    }
  }

  Future<void> _save(bool? choice) async {
    await ready;
    if (_busy) return;
    _busy = true;
    _error = null;
    if (choice != true) _decision = choice;
    notifyListeners();
    try {
      final prefs = _prefs ??= await _preferences();
      final saved = choice == null
          ? await prefs.remove(storageKey)
          : await prefs.setBool(storageKey, choice);
      if (!saved) throw StateError('Consent preference not saved');
      _decision = choice;
    } catch (_) {
      // Disable for this session even if persistence fails. Try to clear any
      // earlier opted-in value so a restart cannot restore it silently.
      _decision = false;
      var cleared = false;
      try {
        cleared = await _prefs?.remove(storageKey) ?? false;
      } catch (_) {}
      _error = cleared
          ? 'Your choice could not be saved. Analytics remains off.'
          : 'Could not save your choice. Analytics is off for this session. Try again before restarting.';
    } finally {
      _busy = false;
      notifyListeners();
    }
  }
}
