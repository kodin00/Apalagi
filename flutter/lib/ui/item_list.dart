import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../item.dart';
import '../store.dart';
import 'editor.dart';

/// The todos or the notes, with their own search text.
class ItemList extends StatefulWidget {
  const ItemList({super.key, required this.store, required this.kind});

  final Store store;
  final ItemKind kind;

  @override
  State<ItemList> createState() => _ItemListState();
}

class _ItemListState extends State<ItemList> {
  final _search = TextEditingController();

  bool get _isTodo => widget.kind == ItemKind.todo;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final messenger = ScaffoldMessenger.of(context);
    final store = widget.store;
    await store.sync();
    final message = store.syncEnabled
        ? store.status
        : 'Sync is off. Your items stay on this device.';
    if (!mounted || message.isEmpty) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final list = ListenableBuilder(
      listenable: Listenable.merge([widget.store, _search]),
      builder: (context, _) {
        // Keyboards add a space after a completed word.
        final query = _search.text.trim().toLowerCase();
        final items =
            widget.store.items
                .where(
                  (item) =>
                      !item.deleted &&
                      item.kind == widget.kind &&
                      (item.title.toLowerCase().contains(query) ||
                          item.notes.toLowerCase().contains(query)),
                )
                .toList()
              ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        final completed = _isTodo
            ? items.where((item) => item.completed).toList()
            : const <Item>[];
        final open = _isTodo
            ? items.where((item) => !item.completed).toList()
            : items;
        return CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverAppBar(
              pinned: true,
              title: Text(_isTodo ? 'Todos' : 'Notes'),
            ),
            SliverSafeArea(
              top: false,
              bottom: false,
              sliver: SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                sliver: SliverToBoxAdapter(child: _searchBar(context)),
              ),
            ),
            if (items.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _Empty(kind: widget.kind, searching: query.isNotEmpty),
              )
            else ...[
              _rows(open),
              if (completed.isNotEmpty) ...[
                SliverSafeArea(
                  top: false,
                  bottom: false,
                  sliver: SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    sliver: SliverToBoxAdapter(
                      child: Semantics(
                        header: true,
                        child: Text(
                          'Completed (${completed.length})',
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(
                                color: Theme.of(context).colorScheme.primary,
                              ),
                        ),
                      ),
                    ),
                  ),
                ),
                _rows(completed),
              ],
              // Room to scroll the last row clear of the add button.
              const SliverToBoxAdapter(child: SizedBox(height: 88)),
            ],
          ],
        );
      },
    );
    if (!_isTodo) return list;
    return RefreshIndicator(
      onRefresh: _refresh,
      edgeOffset: MediaQuery.paddingOf(context).top + kToolbarHeight,
      child: list,
    );
  }

  Widget _searchBar(BuildContext context) => SearchBar(
    controller: _search,
    hintText: 'Search',
    leading: Padding(
      padding: const EdgeInsetsDirectional.only(start: 8),
      child: Icon(
        Icons.search,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
    trailing: [
      if (_search.text.isNotEmpty)
        IconButton(
          icon: const Icon(Icons.close),
          tooltip: 'Clear search',
          onPressed: _search.clear,
        ),
    ],
    elevation: const WidgetStatePropertyAll(0),
    textInputAction: TextInputAction.search,
    onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
  );

  Widget _rows(List<Item> items) => SliverList.builder(
    itemCount: items.length,
    itemBuilder: (context, index) => _Row(
      key: ValueKey(items[index].id),
      store: widget.store,
      item: items[index],
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty({required this.kind, required this.searching});

  final ItemKind kind;
  final bool searching;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (icon, title, text) = switch ((searching, kind)) {
      (true, _) => (Icons.search, 'No Results', 'Try a different search.'),
      (_, ItemKind.todo) => (
        Icons.check_circle_outline,
        'No Todos Yet',
        'Add a todo to keep track of what’s next.',
      ),
      _ => (
        Icons.sticky_note_2_outlined,
        'No Notes Yet',
        'Capture a thought or idea in a new note.',
      ),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 16, 32, 88),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 48, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(height: 16),
          Text(
            title,
            style: theme.textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            text,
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
  const _Row({super.key, required this.store, required this.item});

  final Store store;
  final Item item;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  Offset? _pressedAt;

  Store get _store => widget.store;
  Item get _item => widget.item;

  void _edit() => openEditor(context, _store, item: _item);

  void _delete() {
    final (store, item) = (_store, _item);
    final messenger = ScaffoldMessenger.of(context);
    store.delete(item);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(item.isTodo ? 'Todo deleted' : 'Note deleted'),
          duration: const Duration(seconds: 6),
          // Snack bars with an action otherwise stay until dismissed.
          persist: false,
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => store.save(item),
          ),
        ),
      );
  }

  Future<void> _showMenu() async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final row = context.findRenderObject()! as RenderBox;
    // Screen readers long-press without a touch position.
    final at = overlay.globalToLocal(
      _pressedAt ?? row.localToGlobal(row.size.center(Offset.zero)),
    );
    final colors = Theme.of(context).colorScheme;
    final action = await showMenu<VoidCallback>(
      context: context,
      position: RelativeRect.fromSize(at & Size.zero, overlay.size),
      items: [
        _menuItem(Icons.edit_outlined, 'Edit', _edit),
        if (_item.isTodo)
          _menuItem(
            _item.completed
                ? Icons.circle_outlined
                : Icons.check_circle_outline,
            _item.completed ? 'Mark Incomplete' : 'Mark Complete',
            () => _store.toggle(_item),
          ),
        _menuItem(Icons.delete_outline, 'Delete', _delete, colors.error),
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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Dismissible(
      key: ValueKey(_item.id),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => _delete(),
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
          onTap: _edit,
          onTapDown: (details) => _pressedAt = details.globalPosition,
          onLongPress: _showMenu,
          child: SafeArea(
            top: false,
            bottom: false,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_item.isTodo)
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
                        value: _item.completed,
                        shape: const CircleBorder(),
                        semanticLabel:
                            '${_item.completed ? 'Mark incomplete' : 'Mark complete'}: ${_item.title}',
                        onChanged: (_) => _store.toggle(_item),
                      ),
                    ),
                  ),
                Expanded(
                  child: Padding(
                    padding: EdgeInsetsDirectional.fromSTEB(
                      _item.isTodo ? 7 : 16,
                      12,
                      16,
                      12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _item.title,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: _item.completed
                                ? colors.onSurfaceVariant
                                : null,
                            decoration: _item.completed
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        if (_item.notes.isNotEmpty)
                          Text(
                            _item.notes,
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
