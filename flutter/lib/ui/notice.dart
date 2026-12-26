import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Shows short messages over the top bar of [child], where they don't cover
/// the add button as a snack bar would.
class NoticeHost extends StatefulWidget {
  const NoticeHost({super.key, required this.child});

  final Widget child;

  @override
  State<NoticeHost> createState() => NoticeHostState();
}

class NoticeHostState extends State<NoticeHost> {
  (String, VoidCallback?)? _notice;
  Timer? _timer;

  /// Replaces the current message. With [onUndo] it has an Undo button.
  void show(String text, {VoidCallback? onUndo}) {
    setState(() => _notice = (text, onUndo));
    _timer?.cancel();
    final seconds = MediaQuery.accessibleNavigationOf(context) ? 20 : 6;
    _timer = Timer(Duration(seconds: seconds), hide);
  }

  void hide() {
    _timer?.cancel();
    setState(() => _notice = null);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      widget.child,
      Align(
        alignment: Alignment.topCenter,
        child: SafeArea(
          bottom: false,
          minimum: const EdgeInsets.symmetric(horizontal: 8),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween(
                  begin: const Offset(0, -0.5),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: switch (_notice) {
              final notice? => _Banner(
                key: ObjectKey(notice),
                text: notice.$1,
                onUndo: switch (notice.$2) {
                  final undo? => () {
                    hide();
                    undo();
                  },
                  null => null,
                },
              ),
              null => const SizedBox.shrink(),
            },
          ),
        ),
      ),
    ],
  );
}

class _Banner extends StatelessWidget {
  const _Banner({super.key, required this.text, required this.onUndo});

  final String text;
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Material(
        color: colors.inverseSurface,
        elevation: 3,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            // Fills the top bar.
            minHeight: kToolbarHeight,
            maxWidth: 600,
          ),
          child: Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Text(
                    text,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onInverseSurface,
                    ),
                  ),
                ),
              ),
              if (onUndo != null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 4),
                  child: TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: colors.inversePrimary,
                    ),
                    onPressed: onUndo,
                    child: const Text('Undo'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
