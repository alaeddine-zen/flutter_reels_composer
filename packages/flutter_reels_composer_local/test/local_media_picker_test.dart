import 'package:flutter_reels_composer_local/src/capture/local_media_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';

void main() {
  test('gallery query always has a valid newest-first order', () {
    final options = galleryFilterOptions();

    expect(options.orders, hasLength(1));
    expect(options.orders.single.type, OrderOptionType.createDate);
    expect(options.orders.single.asc, isFalse);
  });
}
