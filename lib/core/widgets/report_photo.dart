import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/report_photo_loader.dart';

/// Download bytes through Storage rather than an unauthenticated HTML image
/// request. Keep the future stable across rebuilds without caching failures.
class ReportPhoto extends StatefulWidget {
  const ReportPhoto(this.url, {
    super.key,
    this.projectId,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.errorBuilder,
  });

  final String url;
  final String? projectId;
  final double? width;
  final double? height;
  final BoxFit fit;
  final ImageErrorWidgetBuilder? errorBuilder;

  @override
  State<ReportPhoto> createState() => _ReportPhotoState();
}

class _ReportPhotoState extends State<ReportPhoto> {
  late Future<Uint8List> _bytes;

  @override
  void initState() {
    super.initState();
    _bytes = loadReportPhoto(widget.url, projectId: widget.projectId);
  }

  @override
  void didUpdateWidget(ReportPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.projectId != widget.projectId) {
      _bytes = loadReportPhoto(widget.url, projectId: widget.projectId);
    }
  }

  /// يطبع سبب الفشل مرة واحدة لكل رابط في وحدة تحكم المتصفح/Logcat، فيظهر
  /// رمز HTTP أو رمز خطأ الدالة الآمنة بدل صورة مكسورة صامتة.
  void _logFailureOnce(Object error, String message) {
    final key = '${widget.url}|$message';
    if (!_loggedFailures.add(key)) return;
    final safeUrl = widget.url.split('?').first;
    final safeProject = (widget.projectId ?? '').isEmpty
        ? 'بدون معرّف مشروع'
        : 'المشروع ${widget.projectId}';
    debugPrint('[report-photo] $safeProject — $safeUrl — $message'
        '${error is ReportPhotoLoadException ? '' : ' — $error'}');
  }

  final Set<String> _loggedFailures = <String>{};

  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.width, height: widget.height,
    child: FutureBuilder<Uint8List>(
      future: _bytes,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          final errorMessage = snapshot.error is ReportPhotoLoadException
              ? (snapshot.error as ReportPhotoLoadException).message
              : 'تعذر تحميل الصورة؛ تحقق من الاتصال وصلاحية المشروع ثم أعد فتح التقرير.';
          _logFailureOnce(snapshot.error!, errorMessage);
          return widget.errorBuilder?.call(
                context,
                snapshot.error!,
                StackTrace.empty,
              ) ??
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Tooltip(
                        message: errorMessage,
                        child: const Icon(Icons.broken_image_outlined),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        errorMessage,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Colors.red.shade700,
                            ),
                      ),
                    ],
                  ),
                ),
              );
        }
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        return Image.memory(snapshot.data!, width: widget.width,
          height: widget.height, fit: widget.fit, errorBuilder: widget.errorBuilder);
      },
    ),
  );
}
