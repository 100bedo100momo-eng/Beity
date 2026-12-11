import 'package:flutter/foundation.dart';

class AppConfig {
  static const applicationId = 'com.baytna.app';
  static const redirectUrl = 'baytna://auth-callback';
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const useDemoData = bool.fromEnvironment('BAYTNA_DEMO', defaultValue: true);

  static bool get isSupabaseConfigured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
  static bool get isWeb => kIsWeb;
}
