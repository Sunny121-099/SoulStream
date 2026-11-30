import 'package:flutter/material.dart';
import 'app.dart';
import 'services/usage_tracker.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await UsageTracker().init();
  runApp(const SoulStreamApp());
}
