import 'package:apalagi/item.dart';
import 'package:apalagi/ui/app.dart';
import 'package:apalagi/ui/tagged_title.dart';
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

/// Gives the app a window of [width] by [height] dp.
void resize(WidgetTester tester, double width, double height) => tester.view
  ..physicalSize = Size(width, height)
  ..devicePixelRatio = 1;

void main() {
  setUp(() {
    final view = TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .implicitView!;
    view
      ..physicalSize = const Size(412, 915)
      ..devicePixelRatio = 1;
    addTearDown(view.reset);
  });

  group('lists', () {
    testWidgets('show Todo, Going and Done in the order of the store', (
      tester,
    ) async {
      final store = FakeStore([
        todo('done 1', at: 1, completed: true),
        todo('going 2', at: 6, going: true),
        todo('todo 2', at: 5),
        todo('going 1', at: 2, going: true),
        todo('todo 1', at: 3),
        todo('done 2', at: 7, completed: true),
        todo('gone', at: 8, deleted: true),
        note('a note'),
      ]);
      await open(tester, store);
      expect(shown(tester, store), [
        'todo 1', 'todo 2', 'going 1', 'going 2', 'done 1', 'done 2', //
      ]);
      double top(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(top('Todo'), lessThan(top('todo 1')));
      expect(top('Going'), inExclusiveRange(top('todo 2'), top('going 1')));
      expect(top('Done'), inExclusiveRange(top('going 2'), top('done 1')));
      expect(find.byType(Divider), findsNWidgets(2));
      expect(find.byType(NavigationDestination), findsNWidgets(2));
      expect(find.byType(SearchBar), findsNothing);
    });

    testWidgets('always show Todo and Going, but not an empty Done', (
      tester,
    ) async {
      final store = FakeStore([todo('A')]);
      await open(tester, store);
      expect(find.text('Todo'), findsOneWidget);
      expect(find.text('Going'), findsOneWidget);
      expect(find.textContaining('Nothing in progress'), findsOneWidget);
      expect(find.text('Nothing here'), findsNothing);
      expect(find.text('Done'), findsNothing);
      expect(find.byType(Divider), findsOneWidget);
      store.setGoing(store.items.single, true);
      await tester.pumpAndSettle();
      expect(find.textContaining('Nothing in progress'), findsNothing);
      expect(find.text('Nothing here'), findsOneWidget);
      store.toggle(store.items.single);
      await tester.pumpAndSettle();
      expect(find.text('Going'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
      expect(find.byType(Divider), findsNWidgets(2));
      store.delete(store.items.single);
      await tester.pumpAndSettle();
      expect(find.text('No Todos Yet'), findsOneWidget);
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
        find.text('Sync is off. Your todos stay on this device.'),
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
    testWidgets('add a todo', (tester) async {
      final store = FakeStore();
      await open(tester, store);
      await tap(tester, find.byTooltip('New Todo'));
      expect(find.widgetWithText(AppBar, 'New Todo'), findsOneWidget);
      await tester.enterText(field('Title'), '  Fresh  ');
      await tester.enterText(field('Notes'), 'details');
      await tester.pump();
      await tap(tester, find.text('Save'));
      expect(find.text('Save'), findsNothing);
      final item = store.items.single;
      expect((item.title, item.notes), ('Fresh', 'details'));
      expect(item.isTodo, isTrue);
      expect(shown(tester, store), ['Fresh']);
    });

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
      expect(find.text('Done'), findsOneWidget);
      await tap(tester, find.byType(Checkbox));
      expect(store.items.single.completed, isFalse);
      expect(find.text('Done'), findsNothing);
    });

    testWidgets('delete with a swipe, then undo', (tester) async {
      final item = todo('Task', notes: 'n', completed: true);
      final store = FakeStore([item]);
      await open(tester, store);
      await tester.drag(find.text('Task'), const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(store.items.single.deleted, isTrue);
      expect(find.text('Task'), findsNothing);
      // Over the top bar, clear of the add button.
      final bar = tester.getRect(find.byType(AppBar));
      final undo = tester.getRect(find.widgetWithText(TextButton, 'Undo'));
      expect(bar.expandToInclude(undo), bar);
      await tap(tester, find.text('Undo'));
      expect(find.text('Undo'), findsNothing);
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
      final store = FakeStore([todo('Task')]);
      await open(tester, store);
      Future<void> choose(String title, String action) async {
        await tester.longPress(find.text(title));
        await tester.pumpAndSettle();
        await tap(tester, find.text(action));
      }

      await choose('Task', 'Start');
      expect(store.byTitle('Task').section, Section.going);
      await choose('Task', 'Move to Todo');
      expect(store.byTitle('Task').section, Section.todo);
      await choose('Task', 'Start');
      await choose('Task', 'Mark Complete');
      expect(store.byTitle('Task').completed, isTrue);
      await tester.longPress(find.text('Task'));
      await tester.pumpAndSettle();
      expect(find.text('Start'), findsNothing);
      expect(find.text('Move to Todo'), findsNothing);
      await tap(tester, find.text('Mark Incomplete'));
      expect(store.byTitle('Task').section, Section.todo);
      await choose('Task', 'Edit');
      expect(find.text('Save'), findsOneWidget);
      await tap(tester, find.byTooltip('Cancel'));
      await choose('Task', 'Delete');
      expect(store.byTitle('Task').deleted, isTrue);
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

    testWidgets('shows a tag as it was typed', (tester) async {
      await open(tester, FakeStore([todo('[api] Task')]));
      await tap(tester, find.text('API'));
      expect(find.text('[api] Task'), findsOneWidget);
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

  group('tags', () {
    test('are read like Kantui reads them', () {
      for (final (title, tag, text) in [
        ('[api] ship it', 'API', 'ship it'),
        ('[ my app ]ship it', 'MY APP', 'ship it'),
        ('[a][b] c', 'A', '[b] c'),
        ('[${'x' * 24}] a', 'X' * 24, 'a'),
        ('[caf\u00e9] \u{1f600}', 'CAF\u00c9', '\u{1f600}'),
        ('[${'\u{1f600}' * 24}] a', '\u{1f600}' * 24, 'a'),
      ]) {
        expect(splitTag(title), (tag, text), reason: title);
      }
      for (final title in [
        'no tag',
        'late [api] tag',
        ' [api] space first',
        '[api]',
        '[api]  ',
        '[] a',
        '[ ] a',
        '[a[b] c',
        '[a\tb] c',
        '[open',
        '[${'x' * 25}] a',
      ]) {
        expect(splitTag(title), (null, title), reason: title);
      }
    });

    test('have readable colours of their own', () {
      final tags = [
        'API', 'WEB', 'HOME', 'WORK', 'UI', 'DOCS', //
        for (var i = 0; i < 500; i++) 'T$i',
      ];
      for (final brightness in Brightness.values) {
        for (final tag in tags) {
          final (background, text) = tagColors(tag, brightness);
          final light = [
            background.computeLuminance() + 0.05,
            text.computeLuminance() + 0.05,
          ]..sort();
          expect(light.last / light.first, greaterThan(4.5), reason: tag);
        }
        expect({
          for (final tag in tags.take(6)) tagColors(tag, brightness).$1,
        }, hasLength(6));
      }
      // Changing these would recolour everyone's tags.
      expect(
        tagColors('API', Brightness.light).$1.toARGB32().toRadixString(16),
        'ffc1d8f6',
      );
    });

    testWidgets('are chips, and are read out without brackets', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(
        tester,
        FakeStore([todo('[api] Ship'), todo('[api] Shipped', completed: true)]),
      );
      Color chip(int index) {
        final box = tester.widget<Container>(
          find
              .ancestor(
                of: find.text('API').at(index),
                matching: find.byType(Container),
              )
              .first,
        );
        return (box.decoration! as BoxDecoration).color!;
      }

      expect(chip(0), tagColors('API', Brightness.light).$1);
      expect(chip(1), isNot(chip(0)));
      expect(find.textContaining('['), findsNothing);
      expect(find.bySemanticsLabel('API, Ship'), findsOneWidget);
      expect(find.bySemanticsLabel('Mark complete: API, Ship'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('grow with the text, once', (tester) async {
      double height() => tester.getRect(find.text('API')).height;
      await open(tester, FakeStore([todo('[api] Ship')]));
      final before = height();
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpAndSettle();
      expect(height(), closeTo(2 * before, 1));
    });
  });

  group('wide screens', () {
    Offset at(WidgetTester tester, String text) =>
        tester.getTopLeft(find.text(text));

    testWidgets('put Todo and Going side by side, above Done', (tester) async {
      resize(tester, 915, 412);
      final store = FakeStore([
        todo('a'),
        todo('b', at: 2),
        todo('c', at: 3, going: true),
        todo('d', at: 4, completed: true),
      ]);
      await open(tester, store);
      expect(at(tester, 'Todo').dy, at(tester, 'Going').dy);
      expect(at(tester, 'a').dy, at(tester, 'c').dy);
      expect(at(tester, 'a').dx, lessThan(915 / 2));
      expect(at(tester, 'c').dx, greaterThan(915 / 2));
      expect(at(tester, 'Done').dy, greaterThan(at(tester, 'b').dy));
      expect(at(tester, 'd').dx, at(tester, 'a').dx);
      expect(find.text('Nothing here'), findsNothing);
      expect(tester.takeException(), isNull);

      // Pull to refresh works from either column.
      for (final title in ['a', 'c']) {
        await tester.fling(find.text(title), const Offset(0, 300), 1000);
        await tester.pumpAndSettle();
      }
      expect(store.synced, 2);
    });

    testWidgets('keep both headers while one column has todos', (tester) async {
      resize(tester, 1280, 800);
      final store = FakeStore([todo('a')]);
      await open(tester, store);
      expect(find.text('Going'), findsOneWidget);
      expect(
        tester.getTopLeft(find.textContaining('Nothing in progress')).dx,
        greaterThan(640),
      );
      store.setGoing(store.items.single, true);
      await tester.pumpAndSettle();
      expect(find.text('Todo'), findsOneWidget);
      expect(at(tester, 'Nothing here').dx, lessThan(640));
      store.toggle(store.items.single);
      await tester.pumpAndSettle();
      expect(at(tester, 'Todo').dy, at(tester, 'Going').dy);
      expect(find.text('Done'), findsOneWidget);
    });

    testWidgets('start at 600 dp between the insets', (tester) async {
      resize(tester, 640, 360);
      tester.view.padding = const FakeViewPadding(left: 41);
      await open(tester, FakeStore([todo('a')]));
      expect(at(tester, 'Going').dy, greaterThan(at(tester, 'a').dy));
      tester.view.padding = const FakeViewPadding(left: 40);
      await tester.pumpAndSettle();
      expect(at(tester, 'Going').dy, at(tester, 'Todo').dy);
    });

    testWidgets('scroll long columns to the end', (tester) async {
      resize(tester, 915, 412);
      await open(
        tester,
        FakeStore([
          for (var i = 0; i < 40; i++) todo('t$i', at: i),
          for (var i = 0; i < 5; i++) todo('g$i', at: i, going: true),
          todo('last', completed: true),
        ]),
      );
      await tester.scrollUntilVisible(
        find.text('last'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(at(tester, 't39').dy, lessThan(at(tester, 'Done').dy));
      expect(at(tester, 'last').dx, lessThan(100));
    });

    testWidgets('turning keeps the scroll, undo, menu and editor', (
      tester,
    ) async {
      resize(tester, 412, 915);
      final store = FakeStore([
        for (var i = 0; i < 40; i++) todo('t$i', at: i),
        todo('g', at: 50, going: true),
      ]);
      await open(tester, store);
      await tester.drag(find.text('t5'), const Offset(0, -300));
      await tester.pumpAndSettle();
      double offset() => tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .pixels;
      final before = offset();
      expect(before, greaterThan(200));

      await tester.longPress(find.text('t9'));
      await tester.pumpAndSettle();
      resize(tester, 915, 412);
      await tester.pumpAndSettle();
      expect(offset(), before);
      await tap(tester, find.text('Delete'));
      expect(store.byTitle('t9').deleted, isTrue);
      resize(tester, 412, 915);
      await tester.pumpAndSettle();
      await tap(tester, find.text('Undo'));
      expect(store.byTitle('t9').deleted, isFalse);

      await tap(tester, find.text('t9'));
      await tester.enterText(field('Title'), 'half');
      resize(tester, 915, 412);
      await tester.pumpAndSettle();
      expect(find.text('half'), findsOneWidget);
      await tap(tester, find.text('Save'));
      expect(store.byTitle('half').position, 9);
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
    expect(store.cleared, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(store.scheduled, 2);
    expect(store.cleared, 1);
  });

  for (final (brightness, size) in [
    for (final brightness in Brightness.values)
      for (final size in const [Size(360, 640), Size(915, 412)])
        (brightness, size),
  ]) {
    testWidgets('fits $size at text scale 2.0, ${brightness.name}', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      tester.view
        ..physicalSize = size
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
      final scroll = tester.state<ScrollableState>(find.byType(Scrollable));
      // The end is an estimate until the rows before it are built.
      while (scroll.position.extentAfter > 0) {
        scroll.position.jumpTo(scroll.position.maxScrollExtent);
        await tester.pump();
      }
      expect(find.text('Fix the kitchen tap'), findsOneWidget);
      await check();
      await tap(tester, find.byTooltip('New Todo'));
      await tester.enterText(field('Title'), 'word ' * 40);
      tester.view.viewInsets = FakeViewPadding(bottom: size.height * 0.44);
      await check();
      await tap(tester, find.byTooltip('Cancel'));
      await check();
      await tap(tester, find.text('Discard'));
      tester.view.viewInsets = FakeViewPadding.zero;
      await goTo(tester, 'Settings');
      await check();
      await tester.ensureVisible(find.text('Sync Now'));
      await check();
      semantics.dispose();
    });
  }
}
