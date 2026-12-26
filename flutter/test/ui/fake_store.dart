import 'package:apalagi/item.dart';
import 'package:apalagi/store.dart';

class FakeStore extends Store {
  FakeStore([Iterable<Item> items = const []])
    : _items = {for (final item in items) item.id: item};

  final Map<String, Item> _items;
  int scheduled = 0;
  int synced = 0;
  int cleared = 0;

  @override
  List<Item> get items =>
      _items.values.toList()
        ..sort((a, b) => (a.position ?? 0).compareTo(b.position ?? 0));
  @override
  bool syncEnabled = false;
  @override
  String serverUrl = 'https://todo.example.com';
  @override
  String writeKey = '';
  @override
  bool syncing = false;
  @override
  String status = '';
  @override
  DateTime? lastSynced;

  Item byTitle(String title) => items.singleWhere((i) => i.title == title);

  void change(void Function() edit) {
    edit();
    notifyListeners();
  }

  @override
  void save(Item item) {
    if (titleProblem(item.title) != null) return;
    change(
      () => _items[item.id] = item.copyWith(updatedAt: DateTime.now().toUtc()),
    );
  }

  @override
  void toggle(Item item) => save(item.copyWith(completed: !item.completed));
  @override
  void setGoing(Item item, bool going) => save(item.copyWith(going: going));
  @override
  void delete(Item item) => save(item.copyWith(deleted: true));
  @override
  void clearDone() => cleared++;
  @override
  void setSyncEnabled(bool value) => change(() => syncEnabled = value);
  @override
  void setServerUrl(String value) => change(() => serverUrl = value);
  @override
  void setWriteKey(String value) => change(() => writeKey = value);
  @override
  void scheduleSync() => scheduled++;
  @override
  Future<void> sync() async => synced++;
}

Item todo(
  String title, {
  int at = 1,
  String notes = '',
  bool completed = false,
  bool going = false,
  bool deleted = false,
}) => Item(
  title: title,
  notes: notes,
  completed: completed,
  going: going,
  position: at,
  deleted: deleted,
  updatedAt: DateTime.utc(2026),
);

Item note(String title) => Item(title: title, kind: ItemKind.note);

List<Item> samples() => [
  todo('Buy oat milk'),
  todo(
    '[home] Book the dentist',
    at: 2,
    notes:
        'Ask for a morning slot, and whether the X-ray from last year is '
        'still good enough for the insurance form.',
  ),
  todo(
    '[work] Send the slides for the quarterly planning meeting to everyone '
    'who could not join on Tuesday',
    at: 3,
  ),
  todo('Water the plants', at: 4, notes: 'Not the cactus'),
  todo('[api] Return the order of a list', at: 5, going: true),
  todo('Paint the fence', at: 6, going: true, notes: 'Two coats'),
  todo('[home] Renew the library card', at: 7, completed: true),
  todo('Fix the kitchen tap', at: 8, completed: true, notes: '12 mm washer'),
  note('Wi-Fi at the cabin'),
];
