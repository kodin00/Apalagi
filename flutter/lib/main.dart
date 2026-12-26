import 'package:material_ui/material_ui.dart';

import 'data/app_store.dart';
import 'ui/app.dart';
import 'ui/home_widget.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await AppStore.open(onOpenTodos: updateHomeWidget);
  runApp(ApalagiApp(store: store));
}
