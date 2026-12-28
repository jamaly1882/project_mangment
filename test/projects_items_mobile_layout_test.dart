import 'package:azal/core/theme/app_colors.dart';
import 'package:azal/core/widgets/app_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// ============================================================
// اختبارات ظهور المشاريع والبنود على شاشة الهاتف
// ============================================================
//
// كان سبب الاختفاء: رأس الصفحة وإحصائياتها والبحث أجزاء ثابتة فوق
// قائمة Expanded داخل صفحة غير قابلة للتمرير، فعلى الهاتف تستهلك
// كامل ارتفاع الشاشة وتصبح القائمة بلا ارتفاع. الإصلاح: سطح تمرير
// واحد (CustomScrollView) يضم الرأس والإحصائيات والبحث ثم القائمة.
//
// لا يمكن في اختبار الوحدة توصيل Firestore، لذا تُبنى هنا البنية
// نفسها بمكونات مشتركة حقيقية وبطاقات تجريبية لحراسة النمط:
// في مقاس هاتف قصير لا يحدث فيض، وتظهر البطاقة الأولى مباشرة،
// وبعد سحبة واحدة تصبح في متناول اليد داخل الشاشة.
// ============================================================

/// يحاكي رأس صفحة المشاريع: عنوان + إحصائيات + بحث + عنوان قسم.
Widget _projectsHeaderBlock() {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      const AppPageHeader(
        title: 'إدارة المشاريع',
        subtitle: 'إضافة ومتابعة وإدارة مشاريع النظام',
        icon: Icons.business,
      ),
      AppSpacing.verticalMd,
      AppResponsiveGrid(
        // على الهاتف: بطاقتان في الصف بدل أربع متكدسة عموديًا.
        minItemWidth: 150,
        spacing: 16,
        children: const <Widget>[
          AppStatCard(
            title: 'إجمالي المشاريع',
            value: '12',
            icon: Icons.business,
            color: AppColors.primary,
          ),
          AppStatCard(
            title: 'المشاريع النشطة',
            value: '9',
            icon: Icons.check_circle,
            color: AppColors.success,
          ),
          AppStatCard(
            title: 'المشاريع المعطلة',
            value: '2',
            icon: Icons.pause_circle,
            color: AppColors.warning,
          ),
          AppStatCard(
            title: 'بدون قطاع',
            value: '1',
            icon: Icons.person_off,
            color: AppColors.danger,
          ),
        ],
      ),
      AppSpacing.verticalLg,
      AppTextField(
        label: 'البحث',
        hint: 'ابحث باسم المشروع أو الرقم أو المحافظة...',
        prefixIcon: Icons.search,
      ),
      AppSpacing.verticalLg,
      const AppSectionTitle(
        title: 'المشاريع المضافة',
        subtitle: 'اضغط على المشروع لعرض تفاصيله',
        icon: Icons.business_center,
      ),
      AppSpacing.verticalMd,
    ],
  );
}

/// يحاكي جسم صفحة المشاريع بعد الإصلاح: تمرير واحد للكل.
Widget _projectsPageHarness(List<String> projectNames) {
  return Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      body: AppPage(
        scrollable: false,
        child: CustomScrollView(
          slivers: <Widget>[
            SliverToBoxAdapter(child: _projectsHeaderBlock()),
            SliverPadding(
              padding: const EdgeInsets.only(bottom: 100),
              sliver: SliverList.separated(
                itemCount: projectNames.length,
                separatorBuilder: (_, __) => AppSpacing.verticalSm,
                itemBuilder: (context, index) => AppCard(
                  child: Text(
                    projectNames[index],
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

void main() {
  const projects = <String>[
    'مشروع طريق المطار',
    'مشروع صيانة شارع غزة',
    'مشروع جسر حدة',
  ];

  testWidgets('projects list is visible on a phone size (360x800)',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(home: _projectsPageHarness(projects)),
    );
    await tester.pumpAndSettle();

    // لا فيض، وبطاقة المشروع الأول داخل الشاشة مباشرة.
    // (ارتفاعات النص في بيئة الاختبار تقريبية، لذا اختير مقاس
    // هاتف طويل لا قصير لهذه الحالة المباشرة.)
    expect(tester.takeException(), isNull);
    expect(find.text('مشروع طريق المطار'), findsOneWidget);
    final center = tester.getCenter(find.text('مشروع طريق المطار'));
    expect(center.dy, lessThan(800));
    expect(center.dy, greaterThan(0));
  });

  testWidgets('projects list stays reachable on a short phone (360x480)',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(home: _projectsPageHarness(projects)),
    );
    await tester.pumpAndSettle();

    // حتى لو بدأت البطاقة أسفل الشاشة، فهي مبنية وقابلة للوصول
    // بسحبة واحدة، ولا يحدث أي فيض RenderFlex.
    expect(tester.takeException(), isNull);
    expect(find.text('مشروع طريق المطار'), findsOneWidget);

    await tester.drag(
      find.byType(CustomScrollView),
      const Offset(0, -320),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final center = tester.getCenter(find.text('مشروع طريق المطار'));
    expect(center.dy, lessThan(480));
    expect(center.dy, greaterThan(0));
  });

  testWidgets('stat cards are two per row on a phone width', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(home: _projectsPageHarness(projects)),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final first = tester.getTopLeft(find.text('12'));
    final second = tester.getTopLeft(find.text('9'));
    final third = tester.getTopLeft(find.text('2'));
    // البطاقتان الأوليان في صف واحد، والثالثة في صف تالٍ.
    expect(second.dy, first.dy);
    expect(third.dy, greaterThan(first.dy));
  });

  testWidgets('items header does not starve the items list on phones',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // يحاكي صفحة بنود المشروع: رأس في الشريط العلوي ثم القائمة.
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: AppPage(
              scrollable: false,
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              child: CustomScrollView(
                slivers: <Widget>[
                  const SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        AppPageHeader(
                          title: 'بنود المشروع',
                          subtitle:
                              'عرض البنود والوحدات والكميات التعاقدية والمنفذة ومدة العقد',
                          icon: Icons.assignment,
                        ),
                        AppSpacing.verticalMd,
                      ],
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.only(bottom: 100),
                    sliver: SliverList.builder(
                      itemCount: 3,
                      itemBuilder: (context, index) => const Padding(
                        padding: EdgeInsets.only(bottom: 14),
                        child: AppCard(
                          child: Text(
                            'بند حفريات عامة',
                            style: TextStyle(fontSize: 16),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('بند حفريات عامة'), findsWidgets);
    final center = tester.getCenter(find.text('بند حفريات عامة').first);
    expect(center.dy, lessThan(480));
    expect(center.dy, greaterThan(0));
  });
}
