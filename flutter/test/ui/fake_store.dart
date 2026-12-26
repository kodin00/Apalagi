import 'package:apalagi/item.dart';
import 'package:apalagi/store.dart';

class FakeStore extends Store {
  FakeStore([Iterable<Item> items = const []])
    : _items = {for (final item in items) item.id: item};

  final Map<String, Item> _items;
  int scheduled = 0;
  int synced = 0;

  @override
  List<Item> get items => _items.values.toList();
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
    if (titleProblem(item.title, item.kind) != null) return;
    change(
      () => _items[item.id] = item.copyWith(updatedAt: DateTime.now().toUtc()),
    );
  }

  @override
  void toggle(Item item) => save(item.copyWith(completed: !item.completed));
  @override
  void delete(Item item) => save(item.copyWith(deleted: true));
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
  int day = 1,
  String notes = '',
  bool completed = false,
  bool deleted = false,
}) => Item(
  title: title,
  notes: notes,
  completed: completed,
  deleted: deleted,
  updatedAt: DateTime.utc(2026, 1, day),
);

Item note(String title, {int day = 1, String notes = ''}) => Item(
  title: title,
  notes: notes,
  kind: ItemKind.note,
  updatedAt: DateTime.utc(2026, 1, day),
);

List<Item> samples() => [
  todo('Buy oat milk', day: 9),
  todo(
    'Book the dentist',
    day: 8,
    notes:
        'Ask for a morning slot, and whether the X-ray from last year is '
        'still good enough for the insurance form.',
  ),
  todo(
    'Send the slides for the quarterly planning meeting to everyone who '
    'could not join on Tuesday',
    day: 7,
  ),
  todo('Water the plants', day: 6, notes: 'Not the cactus'),
  todo('Renew the library card', day: 5, completed: true),
  todo('Fix the kitchen tap', day: 4, completed: true, notes: '12 mm washer'),
  note('Gift ideas', day: 3, notes: 'Lamp, tea set, that book about maps'),
  note('Wi-Fi at the cabin', day: 2),
];
