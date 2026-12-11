import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'core/config/app_config.dart';
import 'core/db/local_database.dart';
import 'core/notifications/local_notifications_service.dart';
import 'core/providers.dart';
import 'data/local/demo_data.dart';
import 'data/local/local_repository.dart';
import 'data/remote/supabase_service.dart';
import 'features/app/baytna_app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  tz_data.initializeTimeZones();
  tz.setLocalLocation(tz.getLocation('Africa/Cairo'));

  final database = await DriftLocalDatabase.open();
  final local = LocalRepository(database);
  SupabaseService? supabase;
  if (AppConfig.isSupabaseConfigured) {
    try {
      supabase = await SupabaseService.initialize();
    } catch (error) {
      debugPrint('Supabase is not available: $error');
    }
  }
  if (supabase == null && AppConfig.useDemoData) await DemoDataSeeder.seed(local);

  LocalNotificationsService? notifications;
  try {
    notifications = await LocalNotificationsService.initialize();
  } catch (error) {
    debugPrint('Local notifications are not available: $error');
  }

  runApp(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(database),
        supabaseServiceProvider.overrideWithValue(supabase),
        notificationsProvider.overrideWithValue(notifications),
      ],
      child: const BaytnaApp(),
    ),
  );
}
