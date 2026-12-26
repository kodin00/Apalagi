import 'package:flutter/foundation.dart';

import 'item.dart';

/// Everything the screens need. Notifies its listeners on every change.
abstract class Store extends ChangeNotifier {
  /// All items, including deleted ones and old notes. Todos are in list order.
  List<Item> get items;

  bool get syncEnabled;
  String get serverUrl;
  String get writeKey;
  bool get syncing;

  /// The last sync or storage message; empty when there is nothing to say.
  String get status;
  DateTime? get lastSynced;

  /// Adds or replaces [item] by id. Ignores a title that [titleProblem]
  /// rejects.
  void save(Item item);
  void toggle(Item item);

  /// Moves an open todo between Going and Todo.
  void setGoing(Item item, bool going);
  void delete(Item item);

  /// Deletes the todos that have been in Done for a day.
  void clearDone();

  void setSyncEnabled(bool value);
  void setServerUrl(String value);
  void setWriteKey(String value);

  /// Syncs in about a second, so quick edits share one sync.
  void scheduleSync();
  Future<void> sync();
}
