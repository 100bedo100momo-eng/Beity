import 'package:uuid/uuid.dart';

const baytnaBillNamespace = '6f1c2a9e-3b7d-4c58-9a41-2d8e5b7c1f30';
final _uuid = const Uuid();

String newId() => _uuid.v7();
String deterministicBillId(String templateId, String period) =>
    _uuid.v5(baytnaBillNamespace, '$templateId|$period');
