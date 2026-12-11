// lib/services/api_client.dart
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Серверийн алдааг хэрэглэгчид ойлгомжтой мессежээр дамжуулна.
class ApiException implements Exception {
  const ApiException(this.message, [this.status]);

  final String message;
  final int? status;

  @override
  String toString() => message;
}

/// Travel MN REST API (Render + MongoDB Atlas) руу хүсэлт илгээх клиент.
///
/// [baseUrl] хоосон бол сервергүй (локал) горимд ажиллана — тест болон
/// интернэтгүй хөгжүүлэлтэд. Нэвтэрсний дараа JWT токен [token]-д хадгалагдана.
class ApiClient {
  ApiClient({this.baseUrl = '', http.Client? client})
    : client = client ?? http.Client();

  String baseUrl;
  String? token;

  /// HTTP клиент — тестэд MockClient-оор солино.
  http.Client client;

  /// Render-ийн үнэгүй сервер унтсан бол сэрэхэд ~50 секунд шаардана.
  static const timeout = Duration(seconds: 70);

  bool get enabled => baseUrl.isNotEmpty;
  bool get signedIn => enabled && token != null;

  Future<dynamic> get(String path) => _send('GET', path);
  Future<dynamic> post(String path, [Object? body]) =>
      _send('POST', path, body);
  Future<dynamic> put(String path, Object? body) => _send('PUT', path, body);
  Future<dynamic> delete(String path) => _send('DELETE', path);

  Future<dynamic> _send(String method, String path, [Object? body]) async {
    final request = http.Request(method, Uri.parse('$baseUrl$path'));
    request.headers['content-type'] = 'application/json';
    if (token != null) request.headers['authorization'] = 'Bearer $token';
    if (body != null) request.body = jsonEncode(body);
    http.Response res;
    try {
      res = await http.Response.fromStream(
        await client.send(request).timeout(timeout),
      );
    } on TimeoutException {
      throw const ApiException('Сервер хариу өгсөнгүй. Дахин оролдоно уу.');
    } catch (_) {
      throw const ApiException(
        'Сервертэй холбогдож чадсангүй. Интернэтээ шалгана уу.',
      );
    }
    final decoded = res.body.isEmpty
        ? null
        : jsonDecode(utf8.decode(res.bodyBytes));
    if (res.statusCode >= 400) {
      final msg = decoded is Map ? decoded['error'] as String? : null;
      throw ApiException(
        msg ?? 'Алдаа гарлаа (${res.statusCode})',
        res.statusCode,
      );
    }
    return decoded;
  }
}

/// Апп даяар ашиглах нэг клиент. `main()` дотор [baseUrl]-ийг тохируулна.
final api = ApiClient();
