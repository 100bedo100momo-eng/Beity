import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'core/config/app_config.dart';
import 'core/config/app_theme.dart';
import 'core/db/local_database.dart';
import 'core/notifications/local_notifications_service.dart';
import 'core/providers.dart';
import 'data/local/demo_data.dart';
import 'data/local/local_repository.dart';
import 'data/remote/supabase_service.dart';
import 'features/app/baytna_app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    tz_data.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Africa/Cairo'));
  } catch (error, stackTrace) {
    debugPrint('Timezone initialization failed: $error\n$stackTrace');
  }

  // Do not await plugins or SQLite before runApp. Android keeps its native
  // launch screen visible until Flutter paints its first frame, so a plugin
  // failure or a locked database would otherwise look like a frozen splash.
  runApp(const _BootstrapApp());
}

class _BootstrapResult {
  const _BootstrapResult({
    required this.database,
    required this.supabase,
    required this.notifications,
  });

  final DriftLocalDatabase database;
  final SupabaseService? supabase;
  final LocalNotificationsService? notifications;
}

class _BootstrapApp extends StatefulWidget {
  const _BootstrapApp();

  @override
  State<_BootstrapApp> createState() => _BootstrapAppState();
}

class _BootstrapAppState extends State<_BootstrapApp> {
  late Future<_BootstrapResult> _future;

  @override
  void initState() {
    super.initState();
    _future = _prepare();
  }

  void _retry() {
    setState(() => _future = _prepare());
  }

  Future<_BootstrapResult> _prepare() async {
    // A bounded timeout turns a native plugin/database problem into a visible
    // retry screen instead of leaving the Android launch screen indefinitely.
    final database = await DriftLocalDatabase.open().timeout(const Duration(seconds: 20));
    final local = LocalRepository(database);

    SupabaseService? supabase;
    if (AppConfig.isSupabaseConfigured) {
      try {
        supabase = await SupabaseService.initialize().timeout(const Duration(seconds: 15));
      } catch (error, stackTrace) {
        debugPrint('Supabase is not available: $error\n$stackTrace');
      }
    }

    if (supabase == null && AppConfig.useDemoData) {
      try {
        await DemoDataSeeder.seed(local).timeout(const Duration(seconds: 15));
      } catch (error, stackTrace) {
        // Demo data is only a local preview convenience. A bad/old preview
        // database must not prevent the real app shell from opening.
        debugPrint('Demo data could not be seeded: $error\n$stackTrace');
      }
    }

    LocalNotificationsService? notifications;
    try {
      notifications = await LocalNotificationsService.initialize().timeout(const Duration(seconds: 10));
    } catch (error, stackTrace) {
      debugPrint('Local notifications are not available: $error\n$stackTrace');
    }

    return _BootstrapResult(
      database: database,
      supabase: supabase,
      notifications: notifications,
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_BootstrapResult>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const _BootstrapStatusApp(
            body: _BootstrapLoadingBody(),
          );
        }
        if (snapshot.hasError || !snapshot.hasData) {
          return _BootstrapStatusApp(
            body: _BootstrapErrorBody(
              error: snapshot.error,
              onRetry: _retry,
            ),
          );
        }

        final result = snapshot.data!;
        return ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(result.database),
            supabaseServiceProvider.overrideWithValue(result.supabase),
            notificationsProvider.overrideWithValue(result.notifications),
          ],
          child: const BaytnaApp(),
        );
      },
    );
  }
}

class _BootstrapStatusApp extends StatelessWidget {
  const _BootstrapStatusApp({required this.body});

  final Widget body;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'بيتنا',
      debugShowCheckedModeBanner: false,
      theme: buildBaytnaTheme(),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: SafeArea(child: body)),
      ),
    );
  }
}

class _BootstrapLoadingBody extends StatelessWidget {
  const _BootstrapLoadingBody();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.home_rounded, size: 72, color: Color(0xFF1F7774)),
            const SizedBox(height: 20),
            Text('بنجهّز بيتنا', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            const Text('جاري تجهيز البيانات المحلية لأول تشغيل…', textAlign: TextAlign.center),
            const SizedBox(height: 24),
            const CircularProgressIndicator(),
          ],
        ),
      ),
    );
  }
}

class _BootstrapErrorBody extends StatelessWidget {
  const _BootstrapErrorBody({required this.error, required this.onRetry});

  final Object? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.warning_amber_rounded, size: 64, color: Color(0xFFC45A35)),
            const SizedBox(height: 18),
            Text('حصلت مشكلة في تشغيل بيتنا', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800), textAlign: TextAlign.center),
            const SizedBox(height: 10),
            const Text('اقفل التطبيق وافتحه مرة ثانية. لو المشكلة استمرت اضغط إعادة المحاولة.', textAlign: TextAlign.center),
            if (kDebugMode && error != null) ...[
              const SizedBox(height: 18),
              SelectableText('$error', textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, color: Colors.grey)),
            ],
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('إعادة المحاولة'),
            ),
          ],
        ),
      ),
    );
  }
}
