import 'package:apalagi/item.dart';
import 'package:apalagi/ui/home_widget.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('home-screen rows carry the tag, its colours and going', () {
    expect(homeWidgetRow(Item(title: 'Plain')), {
      'text': 'Plain',
      'going': false,
    });
    final row = homeWidgetRow(Item(title: '[api] Ship', going: true));
    expect((row['tag'], row['text'], row['going']), ('API', 'Ship', true));
    // The light background of API in the app, as a signed 32-bit number.
    expect(row['back'], 0xffc1d8f6 - (1 << 32));
    expect(row.values.whereType<int>(), hasLength(4));
  });
}
