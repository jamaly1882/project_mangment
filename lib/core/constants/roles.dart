// ============================================================
// أدوار النظام — الهيكل الإداري
// ============================================================
//
// الهيكل الإداري المعتمد:
//
//   المشرف الرئيسي (المدير)
//   ├── مدير إدارة المشاريع
//   │   ├── مدير التكلفة والإنتاج
//   │   ├── ضابط القطاع
//   │   │   └── مشرف المشروع
//   │   └── مهندس المشروع (= مدير المشروع)
//   ├── مدير إدارة الحركة
//   │   ├── مدير المحروقات (إدارة الديزل)
//   │   │   └── مراقب الحركة
//   │   └── مدير الورشة والصيانة
//   └── المدير المالي
//       ├── المحاسب (محاسب المشروع)
//       ├── المشتروات
//       ├── المخازن
//       └── الحسابات والمراجعة
//
// ------------------------------------------------------------
// مسار العمل (من يخلق مَن، ومن يدخل ماذا)
// ------------------------------------------------------------
//
// 1) المشرف الرئيسي:
//    • يحدد المحافظة والمديرية.
//    • ينشئ ثلاثة حسابات فقط: مدير إدارة المشاريع ومدير
//      إدارة الحركة والمدير المالي (الاسم + الهاتف
//      + اسم المستخدم + كلمة السر).
//    • بقية المستخدمين تنشئهم إداراتهم من صفحاتها.
//
// 2) مدير إدارة المشاريع (يدخل باسم مستخدم وكلمة سر):
//    • يُدخل جدول القطاعات: المحافظة + المديرية + اسم القطاع.
//    • ينشئ المشروع ويختار له المحافظة والمديرية والقطاع من
//      جدول القطاعات، فيصبح المشروع تابعًا لقطاع محدد.
//    • ينشئ حسابات إدارته: مدير التكلفة والإنتاج، وضابط القطاع
//      (ويُحدَّد له قطاعه)، ومهندس المشروع (= مدير المشروع) ويربطه
//      بالمشروع، ومشرف المشروع عند الحاجة.
//    • عند اختيار أي مشروع يستورد ملف إكسل للبنود (اسم البند والوحدة
//      والسعر والإجمالي والكمية)، ويدير المواد.
//
// 2.1) ضابط القطاع (يدخل باسم مستخدم وكلمة سر):
//    • يُحدَّد له قطاع واحد عند إنشاء الحساب.
//    • يرى مشاريع قطاعه فقط (محافظته ∩ قطاعه).
//    • ينشئ حساب مشرف المشروع ويربطه بمشاريع القطاع.
//    • يتابع التنفيذ التابع للقطاع: الكميات المنفذة ونسب الإنجاز
//      وتقارير الصرف والإنجاز لمشاريع القطاع.
//
// 3) مدير التكلفة والإنتاج:
//    • يختار البند من البنود المستوردة فتظهر الوحدة والكمية تلقائيًا
//      للقراءة فقط، ويضيف فقط المدة الزمنية للعقد.
//    • يحدد التكلفة التقديرية لكل بند، والتكاليف المحملة على المشروع،
//      والموازنة التخطيطية للمشروع.
//    • يربط التكلفة الفعلية لكل بند.
//    • يحدد مشرفًا لكل بند في المشروع.
//
// 4) مشرف المشروع (ميداني — يدخل باسم مستخدم وكلمة سر):
//    • يدخل الكميات المنفذة.
//    • يدخل التكاليف الفعلية للبنود.
//
// 5) مدير إدارة الحركة:
//    • ينشئ حسابات إدارته: مدير المحروقات ومدير الورشة
//      والصيانة ومراقب الحركة.
//    • يضيف المعدة بكودها ويربطها بالمشروع الذي تعمل فيه،
//      فتنتقل بياناتها إلى إدارة الديزل وإدارة الورشة والصيانة.
//    • ينقل المعدات بين المشاريع ويتابع ملف كل معدة.
//
// 6) إدارة الديزل — مدير المحروقات ومراقب الحركة
//    (مراقب الحركة مستقل عن تكاليف المشرف):
//    • نافذة «استهلاك المعدات»: كل معدة بكودها ورقم مشروعها،
//      يُسجَّل صرف ديزلها وكمية ما اشتغلته.
//    • نافذة «استهلاك الوقود»: استهلاك كل مشروع برقمه
//      وكمية استهلاكه في اليوم.
//
// 7) مدير الورشة والصيانة:
//    • يكتب الأعطال وبدلات التواير وقطع الغيار والصيانة.
//    • كل ما سبق يُضاف إلى ملف المعدة، ويُحتسب فيه الإهلاك
//      وبدل الأعطال تلقائيًا.
//
// 8) المدير المالي:
//    • ينشئ حساب المحاسب (حساب واحد أو أكثر حسب وحدات العمل).
//    • يعتمد الموازنات ويتابع الالتزامات المالية (وضع إشراف).
//
// 9) المحاسب — المسؤول عن كل الأعمال المحاسبية في الوحدة:
//    • سندات القبض وسندات الصرف.
//    • الصندوق: الرصيد الافتتاحي وحركة القبض والصرف والرصيد الجاري.
//    • القيود اليومية (يدوية، وسندات تُرحَّل تلقائيًا إلى القيود).
//    • يُربطه المدير المالي بمشروع واحد (projectId)، فتُقيَّد كل
//      أعماله بسندات وقيود وصندوق ذلك المشروع فقط.
//
// كل سند يُرحَّل تلقائيًا إلى قيد يومية متوازن (مدين = دائن)،
// وتعديل السند أو حذفه يعدّل قيده أو يحذفه معه.
//
// ------------------------------------------------------------
// الأدوار القديمة
// ------------------------------------------------------------
//
// الأدوار القديمة (admin / project_manager / engineer /
// supervisor / driver / accountant) تبقى مقبولة للقراءة حتى لا
// تتعطل الحسابات الموجودة، وتترجم تلقائيًا إلى الدور الجديد
// المكافئ عبر [AppRoles.normalize].
// ============================================================

class AppRoles {
  AppRoles._();

  // ==========================================================
  // أدوار الهيكل الإداري (المفاتيح الجديدة)
  // ==========================================================

  /// المشرف الرئيسي — قمة الهرم.
  static const String generalManager = 'general_manager';

  /// المشرف الرئيسي للمحافظة — يصفّه المشرف الرئيسي العام بمحافظة.
  ///
  /// يحمل `governorateId`/`governorateName` في وثيقته، ولا يرى إلا بيانات
  /// محافظته. ينشئ مديري محافظته الثلاثة: إدارة المشاريع، الحركة، والمالي.
  static const String governorateManager = 'governorate_manager';

  /// مدير إدارة المشاريع.
  static const String projectsDeptManager = 'projects_dept_manager';

  /// مدير التكلفة والإنتاج.
  static const String qualityCostManager = 'quality_cost_manager';

  /// ضابط القطاع — يُحدَّد له قطاع واحد من جدول القطاعات الذي
  /// يدخله مدير إدارة المشاريع (المحافظة/المديرية/القطاع).
  ///
  /// يرى مشاريع قطاعه فقط، وينشئ حساب مشرف المشروع لقطاعه،
  /// ويتابع تنفيذ المشاريع التابعة للقطاع.
  static const String sectorOfficer = 'sector_officer';

  /// مهندس المشروع — هو مدير المشروع، يحدده مدير إدارة
  /// المشاريع عند بناء المشروع.
  static const String projectEngineer = 'project_engineer';

  /// مشرف المشروع — ميداني، يدخل الكميات المنفذة والتكاليف.
  static const String projectSupervisor = 'project_supervisor';

  /// مدير إدارة الحركة.
  static const String movementDeptManager = 'movement_dept_manager';

  /// مدير المحروقات.
  static const String fuelManager = 'fuel_manager';

  /// مراقب الحركة — استهلاك المعدات من المحروقات والكمية
  /// التي اشتغلت فيها المعدة. مستقل عن تكاليف المشرف.
  static const String movementMonitor = 'movement_monitor';

  /// مدير الورشة والصيانة — يسجّل الأعطال وبدلات التواير
  /// وقطع الغيار، وكلها تُضاف إلى ملف المعدة.
  static const String workshopManager = 'workshop_manager';

  /// المدير المالي.
  static const String financialManager = 'financial_manager';

  /// إدارة الحسابات — دور قديم، صار مكافئًا للمحاسب.
  ///
  /// يبقى المفتاح مقبولًا للقراءة حتى لا تتعطل الحسابات
  /// الموجودة، ويُترجَم تلقائيًا إلى `project_accountant` عبر
  /// [normalize]، ولم يبقَ له منصب مستقل في الشجرة.
  static const String accountsManager = 'accounts_manager';

  /// المحاسب — مسؤول عن كل الأعمال المحاسبية في المشروع/الوحدة:
  /// سندات القبض والصرف، والصندوق، والقيود اليومية.
  static const String projectAccountant = 'project_accountant';

  /// المشتروات — تتبع المدير المالي لإدارة طلبات الشراء
  /// والمشتريات المركزية للمشاريع والمخازن.
  static const String centralPurchasing = 'central_purchasing';

  /// المخازن — تتبع المدير المالي لإدارة المخزون والوارد والمنصرف
  /// على المشاريع.
  static const String warehouses = 'warehouses';

  /// الحسابات والمراجعة — تتبع المدير المالي لمراجعة السندات
  /// والقيود وموازنات المشاريع وتدقيق الحسابات.
  static const String accountsAudit = 'accounts_audit';

  // ==========================================================
  // أدوار قديمة (تبقى للقراءة والتوافق مع البيانات السابقة)
  // ==========================================================

  static const String admin = 'admin';

  /// مدير المشروع = مهندس المشروع في الهيكل الجديد.
  static const String projectManager = 'project_manager';

  static const String engineer = 'engineer';

  static const String supervisor = 'supervisor';

  /// السائق — دور قديم استُبدل بمشرف البند/المشروع.
  static const String driver = 'driver';

  static const String accountant = 'accountant';

  static const String user = 'user';

  // ==========================================================
  // ترجمة الأدوار القديمة إلى أدوار الهيكل الجديد
  // ==========================================================

  static const Map<String, String> _legacyAliases = <String, String>{
    admin: generalManager,
    projectManager: projectEngineer,
    engineer: projectEngineer,
    supervisor: projectSupervisor,
    driver: projectSupervisor,
    accountant: projectAccountant,
    // «إدارة الحسابات» كانت منصبًا وسيطًا بين المدير المالي
    // والمحاسب، وقد أُلغي: المدير المالي ينشئ المحاسب مباشرة.
    // الحسابات القديمة بهذا الدور تعمل كمحاسب.
    accountsManager: projectAccountant,
  };

  // ==========================================================
  // شجرة الهيكل: كل دور ومديره المباشر
  // (الترتيب هنا هو ترتيب العرض في المخطط)
  // ==========================================================

  static const Map<String, String> _parentOf = <String, String>{
    generalManager: '',
    governorateManager: generalManager,
    // المدراء الثلاثة صاروا تابعين لمشرف المحافظة، لا للمشرف العام:
    // «مشرف المحافظة ... يضيف مدير إدارة مشاريع للمحافظة ومدير حركة
    // للمحافظة ومدير مالي للمحافظة».
    projectsDeptManager: governorateManager,
    qualityCostManager: projectsDeptManager,
    projectEngineer: projectsDeptManager,
    // ضابط القطاع: مديره المباشر مدير إدارة المشاريع، وهو الذي
    // يحدد له قطاعه من جدول القطاعات.
    sectorOfficer: projectsDeptManager,
    // مشرف المشروع ينشئه ضابط القطاع التابع له (أو مدير إدارة
    // المشاريع)، وعمله ميداني داخل مشاريع القطاع.
    projectSupervisor: sectorOfficer,
    movementDeptManager: governorateManager,
    fuelManager: movementDeptManager,
    movementMonitor: fuelManager,
    workshopManager: movementDeptManager,
    financialManager: governorateManager,
    // حسابات الإدارة المالية التابعة للمدير المالي مباشرة:
    projectAccountant: financialManager,
    centralPurchasing: financialManager,
    warehouses: financialManager,
    accountsAudit: financialManager,
  };

  // ==========================================================
  // مهام كل دور
  // ==========================================================

  static const Map<String, String> _duties = <String, String>{
    generalManager:
        'الإشراف العام على جميع الإدارات. يحدد المحافظة والمديرية، '
            'وينشئ حسابات رؤساء الإدارات الثلاثة فقط: مدير إدارة المشاريع '
            'ومدير إدارة الحركة والمدير المالي (الاسم والهاتف واسم المستخدم '
            'وكلمة السر) — وكل إدارة تنشئ بقية مستخدميها بنفسها. '
            'يعتمد الخطط والموازنات وتقارير الإنجاز.',
    governorateManager:
        'المشرف الرئيسي للمحافظة: يشرف على كل مشاريع محافظته. '
            'ينشئ مدراء محافظته الثلاثة (إدارة المشاريع، الحركة، المالي)، '
            'ولكل منهم أيقونات المتابعة والتقارير. لا يرى إلا بيانات محافظته.',
    projectsDeptManager:
        'ينشئ المشروع، ويُدخل جدول القطاعات (المحافظة والمديرية والقطاع) '
            'ثم يستدعيه عند بناء المشروع، ويستورد ملف إكسل لبنود كل مشروع '
            '(اسم البند والوحدة والسعر والإجمالي والكمية)، وينشئ حسابات '
            'إدارته: مدير التكلفة والإنتاج وضابط القطاع ومهندس المشروع '
            '(ومشرف المشروع عند الحاجة)، ويدير المواد، ويشرف على مديري '
            'التكلفة والإنتاج وضباط القطاعات ومهندسي المشاريع.',
    qualityCostManager:
        'يختار البند من بنود المشروع المستوردة فتظهر الوحدة والكمية تلقائيًا '
            'للقراءة فقط، ويضيف فقط المدة الزمنية للعقد، ويحدد التكلفة '
            'التقديرية لكل بند، ويربط التكلفة الفعلية لكل بند، ويدير التكاليف '
            'المحملة على المشروع والموازنة التخطيطية، ويحدد مشرفًا لكل بند في المشروع.',
    sectorOfficer:
        'يُحدَّد له قطاع واحد (محافظة + مديرية + قطاع) من جدول القطاعات '
            'الذي يدخله مدير إدارة المشاريع. يرى مشاريع قطاعه فقط، '
            'وينشئ حساب مشرف المشروع ويربطه بمشاريع القطاع، ويتابع '
            'تنفيذ المشاريع التابعة للقطاع (الكميات المنفذة ونسب الإنجاز '
            'وتقارير الصرف والإنجاز).',
    projectEngineer:
        'هو مدير المشروع: يحدده مدير إدارة المشاريع عند بناء المشروع. '
            'يحدد كمية العقد للبنود والتفاصيل ويتابع تنفيذ مشروعه.',
    projectSupervisor:
        'ميداني: يدخل الكميات المنفذة لكل بند وتكاليف التنفيذ الفعلية '
            'من مواد وعمالة ومعدات.',
    movementDeptManager:
        'يضيف المعدة إلى حصر المعدات بكودها ويربطها بالمشروع الذي تعمل '
            'فيه (برقم المشروع)، فتنتقل بياناتها تلقائيًا إلى إدارة الديزل '
            'وإدارة الورشة والصيانة. ينقل المعدات بين المشاريع، ويتابع ملف '
            'كل معدة: استهلاكها وأعطالها وإهلاكها. وينشئ حسابات إدارته: '
            'مدير المحروقات ومدير الورشة والصيانة ومراقب الحركة.',
    fuelManager:
        'يدير صرف الديزل من نافذتين: «استهلاك المعدات» حيث تظهر كل معدة '
            'بكودها ورقم مشروعها فيُسجَّل صرفها ووحدات عملها، و«استهلاك '
            'الوقود» حيث يظهر استهلاك كل مشروع برقمه وكميته في اليوم. '
            'كل صرف يُضاف إلى ملف المعدة.',
    movementMonitor:
        'يدخل استهلاك المعدة من المحروقات والكمية التي اشتغلت فيها المعدة. '
            'هذا الإدخال مستقل عن التكاليف التي يدخلها المشرف.',
    workshopManager:
        'يسجّل أعطال المعدات وبدلات التواير وقطع الغيار والصيانة الدورية '
            'بتكلفتها وساعات التوقف، وكل سجل يُضاف إلى ملف المعدة. العطل '
            'المفتوح يجعل حالة المعدة «معطلة» حتى يُغلق بعد الإصلاح، '
            'ويُحتسب الإهلاك وبدل الأعطال في ملف المعدة تلقائيًا.',
    financialManager:
        'الإشراف المالي العام واعتماد الموازنات والصرف ومتابعة '
            'الالتزامات المالية للمشاريع. ينشئ محاسبًا لكل مشروع، '
            'وينشئ حسابات: المشتروات، المخازن، والحسابات والمراجعة. '
            'يراجع القيود والموازنات ويعتمدها.',
    accountsManager:
        'دور قديم مكافئ للمحاسب: سندات الصرف والقبض، والصندوق، '
            'والقيود اليومية.',
    projectAccountant:
        'المحاسب — مسؤول عن كل الأعمال المحاسبية في المشروع: '
            'سندات القبض وسندات الصرف، والصندوق (الرصيد الافتتاحي '
            'والحركة اليومية والرصيد الجاري)، والقيود اليومية، '
            'وتقارير المشروع المالية. كل سند يُرحَّل تلقائيًا إلى '
            'قيد يومية متوازن. يُربطه المدير المالي بمشروع محدد، '
            'فتقتصر كل أعماله على سندات وقيود وصندوق ذلك المشروع.',
    centralPurchasing:
        'المشتروات — تتبع المدير المالي لإدارة أوامر الشراء '
            'المركزية والموردين وطلبات الاحتياج المعتمدة للمشاريع.',
    warehouses:
        'المخازن — تتبع المدير المالي لإدارة المخزون، وسندات '
            'الاستلام والصرف المخزني، وأرصدة المواد في المشاريع.',
    accountsAudit:
        'الحسابات والمراجعة — تتبع المدير المالي لمراجعة وتدقيق '
            'السندات والقيود اليومية وميزان المراجعة والموازنات التخطيطية والفعلية.',
  };

  // ==========================================================
  // عمليات على الأدوار
  // ==========================================================

  /// يطبّع الدور: يزيل الفراغات، ويحوّل الدور القديم إلى
  /// الدور الجديد المكافئ في الهيكل الإداري.
  static String normalize(String? role) {
    final String value = (role ?? '').trim().toLowerCase();

    if (value.isEmpty) return user;

    return _legacyAliases[value] ?? value;
  }

  /// هل الدور دور مشرف ميداني (مشرف مشروع/بند)؟
  ///
  /// يقبل الدور الجديد `project_supervisor` والأدوار القديمة
  /// `supervisor` و`driver` بعد التطبيع، فلا يُرفض حساب سليم
  /// بسبب اختلاف اسم المفتاح بين صفحات الإنشاء.
  static bool isFieldSupervisor(String? role) {
    return normalize(role) == projectSupervisor;
  }

  /// هل هذا المفتاح دور قديم؟
  static bool isLegacy(String? role) {
    return _legacyAliases.containsKey(
      (role ?? '').trim().toLowerCase(),
    );
  }

  /// اسم الدور بالعربية (بعد التطبيع).
  static String label(String? role) {
    final String value = normalize(role);

    switch (value) {
      case generalManager:
        return 'المشرف الرئيسي (المدير)';
      case governorateManager:
        return 'المشرف الرئيسي للمحافظة';
      case projectsDeptManager:
        return 'مدير إدارة المشاريع';
      case qualityCostManager:
        return 'مدير التكلفة والإنتاج';
      case sectorOfficer:
        return 'ضابط القطاع';
      case projectEngineer:
        return 'مهندس المشروع';
      case projectSupervisor:
        return 'مشرف المشروع';
      case movementDeptManager:
        return 'مدير إدارة الحركة';
      case fuelManager:
        return 'مدير المحروقات';
      case movementMonitor:
        return 'مراقب الحركة';
      case workshopManager:
        return 'مدير الورشة والصيانة';
      case financialManager:
        return 'المدير المالي';
      case accountsManager:
        return 'المحاسب';
      case projectAccountant:
        return 'المحاسب';
      case centralPurchasing:
        return 'المشتروات';
      case warehouses:
        return 'المخازن';
      case accountsAudit:
        return 'الحسابات والمراجعة';

      // تسميات قديمة إن وصلت كما هي.
      case admin:
        return 'مسؤول النظام';
      case projectManager:
        return 'مهندس المشروع';
      case engineer:
        return 'مهندس';
      case supervisor:
        return 'مشرف';
      case driver:
        return 'سائق';
      case accountant:
        return 'محاسب';
      default:
        return 'مستخدم';
    }
  }

  /// مهام الدور بالعربية.
  static String duties(String? role) {
    return _duties[normalize(role)] ?? 'لا توجد مهام معرّفة لهذا الدور.';
  }

  /// الدور المدير المباشر (فارغ إن كان الدور في القمة).
  static String parentOf(String? role) {
    final String value = normalize(role);
    return _parentOf[value] ?? '';
  }

  /// الأدوار التابعة مباشرة لهذا الدور.
  static List<String> childrenOf(String? role) {
    final String value = normalize(role);

    return _parentOf.entries
        .where((entry) => entry.value == value)
        .map((entry) => entry.key)
        .toList();
  }

  /// مستوى الدور في الهرم (القمة = 0).
  static int levelOf(String? role) {
    final String value = normalize(role);

    if (!_parentOf.containsKey(value)) return 0;

    int level = 0;
    String current = value;

    while (_parentOf.containsKey(current)) {
      final String parent = _parentOf[current] ?? '';

      if (parent.isEmpty) break;

      level++;
      current = parent;
    }

    return level;
  }

  /// كل الأدوار الواقعة تحت هذا الدور في الشجرة (الأبناء والأحفاد).
  static List<String> descendantsOf(String? role) {
    final List<String> result = <String>[];

    void walk(String current) {
      for (final String child in childrenOf(current)) {
        result.add(child);
        walk(child);
      }
    }

    walk(normalize(role));

    return result;
  }

  /// سلسلة المديرين من القمة وحتى هذا الدور (شاملة الدور نفسه).
  static List<String> chainOf(String? role) {
    final List<String> chain = <String>[normalize(role)];

    String current = chain.first;

    while (_parentOf.containsKey(current)) {
      final String parent = _parentOf[current] ?? '';

      if (parent.isEmpty) break;

      chain.insert(0, parent);
      current = parent;
    }

    return chain;
  }

  /// هل [maybeSuperior] يشرف على [other]؟
  ///
  /// يشمل الدور نفسه وكل من تحته في الشجرة.
  static bool manages(String? maybeSuperior, String? other) {
    final String superior = normalize(maybeSuperior);
    final String target = normalize(other);

    if (superior == target) return true;

    return descendantsOf(superior).contains(target);
  }

  /// هل الدور رئيس إدارة من الإدارات الثلاث؟
  ///
  /// رؤساء الإدارات هم أبناء المشرف الرئيسي المباشرون:
  /// مدير إدارة المشاريع، مدير إدارة الحركة، المدير المالي —
  /// وكل واحد منهم ينشئ حسابات كل من في إدارته.
  static bool isDepartmentHead(String? role) {
    final String value = normalize(role);

    return value == projectsDeptManager ||
        value == movementDeptManager ||
        value == financialManager;
  }

  /// الأدوار التي يستطيع هذا الدور إنشاء حسابات لها.
  ///
  /// القاعدة المعتمدة: المشرف الرئيسي ينشئ رؤساء الإدارات
  /// الثلاثة فقط (أبناءه المباشرين)، وكل رئيس إدارة ينشئ
  /// كل من في إدارته (شجرته كاملة)، وبقية الأدوار لا تنشئ
  /// حسابات إطلاقًا.
  static List<String> creatableBy(String? role) {
    final String value = normalize(role);

    if (value == generalManager) return childrenOf(value);

    // مشرف المحافظة ينشئ مديري محافظته الثلاثة (أبناءه المباشرين).
    if (value == governorateManager) return childrenOf(value);

    // ضابط القطاع ينشئ مشرف المشروع التابع لقطاعه فقط.
    if (value == sectorOfficer) return const <String>[projectSupervisor];

    if (isDepartmentHead(value)) return descendantsOf(value);

    return const <String>[];
  }

  /// أدوار تُقيَّد بمحافظة، وكل مستخدميها يجب أن ينتموا إلى المحافظة نفسها.
  ///
  /// [governorateManager] نفسه يحمل المحافظة، وكل من ينشئه من مدراء
  /// الإدارات الثلاثة يحملها أيضًا، ومن ينشئه هؤلاء يحملها بالوراثة —
  /// فلا يستطيع مدير حركة صنعاء إنشاء مستخدم في محافظة أخرى.
  static bool isGovernorateScoped(String? role) {
    final String value = normalize(role);
    return value == governorateManager || _governorateScoped.contains(value);
  }

  static const Set<String> _governorateScoped = <String>{
    governorateManager,
    projectsDeptManager,
    movementDeptManager,
    financialManager,
    qualityCostManager,
    sectorOfficer,
    projectEngineer,
    projectSupervisor,
    fuelManager,
    movementMonitor,
    workshopManager,
    projectAccountant,
    centralPurchasing,
    warehouses,
    accountsAudit,
  };

  /// المحافظة التي يراها هذا الدور من وثيقة المستخدم (فارغة = كل المحافظات).
  ///
  /// المشرف الرئيسي العام غير مقيّد. بقية الأدوار تُقيَّد بحقل
  /// `governorateId` في وثيقة المستخدم إن وُجد.
  static String governorateOf(String? role, Map<String, dynamic>? data) {
    final String value = normalize(role);
    if (value == generalManager || value == admin) return '';

    return (data?['governorateId'] ?? '').toString().trim();
  }

  /// كل الأدوار التي لها حسابات في النظام (عدا المشرف
  /// الرئيسي)، أياً كان رئيس الإدارة الذي ينشئها.
  static List<String> get creatable {
    return descendantsOf(generalManager);
  }

  /// كل أدوار الهيكل الإداري مرتبة من القمة إلى الأسفل.
  static List<String> get all {
    return _parentOf.keys.toList();
  }

  /// هل الدور مرتبط بمشروع واحد عبر `projectId`؟
  ///
  /// مهندس المشروع (= مدير المشروع) يرتبط بمشروع واحد فقط،
  /// وكذلك المحاسب: المدير المالي يحدد له المشروع الذي يحاسب
  /// عليه، فلا يرى سندات ولا قيود ولا صندوق غيره.
  static bool bindsSingleProject(String? role) {
    final String value = normalize(role);

    return value == projectEngineer || value == projectAccountant;
  }

  /// هل الدور مرتبط بمشاريع متعددة عبر `projectIds`؟
  static bool bindsMultipleProjects(String? role) {
    final String value = normalize(role);

    return value == projectSupervisor || value == movementMonitor;
  }

  /// هل يحتاج هذا الدور إلى إسناد صريح قبل الدخول إلى بيانات المشاريع؟
  ///
  /// المحاسب كذلك يحتاج مشروعًا محددًا؛ تركه بلا ربط كان يمنحه كل
  /// مشاريع الوحدة، وهو يخالف قاعدة «المحافظة ∩ الإسناد».
  static bool requiresProjectBinding(String? role) {
    final String value = normalize(role);
    return bindsSingleProject(value) || bindsMultipleProjects(value);
  }

  /// هل يُربط الدور بقطاع واحد بدل المشاريع (ضابط القطاع)؟
  static bool bindsSector(String? role) {
    return normalize(role) == sectorOfficer;
  }

  /// هل يشترط الدور قطاعًا صريحًا قبل الدخول إلى بياناته؟
  ///
  /// ضابط القطاع بلا `sectorId` لا يرى أي مشروع؛ الرفض هنا يمنع
  /// تحوّل حساب ناقص الربط إلى صلاحية على كل مشاريع المحافظة.
  static bool requiresSectorBinding(String? role) {
    return bindsSector(role);
  }

  /// معرّف القطاع من وثيقة المستخدم (فارغ لكل دور غير ضابط القطاع).
  static String sectorOf(String? role, Map<String, dynamic>? data) {
    if (!bindsSector(role)) return '';
    return (data?['sectorId'] ?? '').toString().trim();
  }

  /// اسم القطاع من وثيقة المستخدم.
  static String sectorNameOf(String? role, Map<String, dynamic>? data) {
    if (!bindsSector(role)) return '';
    return (data?['sectorName'] ?? '').toString().trim();
  }

  /// هل الدور دورًا ميدانيًا؟
  static bool isFieldRole(String? role) {
    final String value = normalize(role);

    return value == projectSupervisor || value == movementMonitor;
  }
}
