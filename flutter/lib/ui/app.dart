import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../item.dart';
import '../store.dart';
import 'editor.dart';
import 'item_list.dart';
import 'settings.dart';

/// The green of the check mark in the app icon.
const _seed = Color(0xFF037C72);

ThemeData _theme(Brightness brightness) => ThemeData(
  colorScheme: ColorScheme.fromSeed(seedColor: _seed, brightness: brightness),
  snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
);

class ApalagiApp extends StatefulWidget {
  const ApalagiApp({super.key, required this.store});

  final Store store;

  @override
  State<ApalagiApp> createState() => _ApalagiAppState();
}

class _ApalagiAppState extends State<ApalagiApp> {
  late final _lifecycle = AppLifecycleListener(
    onResume: widget.store.scheduleSync,
  );

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _lifecycle;
    widget.store.scheduleSync();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Apalagi',
    debugShowCheckedModeBanner: false,
    theme: _theme(Brightness.light),
    darkTheme: _theme(Brightness.dark),
    builder: (context, child) {
      final icons = Theme.of(context).brightness == Brightness.dark
          ? Brightness.light
          : Brightness.dark;
      return AnnotatedRegion(
        value: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: icons,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarIconBrightness: icons,
          systemNavigationBarContrastEnforced: false,
        ),
        child: child!,
      );
    },
    home: _Home(store: widget.store),
  );
}

class _Home extends StatefulWidget {
  const _Home({required this.store});

  final Store store;

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final kind = switch (_tab) {
      0 => ItemKind.todo,
      1 => ItemKind.note,
      _ => null,
    };
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          ItemList(store: widget.store, kind: ItemKind.todo),
          ItemList(store: widget.store, kind: ItemKind.note),
          SettingsScreen(store: widget.store),
        ],
      ),
      floatingActionButton: kind == null
          ? null
          : FloatingActionButton(
              shape: const CircleBorder(),
              backgroundColor: colors.primary,
              foregroundColor: colors.onPrimary,
              tooltip: newItemLabel(kind),
              onPressed: () => openEditor(context, widget.store, kind: kind),
              child: const Icon(Icons.add),
            ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (index) {
          // The hidden tab would otherwise keep the keyboard open.
          FocusManager.instance.primaryFocus?.unfocus();
          setState(() => _tab = index);
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.checklist), label: 'Todos'),
          NavigationDestination(
            icon: Icon(Icons.sticky_note_2_outlined),
            selectedIcon: Icon(Icons.sticky_note_2),
            label: 'Notes',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}
