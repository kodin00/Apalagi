import 'package:uuid/uuid.dart';

/// Notes are no longer shown or made, but those saved earlier are kept.
enum ItemKind { todo, note }

/// The parts of the todo list, top to bottom.
enum Section {
  todo('Todo'),
  going('Going'),
  done('Done');

  const Section(this.label);

  final String label;
}

/// Longest todo title the server accepts, in UTF-16 code units.
const maxTodoTitle = 160;

/// Room between new todos, so that one can be moved in between.
const positionStep = 1 << 20;

/// Immutable: change one with [copyWith] and `store.save`.
class Item {
  Item({
    String? id,
    this.title = '',
    this.notes = '',
    this.completed = false,
    bool going = false,
    this.position,
    DateTime? completedAt,
    this.kind = ItemKind.todo,
    DateTime? updatedAt,
    this.deleted = false,
  }) : id = id ?? const Uuid().v4(),
       going = going && !completed,
       updatedAt = updatedAt ??= DateTime.now().toUtc(),
       completedAt = completed ? completedAt ?? updatedAt : null;

  factory Item.fromJson(Map<String, dynamic> json) => Item(
    id: json['id'] as String,
    title: json['title'] as String,
    notes: json['notes'] as String,
    completed: json['completed'] as bool,
    going: json['going'] as bool? ?? false,
    position: json['position'] as int?,
    completedAt: switch (json['completedAt']) {
      final String time => DateTime.parse(time),
      _ => null,
    },
    kind: ItemKind.values.byName(json['kind'] as String),
    updatedAt: DateTime.parse(json['updatedAt'] as String),
    deleted: json['deleted'] as bool,
  );

  final String id;
  final String title;
  final String notes;
  final bool completed;

  /// Being worked on. Never true for a completed todo.
  final bool going;

  /// Todos are listed by ascending position. The store gives every todo one.
  final int? position;

  /// When it was completed; null while it is open.
  final DateTime? completedAt;
  final ItemKind kind;
  final DateTime updatedAt;

  /// Deleted items are kept so sync can tell the server about them.
  final bool deleted;

  bool get isTodo => kind == ItemKind.todo;

  Section get section => completed
      ? Section.done
      : going
      ? Section.going
      : Section.todo;

  Item copyWith({
    String? title,
    String? notes,
    bool? completed,
    bool? going,
    int? position,
    DateTime? updatedAt,
    bool? deleted,
  }) => Item(
    id: id,
    title: title ?? this.title,
    notes: notes ?? this.notes,
    completed: completed ?? this.completed,
    going: going ?? this.going,
    position: position ?? this.position,
    completedAt: completedAt,
    kind: kind,
    updatedAt: updatedAt ?? this.updatedAt,
    deleted: deleted ?? this.deleted,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'notes': notes,
    'completed': completed,
    if (going) 'going': true,
    'position': ?position,
    'completedAt': ?completedAt?.toIso8601String(),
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
      other.going == going &&
      other.position == position &&
      other.completedAt == completedAt &&
      other.kind == kind &&
      other.updatedAt == updatedAt &&
      other.deleted == deleted;

  @override
  int get hashCode => Object.hash(
    id,
    title,
    notes,
    completed,
    going,
    position,
    completedAt,
    kind,
    updatedAt,
    deleted,
  );
}

/// Splits `[tag] text` into the upper-cased tag and the text, by the rules of
/// Kantui. The tag is null when [title] doesn't start with one.
(String?, String) splitTag(String title) {
  final match = RegExp(
    r'^\[([^\[\]\p{Cc}]+)\](.+)$',
    dotAll: true,
    unicode: true,
  ).firstMatch(title);
  final tag = match?[1]!.trim() ?? '';
  final text = match?[2]!.trim() ?? '';
  return tag.isEmpty || tag.runes.length > 24 || text.isEmpty
      ? (null, title)
      : (tag.toUpperCase(), text);
}

/// Why [title] can't be saved, or null when it can.
String? titleProblem(String title) {
  final trimmed = title.trim();
  if (trimmed.isEmpty) return 'Enter a title.';
  if (trimmed.length > maxTodoTitle) {
    return 'Todo titles can contain at most $maxTodoTitle characters.';
  }
  return null;
}
