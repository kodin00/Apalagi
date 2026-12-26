import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../store.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.store});

  final Store store;

  @override
  Widget build(BuildContext context) => CustomScrollView(
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    slivers: [
      const SliverAppBar(pinned: true, title: Text('Settings')),
      SliverSafeArea(
        top: false,
        bottom: false,
        sliver: SliverToBoxAdapter(
          child: ListenableBuilder(
            listenable: store,
            builder: (context, _) => _content(context),
          ),
        ),
      ),
    ],
  );

  Widget _content(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          title: const Text('Sync'),
          subtitle: const Text(
            'Sync your todos with your server. Their notes stay on this device.',
          ),
          value: store.syncEnabled,
          onChanged: store.setSyncEnabled,
        ),
        header('Server'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Column(
            spacing: 16,
            children: [
              _StoreField(
                label: 'Base URL',
                value: store.serverUrl,
                onSaved: store.setServerUrl,
              ),
              _StoreField(
                label: 'TODO_WRITE_KEY',
                value: store.writeKey,
                onSaved: store.setWriteKey,
                secret: true,
              ),
              Text(
                'Enter your HTTPS base URL and TODO_WRITE_KEY. The same key is '
                'used for reads and writes and is stored in the Android '
                'Keystore. Sync runs after changes and when you open the app. '
                'Titles, order, and what is going or done sync; the notes in a '
                'todo stay on this device.',
                style: quiet,
              ),
            ],
          ),
        ),
        header('Sync Status'),
        ListTile(
          title: Semantics(
            liveRegion: true,
            child: Text(
              store.status.isNotEmpty
                  ? store.status
                  : store.syncEnabled
                  ? 'Ready to sync when you are.'
                  : 'Sync is off. Your todos stay on this device.',
            ),
          ),
          subtitle: switch (store.lastSynced) {
            final time? => Text('Last synced ${_format(context, time)}'),
            null => null,
          },
          trailing: store.syncing
              ? const SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    semanticsLabel: 'Syncing',
                  ),
                )
              : null,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: FilledButton.tonalIcon(
            onPressed: store.syncEnabled && !store.syncing
                ? () => unawaited(store.sync())
                : null,
            icon: const Icon(Icons.sync),
            label: const Text('Sync Now'),
          ),
        ),
      ],
    );
  }

  static String _format(BuildContext context, DateTime time) {
    final local = time.toLocal();
    final format = MaterialLocalizations.of(context);
    final clock = format.formatTimeOfDay(
      TimeOfDay.fromDateTime(local),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return '${format.formatShortDate(local)} at $clock';
  }
}

/// A text field that follows [value], except while the user is typing in it.
///
/// Saves when editing ends, not on every key press: a sync that starts halfway
/// through typing the URL would send the key to the wrong server.
class _StoreField extends StatefulWidget {
  const _StoreField({
    required this.label,
    required this.value,
    required this.onSaved,
    this.secret = false,
  });

  final String label;
  final String value;
  final ValueChanged<String> onSaved;
  final bool secret;

  @override
  State<_StoreField> createState() => _StoreFieldState();
}

class _StoreFieldState extends State<_StoreField> {
  late final _text = TextEditingController(text: widget.value);
  final _focus = FocusNode();
  late bool _hidden = widget.secret;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _save();
    });
  }

  void _save() {
    final text = _text.text.trim();
    if (text != widget.value) widget.onSaved(text);
  }

  @override
  void didUpdateWidget(_StoreField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && _text.text != widget.value) {
      _text.text = widget.value;
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _text,
    focusNode: _focus,
    // Saves before the tap lands, so Sync Now and the switch use the new value.
    onTapOutside: (_) {
      _save();
      _focus.unfocus();
    },
    obscureText: _hidden,
    autocorrect: false,
    enableSuggestions: false,
    enableIMEPersonalizedLearning: !widget.secret,
    keyboardType: widget.secret
        ? TextInputType.visiblePassword
        : TextInputType.url,
    decoration: InputDecoration(
      border: const OutlineInputBorder(),
      labelText: widget.label,
      suffixIcon: widget.secret
          ? IconButton(
              icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off),
              tooltip: _hidden ? 'Show key' : 'Hide key',
              onPressed: () => setState(() => _hidden = !_hidden),
            )
          : null,
    ),
  );
}
