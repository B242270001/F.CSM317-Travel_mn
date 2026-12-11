// lib/state/subscription.dart
import 'package:flutter/foundation.dart';

import '../db/app_db.dart';
import '../services/api_client.dart';
import 'auth_service.dart';

/// Premium захиалгын багц.
enum PremiumPlan {
  monthly('Сарын', 9900, 30),
  yearly('Жилийн', 79000, 365);

  const PremiumPlan(this.label, this.price, this.days);

  final String label;
  final int price; // ₮
  final int days;

  /// Сард ногдох үнэ (жилийн багцын хэмнэлтийг харуулахад).
  int get perMonth => (price / days * 30).round();

  static PremiumPlan? byName(String? name) =>
      values.where((p) => p.name == name).firstOrNull;
}

/// Төлбөрийн хэрэгсэл.
enum PaymentMethod {
  qpay('QPay'),
  socialPay('SocialPay'),
  card('Банкны карт');

  const PaymentMethod(this.label);

  final String label;
}

/// Free хэрэглэгчийн хязгаар.
const freeOfflineRegions = 1; // офлайнд татах бүс
const freeRoadMarksPerRoute = 3; // маршрут бүрт замын тэмдэглэгээ

/// 9900 → «9,900₮»
String formatPrice(int tugrug) =>
    '${tugrug.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},')}₮';

/// Premium-ийн нэхэмжлэх (QPay-ийн invoice-тэй ижил бүтэцтэй).
class Invoice {
  const Invoice({
    required this.id,
    required this.plan,
    required this.method,
    required this.amount,
    required this.status,
    required this.qrText,
  });

  factory Invoice.fromJson(Map<String, dynamic> j) => Invoice(
    id: j['id'] as String,
    plan: PremiumPlan.byName(j['plan'] as String?) ?? PremiumPlan.monthly,
    method: PaymentMethod.values.byName(j['method'] as String),
    amount: (j['amount'] as num).toInt(),
    status: j['status'] as String,
    qrText: j['qrText'] as String? ?? '',
  );

  final String id;
  final PremiumPlan plan;
  final PaymentMethod method;
  final int amount; // ₮, серверээс тогтоосон
  final String status; // pending | paid | expired
  final String qrText;

  bool get paid => status == 'paid';
}

/// Хэрэглэгч бүрийн Premium захиалга.
///
/// • Сервертэй горим: төлбөрийг сервер шалгаж, Premium-ийг сервер талд
///   идэвхжүүлнэ (апп өөрөө Premium асааж чадахгүй). Урсгал нь QPay-тэй
///   ижил: нэхэмжлэх үүсгэх → банкаар төлөх → сервер төлөгдсөнийг баталгаажуулна.
///   Сургалтын хувилбарт банкны алхмыг серверийн туршилтын горимоор хийнэ.
/// • Локал горим (тест): `subscriptions` түлхүүрээр Hive-д хадгална.
class SubscriptionService extends ChangeNotifier {
  SubscriptionService() {
    auth.addListener(notifyListeners);
  }

  /// Тестэд цагийг солих боломжтой.
  DateTime Function() now = DateTime.now;

  String get _key => auth.email?.toLowerCase() ?? 'guest';

  Map<String, dynamic> get _all => AppDb.readMap('subscriptions');

  Map<String, dynamic>? get _mine => api.enabled
      ? auth.remoteSubscription
      : (_all[_key] as Map?)?.cast<String, dynamic>();

  PremiumPlan? get plan => PremiumPlan.byName(_mine?['plan'] as String?);

  DateTime? get expires {
    final ms = (_mine?['expires'] as num?)?.toInt();
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  bool get isPremium {
    final e = expires;
    return e != null && e.isAfter(now());
  }

  /// Дуусахад үлдсэн өдөр, дээш тоймлосон (Premium биш бол 0).
  int get daysLeft =>
      isPremium ? (expires!.difference(now()).inHours + 23) ~/ 24 : 0;

  /// Сервер дээр нэхэмжлэх үүсгэнэ (үнийг сервер тогтооно).
  Future<Invoice> createInvoice(PremiumPlan plan, PaymentMethod method) async {
    final res = await api.post('/api/payments/invoices', {
      'plan': plan.name,
      'method': method.name,
    });
    return Invoice.fromJson((res as Map).cast<String, dynamic>());
  }

  /// Нэхэмжлэхийг туршилтын банкаар төлнө. Сервер төлбөрийг баталгаажуулж
  /// Premium-ийг идэвхжүүлээд хэрэглэгчийн шинэ мэдээллийг буцаана.
  Future<Invoice> payInvoice(Invoice invoice) async {
    final res =
        (await api.post('/api/payments/invoices/${invoice.id}/pay') as Map)
            .cast<String, dynamic>();
    auth.applyUser((res['user'] as Map).cast<String, dynamic>());
    return Invoice.fromJson(res);
  }

  /// Нэхэмжлэхийн төлөвийг серверээс шалгана.
  Future<Invoice> checkInvoice(Invoice invoice) async => Invoice.fromJson(
    ((await api.get('/api/payments/invoices/${invoice.id}')) as Map)
        .cast<String, dynamic>(),
  );

  /// Локал горим: төлбөрийг дуурайлгаж Premium идэвхжүүлнэ. Идэвхтэй бол
  /// хугацааг сунгана.
  Future<void> purchase(PremiumPlan plan, PaymentMethod method) async {
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    final start = isPremium ? expires! : now();
    await AppDb.write('subscriptions', {
      ..._all,
      _key: {
        'plan': plan.name,
        'method': method.name,
        'expires': start.add(Duration(days: plan.days)).millisecondsSinceEpoch,
      },
    });
    notifyListeners();
  }

  /// Захиалгыг цуцална.
  Future<void> cancel() async {
    if (api.enabled) {
      final res = (await api.delete('/api/subscription') as Map)
          .cast<String, dynamic>();
      auth.applyUser((res['user'] as Map).cast<String, dynamic>());
      return;
    }
    await AppDb.write('subscriptions', {..._all}..remove(_key));
    notifyListeners();
  }
}

/// Апп даяар ашиглах нэг захиалгын үйлчилгээ.
final subscription = SubscriptionService();
