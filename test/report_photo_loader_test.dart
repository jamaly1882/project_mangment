import 'dart:io';

import 'package:azal/core/config/supabase_config.dart';
import 'package:azal/core/services/report_photo_loader.dart';
import 'package:azal/core/utils/report_photo_paths.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final base = SupabaseConfig.projectUrl;

  test('downloads report photos with a web-compatible HTTP client', () {
    final source =
        File('lib/core/services/report_photo_loader.dart').readAsStringSync();
    // `NetworkAssetBundle` builds a dart:io `HttpClient`, which throws
    // `Unsupported operation: Platform._version` in the web build, so every
    // report photo stayed blank on the deployed web app.
    expect(source.contains('NetworkAssetBundle('), isFalse);
    expect(source.contains("import 'dart:io'"), isFalse);
    expect(source.contains("import 'package:flutter/services.dart'"), isFalse);
  });

  for (final mode in ['public', 'sign', 'authenticated']) {
    test('extracts $mode object without retaining an expired token', () {
      final object = reportStorageObject(
        '$base/storage/v1/object/$mode/media/admin/assets/site%20photo.jpg?token=expired',
      );
      expect(object?.bucket, 'media');
      expect(object?.path, 'admin/assets/site photo.jpg');
    });
  }

  test('converts the configured dashboard preview to a Storage object', () {
    const link = 'https://supabase.com/dashboard/project/'
        'tkcixasbyiztnkpiukzl/storage/files/buckets/project_manger_backt'
        '?path=admin%2Fassets&preview=site%20photo.webp';
    final url = reportPhotoObjectUrl(link);
    expect(reportStorageObject(url)?.bucket, SupabaseConfig.mediaBucket);
    expect(reportStorageObject(url)?.path, 'admin/assets/site photo.webp');
  });

  test('does not convert dashboard previews outside the configured scope', () {
    for (final link in [
      'https://supabase.com/dashboard/project/other/storage/files/buckets/'
          'project_manger_backt?path=admin%2Fassets&preview=a.webp',
      'https://supabase.com/dashboard/project/tkcixasbyiztnkpiukzl/storage/files/'
          'buckets/project_manger_backt?path=admin%2Fassets&preview=..%2Fa.webp',
      'https://supabase.com/dashboard/project/tkcixasbyiztnkpiukzl/storage/files/'
          'buckets/project_manger_backt?path=private&preview=a.webp',
    ]) {
      expect(reportPhotoObjectUrl(link), link);
    }
  });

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
