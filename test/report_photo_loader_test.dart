import 'package:azal/core/config/supabase_config.dart';
import 'package:azal/core/services/report_photo_loader.dart';
import 'package:azal/core/utils/report_photo_paths.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final base = SupabaseConfig.projectUrl;
  for (final mode in ['public', 'sign', 'authenticated']) {
    test('extracts $mode object without retaining an expired token', () {
      final object = reportStorageObject(
        '$base/storage/v1/object/$mode/media/admin/assets/site%20photo.jpg?token=expired',
      );
      expect(object?.bucket, 'media');
      expect(object?.path, 'admin/assets/site photo.jpg');
    });
  }

  test('embeds the exact project ID in new photo names', () {
    expect(
      reportPhotoUploadFileName(
        projectId: 'site-12',
        suffix: 'report_1.jpg',
      ),
      'project_photo_p736974652d3132_report_1.jpg',
    );
    expect(
      reportPhotoUploadFileName(
        projectId: 'مشروع-1',
        suffix: 'site_2.png',
      ),
      'project_photo_pd985d8b4d8b1d988d8b92d31_site_2.png',
    );
  });

  test('rejects an empty project ID for upload names', () {
    expect(
      () => reportPhotoUploadFileName(projectId: ' ', suffix: 'photo.jpg'),
      throwsArgumentError,
    );
  });

  test('does not authenticate requests to other origins or malformed paths', () {
    expect(
      reportStorageObject(
        'https://example.com/storage/v1/object/public/media/p.jpg',
      ),
      isNull,
    );
    expect(
      reportStorageObject(
        '$base.evil.example/storage/v1/object/public/media/p.jpg',
      ),
      isNull,
    );
    expect(
      reportStorageObject('$base/storage/v1/object/public/media'),
      isNull,
    );
    expect(
      reportStorageObject(
        '$base/storage/v1/object/public/media/%2E%2E/p.jpg',
      ),
      isNull,
    );
    expect(reportStorageObject('not a URL'), isNull);
  });
}
