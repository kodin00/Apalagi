import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'data/app_store.dart';
import 'ui/app.dart';

const _widget = MethodChannel('com.kodin.apalagi/widget');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await AppStore.open(
    onOpenTodos: (titles) => _widget.invokeMethod<void>('setTitles', titles),
  );
  runApp(ApalagiApp(store: store));
}
