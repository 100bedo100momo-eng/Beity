import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_colors.dart';
import '../../core/models/models.dart';
import '../../core/providers.dart';
import '../../core/utils/time.dart';
import '../../widgets/baytna_widgets.dart';
import '../pairing/pairing_screen.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key, this.onHouseholdChanged});
  final Future<void> Function()? onHouseholdChanged;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late Future<Profile?> _profileFuture;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _profileFuture = _loadProfile();
  }

  Future<Profile?> _loadProfile() async {
    final id = await ref.read(localRepositoryProvider).currentUserId();
    return id == null ? null : ref.read(localRepositoryProvider).profile(id);
  }

  Future<void> _editProfile(Profile? profile) async {
    final controller = TextEditingController(text: profile?.displayName ?? 'صاحب البيت');
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('اسمك الظاهر'),
        content: TextField(controller: controller, autofocus: true, maxLength: 40, decoration: const InputDecoration(labelText: 'الاسم')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty || profile == null) return;
    final updated = Profile(
      id: profile.id,
      displayName: name,
      avatarKey: profile.avatarKey,
      locale: profile.locale,
      theme: profile.theme,
      digits: profile.digits,
      hideAmountsInPush: profile.hideAmountsInPush,
      createdAt: profile.createdAt,
      updatedAt: nowIso(),
    );
    await ref.read(localRepositoryProvider).updateProfile(updated);
    if (mounted) setState(() => _profileFuture = Future.value(updated));
    ref.read(syncServiceProvider).syncNow();
  }

  Future<void> _chooseTheme(Profile? profile) async {
    final selected = await showModalBottomSheet<ThemeMode>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _themeOption(context, ThemeMode.system, 'النظام', Icons.brightness_auto_outlined),
            _themeOption(context, ThemeMode.light, 'فاتح', Icons.light_mode_outlined),
            _themeOption(context, ThemeMode.dark, 'داكن', Icons.dark_mode_outlined),
          ],
        ),
      ),
    );
    if (selected == null) return;
    ref.read(themeModeProvider.notifier).state = selected;
    if (profile != null) {
      await ref.read(localRepositoryProvider).updateProfile(_withProfile(profile, theme: selected.name));
    }
  }

  Widget _themeOption(BuildContext context, ThemeMode mode, String label, IconData icon) => ListTile(
        leading: Icon(icon),
        title: Text(label),
        trailing: ref.read(themeModeProvider) == mode ? const Icon(Icons.check_rounded) : null,
        onTap: () => Navigator.pop(context, mode),
      );

  Future<void> _toggleDigits(Profile? profile) async {
    final enabled = !ref.read(digitsProvider);
    ref.read(digitsProvider.notifier).state = enabled;
    if (profile != null) await ref.read(localRepositoryProvider).updateProfile(_withProfile(profile, digits: enabled ? 'arabic' : 'latin'));
  }

  Profile _withProfile(Profile profile, {String? theme, String? digits}) => Profile(
        id: profile.id,
        displayName: profile.displayName,
        avatarKey: profile.avatarKey,
        locale: profile.locale,
        theme: theme ?? profile.theme,
        digits: digits ?? profile.digits,
        hideAmountsInPush: profile.hideAmountsInPush,
        createdAt: profile.createdAt,
        updatedAt: nowIso(),
      );

  Future<void> _review() async {
    final items = await ref.read(localRepositoryProvider).outbox(status: 'needs_review');
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .7,
            child: items.isEmpty
                ? const EmptyState(icon: Icons.check_circle_outline, title: 'مفيش حاجة معلقة', message: 'كل الكتابات المحلية اتبعت أو مستنية الشبكة.')
                : ListView(
                    children: [
                      const Text('محتاج مراجعة', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 8),
                      const Text('مش هنكرر عملية فشلت بسبب تعارض من غير ما تعرف.', style: TextStyle(color: AppColors.muted)),
                      const SizedBox(height: 15),
                      for (final item in items)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 9),
                          child: BaytnaCard(
                            padding: const EdgeInsets.all(13),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(item.table, style: const TextStyle(fontWeight: FontWeight.w800)),
                              const SizedBox(height: 4),
                              Text(item.error ?? 'مراجعة مطلوبة', style: const TextStyle(color: AppColors.muted, fontSize: 11)),
                              const SizedBox(height: 9),
                              Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: OutlinedButton(
                                  onPressed: () async {
                                    await ref.read(localRepositoryProvider).retryOutbox(item.id);
                                    if (context.mounted) Navigator.pop(context);
                                    await ref.read(syncServiceProvider).syncNow();
                                  },
                                  child: const Text('جرّب تاني'),
                                ),
                              ),
                            ]),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Future<void> _requestNotifications() async {
    final notifications = ref.read(notificationsProvider);
    if (notifications != null) await notifications.requestPermission();
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('إشعارات الموبايل اتفعلت')));
  }

  Future<void> _sync() async {
    setState(() => _busy = true);
    await ref.read(syncServiceProvider).syncNow();
    if (mounted) {
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('خلصنا محاولة المزامنة')));
    }
  }

  Future<void> _logout() async {
    final yes = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('تسجيل خروج؟'),
            content: const Text('الدفتر المحلي مش هيتحذف. تقدر تدخل تاني لما تحب.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('خروج')),
            ],
          ),
        ) ??
        false;
    if (yes) await ref.read(authRepositoryProvider).signOut();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Profile?>(
        future: _profileFuture,
        builder: (context, snapshot) {
          final profile = snapshot.data;
          final themeMode = ref.watch(themeModeProvider);
          final arabicDigits = ref.watch(digitsProvider);
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
            children: [
              BaytnaCard(
                child: Row(children: [
                  const CircleAvatar(radius: 30, backgroundColor: AppColors.surfaceStrong, child: Icon(Icons.person_rounded, color: AppColors.primary, size: 30)),
                  const SizedBox(width: 13),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(profile?.displayName ?? 'صاحب البيت', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)), const SizedBox(height: 4), const Text('بياناتك محفوظة محليًا وبتتزامن بأمان.', style: TextStyle(color: AppColors.muted, fontSize: 11))])),
                  IconButton(onPressed: () => _editProfile(profile), icon: const Icon(Icons.edit_outlined)),
                ]),
              ),
              SectionTitle(title: 'المظهر والأرقام'),
              BaytnaCard(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  ListTile(leading: const Icon(Icons.brightness_6_outlined), title: const Text('المظهر'), subtitle: Text(themeMode == ThemeMode.system ? 'زي النظام' : themeMode == ThemeMode.dark ? 'داكن' : 'فاتح'), trailing: const Icon(Icons.chevron_left_rounded), onTap: () => _chooseTheme(profile)),
                  ListTile(leading: const Icon(Icons.tag_rounded), title: const Text('شكل الأرقام'), subtitle: Text(arabicDigits ? '١ ٢ ٣' : '1 2 3'), trailing: Switch(value: arabicDigits, onChanged: (_) => _toggleDigits(profile)), onTap: () => _toggleDigits(profile)),
                ]),
              ),
              SectionTitle(title: 'الأمان والإشعارات'),
              BaytnaCard(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  ListTile(leading: const Icon(Icons.notifications_outlined), title: const Text('إشعارات الفواتير'), subtitle: const Text('تشتغل محليًا حتى من غير نت'), trailing: const Icon(Icons.chevron_left_rounded), onTap: _requestNotifications),
                  ListTile(leading: const Icon(Icons.sync_rounded), title: const Text('مزامنة الآن'), subtitle: const Text('إرسال Outbox وسحب آخر نسخة'), trailing: const Icon(Icons.chevron_left_rounded), onTap: _sync),
                ]),
              ),
              SectionTitle(title: 'البيت والربط'),
              BaytnaCard(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  ListTile(leading: const Icon(Icons.people_alt_outlined), title: const Text('إدارة البيت'), subtitle: const Text('كود الربط وإعادة الربط'), trailing: const Icon(Icons.chevron_left_rounded), onTap: () => Navigator.push<void>(context, MaterialPageRoute<void>(builder: (_) => PairingScreen(onDone: widget.onHouseholdChanged)))),
                  ListTile(leading: const Icon(Icons.warning_amber_rounded), title: const Text('عمليات محتاجة مراجعة'), subtitle: const Text('تعارضات وإعادات المحاولة'), trailing: const Icon(Icons.chevron_left_rounded), onTap: _review),
                ]),
              ),
              const SizedBox(height: 16),
              if (_busy) const LinearProgressIndicator(),
              OutlinedButton.icon(onPressed: _logout, icon: const Icon(Icons.logout_rounded), label: const Text('تسجيل خروج')),
              const SizedBox(height: 14),
              const Text('بيتنا · فلوسنا في بيت واحد\nنسخة Flutter أصلية · كل المبالغ بالقروش', textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted, fontSize: 10, height: 1.7)),
            ],
          );
        },
      );
}
