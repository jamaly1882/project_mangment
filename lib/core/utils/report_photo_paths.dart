import 'dart:convert';

/// Builds a storage filename that carries an unambiguous project marker.
///
/// The report-photo signing function uses this marker for newly uploaded
/// photos that are still being previewed and have not yet been saved to a
/// Firestore report/gallery document. Existing photo URLs are authorized by
/// checking their Firestore project mapping instead.
String reportPhotoUploadFileName({
  required String projectId,
  required String suffix,
}) {
  final id = projectId.trim();
  if (id.isEmpty) {
    throw ArgumentError.value(projectId, 'projectId', 'must not be empty');
  }
  final hexProjectId = utf8
      .encode(id)
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  final safeSuffix = suffix
      .replaceAll('/', '-')
      .replaceAll(String.fromCharCode(92), '-');
  return 'project_photo_p${hexProjectId}_$safeSuffix';
}
