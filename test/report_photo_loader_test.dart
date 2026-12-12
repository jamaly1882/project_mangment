import 'package:azal/core/config/supabase_config.dart';
import 'package:azal/core/services/report_photo_loader.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final base = SupabaseConfig.projectUrl;
  for (final mode in ['public', 'sign', 'authenticated']) {
    test('extracts $mode object without retaining an expired token', () {
      final object = reportStorageObject('$base/storage/v1/object/$mode/media/admin/assets/site%20photo.jpg?token=expired');
      expect(object?.bucket, 'media');
      expect(object?.path, 'admin/assets/site photo.jpg');
    });
  }

  test('does not authenticate requests to other origins or malformed paths', () {
    expect(reportStorageObject('https://example.com/storage/v1/object/public/media/p.jpg'), isNull);
    expect(reportStorageObject('$base.evil.example/storage/v1/object/public/media/p.jpg'), isNull);
    expect(reportStorageObject('$base/storage/v1/object/public/media'), isNull);
    expect(reportStorageObject('$base/storage/v1/object/public/media/%2E%2E/p.jpg'), isNull);
    expect(reportStorageObject('not a URL'), isNull);
  });
}
