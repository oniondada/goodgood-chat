import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

class Failure implements Exception {
  final int status;
  final String message;
  Failure(this.status, this.message);
  bool get retry => status == 408 || status == 429 || status >= 500;
  @override
  String toString() => message;
}

class ChatApi {
  static const port = int.fromEnvironment('CHAT_PORT', defaultValue: 8443);
  static const ca = String.fromEnvironment('CHAT_CA');
  final String origin;
  final HttpClient _http;
  String _session = '';
  String _cookie = '';
  bool _closed = false;
  ChatApi({int testPort = port, String certificate = ca})
    : origin = 'https://127.0.0.1:$testPort',
      _http = HttpClient(
        context: certificate.isEmpty
            ? null
            : (SecurityContext()
                ..setTrustedCertificatesBytes(base64Decode(certificate))),
      ) {
    _http.findProxy = (_) => 'DIRECT';
    _http.connectionTimeout = const Duration(seconds: 5);
  }
  static String token() {
    final rng = Random.secure();
    return List.generate(
      16,
      (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  bool get canWatch => !_closed && _cookie.isNotEmpty && _session.isNotEmpty;

  Future<WebSocket> events() async {
    if (!canWatch) throw StateError('signed out');
    final pending = WebSocket.connect(
      Uri.parse(origin).replace(scheme: 'wss', path: '/events').toString(),
      headers: {'Origin': origin, 'Cookie': _cookie, 'X-Session': _session},
      compression: CompressionOptions.compressionOff,
      customClient: _http,
    );
    return pending.timeout(
      const Duration(seconds: 8),
      onTimeout: () {
        pending.then((s) {
          s.close();
        }, onError: (Object _) {});
        throw TimeoutException('subscription');
      },
    );
  }

  void close() {
    _closed = true;
    _cookie = _session = '';
    _http.close(force: true);
  }

  Future<dynamic> call(
    String path, [
    Map<String, Object> data = const {},
  ]) async {
    if (_closed) throw Failure(401, '請重新登入');
    final req = await _http
        .postUrl(Uri.parse('$origin/$path'))
        .timeout(const Duration(seconds: 6));
    req.followRedirects = false;
    req.headers.set('Origin', origin);
    req.headers.set('Content-Type', 'application/json');
    if (_session.isNotEmpty) {
      req.headers.set('X-Session', _session);
      req.headers.set('Cookie', _cookie);
    }
    req.add(utf8.encode(jsonEncode(data)));
    final res = await req.close().timeout(const Duration(seconds: 8));
    final raw = await utf8.decoder
        .bind(res)
        .join()
        .timeout(const Duration(seconds: 8));
    if (_closed) throw Failure(401, '請重新登入');
    if (res.statusCode != 200) {
      throw Failure(res.statusCode, switch (res.statusCode) {
        401 => '帳號密碼錯誤或登入已失效',
        403 => '存取權限已變更',
        429 => '嘗試過多，請稍後再試',
        409 => '請求衝突，請重新確認',
        400 => '請檢查輸入內容',
        _ => '伺服器暫時無法處理',
      });
    }
    final result = jsonDecode(raw);
    if (path == 'login') {
      final cookie = res.cookies.singleWhere(
        (c) => c.name == '__Host-gg' && c.secure && c.httpOnly,
      );
      _cookie = '${cookie.name}=${cookie.value}';
      _session = result[0] as String;
    }
    return result;
  }
}
