import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/app_config.dart';
import '../../core/models/models.dart';

enum RemoteActionResult { success, failed }

class SupabaseService {
  SupabaseService._(this.client);
  final SupabaseClient client;

  static SupabaseService? _instance;
  static SupabaseService? get instance => _instance;

  static Future<SupabaseService?> initialize() async {
    if (!AppConfig.isSupabaseConfigured) return null;
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      anonKey: AppConfig.supabaseAnonKey,
      authOptions: const FlutterAuthClientOptions(authFlowType: AuthFlowType.pkce),
    );
    _instance = SupabaseService._(Supabase.instance.client);
    return _instance;
  }
}

class AuthRepository {
  AuthRepository(this.supabase);
  final SupabaseService? supabase;

  User? get currentUser => supabase?.client.auth.currentUser;
  Session? get currentSession => supabase?.client.auth.currentSession;

  Stream<AuthState> get authChanges => supabase?.client.auth.onAuthStateChange ?? const Stream<AuthState>.empty();

  Future<AuthResponse?> signIn(String email, String password) async {
    final client = supabase?.client;
    return client == null ? null : client.auth.signInWithPassword(email: email, password: password);
  }

  Future<AuthResponse?> signUp(String email, String password, String displayName) async {
    final client = supabase?.client;
    return client == null ? null : client.auth.signUp(email: email, password: password, data: {'display_name': displayName});
  }

  Future<void> sendReset(String email) async {
    final client = supabase?.client;
    if (client != null) await client.auth.resetPasswordForEmail(email, redirectTo: AppConfig.redirectUrl);
  }

  Future<void> signOut() async {
    final client = supabase?.client;
    if (client != null) await client.auth.signOut();
  }

  Future<void> updateMetadata({required String displayName, required String avatarKey}) async {
    final client = supabase?.client;
    if (client != null) {
      await client.auth.updateUser(UserAttributes(data: {'display_name': displayName, 'avatar_key': avatarKey}));
    }
  }

  Future<bool> signInWithGoogle() async {
    final client = supabase?.client;
    if (client == null) return false;
    return client.auth.signInWithOAuth(OAuthProvider.google, redirectTo: AppConfig.redirectUrl);
  }
}

class HouseholdRemoteRepository {
  HouseholdRemoteRepository(this.supabase);
  final SupabaseService? supabase;

  Future<JsonRpcResult> _rpc(String function, [Map<String, dynamic> params = const {}]) async {
    final client = supabase?.client;
    if (client == null) return const JsonRpcResult.failure('offline');
    final result = await client.rpc(function, params: params);
    return JsonRpcResult.from(result);
  }

  Future<JsonRpcResult> createHousehold(String name) => _rpc('create_household', {'p_name': name});
  Future<JsonRpcResult> regeneratePairingCode() => _rpc('regenerate_pairing_code');
  Future<JsonRpcResult> previewPairingCode(String code) => _rpc('preview_pairing_code', {'p_code': code});
  Future<JsonRpcResult> requestJoin(String code) => _rpc('request_join', {'p_code': code});
  Future<JsonRpcResult> decideJoin(String requestId, bool approve) => _rpc('decide_join', {'p_request_id': requestId, 'p_approve': approve});
  Future<JsonRpcResult> cancelPendingHousehold() => _rpc('cancel_pending_household');
  Future<JsonRpcResult> requestUnlink() => _rpc('request_unlink');
  Future<JsonRpcResult> respondUnlink(String action) => _rpc('respond_unlink', {'p_action': action});
}

class JsonRpcResult {
  const JsonRpcResult({required this.ok, required this.data, this.error});
  const JsonRpcResult.failure(this.error) : ok = false, data = const {};

  final bool ok;
  final Map<String, dynamic> data;
  final String? error;

  factory JsonRpcResult.from(Object? value) {
    if (value is Map) {
      final data = Map<String, dynamic>.from(value);
      return JsonRpcResult(ok: data['ok'] == true, data: data, error: data['error']?.toString());
    }
    return const JsonRpcResult.failure('invalid_response');
  }
}
