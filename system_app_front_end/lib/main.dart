import 'package:flutter/material.dart';

import 'app/app.dart';
import 'infrastructure/platform/hardware_keyboard_guard.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  installHardwareKeyboardGuard();
  runApp(const SystemApp());
}
