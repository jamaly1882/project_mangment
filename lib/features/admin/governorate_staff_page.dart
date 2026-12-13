import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../../core/constants/roles.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/widgets/app_widgets.dart';

// =============================================================
// شاغلو مناصب المحافظة — المشرف الرئيسي العام
// =============================================================
// ينشئ هنا حساب **المشرف الرئيسي للمحافظة** وحده. وبعد أن يدخل مشرف
// المحافظة بحسابه، ينشئ هو بدوره مديري محافظته الثلاثة من شاشته.
//
// القاعدة: المشرف الرئيسي العام هو الوحيد الذي يختار المحافظة صراحةً؛
// كل من دونه يرث محافظته ولا يستطيع تغييرها.
// =============================================================

class GovernorateStaffPage extends StatefulWidget {
  const GovernorateStaffPage({super.key});

  @override
  State<GovernorateStaffPage> createState() => _GovernorateStaffPageState();
}

class _GovernorateStaffPageState extends State<GovernorateStaffPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final CollectionReference<Map<String, dynamic>> _users =
      FirebaseFirestore.instance.collection('users');

  bool _saving = false;

  String _text(dynamic value, {String fallback = ''}) {
    final text = (value ?? '').toString().trim();
    return text.isEmpty ? fallback : text;
  }

  /// إنشاء مستخدم في Firebase Auth عبر تطبيق ثانوي حتى لا يُطرد
  /// المشرف الرئيسي من جلسته (نفس نهج بقية صفحات الحسابات).
  Future<UserCredential> _createAuthUser({
    required String email,
    required String password,
  }) async {
    final FirebaseApp secondaryApp = await Firebase.initializeApp(
      name: 'govManager_${DateTime.now().microsecondsSinceEpoch}',
      options: Firebase.app().options,
    );

    try {
      final FirebaseAuth secondaryAuth =
          FirebaseAuth.instanceFor(app: secondaryApp);
      return await secondaryAuth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
    } finally {
      await secondaryApp.delete();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'مشرفو المحافظات',
      showBackButton: true,
      child: AppPage(
        scrollable: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppPageHeader(
              title: 'المشرف الرئيسي للمحافظة',
              subtitle:
                  'أنشئ مشرفًا رئيسيًا لكل محافظة (اسم مستخدم وكلمة سر). '
                  'بعد دخوله بحسابه ينشئ مديري محافظته الثلاثة: إدارة '
                  'المشاريع والحركة والمالي.',
              icon: Icons.supervised_user_circle_outlined,
            ),
            AppSpacing.verticalLg,
            Expanded(
              child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: _users
                    .where('role', isEqualTo: AppRoles.governorateManager)
                    .snapshots(),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const AppLoading(
                      message: 'جاري تحميل مشرفي المحافظات...',
                    );
                  }
                  if (snapshot.hasError) {
                    return AppError(
                      message: 'تعذر تحميل الحسابات:\n${snapshot.error}',
                      onRetry: () => setState(() {}),
                    );
                  }

                  final docs = snapshot.data?.docs ?? const [];
                  if (docs.isEmpty) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        _buildAddButton(),
                        const Expanded(
                          child: AppEmpty(
                            message: 'لا يوجد مشرف رئيسي لأي محافظة بعد. '
                                'ابدأ بإضافة مشرف المحافظة الأولى.',
                            icon: Icons.supervised_user_circle_outlined,
                          ),
                        ),
                      ],
                    );
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _buildAddButton(),
                      AppSpacing.verticalMd,
                      Expanded(
                        child: ListView.separated(
                          padding: const EdgeInsets.only(bottom: 24),
                          itemCount: docs.length,
                          separatorBuilder: (_, __) =>
                              AppSpacing.verticalSm,
                          itemBuilder: (context, index) =>
                              _buildCard(docs[index]),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAddButton() => Align(
        alignment: AlignmentDirectional.centerStart,
        child: FilledButton.icon(
          onPressed: _saving ? null : _addGovernorateManager,
          icon: const Icon(Icons.person_add_alt_1),
          label: const Text('إضافة مشرف رئيسي لمحافظة'),
        ),
      );

  Widget _buildCard(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data();
    final String name = _text(d['name'], fallback: 'بدون اسم');
    final String username = _text(d['username'], fallback: '—');
    final String governorate = _text(
      d['governorateName'],
      fallback: 'بدون محافظة',
    );
    final bool active = d['active'] != false;

    return AppCard(
      child: Row(
        children: <Widget>[
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: (active ? AppColors.primary : AppColors.warning)
                  .withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.account_balance_outlined,
              color: active ? AppColors.primary : AppColors.warning,
            ),
          ),
          AppSpacing.horizontalMd,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(name, style: AppTextStyles.cardTitle),
                const SizedBox(height: 2),
                Text(
                  '$governorate • اسم المستخدم: $username',
                  style: AppTextStyles.small,
                ),
              ],
            ),
          ),
          AppStatusBadge(
            text: active ? 'نشط' : 'معطّل',
            color: active ? AppColors.success : AppColors.warning,
          ),
          AppSpacing.horizontalSm,
          IconButton(
            tooltip: active ? 'تعطيل' : 'تفعيل',
            onPressed: () => _toggleActive(doc.id, active),
            icon: Icon(
              active ? Icons.pause_circle_outline : Icons.play_circle_outline,
              color: active ? AppColors.warning : AppColors.success,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleActive(String uid, bool active) async {
    try {
      await _users.doc(uid).set(
        <String, dynamic>{
          'active': !active,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      if (!mounted) return;
      AppWidgets.showSuccess(
        context,
        active ? 'تم تعطيل الحساب.' : 'تم تفعيل الحساب.',
      );
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر تحديث الحساب:\n$e');
    }
  }

  Future<void> _addGovernorateManager() async {
    final nameCtrl = TextEditingController();
    final usernameCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();

    String? governorateId;
    String governorateName = '';
    String error = '';
    bool loading = false;

    final bool ok = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
              title: const Row(
                children: <Widget>[
                  Icon(
                    Icons.supervised_user_circle_outlined,
                    color: AppColors.primary,
                  ),
                  SizedBox(width: 8),
                  Expanded(child: Text('مشرف رئيسي لمحافظة')),
                ],
              ),
              content: SizedBox(
                width: 480,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      const Text(
                        'اختر المحافظة التي يشرف عليها هذا الحساب، وأدخل '
                        'اسم المستخدم وكلمة السر للدخول.',
                        style: AppTextStyles.bodySecondary,
                      ),
                      AppSpacing.verticalMd,
                      // المحافظات من بيانات المشرف الرئيسي نفسه.
                      StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                        stream: _firestore
                            .collection('governorates')
                            .orderBy('name')
                            .snapshots(),
                        builder: (context, snap) {
                          final docs = snap.data?.docs ?? const [];
                          if (docs.isEmpty) {
                            return const Text(
                              'لا توجد محافظات. أضف المحافظات من لوحة '
                              '«المحافظات» أولًا.',
                              style: AppTextStyles.small,
                            );
                          }

                          final options = docs
                              .where((d) => d.data()['active'] != false)
                              .toList();

                          return AppDropdown<String>(
                            label: 'المحافظة *',
                            value: governorateId,
                            items: <DropdownMenuItem<String>>[
                              for (final doc in options)
                                DropdownMenuItem<String>(
                                  value: doc.id,
                                  child: Text(
                                    _text(
                                      doc.data()['name'],
                                      fallback: 'محافظة',
                                    ),
                                  ),
                                ),
                            ],
                            onChanged: (value) {
                              if (value == null) return;
                              final match = options.firstWhere(
                                (d) => d.id == value,
                              );
                              setDialogState(() {
                                governorateId = value;
                                governorateName = _text(
                                  match.data()['name'],
                                  fallback: 'محافظة',
                                );
                                error = '';
                              });
                            },
                          );
                        },
                      ),
                      AppSpacing.verticalSm,
                      AppTextField(
                        controller: nameCtrl,
                        label: 'الاسم الكامل *',
                      ),
                      AppSpacing.verticalSm,
                      AppTextField(
                        controller: usernameCtrl,
                        label: 'اسم المستخدم *',
                        hint: 'أحرف إنجليزية وأرقام بلا مسافات',
                      ),
                      AppSpacing.verticalSm,
                      AppTextField(
                        controller: passwordCtrl,
                        label: 'كلمة السر *',
                        obscureText: true,
                      ),
                      AppSpacing.verticalSm,
                      AppTextField(
                        controller: phoneCtrl,
                        label: 'رقم الهاتف (اختياري)',
                      ),
                      if (error.isNotEmpty) ...<Widget>[
                        AppSpacing.verticalSm,
                        Text(
                          error,
                          style: AppTextStyles.small.copyWith(
                            color: AppColors.danger,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: loading
                      ? null
                      : () => Navigator.pop(dialogContext, false),
                  child: const Text('إلغاء'),
                ),
                FilledButton.icon(
                  onPressed: loading
                      ? null
                      : () async {
                          final String name = nameCtrl.text.trim();
                          final String username = usernameCtrl.text.trim();
                          final String password = passwordCtrl.text;

                          if (governorateId == null) {
                            setDialogState(
                              () => error = 'اختر المحافظة أولًا.',
                            );
                            return;
                          }
                          if (name.isEmpty) {
                            setDialogState(() => error = 'أدخل الاسم الكامل.');
                            return;
                          }
                          if (username.isEmpty) {
                            setDialogState(
                              () => error = 'أدخل اسم المستخدم.',
                            );
                            return;
                          }
                          if (password.length < 6) {
                            setDialogState(
                              () => error = 'كلمة السر 6 أحرف على الأقل.',
                            );
                            return;
                          }

                          setDialogState(() {
                            loading = true;
                            error = '';
                          });

                          final String authEmail =
                              '$username@users.azal.local';

                          try {
                            final credential = await _createAuthUser(
                              email: authEmail,
                              password: password,
                            );
                            final firebaseUser = credential.user;
                            if (firebaseUser == null) {
                              throw Exception('فشل إنشاء حساب الدخول');
                            }

                            await _users.doc(firebaseUser.uid).set(
                              <String, dynamic>{
                                'name': name,
                                'username': username,
                                'phone': phoneCtrl.text.trim().isEmpty
                                    ? username
                                    : phoneCtrl.text.trim(),
                                'authEmail': authEmail,
                                'role': AppRoles.governorateManager,
                                // قيد المحافظة — هو ما يحدد كل بيانات الحساب.
                                'governorateId': governorateId,
                                'governorateName': governorateName,
                                'active': true,
                                'mustChangePassword': true,
                                'createdAt': FieldValue.serverTimestamp(),
                                'createdBy': FirebaseAuth
                                    .instance.currentUser?.uid,
                              },
                            );

                            if (dialogContext.mounted) {
                              Navigator.pop(dialogContext, true);
                            }
                          } on FirebaseAuthException catch (e) {
                            setDialogState(() {
                              loading = false;
                              error = e.code == 'email-already-in-use'
                                  ? 'اسم المستخدم مستخدم بالفعل.'
                                  : (e.code == 'weak-password'
                                      ? 'كلمة السر ضعيفة.'
                                      : (e.message ?? 'تعذر إنشاء الحساب.'));
                            });
                          } catch (e) {
                            setDialogState(() {
                              loading = false;
                              error = 'تعذر إنشاء الحساب: $e';
                            });
                          }
                        },
                  icon: loading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.person_add_alt_1),
                  label: Text(loading ? 'جارٍ الإنشاء...' : 'إنشاء الحساب'),
                ),
              ],
            ),
          ),
        ) ??
        false;

    nameCtrl.dispose();
    usernameCtrl.dispose();
    passwordCtrl.dispose();
    phoneCtrl.dispose();

    if (!ok || !mounted) return;
    AppWidgets.showSuccess(
      context,
      'تم إنشاء حساب المشرف الرئيسي لمحافظة $governorateName بنجاح.',
    );
  }
}
