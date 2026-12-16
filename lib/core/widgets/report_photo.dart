import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/report_photo_loader.dart';

/// Download bytes through the authorized report-photo service rather than an
/// unauthenticated HTML image request. Keep the future stable across rebuilds
/// without caching failures, and let the user retry a transient network error.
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
    _reload();
  }

  @override
  void didUpdateWidget(ReportPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.projectId != widget.projectId) {
      _reload();
    }
  }

  void _reload() {
    _bytes = loadReportPhoto(widget.url, projectId: widget.projectId);
  }

  void _retry() {
    setState(_reload);
  }

  String _errorMessage(Object error) => error is ReportPhotoLoadException
      ? error.message
      : 'تعذر تحميل الصورة؛ تحقق من الاتصال وصلاحية المشروع ثم أعد المحاولة.';

  Widget _errorWidget(
    BuildContext context,
    Object error,
    StackTrace? stackTrace,
  ) {
    final errorMessage = _errorMessage(error);
    final custom = widget.errorBuilder?.call(
      context,
      error,
      stackTrace ?? StackTrace.empty,
    );
    if (custom != null) {
      return Stack(
        fit: StackFit.expand,
        children: [
          custom,
          Align(
            alignment: Alignment.bottomRight,
            child: IconButton(
              tooltip: '$errorMessage\nاضغط لإعادة المحاولة',
              onPressed: _retry,
              icon: const Icon(Icons.refresh, size: 18),
              style: IconButton.styleFrom(
                backgroundColor: Colors.white.withValues(alpha: .82),
                foregroundColor: Colors.red.shade700,
                minimumSize: const Size(32, 32),
                padding: const EdgeInsets.all(5),
              ),
            ),
          ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.hasBoundedHeight &&
            constraints.maxHeight < 120;
        return Tooltip(
          message: '$errorMessage\nاضغط لإعادة المحاولة',
          child: InkWell(
            onTap: _retry,
            child: Center(
              child: compact
                  ? Icon(Icons.refresh, color: Colors.red.shade700)
                  : Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.refresh, color: Colors.red.shade700),
                          const SizedBox(height: 6),
                          Text(
                            errorMessage,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: Colors.red.shade700),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: widget.width,
        height: widget.height,
        child: FutureBuilder<Uint8List>(
          future: _bytes,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return _errorWidget(
                context,
                snapshot.error!,
                snapshot.stackTrace,
              );
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            return Image.memory(
              snapshot.data!,
              width: widget.width,
              height: widget.height,
              fit: widget.fit,
              errorBuilder: (context, error, stackTrace) =>
                  _errorWidget(context, error, stackTrace),
            );
          },
        ),
      );
}
