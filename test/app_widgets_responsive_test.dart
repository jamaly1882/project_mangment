import 'package:azal/core/widgets/app_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('page headers stack actions before they overflow on phones',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppPage(
            padding: EdgeInsets.zero,
            child: AppPageHeader(
              title: 'إدارة المديريات والمحافظات',
              subtitle: 'إضافة البيانات الجغرافية وربطها بالمحافظات',
              icon: Icons.location_on_outlined,
              trailing: FilledButton.icon(
                onPressed: () {},
                icon: const Icon(Icons.add),
                label: const Text('إضافة مديرية'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('إدارة المديريات والمحافظات'), findsOneWidget);
    expect(find.text('إضافة مديرية'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('إضافة مديرية')).dy,
      greaterThan(tester.getBottomLeft(find.text('إدارة المديريات والمحافظات')).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('dashboard hero moves its badge under the title on phones',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: EdgeInsets.all(12),
            child: AppDashboardHero(
              eyebrow: 'إدارة المشاريع',
              title: 'لوحة المشاريع',
              subtitle: 'متابعة البيانات اليومية للمشروع.',
              icon: Icons.apartment_outlined,
              badgeText: 'مدير المشروع',
              badgeIcon: Icons.badge_outlined,
            ),
          ),
        ),
      ),
    );

    expect(find.text('لوحة المشاريع'), findsOneWidget);
    expect(find.text('مدير المشروع'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('مدير المشروع')).dy,
      greaterThan(tester.getBottomLeft(find.text('لوحة المشاريع')).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('responsive grid keeps three columns on a tablet width',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(768, 1024));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final keys = List<UniqueKey>.generate(4, (_) => UniqueKey());

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppPage(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const AppDashboardHero(
                  eyebrow: 'إدارة المشاريع',
                  title: 'لوحة المشاريع',
                  subtitle: 'متابعة البيانات اليومية للمشروع.',
                  icon: Icons.apartment_outlined,
                  badgeText: 'مدير المشروع',
                  badgeIcon: Icons.badge_outlined,
                ),
                const SizedBox(height: 16),
                AppResponsiveGrid(
                  minItemWidth: 220,
                  children: <Widget>[
                    for (final key in keys) SizedBox(key: key, height: 48),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final double firstRowTop = tester.getTopLeft(find.byKey(keys.first)).dy;
    expect(tester.getTopLeft(find.byKey(keys[1])).dy, firstRowTop);
    expect(tester.getTopLeft(find.byKey(keys[2])).dy, firstRowTop);
    expect(tester.getTopLeft(find.byKey(keys[3])).dy, greaterThan(firstRowTop));
    expect(tester.takeException(), isNull);
  });

  testWidgets('wide pages stay centered at a readable content width',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final key = UniqueKey();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppContentFrame(
            maxWidth: 1200,
            child: SizedBox(key: key, height: 32),
          ),
        ),
      ),
    );

    expect(tester.getSize(find.byKey(key)).width, 1200);
    expect(tester.getTopLeft(find.byKey(key)).dx, 200);
    expect(tester.takeException(), isNull);
  });

  testWidgets('filter selects stack instead of overlapping on phones',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppPage(
            padding: EdgeInsets.zero,
            child: AppResponsiveGrid(
              minItemWidth: 280,
              spacing: 10,
              children: <Widget>[
                AppDropdown<String>(
                  label: 'المشروع',
                  value: 'p',
                  isExpanded: true,
                  items: const <DropdownMenuItem<String>>[
                    DropdownMenuItem<String>(
                      value: 'p',
                      child: Text(
                        'مشروع طريق المحافظة الدائري — المرحلة الثانية',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                  onChanged: (_) {},
                ),
                AppDropdown<String>(
                  label: 'الحالة',
                  value: 's',
                  isExpanded: true,
                  items: const <DropdownMenuItem<String>>[
                    DropdownMenuItem<String>(
                      value: 's',
                      child: Text(
                        'بانتظار قرار المشرف الرئيسي',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                  onChanged: (_) {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // حقل الحالة يقع أسفل حقل المشروع بدل أن يدخل فيه على الشاشات الضيقة.
    expect(
      tester.getTopLeft(find.text('الحالة')).dy,
      greaterThan(tester.getBottomLeft(find.text('المشروع')).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('responsive grid lets content define each row height',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const longDescription =
        'بطاقة تحتوي وصفاً عربياً أطول يلتف على عدة أسطر '
        'دون قصّ المحتوى أو فرض ارتفاع ثابت على البطاقة.';
    final shortContentKey = UniqueKey();
    final longContentKey = UniqueKey();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppPage(
            child: AppResponsiveGrid(
              minItemWidth: 220,
              children: <Widget>[
                AppCard(
                  child: SizedBox(
                    key: shortContentKey,
                    child: const Text('بطاقة موجزة'),
                  ),
                ),
                AppCard(
                  child: SizedBox(
                    key: longContentKey,
                    child: const Text(longDescription),
                  ),
                ),
                const AppCard(child: Text('بطاقة أخرى')),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('بطاقة موجزة'), findsOneWidget);
    expect(find.text('بطاقة أخرى'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(longContentKey)).dy,
      greaterThan(tester.getTopLeft(find.byKey(shortContentKey)).dy),
    );
    expect(tester.takeException(), isNull);
  });
}
