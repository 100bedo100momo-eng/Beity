import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'db/local_database.dart';
import 'notifications/local_notifications_service.dart';
import '../data/local/local_repository.dart';
import '../data/remote/supabase_service.dart';
import '../data/remote/sync_service.dart';

final databaseProvider = Provider<DriftLocalDatabase>((ref) => throw UnimplementedError('databaseProvider must be overridden in main'));
final supabaseServiceProvider = Provider<SupabaseService?>((ref) => null);
final localRepositoryProvider = Provider<LocalRepository>((ref) => LocalRepository(ref.watch(databaseProvider)));
final authRepositoryProvider = Provider<AuthRepository>((ref) => AuthRepository(ref.watch(supabaseServiceProvider)));
final householdRemoteProvider = Provider<HouseholdRemoteRepository>((ref) => HouseholdRemoteRepository(ref.watch(supabaseServiceProvider)));
final notificationsProvider = Provider<LocalNotificationsService?>((ref) => null);

final syncServiceProvider = Provider<SyncService>((ref) {
  final service = SyncService(local: ref.watch(localRepositoryProvider), supabase: ref.watch(supabaseServiceProvider));
  ref.onDispose(service.dispose);
  return service;
});

final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.system);
final digitsProvider = StateProvider<bool>((ref) => false);
