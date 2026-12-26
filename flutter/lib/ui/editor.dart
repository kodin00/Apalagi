import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../item.dart';
import '../store.dart';

String newItemLabel(ItemKind kind) =>
    kind == ItemKind.todo ? 'New Todo' : 'New Note';

/// Opens the editor for [item], or for a new item of [kind].
Future<void> openEditor(
  BuildContext context,
  Store store, {
  Item? item,
  ItemKind kind = ItemKind.todo,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => _Editor(
      store: store,
      item: item ?? Item(kind: kind),
      isNew: item == null,
    ),
  ),
);

class _Editor extends StatefulWidget {
  const _Editor({required this.store, required this.item, required this.isNew});

  final Store store;
  final Item item;
  final bool isNew;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final _title = TextEditingController(text: widget.item.title);
  late final _notes = TextEditingController(text: widget.item.notes);

  bool get _changed =>
      _title.text != widget.item.title || _notes.text != widget.item.notes;

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _save() {
    if (_changed) {
      // Sync may have changed the item since it was opened; keep the rest.
      final current = widget.store.items
          .where((item) => item.id == widget.item.id)
          .firstOrNull;
      widget.store.save(
        (current ?? widget.item).copyWith(
          title: _title.text.trim(),
          notes: _notes.text,
          deleted: false,
        ),
      );
    }
    Navigator.pop(context);
  }

  Future<void> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text('Your changes have not been saved.'),
        scrollable: true,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep Editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_title, _notes]),
    builder: (context, _) {
      final kind = widget.item.kind;
      final length = _title.text.trim().length;
      final problem = titleProblem(_title.text, kind);
      final tooLong = problem != null && length > 0;
      return PopScope(
        canPop: !_changed,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _confirmDiscard();
        },
        child: Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.close),
              tooltip: 'Cancel',
              onPressed: () => Navigator.maybePop(context),
            ),
            title: Text(widget.isNew ? newItemLabel(kind) : 'Edit'),
            actions: [
              TextButton(
                onPressed: problem == null ? _save : null,
                child: const Text('Save'),
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              child: Column(
                spacing: 20,
                children: [
                  TextField(
                    controller: _title,
                    autofocus: widget.isNew,
                    // Keeps the length problem above the keyboard too.
                    scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 120),
                    // Wraps, but the keyboard offers Next instead of a newline.
                    maxLines: null,
                    keyboardType: TextInputType.text,
                    textInputAction: TextInputAction.next,
                    textCapitalization: TextCapitalization.sentences,
                    inputFormatters: [
                      FilteringTextInputFormatter.deny(
                        RegExp(r'[\r\n]+'),
                        replacementString: ' ',
                      ),
                    ],
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      labelText: 'Title',
                      hintText: kind == ItemKind.todo
                          ? 'What needs doing?'
                          : 'Note title',
                      errorText: tooLong ? problem : null,
                      errorMaxLines: 4,
                      counterText: tooLong ? '$length/$maxTodoTitle' : null,
                    ),
                  ),
                  TextField(
                    controller: _notes,
                    minLines: 6,
                    maxLines: null,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      labelText: 'Notes',
                      alignLabelWithHint: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
