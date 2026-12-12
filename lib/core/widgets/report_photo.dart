import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/report_photo_loader.dart';

/// Download bytes through Storage rather than an unauthenticated HTML image
/// request. Keep the future stable across rebuilds without caching failures.
class ReportPhoto extends StatefulWidget {
  const ReportPhoto(this.url, {super.key, this.width, this.height,
    this.fit = BoxFit.cover, this.errorBuilder});

  final String url;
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
    _bytes = loadReportPhoto(widget.url);
  }

  @override
  void didUpdateWidget(ReportPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _bytes = loadReportPhoto(widget.url);
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.width, height: widget.height,
    child: FutureBuilder<Uint8List>(
      future: _bytes,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return widget.errorBuilder?.call(context, snapshot.error!, StackTrace.empty) ??
              const Center(child: Tooltip(
                message: 'تعذر تحميل الصورة؛ تحقق من صلاحية القراءة في Storage ثم أعد فتح التقرير',
                child: Icon(Icons.broken_image_outlined),
              ));
        }
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        return Image.memory(snapshot.data!, width: widget.width,
          height: widget.height, fit: widget.fit, errorBuilder: widget.errorBuilder);
      },
    ),
  );
}
