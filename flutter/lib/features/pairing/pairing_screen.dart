import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../widgets/baytna_widgets.dart';

class PairingScreen extends ConsumerStatefulWidget {
  const PairingScreen({super.key, this.onDone});
  final Future<void> Function()? onDone;

  @override
  ConsumerState<PairingScreen> createState() => _PairingScreenState();
}

class _PairingScreenState extends ConsumerState<PairingScreen> {
  bool _createMode = true;
  bool _busy = false;
  String? _message;
  String? _code;
  String? _owner;
  String? _houseName;
  bool _previewing = false;
  final _name = TextEditingController(text: 'بيتنا');
  final _codeController = TextEditingController();
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _refreshTimer = Timer.periodic(const Duration(seconds: 10), (_) => widget.onDone?.call());
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _name.dispose();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    setState(() { _busy = true; _message = null; });
    try {
      final result = await ref.read(householdRemoteProvider).createHousehold(_name.text.trim().isEmpty ? 'بيتنا' : _name.text.trim());
      if (!result.ok) throw StateError(_errorText(result.error));
      final code = result.data['code']?.toString();
      if (code != null) await ref.read(databaseProvider).setMeta('pairing-code', code);
      setState(() { _code = code; _message = 'ابعت الكود لشريكك. هنحدّث الحالة تلقائيًا.'; });
      await ref.read(syncServiceProvider).syncNow();
    } catch (error) {
      setState(() => _message = _errorText('$error'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _preview() async {
    final code = _codeController.text.trim().toUpperCase();
    if (code.length != 8) { setState(() => _message = 'الكود لازم يكون ٨ حروف أو أرقام'); return; }
    setState(() { _busy = true; _message = null; });
    try {
      final result = await ref.read(householdRemoteProvider).previewPairingCode(code);
      if (!result.ok) throw StateError(_errorText(result.error));
      setState(() { _previewing = true; _owner = result.data['owner_name']?.toString(); _houseName = result.data['household_name']?.toString(); });
    } catch (error) {
      setState(() => _message = _errorText('$error'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _join() async {
    setState(() { _busy = true; _message = null; });
    try {
      final result = await ref.read(householdRemoteProvider).requestJoin(_codeController.text.trim().toUpperCase());
      if (!result.ok) throw StateError(_errorText(result.error));
      setState(() => _message = 'الطلب اتبعت لصاحب البيت. هنفتح البيت أول ما يوافق.');
    } catch (error) {
      setState(() => _message = _errorText('$error'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('الربط والبيت', style: TextStyle(fontWeight: FontWeight.w800))),
        body: SafeArea(child: SingleChildScrollView(padding: const EdgeInsets.all(22), child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 500), child: Column(children: [
          const BaytnaMark(size: 68),
          const SizedBox(height: 16),
          Text('شخصين، وبيت واحد شايلكم', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900), textAlign: TextAlign.center),
          const SizedBox(height: 8),
          const Text('اختاروا مين يبدأ البيت، وبعدها الكود يربط الحسابين من خلال Supabase.', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey, height: 1.7)),
          const SizedBox(height: 22),
          SegmentedButton<bool>(segments: const [ButtonSegment(value: true, label: Text('ابدأ بيت جديد'), icon: Icon(Icons.home_outlined)), ButtonSegment(value: false, label: Text('انضم بكود'), icon: Icon(Icons.link_rounded))], selected: {_createMode}, onSelectionChanged: (value) => setState(() { _createMode = value.first; _message = null; _previewing = false; })),
          const SizedBox(height: 18),
          if (_createMode) _createView(context) else _joinView(context),
          if (_message != null) ...[const SizedBox(height: 16), BaytnaCard(child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(Icons.info_outline_rounded, color: Colors.blueGrey), SizedBox(width: 10), Expanded(child: Text(_message!, style: const TextStyle(height: 1.6)))]))],
        ]))))),
      );

  Widget _createView(BuildContext context) => BaytnaCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_code == null) ...[
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'اسم البيت', prefixIcon: Icon(Icons.home_outlined))),
          const SizedBox(height: 14),
          FilledButton.icon(onPressed: _busy ? null : _create, icon: const Icon(Icons.favorite_border_rounded), label: Text(_busy ? 'بنفتح البيت...' : 'ابدأ بيت جديد')),
        ] else ...[
          const Text('كود الربط', style: TextStyle(color: Colors.grey)),
          const SizedBox(height: 8),
          SelectableText(_code!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 32, letterSpacing: 5, fontWeight: FontWeight.w900, color: Color(0xFFC4572F))),
          const SizedBox(height: 8),
          Text(_houseName ?? _name.text, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 14),
          Row(children: [Expanded(child: OutlinedButton.icon(onPressed: () { Clipboard.setData(ClipboardData(text: _code!)); ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('الكود اتنسخ'))); }, icon: const Icon(Icons.copy_rounded), label: const Text('نسخ'))), const SizedBox(width: 10), Expanded(child: OutlinedButton.icon(onPressed: () => setState(() => _code = null), icon: const Icon(Icons.refresh_rounded), label: const Text('كود جديد')))]),
        ],
      ]));

  Widget _joinView(BuildContext context) => BaytnaCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!_previewing) ...[
          TextField(controller: _codeController, textCapitalization: TextCapitalization.characters, textDirection: TextDirection.ltr, textAlign: TextAlign.center, maxLength: 8, decoration: const InputDecoration(labelText: 'كود شريكك', hintText: 'ABCD2345', counterText: '', prefixIcon: Icon(Icons.key_rounded))),
          const SizedBox(height: 14),
          FilledButton.icon(onPressed: _busy ? null : _preview, icon: const Icon(Icons.search_rounded), label: Text(_busy ? 'بنشوف الكود...' : 'شوف البيت')),
        ] else ...[
          CircleAvatar(radius: 32, backgroundColor: Colors.blueGrey.withValues(alpha: .14), child: const Icon(Icons.people_alt_rounded, color: Colors.blueGrey, size: 30)),
          const SizedBox(height: 12),
          Text(_houseName ?? 'بيتنا', textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 5),
          Text('هتطلب الربط مع ${_owner ?? 'شريكك'}؟ راجع الاسم قبل ما تبعت.', textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey, height: 1.6)),
          const SizedBox(height: 15),
          Row(children: [Expanded(child: OutlinedButton(onPressed: () => setState(() => _previewing = false), child: const Text('رجوع'))), const SizedBox(width: 10), Expanded(child: FilledButton.icon(onPressed: _busy ? null : _join, icon: const Icon(Icons.link_rounded), label: const Text('اطلب الربط')))]),
        ],
      ]));

  String _errorText(Object? error) {
    final value = '$error';
    if (value.contains('offline')) return 'الربط محتاج Supabase والإنترنت دلوقتي';
    if (value.contains('invalid_code')) return 'الكود مش صحيح أو انتهت صلاحيته';
    if (value.contains('already')) return 'الحساب مرتبط ببيت بالفعل';
    if (value.contains('too_many')) return 'محاولات كتير. استنى شوية وجرب تاني';
    return value.replaceFirst('Bad state: ', '').replaceFirst('Exception: ', '');
  }
}
