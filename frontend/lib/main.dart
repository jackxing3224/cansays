import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'core/app_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) {
    usePathUrlStrategy();
    // Expose the semantics tree so screen readers (and browser automation) can
    // inspect and operate the CanvasKit-rendered UI.
    SemanticsBinding.instance.ensureSemantics();
  }
  final state = AppState();
  await state.init();
  runApp(
    ChangeNotifierProvider<AppState>.value(
      value: state,
      child: const CansaysApp(),
    ),
  );
}
