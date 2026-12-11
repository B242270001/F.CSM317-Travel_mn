// Сервертэй горимын тест: HTTP хүсэлтийг MockClient-оор хуурамч серверт
// чиглүүлж, нэвтрэлт, өгөгдөл татах/илгээх, төлбөрийн урсгалыг шалгана.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:travel_mn/db/app_db.dart';
import 'package:travel_mn/services/api_client.dart';
import 'package:travel_mn/state/auth_service.dart';
import 'package:travel_mn/state/favorites.dart';
import 'package:travel_mn/state/subscription.dart';
import 'package:travel_mn/state/sync.dart';

void main() {
  late Directory dir;
  final requests = <String>[];
  final saved = <String, dynamic>{};
  var paid = false;

  http.Response json(Object body, [int status = 200]) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  Map<String, dynamic> user() => {
    'email': 'bat@must.mn',
    'name': 'Бат',
    'role': 'admin',
    'subscription': paid
        ? {
            'plan': 'monthly',
            'method': 'qpay',
            'expires': DateTime.now()
                .add(const Duration(days: 30))
                .millisecondsSinceEpoch,
          }
        : null,
  };

  final invoice = {
    'id': 'INV-1',
    'plan': 'monthly',
    'method': 'qpay',
    'amount': 9900,
    'status': 'pending',
    'qrText': 'travelmn://pay?invoice=INV-1',
  };

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('travel_mn_api');
    await AppDb.initForTest(dir.path);
    api.baseUrl = 'https://api.test';
    api.client = MockClient((req) async {
      final path = req.url.path;
      requests.add('${req.method} $path');
      if (path == '/api/auth/login') {
        final body = jsonDecode(req.body) as Map;
        return body['password'] == 'Nuuts123'
            ? json({'token': 'jwt', 'user': user()})
            : json({'error': 'И-мэйл эсвэл нууц үг буруу'}, 401);
      }
      expect(req.headers['authorization'], 'Bearer jwt');
      if (path == '/api/data' && req.method == 'GET') {
        return json({
          'favorites': ['terelj'],
        });
      }
      if (path.startsWith('/api/data/')) {
        saved[path.split('/').last] = (jsonDecode(req.body) as Map)['value'];
        return json({'ok': true});
      }
      if (path == '/api/payments/invoices') return json(invoice, 201);
      if (path == '/api/payments/invoices/INV-1/pay') {
        paid = true;
        return json({...invoice, 'status': 'paid', 'user': user()});
      }
      if (path == '/api/logout') return json({'ok': true});
      return json({'error': 'not found'}, 404);
    });
    initSync();
  });

  tearDownAll(() async {
    api.baseUrl = '';
    AppDb.onWrite = null;
    await AppDb.close();
    await dir.delete(recursive: true);
  });

  test('буруу нууц үг: серверийн алдааны мессежийг харуулна', () async {
    final service = AuthService();
    expect(await service.login('bat@must.mn', 'buruu'), isFalse);
    expect(service.lastError, 'И-мэйл эсвэл нууц үг буруу');
  });

  test(
    'нэвтэрмэгц серверээс өгөгдөл татаж, өөрчлөлтийг буцааж илгээнэ',
    () async {
      expect(await auth.login('bat@must.mn', 'Nuuts123'), isTrue);
      expect(api.token, 'jwt');
      expect(auth.isAdmin, isTrue);
      expect(favorites.value, {'terelj'}); // серверээс ирсэн

      toggleFavorite('gobi');
      await pumpEventQueue();
      expect(saved['favorites'], containsAll(['terelj', 'gobi']));
    },
  );

  test('төлбөр: нэхэмжлэх → төлөх → Premium-ийг сервер идэвхжүүлнэ', () async {
    expect(subscription.isPremium, isFalse);
    final inv = await subscription.createInvoice(
      PremiumPlan.monthly,
      PaymentMethod.qpay,
    );
    expect(inv.amount, 9900);
    expect(inv.paid, isFalse);
    final result = await subscription.payInvoice(inv);
    expect(result.paid, isTrue);
    expect(subscription.isPremium, isTrue);
    expect(subscription.plan, PremiumPlan.monthly);
  });

  test('гарахад токен ба төхөөрөмж дээрх өгөгдөл арилна', () async {
    auth.logout();
    await pumpEventQueue();
    expect(api.token, isNull);
    expect(favorites.value, isEmpty);
    expect(subscription.isPremium, isFalse);
    expect(requests, contains('POST /api/logout'));
  });
}
