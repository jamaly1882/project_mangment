import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/costs.dart';
import '../../core/utils/hijri_date.dart';
import '../../core/widgets/app_widgets.dart';
import '../../firestore_service.dart';
import 'interim_statement_pdf.dart';

// =============================================================
// المستخلص الجاري (جداول قياس الأعمال المنفذة) — مدير إدارة المشاريع
// =============================================================
// تُفتح بعد اختيار المشروع من أيقونة «مستخلص جاري»: إنشاء جلسة
// قياس (رقم + تاريخ) تحتوي مقاطعًا، وكل مقطع عنوانه وصفوف أبعاد
// (بيان العمل، الوحدة، الطول، عرض سفلي، عرض علوي، متوسط الارتفاع،
// إجمالي يدوي اختياري، ملاحظات) — يُحسب متوسط العرض والإجمالي
// تلقائيًا كما في النموذج الورقي، ثم تُحفظ الجلسة في table_cama
// ويُطبع ملف PDF مشابه للنموذج.
// =============================================================

/// سطر قياس في المحرر (نصوص الحقول كما كُتبت).
class InterimRowDraft {
  InterimRowDraft({
    String? uid,
    this.work = '',
    this.unit = '',
    this.length = '',
    this.widthBottom = '',
    this.widthTop = '',
    this.heightAvg = '',
    this.manualTotal = '',
    this.note = '',
  }) : uid = uid ?? DateTime.now().microsecondsSinceEpoch.toString();

  final String uid;
  String work;
  String unit;
  String length;
  String widthBottom;
  String widthTop;
  String heightAvg;
  String manualTotal;
  String note;

  double _num(String text) {
    final double? value =
        double.tryParse(text.trim().replaceAll('٫', '.'));
    return value ?? 0;
  }

  double? get manualTotalValue {
    final String text = manualTotal.trim();
    if (text.isEmpty) return null;
    final double? value = double.tryParse(text.replaceAll('٫', '.'));
    return value;
  }

  double get lengthValue => _num(length);
  double get widthBottomValue => _num(widthBottom);
  double get widthTopValue => _num(widthTop);
  double get heightAvgValue => _num(heightAvg);

  double get widthAvgValue =>
      interimRowWidthAvg(widthBottomValue, widthTopValue);

  double get totalValue => interimRowTotal(
        length: lengthValue,
        widthBottom: widthBottomValue,
        widthTop: widthTopValue,
        heightAvg: heightAvgValue,
        manualTotal: manualTotalValue,
      );

  Map<String, dynamic> toSaveData() => <String, dynamic>{
        'work': work.trim(),
        'unit': unit.trim(),
        'length': lengthValue,
        'widthBottom': widthBottomValue,
        'widthTop': widthTopValue,
        'heightAvg': heightAvgValue,
        'manualTotal': manualTotalValue,
        'total': totalValue,
        'note': note.trim(),
      };

  static InterimRowDraft fromData(Map<String, dynamic> data) {
    String fmt(dynamic value) {
      if (value is! num) return '';
      final double d = value.toDouble();
      return d == d.roundToDouble() ? d.round().toString() : '$d';
    }

    return InterimRowDraft(
      uid: DateTime.now().microsecondsSinceEpoch.toString(),
      work: (data['work'] ?? '').toString(),
      unit: (data['unit'] ?? '').toString(),
      length: fmt(data['length']),
      widthBottom: fmt(data['widthBottom']),
      widthTop: fmt(data['widthTop']),
      heightAvg: fmt(data['heightAvg']),
      manualTotal: data['manualTotal'] == null
          ? ''
          : fmt(data['manualTotal']),
      note: (data['note'] ?? '').toString(),
    );
  }
}

/// مقطع قياس في المحرر.
class InterimSectionDraft {
  InterimSectionDraft({String? uid, this.title = '', List<InterimRowDraft>? rows})
      : uid = uid ?? DateTime.now().microsecondsSinceEpoch.toString(),
        rows = rows ?? <InterimRowDraft>[InterimRowDraft()];

  final String uid;
  String title;
  final List<InterimRowDraft> rows;

  double get sectionTotal =>
      rows.fold(0, (sum, row) => sum + row.totalValue);
}

class InterimStatementPage extends StatefulWidget {
  const InterimStatementPage({
    super.key,
    required this.projectId,
    required this.projectName,
    required this.projectCode,
    required this.governorateName,
  });

  final String projectId;
  final String projectName;
  final String projectCode;
  final String governorateName;

  @override
  State<InterimStatementPage> createState() => _InterimStatementPageState();
}

class _InterimStatementPageState extends State<InterimStatementPage> {
  final FirestoreService _service = FirestoreService();

  bool _loading = true;
  String? _error;

  /// الجلسات المحفوظة لهذا المشروع (الأحدث أولًا).
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> _sessions =
      <QueryDocumentSnapshot<Map<String, dynamic>>>[];

  @override
  void initState() {
    super.initState();
    _loadSessions();
  }

  Future<void> _loadSessions() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs =
          await _service
              .tableCamaRef()
              .where('projectId', isEqualTo: widget.projectId)
              .get()
              // tableCamaRef() معلمة خام، فتُحوَّل الوثائق صراحةً.
              .then((snapshot) =>
                  snapshot.docs.cast<QueryDocumentSnapshot<Map<String, dynamic>>>().toList());

      final List<QueryDocumentSnapshot<Map<String, dynamic>>> filtered =
          docs.where((doc) {
        final dynamic type = doc.data()['type'];
        return type == null || type == 'interim_statement';
      }).toList()
        ..sort((a, b) {
          final dynamic ta = a.data()['createdAt'];
          final dynamic tb = b.data()['createdAt'];
          if (ta is Timestamp && tb is Timestamp) {
            return tb.compareTo(ta);
          }
          return 0;
        });

      if (!mounted) return;
      setState(() {
        _sessions
          ..clear()
          ..addAll(filtered);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = 'تعذر تحميل المستخلصات الجارية: $error';
        _loading = false;
      });
    }
  }

  Future<void> _openEditor({
    QueryDocumentSnapshot<Map<String, dynamic>>? session,
  }) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => InterimStatementEditorPage(
          projectId: widget.projectId,
          projectName: widget.projectName,
          projectCode: widget.projectCode,
          governorateName: widget.governorateName,
          session: session,
        ),
      ),
    );
    _loadSessions();
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'مستخلص جاري',
      showBackButton: true,
      child: AppPage(
        // false: القائمة تستخدم Expanded داخل ارتفاع محدود — التمرير
        // الافتراضي هنا يكسر التخطيط فتظهر الصفحة فارغة.
        scrollable: false,
        child: _loading
            ? const AppLoading(message: 'جاري تحميل المستخلصات...')
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  AppPageHeader(
                    title: widget.projectName.trim().isEmpty
                        ? 'المستخلص الجاري'
                        : 'المستخلص الجاري — ${widget.projectName}',
                    subtitle:
                        'جداول قياس الأعمال المنفذة كما في النموذج الورقي: '
                        'لكل مقطع عنوانه وصفوف الأبعاد (الطول، عرض سفلي '
                        'وعلوي، متوسط العرض والارتفاع) ويُحسب الإجمالي '
                        'تلقائيًا، ثم يُطبع ملف PDF رسمي.',
                    icon: Icons.square_foot_outlined,
                  ),
                  AppSpacing.verticalMd,
                  AppButton(
                    label: 'مستخلص جاري جديد',
                    icon: Icons.post_add_outlined,
                    expanded: true,
                    onPressed: () => _openEditor(),
                  ),
                  AppSpacing.verticalMd,
                  if (_error != null)
                    AppCard(
                      color: AppColors.danger.withValues(alpha: 0.06),
                      child: Text(_error!, style: AppTextStyles.body),
                    )
                  else if (_sessions.isEmpty)
                    const AppEmpty(
                      icon: Icons.square_foot_outlined,
                      message:
                          'لا توجد مستخلصات جارية محفوظة لهذا المشروع بعد. '
                          'أنشئ مستخلصًا جديدًا وابدأ بإدخال مقاطع القياس.',
                    )
                  else
                    Expanded(
                      child: ListView.separated(
                        itemCount: _sessions.length,
                        separatorBuilder: (_, __) => AppSpacing.verticalSm,
                        itemBuilder: (context, index) =>
                            _buildSessionCard(_sessions[index]),
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  Widget _buildSessionCard(
    QueryDocumentSnapshot<Map<String, dynamic>> session,
  ) {
    final Map<String, dynamic> data = session.data();
    final dynamic serial = data['serial'];
    final String dateHijri = (data['dateHijri'] ?? '').toString().trim();
    final String dateGregorian =
        (data['dateGregorian'] ?? '').toString().trim();
    final int sectionCount = (data['sections'] as List<dynamic>? ?? <dynamic>[])
        .length;

    return AppCard(
      onTap: () => _openEditor(session: session),
      child: Row(
        children: <Widget>[
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: AppColors.secondary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.square_foot_outlined,
              color: AppColors.secondary,
            ),
          ),
          AppSpacing.horizontalMd,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'المستخلص رقم ${serial is num ? serial : '—'}',
                  style: AppTextStyles.cardTitle,
                ),
                AppSpacing.verticalXs,
                Text(
                  '$sectionCount مقاطع قياس'
                  '${dateHijri.isEmpty ? '' : '  |  الموافق $dateHijri'}'
                  '${dateGregorian.isEmpty ? '' : ' ($dateGregorian)'}',
                  style: AppTextStyles.bodySecondary,
                ),
              ],
            ),
          ),
          const Icon(
            Icons.arrow_forward_ios,
            size: 16,
            color: AppColors.textSecondary,
          ),
        ],
      ),
    );
  }
}

// =============================================================
// محرر المستخلص الجاري: معلومات الجلسة + المقاطع والصفوف
// =============================================================

class InterimStatementEditorPage extends StatefulWidget {
  const InterimStatementEditorPage({
    super.key,
    required this.projectId,
    required this.projectName,
    required this.projectCode,
    required this.governorateName,
    this.session,
  });

  final String projectId;
  final String projectName;
  final String projectCode;
  final String governorateName;

  /// جلسة محفوظة يُفتح المحرر عليها؛ null = مستخلص جديد.
  final QueryDocumentSnapshot<Map<String, dynamic>>? session;

  @override
  State<InterimStatementEditorPage> createState() =>
      _InterimStatementEditorPageState();
}

class _InterimStatementEditorPageState
    extends State<InterimStatementEditorPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirestoreService _service = FirestoreService();
  final FirebaseAuth _auth = FirebaseAuth.instance;

  late final TextEditingController _serialController;
  late final TextEditingController _dayController;
  late final TextEditingController _dateController;
  late final TextEditingController _hijriController;

  final List<InterimSectionDraft> _sections = <InterimSectionDraft>[];

  /// بنود المشروع (الاسم، الوحدة، الرقم) لتعبئة بيان العمل من البنود.
  List<Map<String, String>> _projectItems = <Map<String, String>>[];

  /// متحكمات حقول الصفوف حسب معرف الصف (تُنشأ كسولًا وتُتخلص عند الخروج).
  final Map<String, Map<String, TextEditingController>> _rowControllers =
      <String, Map<String, TextEditingController>>{};

  bool _saving = false;
  String? _docId;

  @override
  void initState() {
    super.initState();
    final DateTime now = DateTime.now();
    _dayController = TextEditingController(text: HijriDate.weekdayName(now));
    _dateController = TextEditingController(
      text: '${now.year}/${now.month.toString().padLeft(2, '0')}/'
          '${now.day.toString().padLeft(2, '0')}',
    );
    _hijriController = TextEditingController(text: HijriDate.formatDate(now));

    final Map<String, dynamic>? data = widget.session?.data();
    final dynamic serial = data?['serial'];
    _serialController = TextEditingController(
      text: serial is num ? serial.round().toString() : '1',
    );

    _loadProjectItems();

    if (data != null) {
      _docId = widget.session!.id;
      final List<dynamic> sections =
          (data['sections'] as List<dynamic>? ?? <dynamic>[]);
      for (final dynamic section in sections) {
        final Map<String, dynamic> sectionData =
            section is Map<String, dynamic> ? section : <String, dynamic>{};
        _sections.add(InterimSectionDraft(
          title: (sectionData['title'] ?? '').toString(),
          rows: <InterimRowDraft>[
            for (final dynamic row
                in (sectionData['rows'] as List<dynamic>? ?? <dynamic>[]))
              InterimRowDraft.fromData(
                row is Map<String, dynamic> ? row : <String, dynamic>{},
              ),
          ],
        ));
      }
    } else {
      _sections.add(InterimSectionDraft());
    }
  }

  @override
  void dispose() {
    _serialController.dispose();
    _dayController.dispose();
    _dateController.dispose();
    _hijriController.dispose();
    for (final Map<String, TextEditingController> controllers
        in _rowControllers.values) {
      for (final TextEditingController controller in controllers.values) {
        controller.dispose();
      }
    }
    super.dispose();
  }

  // ============================================================
  // بنود المشروع: تعبئة بيان العمل ووحدة السطر من بند مختار
  // ============================================================

  Future<void> _loadProjectItems() async {
    try {
      final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs =
          await _firestore
              .collection('items')
              .where('projectId', isEqualTo: widget.projectId)
              .get()
              .then((snapshot) => snapshot.docs);

      final List<Map<String, String>> items = <Map<String, String>>[];
      for (final QueryDocumentSnapshot<Map<String, dynamic>> doc in docs) {
        final Map<String, dynamic> data = doc.data();
        final String name = (data['name'] ?? '').toString().trim();
        if (name.isEmpty) continue;
        items.add(<String, String>{
          'name': name,
          'unit': (data['unit'] ?? '').toString().trim(),
          'code': (data['code'] ?? '').toString().trim(),
        });
      }
      items.sort((a, b) {
        final int? ca = int.tryParse(a['code'] ?? '');
        final int? cb = int.tryParse(b['code'] ?? '');
        if (ca != null && cb != null) return ca.compareTo(cb);
        return (a['name'] ?? '').compareTo(b['name'] ?? '');
      });

      if (!mounted) return;
      setState(() => _projectItems = items);
    } catch (_) {
      // فشل جلب البنود يبقي الإدخال اليدوي متاحًا كما هو.
    }
  }

  Future<void> _pickItemForRow(
    InterimRowDraft row,
    Map<String, TextEditingController> controllers,
  ) async {
    if (_projectItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'لا توجد بنود محملة لهذا المشروع — أدخل بيان العمل يدويًا.',
            textDirection: TextDirection.rtl,
          ),
        ),
      );
      return;
    }

    final Map<String, String>? selected = await _showItemPicker();
    if (selected == null || !mounted) return;
    setState(() {
      row.work = selected['name'] ?? '';
      row.unit = selected['unit'] ?? '';
      controllers['work']!.text = row.work;
      controllers['unit']!.text = row.unit;
    });
  }

  /// حوار اختيار البند مع بحث بالاسم أو الرقم.
  Future<Map<String, String>?> _showItemPicker() async {
    final TextEditingController search = TextEditingController();

    Future<Map<String, String>?> result = showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (context, setDialogState) {
            final String query = search.text.trim().toLowerCase();
            final List<Map<String, String>> filtered = query.isEmpty
                ? _projectItems
                : _projectItems
                    .where((item) =>
                        (item['name'] ?? '')
                            .toLowerCase()
                            .contains(query) ||
                        (item['code'] ?? '').contains(query))
                    .toList(growable: false);

            return AlertDialog(
              title: const Text('اختر البند من بنود المشروع'),
              content: SizedBox(
                width: 460,
                height: 440,
                child: Column(
                  children: <Widget>[
                    TextField(
                      controller: search,
                      onChanged: (_) => setDialogState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'بحث باسم البند أو رقمه',
                        border: OutlineInputBorder(),
                        isDense: true,
                        prefixIcon: Icon(Icons.search),
                      ),
                    ),
                    AppSpacing.verticalSm,
                    Expanded(
                      child: filtered.isEmpty
                          ? const Center(
                              child: Text('لا توجد بنود مطابقة للبحث.'),
                            )
                          : ListView.separated(
                              itemCount: filtered.length,
                              separatorBuilder: (_, __) =>
                                  const Divider(height: 1),
                              itemBuilder: (context, index) {
                                final Map<String, String> item =
                                    filtered[index];
                                final String code = item['code'] ?? '';
                                final String unit = item['unit'] ?? '';
                                return ListTile(
                                  title: Text(item['name'] ?? ''),
                                  subtitle: Text(
                                    code.isEmpty
                                        ? (unit.isEmpty ? 'بند المشروع' : 'الوحدة: $unit')
                                        : 'رقم: $code'
                                            '${unit.isEmpty ? '' : ' — الوحدة: $unit'}',
                                  ),
                                  trailing: const Icon(Icons.chevron_left),
                                  onTap: () => Navigator.pop(
                                      dialogContext, item),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('إلغاء'),
                ),
              ],
            );
          },
        ),
      ),
    );

    await result;
    if (mounted) search.dispose();
    return result;
  }

  /// متحكمات صف واحد — تُنشأ مرة واحدة لكل حقل ويُحفظ نصها في النموذج.
  Map<String, TextEditingController> _controllersOf(InterimRowDraft row) {
    return _rowControllers.putIfAbsent(row.uid, () {
      return <String, TextEditingController>{
        'work': TextEditingController(text: row.work),
        'unit': TextEditingController(text: row.unit),
        'length': TextEditingController(text: row.length),
        'widthBottom': TextEditingController(text: row.widthBottom),
        'widthTop': TextEditingController(text: row.widthTop),
        'heightAvg': TextEditingController(text: row.heightAvg),
        'manualTotal': TextEditingController(text: row.manualTotal),
        'note': TextEditingController(text: row.note),
      };
    });
  }

  double _num(String text) {
    final double? value = double.tryParse(text.trim().replaceAll('٫', '.'));
    return value ?? 0;
  }

  InterimStatementPdfData _buildPdfData() {
    return InterimStatementPdfData(
      projectName: widget.projectName,
      governorateName: widget.governorateName,
      serialText: _serialController.text.trim(),
      dayName: _dayController.text.trim(),
      dateGregorian: _dateController.text.trim(),
      dateHijri: _hijriController.text.trim(),
      sections: <InterimMeasurementSection>[
        for (final InterimSectionDraft section in _sections)
          InterimMeasurementSection(
            title: section.title.trim().isEmpty
                ? 'المقطع'
                : section.title.trim(),
            lines: <InterimMeasurementLine>[
              for (var i = 0; i < section.rows.length; i++)
                InterimMeasurementLine(
                  index: i + 1,
                  work: section.rows[i].work.trim(),
                  unit: section.rows[i].unit.trim(),
                  length: section.rows[i].lengthValue,
                  widthBottom: section.rows[i].widthBottomValue,
                  widthTop: section.rows[i].widthTopValue,
                  heightAvg: section.rows[i].heightAvgValue,
                  total: section.rows[i].totalValue,
                  note: section.rows[i].note.trim(),
                ),
            ],
          ),
      ],
    );
  }

  Map<String, dynamic> _buildDoc() {
    return <String, dynamic>{
      'type': 'interim_statement',
      'projectId': widget.projectId,
      'projectName': widget.projectName,
      'projectCode': widget.projectCode,
      'governorateName': widget.governorateName,
      'serial': _num(_serialController.text).round(),
      'dayName': _dayController.text.trim(),
      'dateGregorian': _dateController.text.trim(),
      'dateHijri': _hijriController.text.trim(),
      'sections': <Map<String, dynamic>>[
        for (final InterimSectionDraft section in _sections)
          <String, dynamic>{
            'title': section.title.trim(),
            'rows': <Map<String, dynamic>>[
              for (final InterimRowDraft row in section.rows)
                row.toSaveData(),
            ],
          },
      ],
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final User? user = _auth.currentUser;
      if (_docId == null) {
        final doc = await _service.tableCamaRef().add(<String, dynamic>{
          ..._buildDoc(),
          'createdAt': FieldValue.serverTimestamp(),
          'createdBy': user?.uid ?? '',
        });
        _docId = doc.id;
      } else {
        await _service
            .tableCamaRef()
            .doc(_docId)
            .update(<String, dynamic>{..._buildDoc()});
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تم حفظ المستخلص الجاري.',
              textDirection: TextDirection.rtl),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('تعذر حفظ المستخلص: $error',
            textDirection: TextDirection.rtl),
        backgroundColor: AppColors.danger,
      ));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openPdfPreview() async {
    if (_sections.isEmpty) return;
    try {
      final InterimStatementPdfData data = _buildPdfData();
      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(
              title: AppBarBrandTitle('معاينة المستخلص الجاري'),
            ),
            body: PdfPreview(
              pdfFileName:
                  'interim_statement_${_serialController.text.trim()}.pdf',
              canChangeOrientation: false,
              canChangePageFormat: false,
              initialPageFormat: PdfPageFormat.a4,
              build: (_) => buildInterimStatementPdf(data),
            ),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('تعذر فتح معاينة المستخلص: $error',
            textDirection: TextDirection.rtl),
        backgroundColor: AppColors.danger,
      ));
    }
  }

  void _addSection() {
    setState(() => _sections.add(InterimSectionDraft()));
  }

  void _removeSection(int index) {
    setState(() {
      for (final InterimRowDraft row in _sections[index].rows) {
        _rowControllers.remove(row.uid);
      }
      _sections.removeAt(index);
    });
  }

  void _addRow(int sectionIndex) {
    setState(() => _sections[sectionIndex].rows.add(InterimRowDraft()));
  }

  void _removeRow(int sectionIndex, int rowIndex) {
    setState(() {
      _rowControllers.remove(_sections[sectionIndex].rows[rowIndex].uid);
      _sections[sectionIndex].rows.removeAt(rowIndex);
      if (_sections[sectionIndex].rows.isEmpty) {
        _sections[sectionIndex].rows.add(InterimRowDraft());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'تحرير المستخلص الجاري',
      showBackButton: true,
      // الحفظ والطباعة والمجموع في شريط سفلي ثابت ظاهر دائمًا.
      bottomBar: _buildEditorBottomBar(),
      child: AppPage(
        // false: قائمة المقاطع تستخدم Expanded داخل ارتفاع محدود.
        scrollable: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppPageHeader(
              title: 'المستخلص الجاري — ${widget.projectName}',
              subtitle:
                  'أضف مقاطع القياس وصفوف الأبعاد كما في النموذج الورقي؛ '
                  'متوسط العرض والإجمالي يُحسبان تلقائيًا، والإجمالي اليدوي '
                  'يتجاوزهما (يُقبل سالبًا لخصم مثل حجم الفتحة).',
              icon: Icons.square_foot_outlined,
            ),
            AppSpacing.verticalMd,
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('معلومات المستخلص', style: AppTextStyles.sectionTitle),
                  AppSpacing.verticalSm,
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _buildInfoField(
                          controller: _serialController,
                          label: 'الرقم',
                        ),
                      ),
                      AppSpacing.horizontalSm,
                      Expanded(
                        child: _buildInfoField(
                          controller: _dayController,
                          label: 'اليوم',
                        ),
                      ),
                      AppSpacing.horizontalSm,
                      Expanded(
                        child: _buildInfoField(
                          controller: _dateController,
                          label: 'التاريخ',
                        ),
                      ),
                      AppSpacing.horizontalSm,
                      Expanded(
                        child: _buildInfoField(
                          controller: _hijriController,
                          label: 'الموافق (هجري)',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            AppSpacing.verticalMd,
            Expanded(
              child: ListView.separated(
                itemCount: _sections.length,
                separatorBuilder: (_, __) => AppSpacing.verticalSm,
                itemBuilder: (context, index) =>
                    _buildSectionCard(index),
              ),
            ),
            AppSpacing.verticalSm,
            AppOutlinedButton(
              text: 'إضافة مقطع قياس',
              icon: Icons.add_chart_outlined,
              expanded: true,
              onPressed: _addSection,
            ),
          ],
        ),
      ),
    );
  }

  /// الشريط السفلي الثابت: المجموع الكلي + حفظ + عرض وطباعة PDF.
  Widget _buildEditorBottomBar() {
    final double grandTotal = _sections.fold(
      0,
      (sum, section) => sum + section.sectionTotal,
    );

    return Material(
      color: AppColors.surface,
      elevation: 10,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'عدد المقاطع: ${_sections.length}  |  '
                'إجمالي القياس: ${ProjectCosts.formatMoney(grandTotal)}',
                style: AppTextStyles.small,
                textAlign: TextAlign.center,
              ),
              AppSpacing.verticalSm,
              Row(
                children: <Widget>[
                  Expanded(
                    child: AppButton(
                      label: _saving ? 'جارٍ الحفظ...' : 'حفظ المستخلص',
                      icon: Icons.save_outlined,
                      loading: _saving,
                      onPressed: _save,
                    ),
                  ),
                  AppSpacing.horizontalSm,
                  Expanded(
                    child: AppButton(
                      label: 'عرض وطباعة (PDF)',
                      icon: Icons.picture_as_pdf_outlined,
                      onPressed: _openPdfPreview,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInfoField({
    required TextEditingController controller,
    required String label,
  }) {
    return TextField(
      controller: controller,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
    );
  }

  Widget _buildSectionCard(int sectionIndex) {
    final InterimSectionDraft section = _sections[sectionIndex];

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(
                    labelText:
                        'عنوان المقطع (مثال: الجدار الساند عند المحطة 0+038 — 0+055)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (value) => section.title = value,
                ),
              ),
              IconButton(
                tooltip: 'حذف المقطع',
                icon: const Icon(Icons.delete_outline,
                    color: AppColors.danger),
                onPressed: () => _removeSection(sectionIndex),
              ),
            ],
          ),
          AppSpacing.verticalXs,
          Text(
            'استخدم زر «اختيار بند من المشروع» في كل سطر لتعبئة بيان '
            'العمل ووحدته من بنود المشروع المستوردة.',
            style: AppTextStyles.small,
          ),
          AppSpacing.verticalSm,
          for (var rowIndex = 0; rowIndex < section.rows.length; rowIndex++)
            _buildRowEditor(sectionIndex, rowIndex),
          AppOutlinedButton(
            text: 'إضافة سطر قياس',
            icon: Icons.add,
            expanded: true,
            onPressed: () => _addRow(sectionIndex),
          ),
          AppSpacing.verticalSm,
          Text(
            'مجموع المقطع: ${ProjectCosts.formatMoney(section.sectionTotal)}',
            style: AppTextStyles.body
                .copyWith(fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  Widget _buildRowEditor(int sectionIndex, int rowIndex) {
    final InterimRowDraft row = _sections[sectionIndex].rows[rowIndex];
    final Map<String, TextEditingController> controllers =
        _controllersOf(row);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                flex: 4,
                child: _buildRowField(
                  controller: controllers['work']!,
                  label: 'بيان العمل',
                  onChanged: (value) => row.work = value,
                ),
              ),
              AppSpacing.horizontalSm,
              Expanded(
                child: _buildRowField(
                  controller: controllers['unit']!,
                  label: 'الوحدة',
                  onChanged: (value) => row.unit = value,
                ),
              ),
              AppSpacing.horizontalSm,
              SizedBox(
                width: 34,
                child: Align(
                  alignment: Alignment.center,
                  child: IconButton(
                    tooltip: 'اختيار بند من المشروع',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.list_alt_outlined,
                        color: AppColors.info),
                    onPressed: () => _pickItemForRow(row, controllers),
                  ),
                ),
              ),
              AppSpacing.horizontalSm,
              SizedBox(
                width: 34,
                child: Align(
                  alignment: Alignment.center,
                  child: IconButton(
                    tooltip: 'حذف السطر',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.remove_circle_outline,
                        color: AppColors.danger),
                    onPressed: () => _removeRow(sectionIndex, rowIndex),
                  ),
                ),
              ),
            ],
          ),
          AppSpacing.verticalXs,
          Row(
            children: <Widget>[
              Expanded(
                child: _buildRowField(
                  controller: controllers['length']!,
                  label: 'الطول',
                  numeric: true,
                  onChanged: (value) => row.length = value,
                ),
              ),
              AppSpacing.horizontalXs,
              Expanded(
                child: _buildRowField(
                  controller: controllers['widthBottom']!,
                  label: 'عرض سفلي',
                  numeric: true,
                  onChanged: (value) => row.widthBottom = value,
                ),
              ),
              AppSpacing.horizontalXs,
              Expanded(
                child: _buildRowField(
                  controller: controllers['widthTop']!,
                  label: 'عرض علوي',
                  numeric: true,
                  onChanged: (value) => row.widthTop = value,
                ),
              ),
              AppSpacing.horizontalXs,
              Expanded(
                child: _buildRowField(
                  controller: controllers['heightAvg']!,
                  label: 'متوسط الارتفاع',
                  numeric: true,
                  onChanged: (value) => row.heightAvg = value,
                ),
              ),
            ],
          ),
          AppSpacing.verticalXs,
          Row(
            children: <Widget>[
              Expanded(
                child: _buildRowField(
                  controller: controllers['manualTotal']!,
                  label: 'إجمالي يدوي (اختياري — يُقبل سالبًا)',
                  numeric: true,
                  onChanged: (value) => row.manualTotal = value,
                ),
              ),
              AppSpacing.horizontalSm,
              Expanded(
                child: _buildRowField(
                  controller: controllers['note']!,
                  label: 'ملاحظات',
                  onChanged: (value) => row.note = value,
                ),
              ),
            ],
          ),
          AppSpacing.verticalXs,
          Text(
            'متوسط العرض: ${ProjectCosts.formatNumber(row.widthAvgValue)}  |  '
            'الإجمالي: ${ProjectCosts.formatNumber(row.totalValue)}',
            style: AppTextStyles.small,
          ),
        ],
      ),
    );
  }

  Widget _buildRowField({
    required TextEditingController controller,
    required String label,
    required void Function(String) onChanged,
    bool numeric = false,
  }) {
    return TextField(
      controller: controller,
      keyboardType: numeric
          ? const TextInputType.numberWithOptions(
              decimal: true, signed: false)
          : TextInputType.text,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
      onChanged: (value) {
        onChanged(value);
        setState(() {});
      },
    );
  }
}
