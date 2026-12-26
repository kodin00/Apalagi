import 'package:uuid/uuid.dart';

enum ItemKind { todo, note }

/// Longest todo title the server accepts, in UTF-16 code units.
const maxTodoTitle = 160;

/// A todo or a note. Immutable: change one with [copyWith] and `store.save`.
class Item {
  Item({
    String? id,
    this.title = '',
    this.notes = '',
    this.completed = false,
    this.kind = ItemKind.todo,
    DateTime? updatedAt,
    this.deleted = false,
  }) : id = id ?? const Uuid().v4(),
       updatedAt = updatedAt ?? DateTime.now().toUtc();

  factory Item.fromJson(Map<String, dynamic> json) => Item(
    id: json['id'] as String,
    title: json['title'] as String,
    notes: json['notes'] as String,
    completed: json['completed'] as bool,
    kind: ItemKind.values.byName(json['kind'] as String),
    updatedAt: DateTime.parse(json['updatedAt'] as String),
    deleted: json['deleted'] as bool,
  );

  final String id;
  final String title;
  final String notes;
  final bool completed;
  final ItemKind kind;
  final DateTime updatedAt;

  /// Deleted items are kept so sync can tell the server about them.
  final bool deleted;

  bool get isTodo => kind == ItemKind.todo;

  Item copyWith({
    String? title,
    String? notes,
    bool? completed,
    DateTime? updatedAt,
    bool? deleted,
  }) => Item(
    id: id,
    title: title ?? this.title,
    notes: notes ?? this.notes,
    completed: completed ?? this.completed,
    kind: kind,
    updatedAt: updatedAt ?? this.updatedAt,
    deleted: deleted ?? this.deleted,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'notes': notes,
    'completed': completed,
    'kind': kind.name,
    'updatedAt': updatedAt.toIso8601String(),
    'deleted': deleted,
  };

  @override
  bool operator ==(Object other) =>
      other is Item &&
      other.id == id &&
      other.title == title &&
      other.notes == notes &&
      other.completed == completed &&
      other.kind == kind &&
      other.updatedAt == updatedAt &&
      other.deleted == deleted;

  @override
  int get hashCode =>
      Object.hash(id, title, notes, completed, kind, updatedAt, deleted);
}

/// Why [title] can't be saved for [kind], or null when it can.
String? titleProblem(String title, ItemKind kind) {
  final trimmed = title.trim();
  if (trimmed.isEmpty) return 'Enter a title.';
  if (kind == ItemKind.todo && trimmed.length > maxTodoTitle) {
    return 'Todo titles can contain at most $maxTodoTitle characters.';
  }
  return null;
}
