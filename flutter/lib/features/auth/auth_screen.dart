import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../widgets/baytna_widgets.dart';

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  bool _create = false;
  bool _forgot = false;
  bool _busy = false;
  bool _obscure = true;
  String? _message;
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      setState(() => _message = 'اكتب إيميل صحيح الأول');
      return;
    }
    if (!_forgot && _password.text.length < 8) {
      setState(() => _message = 'كلمة السر لازم تكون ٨ حروف على الأقل');
      return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      final auth = ref.read(authRepositoryProvider);
      if (_forgot) {
        await auth.sendReset(email);
        _message = 'بعتنا رابط استرجاع على الإيميل';
      } else if (_create) {
        final response = await auth.signUp(email, _password.text, _name.text.trim().isEmpty ? 'صاحب البيت' : _name.text.trim());
        _message = response?.session == null ? 'الحساب اتعمل. راجع إيميلك لتأكيد الحساب، وبعدها ادخل من هنا.' : 'الحساب جاهز';
      } else {
        await auth.signIn(email, _password.text);
      }
    } catch (error) {
      _message = _friendlyError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _google() async {
    setState(() => _busy = true);
    try {
      final ok = await ref.read(authRepositoryProvider).signInWithGoogle();
      if (!ok && mounted) setState(() => _message = 'تسجيل جوجل مش متاح في إعداد Supabase الحالي');
    } catch (error) {
      if (mounted) setState(() => _message = _friendlyError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _forgot ? 'نرجّع كلمة السر' : _create ? 'اعمل حسابك' : 'نورت بيتنا';
    final subtitle = _forgot ? 'اكتب إيميلك وهنبعتلك رابط يرجّعك.' : _create ? 'حساب مستقل لكل واحد فيكم، والربط بكود آمن.' : 'دخل من موبايلك، وبيتنا هيفضل فاكر جلستك حتى لو النت فصل.';
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 30, 24, 30),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(children: [
                const BaytnaMark(size: 70),
                const SizedBox(height: 22),
                Text(title, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
                const SizedBox(height: 8),
                Text(subtitle, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey, height: 1.7)),
                const SizedBox(height: 24),
                BaytnaCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (_create) ...[
                    TextField(controller: _name, textInputAction: TextInputAction.next, decoration: const InputDecoration(labelText: 'اسمك الظاهر', prefixIcon: Icon(Icons.person_outline))),
                    const SizedBox(height: 12),
                  ],
                  TextField(controller: _email, keyboardType: TextInputType.emailAddress, textDirection: TextDirection.ltr, textAlign: TextAlign.left, textInputAction: _forgot ? TextInputAction.done : TextInputAction.next, decoration: const InputDecoration(labelText: 'الإيميل', prefixIcon: Icon(Icons.alternate_email_rounded))),
                  if (!_forgot) ...[
                    const SizedBox(height: 12),
                    TextField(controller: _password, obscureText: _obscure, textDirection: TextDirection.ltr, textAlign: TextAlign.left, onSubmitted: (_) => _submit(), decoration: InputDecoration(labelText: 'كلمة السر', prefixIcon: const Icon(Icons.lock_outline), suffixIcon: IconButton(onPressed: () => setState(() => _obscure = !_obscure), icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined)))),
                  ],
                  if (_message != null) ...[const SizedBox(height: 14), Text(_message!, style: TextStyle(color: _message!.contains('بعتنا') || _message!.contains('جاهز') ? Colors.green.shade700 : Colors.red.shade700, height: 1.6))],
                  const SizedBox(height: 18),
                  FilledButton.icon(onPressed: _busy ? null : _submit, icon: _busy ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Icon(_forgot ? Icons.send_rounded : Icons.login_rounded), label: Text(_busy ? 'ثواني...' : _forgot ? 'ابعت الرابط' : _create ? 'اعمل حساب' : 'دخول')),
                ])),
                const SizedBox(height: 15),
                if (!_forgot && !_create) TextButton(onPressed: () => setState(() => _forgot = true), child: const Text('نسيت كلمة السر؟')),
                TextButton(onPressed: () => setState(() { _forgot = false; _create = !_create; _message = null; }), child: Text(_forgot ? 'رجوع لتسجيل الدخول' : _create ? 'عندي حساب بالفعل' : 'لسه جديد؟ اعمل حساب')),
                if (!_forgot) ...[const SizedBox(height: 6), OutlinedButton.icon(onPressed: _busy ? null : _google, icon: const Icon(Icons.account_circle_outlined), label: const Text('الدخول بجوجل'))],
                const SizedBox(height: 24),
                const Text('البريد الإلكتروني وتأكيد الحساب محفوظين في Supabase. لا يتم تخزين كلمة السر على الجهاز.', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey, fontSize: 10, height: 1.6)),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  String _friendlyError(Object error) {
    final text = '$error'.toLowerCase();
    if (text.contains('invalid login')) return 'الإيميل أو كلمة السر مش صح';
    if (text.contains('email not confirmed')) return 'أكد إيميلك الأول من الرسالة اللي وصلتك';
    if (text.contains('already registered')) return 'الإيميل ده عنده حساب بالفعل';
    if (text.contains('network')) return 'مفيش شبكة دلوقتي. جرّب لما الاتصال يرجع';
    return 'حصلت مشكلة. راجع البيانات وحاول تاني';
  }
}
