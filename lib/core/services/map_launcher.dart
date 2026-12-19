import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import '../utils/project_location.dart';

// =============================================================
// فتح الموقع الجغرافي للمشروع في تطبيق/ويب الخرائط
// =============================================================

class MapLauncher {
  MapLauncher._();

  /// يفتح إحداثيات [location] في خرائط جوجل (تطبيق إن كان
  /// مثبتًا، وإلا المتصفح). يُرجع false عند الفشل أو الإلغاء.
  static Future<bool> openLocation(ProjectLocation location) async {
    try {
      return await launchUrl(
        Uri.parse(location.mapsUrl),
        mode: LaunchMode.externalApplication,
      );
    } catch (e) {
      debugPrint('فتح الخرائط: $e');
      return false;
    }
  }
}
