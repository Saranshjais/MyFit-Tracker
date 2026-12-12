import 'package:flutter_test/flutter_test.dart';
import 'package:myfit_tracker/features/form_coach/screens/breakdown_models.dart';

void main() {
  test("the picker's cache copy is the app's to delete", () {
    expect(isPickerCopy('/data/user/0/com.saranshjais.myfittracker/cache/file_picker/1734/curls.mp4'), isTrue);
    expect(isPickerCopy(r'C:\Users\x\AppData\cache\file_picker\1\curls.mp4'), isTrue);
  });

  test('gallery videos are never the app\'s to delete', () {
    expect(isPickerCopy('/storage/emulated/0/DCIM/Camera/VID_2026.mp4'), isFalse);
    expect(isPickerCopy('/storage/emulated/0/Movies/row.mp4'), isFalse);
    expect(isPickerCopy('content://media/external/video/media/12'), isFalse);
  });
}
