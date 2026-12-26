import 'package:flutter/services.dart';

import '../item.dart';
import 'tagged_title.dart';

const _channel = MethodChannel('com.kodin.apalagi/widget');

/// Shows [todos] on the Android home screen, in this order.
Future<void> updateHomeWidget(List<Item> todos) => _channel.invokeMethod(
  'setTodos',
  [for (final todo in todos) homeWidgetRow(todo)],
);

/// What TodoWidget.kt needs to draw [todo] without starting Flutter.
Map<String, Object?> homeWidgetRow(Item todo) {
  final (tag, text) = splitTag(todo.title);
  if (tag == null) return {'text': text, 'going': todo.going};
  final (back, textColor) = tagColors(tag, Brightness.light);
  final (backNight, textColorNight) = tagColors(tag, Brightness.dark);
  // Android's colours are signed.
  int argb(Color color) => color.toARGB32().toSigned(32);
  return {
    'text': text,
    'going': todo.going,
    'tag': tag,
    'back': argb(back),
    'textColor': argb(textColor),
    'backNight': argb(backNight),
    'textColorNight': argb(textColorNight),
  };
}
