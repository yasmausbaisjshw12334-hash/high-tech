import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

class Device {
  Device(this.name, this.ip, this.mac, this.active);
  final String name, ip, mac;
  final bool active;
}

/// Huawei HG630 V2
class Router {
  Router(this.host) {
    // لا نرسل كلمة السر إلا لعنوان داخل الشبكة المنزلية
    if (!RegExp(r'^(192\.168|10\.\d{1,3}|172\.(1[6-9]|2\d|3[01]))\.\d{1,3}\.\d{1,3}$').hasMatch(host)) {
      throw 'عنوان الراوتر يجب أن يكون محلياً مثل 192.168.1.1';
    }
  }
  final String host;
  final _client = http.Client();
  final _cookies = <String, String>{};

  Future<String> _send(String path, [Object? body]) async {
    final req = http.Request(body == null ? 'GET' : 'POST', Uri.parse('http://$host$path'))
      ..followRedirects = false;
    req.headers['Cookie'] = _cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');
    if (body != null) req.body = jsonEncode(body);
    final res = await http.Response.fromStream(
        await _client.send(req).timeout(const Duration(seconds: 8)));
    final m = RegExp(r'(SessionID\w*)=([^;,]+)').firstMatch(res.headers['set-cookie'] ?? '');
    if (m != null) _cookies[m[1]!] = m[2]!;
    if (res.statusCode >= 400) throw 'الراوتر رفض الطلب (${res.statusCode})';
    return utf8.decode(res.bodyBytes, allowMalformed: true);
  }

  dynamic _json(String s) => jsonDecode(
      s.replaceFirst(RegExp(r'^while\(1\);\s*/\*'), '').replaceFirst(RegExp(r'\*/\s*$'), ''));

  Future<Map<String, String>> _csrf() async {
    final page = await _send('/');
    String meta(String n) {
      final m = RegExp('name=["\']$n["\']\\s+content=["\']([^"\']+)').firstMatch(page);
      if (m == null) throw 'هذا الراوتر غير مدعوم حالياً';
      return m[1]!;
    }
    return {'csrf_param': meta('csrf_param'), 'csrf_token': meta('csrf_token')};
  }

  Future<void> login(String user, String password) async {
    final c = await _csrf();
    String hex(String s) => sha256.convert(utf8.encode(s)).toString();
    final hash = hex(user + base64.encode(utf8.encode(hex(password))) + c['csrf_param']! + c['csrf_token']!);
    final r = _json(await _send('/api/system/user_login',
        {'csrf': c, 'data': {'UserName': user, 'Password': hash}}));
    if (r['errorCategory'] == 'user_pass_err') throw 'اسم المستخدم أو كلمة السر غير صحيحة';
    if (r['errorCategory'] == 'Three_time_err') throw 'محاولات كثيرة، انتظر دقيقة';
  }

  Future<List<Device>> devices() async {
    final r = _json(await _send('/api/system/HostInfo'));
    if (r is! List) throw 'انتهت الجلسة، سجّل الدخول من جديد';
    return [
      for (final d in r)
        Device('${d['HostName'] ?? ''}', '${d['IPAddress'] ?? ''}', '${d['MACAddress'] ?? ''}',
            d['Active'] == true || '${d['Active']}' == '1')
    ];
  }

  Future<void> reboot() async => _send('/api/service/reboot.cgi', {'csrf': await _csrf()});
}
