import 'package:apalagi/item.dart';
import 'package:apalagi/ui/app.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_store.dart';

Future<void> open(WidgetTester tester, FakeStore store, [String? tab]) async {
  await tester.pumpWidget(ApalagiApp(store: store));
  await tester.pumpAndSettle();
  if (tab != null) await goTo(tester, tab);
}

Future<void> goTo(WidgetTester tester, String tab) => tap(
  tester,
  find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)),
);

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder field(String label) => find.widgetWithText(TextField, label);

/// Titles of the visible items, top to bottom.
List<String> shown(WidgetTester tester, FakeStore store) {
  final titles = {for (final item in store.items) item.title};
  final found = find
      .byWidgetPredicate((w) => w is Text && titles.contains(w.data))
      .evaluate()
      .toList();
  double top(Element e) =>
      (e.renderObject! as RenderBox).localToGlobal(Offset.zero).dy;
  found.sort((a, b) => top(a).compareTo(top(b)));
  return [for (final e in found) (e.widget as Text).data!];
}

bool saveEnabled(WidgetTester tester) =>
    tester.widget<TextButton>(find.widgetWithText(TextButton, 'Save')).enabled;

void main() {
  group('lists', () {
    testWidgets('show newest first, completed last, nothing deleted', (
      tester,
    ) async {
      final store = FakeStore([
        todo('old', day: 1),
        todo('done old', day: 2, completed: true),
        todo('new', day: 3),
        todo('done new', day: 4, completed: true),
        todo('gone', day: 5, deleted: true),
        note('a note', day: 6),
      ]);
      await open(tester, store);
      expect(shown(tester, store), ['new', 'old', 'done new', 'done old']);
      expect(
        tester.getTopLeft(find.text('Completed (2)')).dy,
        inExclusiveRange(
          tester.getTopLeft(find.text('old')).dy,
          tester.getTopLeft(find.text('done new')).dy,
        ),
      );
      await goTo(tester, 'Notes');
      expect(shown(tester, store), ['a note']);
      expect(find.byType(Checkbox), findsNothing);
    });

    testWidgets('search titles and notes, per tab', (tester) async {
      final store = FakeStore([
        todo('Milk', day: 2),
        todo('Shop', notes: 'more MILK'),
        todo('Other'),
        note('Idea'),
      ]);
      await open(tester, store);
      await tester.enterText(find.byType(SearchBar), 'milk ');
      await tester.pumpAndSettle();
      expect(shown(tester, store), ['Milk', 'Shop']);

      await tester.enterText(find.byType(SearchBar), 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('No Results'), findsOneWidget);

      await goTo(tester, 'Notes');
      expect(shown(tester, store), ['Idea']);

      await goTo(tester, 'Todos');
      await tap(tester, find.byTooltip('Clear search'));
      expect(shown(tester, store), hasLength(3));
    });

    testWidgets('say when they are empty', (tester) async {
      await open(tester, FakeStore());
      expect(find.text('No Todos Yet'), findsOneWidget);
      await goTo(tester, 'Notes');
      expect(find.text('No Notes Yet'), findsOneWidget);
    });

    testWidgets('sync todos on pull, and say how it went', (tester) async {
      final store = FakeStore(samples());
      await open(tester, store);
      Future<void> pull() async {
        await tester.fling(
          find.text('Buy oat milk'),
          const Offset(0, 400),
          1000,
        );
        await tester.pumpAndSettle();
      }

      await pull();
      expect(store.synced, 1);
      expect(
        find.text('Sync is off. Your items stay on this device.'),
        findsWidgets,
      );
      store.change(() {
        store.syncEnabled = true;
        store.status = 'Everything is up to date.';
      });
      await pull();
      expect(store.synced, 2);
      expect(find.text('Everything is up to date.'), findsWidgets);
    });
  });

  group('items', () {
    for (final kind in ItemKind.values) {
      testWidgets('add a ${kind.name}', (tester) async {
        final store = FakeStore();
        final label = kind == ItemKind.todo ? 'New Todo' : 'New Note';
        await open(tester, store, kind == ItemKind.note ? 'Notes' : null);
        await tap(tester, find.byTooltip(label));
        expect(find.widgetWithText(AppBar, label), findsOneWidget);
        await tester.enterText(field('Title'), '  Fresh  ');
        await tester.enterText(field('Notes'), 'details');
        await tester.pump();
        await tap(tester, find.text('Save'));
        expect(find.text('Save'), findsNothing);
        final item = store.items.single;
        expect((item.title, item.notes, item.kind), ('Fresh', 'details', kind));
        expect(shown(tester, store), ['Fresh']);
      });
    }

    testWidgets('edit, keeping what sync changed meanwhile', (tester) async {
      final store = FakeStore([todo('Before')]);
      await open(tester, store);
      await tap(tester, find.text('Before'));
      await tester.enterText(field('Title'), 'After');
      store.toggle(store.items.single);
      await tester.pump();
      await tap(tester, find.text('Save'));
      expect(store.items.single.title, 'After');
      expect(store.items.single.completed, isTrue);
    });

    testWidgets('are not touched by saving without changes', (tester) async {
      final item = todo('Same');
      final store = FakeStore([item]);
      await open(tester, store);
      await tap(tester, find.text('Same'));
      await tap(tester, find.text('Save'));
      expect(store.items.single, item);
    });

    testWidgets('toggle with the checkbox', (tester) async {
      final store = FakeStore([todo('Task')]);
      await open(tester, store);
      await tap(tester, find.byType(Checkbox));
      expect(store.items.single.completed, isTrue);
      expect(find.text('Completed (1)'), findsOneWidget);
      await tap(tester, find.byType(Checkbox));
      expect(store.items.single.completed, isFalse);
      expect(find.textContaining('Completed'), findsNothing);
    });

    testWidgets('count the completed todos in the heading', (tester) async {
      final store = FakeStore([
        todo('done alpha', day: 1, completed: true),
        todo('done too', day: 2, completed: true),
        todo('open beta', day: 3),
        todo('open gamma', day: 4),
      ]);
      await open(tester, store);
      expect(find.text('Completed (2)'), findsOneWidget);

      // The count covers only the completed todos matching the search.
      await tester.enterText(find.byType(SearchBar), 'alpha');
      await tester.pumpAndSettle();
      expect(find.text('Completed (1)'), findsOneWidget);

      await tap(tester, find.byTooltip('Clear search'));
      // The heading disappears when nothing is completed.
      store.change(() {
        for (final item in store.items.where((i) => i.completed)) {
          store.toggle(item);
        }
      });
      await tester.pumpAndSettle();
      expect(find.textContaining('Completed'), findsNothing);
    });

    testWidgets('delete with a swipe, then undo', (tester) async {
      final item = todo('Task', notes: 'n', completed: true);
      final store = FakeStore([item]);
      await open(tester, store);
      await tester.drag(find.text('Task'), const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(store.items.single.deleted, isTrue);
      expect(find.text('Task'), findsNothing);
      await tap(tester, find.text('Undo'));
      expect(store.items.single.copyWith(updatedAt: item.updatedAt), item);
      expect(find.text('Task'), findsOneWidget);
    });

    testWidgets('undo goes away by itself', (tester) async {
      final store = FakeStore([todo('Task')]);
      await open(tester, store);
      await tester.drag(find.text('Task'), const Offset(-600, 0));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('have a long-press menu', (tester) async {
      final store = FakeStore([todo('Task'), note('Memo')]);
      await open(tester, store);
      Future<void> choose(String title, String action) async {
        await tester.longPress(find.text(title));
        await tester.pumpAndSettle();
        await tap(tester, find.text(action));
      }

      await choose('Task', 'Mark Complete');
      expect(store.byTitle('Task').completed, isTrue);
      await choose('Task', 'Mark Incomplete');
      expect(store.byTitle('Task').completed, isFalse);
      await choose('Task', 'Edit');
      expect(find.text('Save'), findsOneWidget);
      await tap(tester, find.byTooltip('Cancel'));
      await choose('Task', 'Delete');
      expect(store.byTitle('Task').deleted, isTrue);

      await goTo(tester, 'Notes');
      await tester.longPress(find.text('Memo'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Mark'), findsNothing);
    });
  });

  group('editor', () {
    testWidgets('saves only a usable title', (tester) async {
      await open(tester, FakeStore());
      await tap(tester, find.byTooltip('New Todo'));
      expect(saveEnabled(tester), isFalse);
      Future<void> type(String title) async {
        await tester.enterText(field('Title'), title);
        await tester.pumpAndSettle();
      }

      await type('   ');
      expect(saveEnabled(tester), isFalse);
      await type('a' * 160);
      expect(saveEnabled(tester), isTrue);
      await type('a' * 161);
      expect(saveEnabled(tester), isFalse);
      expect(
        find.text('Todo titles can contain at most 160 characters.'),
        findsOneWidget,
      );
      expect(find.text('161/160'), findsOneWidget);
    });

    testWidgets('lets notes have long titles', (tester) async {
      await open(tester, FakeStore(), 'Notes');
      await tap(tester, find.byTooltip('New Note'));
      await tester.enterText(field('Title'), 'a' * 161);
      await tester.pump();
      expect(saveEnabled(tester), isTrue);
    });

    testWidgets('asks before dropping changes', (tester) async {
      final store = FakeStore([todo('Task')]);
      await open(tester, store);
      await tap(tester, find.text('Task'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Save'), findsNothing);

      await tap(tester, find.text('Task'));
      await tester.enterText(field('Notes'), 'typed');
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(tester, find.text('Keep Editing'));
      expect(find.text('typed'), findsOneWidget);
      await tap(tester, find.byTooltip('Cancel'));
      await tap(tester, find.text('Discard'));
      expect(find.text('Save'), findsNothing);
      expect(store.items.single.notes, isEmpty);
    });
  });

  group('settings', () {
    testWidgets('reach the store', (tester) async {
      final store = FakeStore();
      await open(tester, store, 'Settings');
      final syncNow = find.widgetWithText(FilledButton, 'Sync Now');
      expect(tester.widget<FilledButton>(syncNow).enabled, isFalse);
      await tap(tester, find.byType(Switch));
      expect(store.syncEnabled, isTrue);
      final oldUrl = store.serverUrl;
      await tester.enterText(field('Base URL'), 'https://other.example.co');
      await tester.pump(const Duration(seconds: 5));
      expect(store.serverUrl, oldUrl, reason: 'half-typed');
      await tester.enterText(field('Base URL'), 'https://other.example.com ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(store.serverUrl, 'https://other.example.com');
      await tester.enterText(field('TODO_WRITE_KEY'), 'not-a-real-key');
      await tester.pumpAndSettle();
      expect(store.writeKey, isEmpty);
      await tester.ensureVisible(syncNow);
      await tester.pumpAndSettle();
      await tap(tester, syncNow);
      expect(store.writeKey, 'not-a-real-key');
      expect(store.synced, 1);
    });

    testWidgets('hide the key until asked', (tester) async {
      await open(tester, FakeStore(), 'Settings');
      TextField key() => tester.widget(field('TODO_WRITE_KEY'));
      expect(key().obscureText, isTrue);
      expect(key().autocorrect, isFalse);
      expect(key().enableSuggestions, isFalse);
      await tap(tester, find.byTooltip('Show key'));
      expect(key().obscureText, isFalse);
      await tap(tester, find.byTooltip('Hide key'));
      expect(key().obscureText, isTrue);
    });

    testWidgets('keep the cursor when the store notifies', (tester) async {
      final store = FakeStore();
      await open(tester, store, 'Settings');
      await tester.tap(field('Base URL'));
      await tester.pump();
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'https://x.example.com',
          selection: TextSelection.collapsed(offset: 9),
        ),
      );
      await tester.pump();
      store.change(() => store.status = 'Everything is up to date.');
      await tester.pump();
      final controller = tester
          .widget<TextField>(field('Base URL'))
          .controller!;
      expect(controller.selection.baseOffset, 9);
      expect(controller.text, 'https://x.example.com');
    });

    testWidgets('show progress and the last sync', (tester) async {
      final store = FakeStore()
        ..syncEnabled = true
        ..lastSynced = DateTime(2026, 3, 4, 15, 5);
      await open(tester, store, 'Settings');
      expect(find.text('Ready to sync when you are.'), findsOneWidget);
      expect(find.text('Last synced Mar 4, 2026 at 3:05 PM'), findsOneWidget);
      store.change(() => store.syncing = true);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });
  });

  testWidgets('start and resume schedule a sync', (tester) async {
    final store = FakeStore();
    await open(tester, store);
    expect(store.scheduled, 1);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    expect(store.scheduled, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(store.scheduled, 2);
  });

  for (final brightness in Brightness.values) {
    testWidgets('fits 360x640 at text scale 2.0, ${brightness.name}', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      tester.view
        ..physicalSize = const Size(360, 640)
        ..devicePixelRatio = 1
        ..padding = const FakeViewPadding(top: 24, bottom: 24);
      tester.platformDispatcher
        ..textScaleFactorTestValue = 2
        ..platformBrightnessTestValue = brightness;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);

      // An overflow fails the test by itself.
      Future<void> check() async {
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }

      final store = FakeStore(samples())..status = 'Sync failed: no network';
      await open(tester, store);
      expect(
        Theme.of(tester.element(find.byType(NavigationBar))).brightness,
        brightness,
      );
      await check();
      await tester.longPress(find.text('Buy oat milk'));
      await check();
      await tap(tester, find.text('Delete'));
      await check();
      await tester.enterText(find.byType(SearchBar), 'zzz');
      await check();
      await tap(tester, find.byTooltip('New Todo'));
      await tester.enterText(field('Title'), 'word ' * 40);
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      await check();
      await tap(tester, find.byTooltip('Cancel'));
      await check();
      await tap(tester, find.text('Discard'));
      tester.view.viewInsets = FakeViewPadding.zero;
      await goTo(tester, 'Notes');
      await check();
      await goTo(tester, 'Settings');
      await check();
      await tester.ensureVisible(find.text('Sync Now'));
      await check();
      semantics.dispose();
    });
  }
}
