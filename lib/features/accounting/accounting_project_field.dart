import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/services/project_access.dart';

// ============================================================
// اختيار المشروع في وثائق الوحدة المالية
// ============================================================
//
// السند/القيد قد يُربط بمشروع (اختياريًا) لتظهر حركته في
// تقارير المشروع. القائمة بثّ مباشر من `projects` (انظر
// [watchAccountingProjects]) وتبقى قابلة لإعادة الاستخدام في
// نموذج السند ونموذج القيد، فتتحدث فور إضافة مشروع جديد.
// ============================================================

class AccountingProjectOption {
  const AccountingProjectOption({
    required this.id,
    required this.code,
    required this.name,
  });

  final String id;
  final String code;
  final String name;

  String get label {
    if (code.isNotEmpty && name.isNotEmpty) return '$code — $name';
    if (name.isNotEmpty) return name;
    if (code.isNotEmpty) return code;
    return 'مشروع بدون اسم';
  }
}

List<AccountingProjectOption> _optionsFrom(
  List<QueryDocumentSnapshot<Map<String, dynamic>>> documents,
  String requestedProjectId,
) {
  final List<AccountingProjectOption> options = documents
      .where((doc) =>
          requestedProjectId.isEmpty || doc.id == requestedProjectId)
      .map((doc) {
    final Map<String, dynamic> data = doc.data() ?? <String, dynamic>{};

    return AccountingProjectOption(
      id: doc.id,
      code: (data['code'] ?? '').toString().trim(),
      name: (data['name'] ?? '').toString().trim(),
    );
  }).toList();

  options.sort((a, b) => a.label.compareTo(b.label));

  return options;
}

Future<List<AccountingProjectOption>> loadAccountingProjects({
  ProjectAccess? access,
  String projectId = '',
}) =>
    watchAccountingProjects(access: access, projectId: projectId).first;

/// بثّ مباشر لخيارات المشاريع بنفس نطاق [loadAccountingProjects]
/// وقاعدة تحققها تمامًا: أي مشروع يُضاف أو يُعطَّل في أي متصفح
/// يظهر في القائمة فورًا دون إعادة فتح النموذج.
Stream<List<AccountingProjectOption>> watchAccountingProjects({
  ProjectAccess? access,
  String projectId = '',
}) async* {
  final String requestedProjectId = projectId.trim();
  final ProjectAccess resolvedAccess = access ?? await ProjectAccess.resolve(
    userProjectIds: requestedProjectId.isEmpty
        ? const <String>[]
        : <String>[requestedProjectId],
  );
  if (!resolvedAccess.isResolved || !resolvedAccess.scope.isValid) {
    throw StateError('تعذر التحقق من نطاق المشاريع المالية.');
  }
  if (requestedProjectId.isNotEmpty &&
      !resolvedAccess.allows(requestedProjectId)) {
    throw StateError('المشروع خارج نطاق المحافظة أو الإسناد.');
  }

  final CollectionReference<Map<String, dynamic>> projects =
      FirebaseFirestore.instance.collection('projects');

  yield* resolvedAccess.projectsStream(projects).map(
        (documents) => _optionsFrom(documents, requestedProjectId),
      );
}

class AccountingProjectField extends StatefulWidget {
  const AccountingProjectField({
    super.key,
    required this.projectId,
    required this.projectCode,
    required this.projectName,
    required this.onChanged,
    this.label = 'المشروع (اختياري)',
    this.enabled = true,
    this.allowNoProject = true,
    this.access,
  });

  final String projectId;
  final String projectCode;
  final String projectName;

  /// تُستدعى عند الاختيار؛ القيم الثلاث فارغة عند «بدون مشروع».
  final void Function(String id, String code, String name) onChanged;

  final String label;
  final bool enabled;
  final bool allowNoProject;
  final ProjectAccess? access;

  @override
  State<AccountingProjectField> createState() => _AccountingProjectFieldState();
}

class _AccountingProjectFieldState extends State<AccountingProjectField> {
  late Stream<List<AccountingProjectOption>> _stream;

  @override
  void initState() {
    super.initState();
    _stream = _watchProjects();
  }

  Stream<List<AccountingProjectOption>> _watchProjects() =>
      watchAccountingProjects(
        access: widget.access,
        projectId: widget.projectId,
      );

  @override
  void didUpdateWidget(covariant AccountingProjectField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.projectId != widget.projectId ||
        oldWidget.access != widget.access) {
      _stream = _watchProjects();
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<AccountingProjectOption>>(
      stream: _stream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return InputDecorator(
            decoration: InputDecoration(
              labelText: widget.label,
              prefixIcon: const Icon(Icons.apartment_outlined),
            ),
            child: const Text('جاري التحقق من نطاق المشاريع...'),
          );
        }

        if (snapshot.hasError || !snapshot.hasData) {
          return InputDecorator(
            decoration: InputDecoration(
              labelText: widget.label,
              prefixIcon: const Icon(Icons.apartment_outlined),
              errorText: 'تعذر التحقق من نطاق المحافظة أو الإسناد.',
            ),
            child: const Text('اختيار المشروع غير متاح'),
          );
        }

        final List<AccountingProjectOption> options =
            <AccountingProjectOption>[...snapshot.data!];

        if (widget.projectId.isNotEmpty &&
            !options.any((option) => option.id == widget.projectId)) {
          return InputDecorator(
            decoration: InputDecoration(
              labelText: widget.label,
              prefixIcon: const Icon(Icons.apartment_outlined),
              errorText: 'المشروع خارج النطاق أو لم يعد متاحًا.',
            ),
            child: Text(widget.projectName.isEmpty
                ? widget.projectId
                : widget.projectName),
          );
        }

        final bool hasNoProjectItem = widget.allowNoProject;
        final String? initialValue = widget.projectId.isNotEmpty
            ? widget.projectId
            : (hasNoProjectItem ? '' : null);

        return DropdownButtonFormField<String>(
          key: ValueKey<String>(
            'accounting-project-${widget.label}-${widget.projectId}',
          ),
          initialValue: initialValue,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: widget.label,
            prefixIcon: const Icon(Icons.apartment_outlined),
          ),
          items: <DropdownMenuItem<String>>[
            if (hasNoProjectItem)
              const DropdownMenuItem<String>(
                value: '',
                child: Text('بدون ربط بمشروع'),
              ),
            ...options.map((option) {
              return DropdownMenuItem<String>(
                value: option.id,
                child: Text(
                  option.label,
                  overflow: TextOverflow.ellipsis,
                ),
              );
            }),
          ],
          onChanged: widget.enabled
              ? (value) {
                  final String id = value ?? '';

                  if (id.isEmpty) {
                    widget.onChanged('', '', '');
                    return;
                  }

                  for (final AccountingProjectOption option in options) {
                    if (option.id == id) {
                      widget.onChanged(option.id, option.code, option.name);
                      return;
                    }
                  }
                }
              : null,
        );
      },
    );
  }
}
