import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../item.dart';
import '../store.dart';
import 'editor.dart';
import 'notice.dart';
import 'tagged_title.dart';

/// From this width, Todo and Going stand side by side.
const _wide = 600;

class TodoList extends StatefulWidget {
  const TodoList({super.key, required this.store});

  final Store store;

  @override
  State<TodoList> createState() => _TodoListState();
}

// The actions live here, not in the rows: a row is replaced when its todo
// changes section or the screen turns, also while its menu is open.
class _TodoListState extends State<TodoList> {
  final _notices = GlobalKey<NoticeHostState>();

  Store get _store => widget.store;

  Future<void> _refresh() async {
    final store = _store;
    await store.sync();
    final message = store.syncEnabled
        ? store.status
        : 'Sync is off. Your todos stay on this device.';
    if (message.isNotEmpty) _notices.currentState?.show(message);
  }

  void _edit(Item item) => openEditor(context, _store, item);

  void _delete(Item item) {
    final store = _store;
    // Undo restores this; [item] may be from before a sync.
    final current = store.items.firstWhere((other) => other.id == item.id);
    store.delete(item);
    _notices.currentState?.show(
      'Todo deleted',
      onUndo: () => store.save(current),
    );
  }

  Future<void> _showMenu(Item item, Offset position) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final at = overlay.globalToLocal(position);
    final action = await showMenu<VoidCallback>(
      context: context,
      position: RelativeRect.fromSize(at & Size.zero, overlay.size),
      items: [
        _menuItem(Icons.edit_outlined, 'Edit', () => _edit(item)),
        if (!item.completed)
          _menuItem(
            item.going ? Icons.stop : Icons.play_arrow_outlined,
            item.going ? 'Move to Todo' : 'Start',
            () => _store.setGoing(item, !item.going),
          ),
        _menuItem(
          item.completed ? Icons.circle_outlined : Icons.check_circle_outline,
          item.completed ? 'Mark Incomplete' : 'Mark Complete',
          () => _store.toggle(item),
        ),
        _menuItem(
          Icons.delete_outline,
          'Delete',
          () => _delete(item),
          Theme.of(context).colorScheme.error,
        ),
      ],
    );
    if (mounted) action?.call();
  }

  PopupMenuItem<VoidCallback> _menuItem(
    IconData icon,
    String label,
    VoidCallback action, [
    Color? color,
  ]) => PopupMenuItem(
    value: action,
    child: Row(
      spacing: 12,
      children: [
        Icon(icon, color: color),
        Flexible(
          child: Text(label, style: TextStyle(color: color)),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => NoticeHost(
    key: _notices,
    child: RefreshIndicator(
      onRefresh: _refresh,
      edgeOffset: MediaQuery.paddingOf(context).top + kToolbarHeight,
      child: ListenableBuilder(
        listenable: _store,
        builder: (context, _) => CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            const SliverAppBar(pinned: true, title: Text('Todos')),
            ..._content(context),
          ],
        ),
      ),
    ),
  );

  List<Widget> _content(BuildContext context) {
    final sections = {for (final section in Section.values) section: <Item>[]};
    for (final item in _store.items) {
      if (item.isTodo && !item.deleted) sections[item.section]!.add(item);
    }
    if (sections.values.every((items) => items.isEmpty)) {
      return const [SliverFillRemaining(hasScrollBody: false, child: _Empty())];
    }

    Widget list(Section section) {
      final items = sections[section]!;
      return SliverList.builder(
        // Without the key, a section would take over the rows of another one
        // when the sections above it come and go.
        key: ValueKey(section),
        itemCount: 1 + max(1, items.length),
        itemBuilder: (context, index) => index == 0
            ? _Header(section)
            : items.isEmpty
            ? _Nothing(section)
            : _row(items[index - 1]),
      );
    }

    const divider = SliverToBoxAdapter(child: Divider(height: 1));
    final media = MediaQuery.of(context);
    final columns = media.size.width - media.padding.horizontal >= _wide;
    return [
      if (columns) ...[
        SliverToBoxAdapter(
          child: _Columns(
            left: _column(Section.todo, sections[Section.todo]!),
            right: _column(Section.going, sections[Section.going]!),
          ),
        ),
      ] else ...[
        list(Section.todo),
        divider,
        list(Section.going),
      ],
      if (sections[Section.done]!.isNotEmpty) ...[divider, list(Section.done)],
      // Room to scroll the last row clear of the add button.
      const SliverToBoxAdapter(child: SizedBox(height: 88)),
    ];
  }

  Widget _column(Section section, List<Item> items) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _Header(section),
      if (items.isEmpty) _Nothing(section),
      for (final item in items) _row(item),
    ],
  );

  Widget _row(Item item) => _Row(
    key: ValueKey(item.id),
    item: item,
    onEdit: () => _edit(item),
    onToggle: () => _store.toggle(item),
    onDelete: () => _delete(item),
    onMenu: (position) => _showMenu(item, position),
  );
}

/// Two halves with a line between them, as long as the taller one.
///
/// Builds every row at once. A SliverCrossAxisGroup wouldn't, but it ignores
/// the scroll corrections of the lists in it.
class _Columns extends StatelessWidget {
  const _Columns({required this.left, required this.right});

  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Each half keeps clear only of the screen edge it is on.
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeRight: true,
              child: left,
            ),
          ),
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeLeft: true,
              child: right,
            ),
          ),
        ],
      ),
      const Positioned.fill(child: Center(child: VerticalDivider(width: 1))),
    ],
  );
}

class _Header extends StatelessWidget {
  const _Header(this.section);

  final Section section;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Semantics(
          header: true,
          child: Text(
            section.label,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
        ),
      ),
    );
  }
}

class _Nothing extends StatelessWidget {
  const _Nothing(this.section);

  final Section section;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Text(
          section == Section.going
              ? 'Nothing in progress. Touch and hold a todo, then tap Start.'
              : 'Nothing here',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 16, 32, 88),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.check_circle_outline,
            size: 48,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 16),
          Text(
            'No Todos Yet',
            style: theme.textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            'Add a todo to keep track of what’s next.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _Row extends StatefulWidget {
  const _Row({
    super.key,
    required this.item,
    required this.onEdit,
    required this.onToggle,
    required this.onDelete,
    required this.onMenu,
  });

  final Item item;
  final VoidCallback onEdit;
  final VoidCallback onToggle;
  final VoidCallback onDelete;

  /// Called with the global position to open the menu at.
  final ValueChanged<Offset> onMenu;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  Offset? _pressedAt;

  void _showMenu() {
    final row = context.findRenderObject()! as RenderBox;
    // Screen readers long-press without a touch position.
    widget.onMenu(
      _pressedAt ?? row.localToGlobal(row.size.center(Offset.zero)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final item = widget.item;
    return Dismissible(
      key: ValueKey(item.id),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => widget.onDelete(),
      background: ColoredBox(
        color: colors.errorContainer,
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Icon(Icons.delete_outline, color: colors.onErrorContainer),
          ),
        ),
      ),
      child: Material(
        child: InkWell(
          onTap: widget.onEdit,
          onTapDown: (details) => _pressedAt = details.globalPosition,
          onLongPress: _showMenu,
          child: SafeArea(
            top: false,
            bottom: false,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  // Puts the circle, not its 48 dp target, on the margin.
                  padding: const EdgeInsetsDirectional.only(start: 1),
                  // As tall as the title's first line and its padding.
                  child: SizedBox(
                    height: max(
                      48,
                      24 + 1.5 * MediaQuery.textScalerOf(context).scale(16),
                    ),
                    child: Checkbox(
                      value: item.completed,
                      shape: const CircleBorder(),
                      semanticLabel:
                          '${item.completed ? 'Mark incomplete' : 'Mark complete'}: '
                          '${spokenTitle(item.title)}',
                      onChanged: (_) => widget.onToggle(),
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      7,
                      12,
                      16,
                      12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TaggedTitle(item),
                        if (item.notes.isNotEmpty)
                          Text(
                            item.notes,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
