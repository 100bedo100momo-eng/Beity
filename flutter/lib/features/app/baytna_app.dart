import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/app_theme.dart';
import '../../core/providers.dart';
import '../../data/remote/sync_service.dart';
import '../../widgets/baytna_widgets.dart';
import '../auth/auth_screen.dart';
import '../bills/bills_screen.dart';
import '../home/home_screen.dart';
import '../pairing/pairing_screen.dart';
import '../reports/reports_screen.dart';
import '../settings/settings_screen.dart';
import '../transactions/ledger_screen.dart';

class BaytnaApp extends ConsumerWidget {
  const BaytnaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    return MaterialApp(
      title: 'بيتنا',
      debugShowCheckedModeBanner: false,
      theme: buildBaytnaTheme(),
      darkTheme: buildBaytnaTheme(dark: true),
      themeMode: themeMode,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: child ?? const SizedBox.shrink()),
      home: const AuthGate(),
    );
  }
}

class AuthGate extends ConsumerStatefulWidget {
  const AuthGate({super.key});

  @override
  ConsumerState<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends ConsumerState<AuthGate> {
  StreamSubscription<AuthState>? _subscription;
  User? _user;

  @override
  void initState() {
    super.initState();
    final auth = ref.read(authRepositoryProvider);
    _user = auth.currentUser;
    _subscription = auth.authChanges.listen((state) {
      if (mounted) setState(() => _user = state.session?.user);
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final remote = ref.watch(supabaseServiceProvider);
    if (remote == null) return const HouseholdGate();
    return _user == null ? const AuthScreen() : HouseholdGate(user: _user);
  }
}

class HouseholdGate extends ConsumerStatefulWidget {
  const HouseholdGate({super.key, this.user});
  final User? user;

  @override
  ConsumerState<HouseholdGate> createState() => _HouseholdGateState();
}

class _HouseholdGateState extends ConsumerState<HouseholdGate> {
  String? _householdId;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final sync = ref.read(syncServiceProvider);
    sync.start();
    if (ref.read(supabaseServiceProvider) != null) {
      try {
        await sync.syncNow();
      } catch (error) {
        _error = '$error';
      }
    }
    final local = ref.read(localRepositoryProvider);
    final id = await local.currentHouseholdId();
    final userId = await local.currentUserId();
    if (userId != null) {
      final profile = await local.profile(userId);
      if (profile != null) {
        ref.read(themeModeProvider.notifier).state = profile.theme == 'dark' ? ThemeMode.dark : profile.theme == 'light' ? ThemeMode.light : ThemeMode.system;
        ref.read(digitsProvider.notifier).state = profile.digits == 'arabic';
      }
    }
    if (mounted) setState(() { _householdId = id; _loading = false; });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const _LoadingScreen();
    if (_householdId == null || _householdId!.isEmpty) return PairingScreen(onDone: _load);
    return AppShell(user: widget.user, onHouseholdChanged: _load);
  }
}

class _LoadingScreen extends StatelessWidget {
  const _LoadingScreen();

  @override
  Widget build(BuildContext context) => const Scaffold(body: Center(child: CircularProgressIndicator()));
}

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, this.user, this.onHouseholdChanged});
  final User? user;
  final Future<void> Function()? onHouseholdChanged;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  int _index = 0;

  final _titles = const ['الرئيسية', 'السجل', 'الفواتير', 'التقارير', 'الإعدادات'];

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(syncServiceProvider);
    final pages = [
      HomeScreen(onNavigate: (index) => setState(() => _index = index)),
      const LedgerScreen(),
      const BillsScreen(),
      const ReportsScreen(),
      SettingsScreen(onHouseholdChanged: widget.onHouseholdChanged),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(_titles[_index], style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          ValueListenableBuilder<SyncSnapshot>(
            valueListenable: sync.snapshot,
            builder: (context, value, _) => IconButton(
              tooltip: 'مزامنة',
              onPressed: () => sync.syncNow(),
              icon: Icon(value.status == SyncStatus.syncing ? Icons.sync : value.pending > 0 ? Icons.cloud_upload_outlined : Icons.cloud_done_outlined),
            ),
          ),
          Builder(builder: (context) => IconButton(onPressed: () => Scaffold.of(context).openDrawer(), icon: const Icon(Icons.menu_rounded))),
        ],
      ),
      drawer: _AppDrawer(user: widget.user, onSelect: (index) { Navigator.pop(context); setState(() => _index = index); }),
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() => _index = value),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'الرئيسية'),
          NavigationDestination(icon: Icon(Icons.receipt_long_outlined), selectedIcon: Icon(Icons.receipt_long_rounded), label: 'السجل'),
          NavigationDestination(icon: Icon(Icons.event_note_outlined), selectedIcon: Icon(Icons.event_note_rounded), label: 'الفواتير'),
          NavigationDestination(icon: Icon(Icons.insights_outlined), selectedIcon: Icon(Icons.insights_rounded), label: 'التقارير'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings_rounded), label: 'الإعدادات'),
        ],
      ),
    );
  }
}

class _AppDrawer extends ConsumerWidget {
  const _AppDrawer({this.user, required this.onSelect});
  final User? user;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final local = ref.watch(localRepositoryProvider);
    return Drawer(
      child: SafeArea(
        child: FutureBuilder<String?>(
          future: local.currentHouseholdId(),
          builder: (context, snapshot) => ListView(padding: const EdgeInsets.all(18), children: [
            const BaytnaMark(size: 58),
            const SizedBox(height: 12),
            Text('بيتنا', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
            Text(user?.email ?? 'وضع العرض المحلي', style: const TextStyle(color: Colors.grey, fontSize: 12)),
            if (snapshot.data != null) const Padding(padding: EdgeInsets.only(top: 6), child: Text('بياناتكم محفوظة على الجهاز', style: TextStyle(color: Colors.grey, fontSize: 11))),
            const Divider(height: 32),
            for (final item in const [(0, Icons.home_rounded, 'الرئيسية'), (1, Icons.receipt_long_rounded, 'السجل'), (2, Icons.event_note_rounded, 'الفواتير'), (3, Icons.insights_rounded, 'التقارير'), (4, Icons.settings_rounded, 'الإعدادات')])
              ListTile(leading: Icon(item.$2), title: Text(item.$3), onTap: () => onSelect(item.$1)),
            const SizedBox(height: 20),
            const Text('كل كتابة بتتحفظ محليًا الأول، والمزامنة تكمل لما الشبكة ترجع.', style: TextStyle(color: Colors.grey, height: 1.6, fontSize: 11)),
          ]),
        ),
      ),
    );
  }
}
