import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../infrastructure/ui/app_theme.dart';
import 'app_state.dart';
import '../features/documents/editor/editor_key_handoff.dart';
import 'dart:async';
import '../features/documents/editor/document_text_size.dart';
import '../infrastructure/localization/app_language.dart';
import 'shell/app_shell.dart';

class SystemApp extends StatefulWidget {
  const SystemApp({super.key});

  @override
  State<SystemApp> createState() => _SystemAppState();
}

class _SystemAppState extends State<SystemApp> {
  int _profileGeneration = 0;

  Future<void> _switchProfile(int id) async {
    final done = Completer<void>();
    runWhenKeyboardIdle(() {
      if (mounted) setState(() => _profileGeneration++);
      done.complete();
    });
    await done.future;
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      key: ValueKey(_profileGeneration),
      create: (_) => AppState()
        ..onProfileSelected = _switchProfile
        ..initialize(),
      child: const _SystemAppView(),
    );
  }
}

/// Rebuilds [MaterialApp] only when language or document text size changes.
///
/// A `Consumer<AppState>` around the whole app remounts the file editor on
/// every `notifyListeners` and desyncs [HardwareKeyboard] while typing
/// (`KeyDownEvent … already pressed`).
class _SystemAppView extends StatefulWidget {
  const _SystemAppView();

  @override
  State<_SystemAppView> createState() => _SystemAppViewState();
}

class _SystemAppViewState extends State<_SystemAppView> {
  late final AppState _state;
  late AppLanguage _language;
  late DocumentTextSize _documentTextSize;

  @override
  void initState() {
    super.initState();
    _state = context.read<AppState>();
    _language = _state.language;
    _documentTextSize = _state.documentTextSize;
    _state.addListener(_onState);
  }

  @override
  void dispose() {
    _state.removeListener(_onState);
    super.dispose();
  }

  void _onState() {
    if (_state.language == _language &&
        _state.documentTextSize == _documentTextSize) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _language = _state.language;
      _documentTextSize = _state.documentTextSize;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'system_app',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(_language, documentTextSize: _documentTextSize),
      builder: (context, child) {
        return Directionality(
          textDirection: _state.textDirection,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: AppShell(state: _state),
    );
  }
}
