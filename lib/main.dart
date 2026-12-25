import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'router.dart';

const store = FlutterSecureStorage();
void main() => runApp(const App());

class App extends StatelessWidget {
  const App({super.key});
  ThemeData theme(Brightness b) => ThemeData(
      colorSchemeSeed: const Color(0xFF00695C),
      brightness: b,
      filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(64), textStyle: const TextStyle(fontSize: 22))));
  @override
  Widget build(BuildContext context) => MaterialApp(
      title: 'High Tech',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      builder: (c, child) => Directionality(textDirection: TextDirection.rtl, child: Lock(
          child: ColoredBox(
              color: Theme.of(c).scaffoldBackgroundColor,
              child: Center(child: SizedBox(width: 600, child: child!))))),
      home: const Home());
}

/// قفل بالبصمة، ويقفل تلقائياً عند الخروج من التطبيق
class Lock extends StatefulWidget {
  const Lock({super.key, required this.child});
  final Widget child;
  @override
  State<Lock> createState() => _LockState();
}

class _LockState extends State<Lock> with WidgetsBindingObserver {
  bool locked = true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unlock();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // hidden تغطي تصغير النافذة على ويندوز
    if (s == AppLifecycleState.hidden || s == AppLifecycleState.paused) setState(() => locked = true);
  }

  Future<void> unlock() async {
    try {
      final auth = LocalAuthentication();
      // هاتف بدون أي قفل: ندخل مباشرة
      final ok = !await auth.isDeviceSupported() ||
          await auth.authenticate(localizedReason: 'افتح High Tech');
      if (ok && mounted) setState(() => locked = false);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => Stack(children: [
        Offstage(offstage: locked, child: widget.child),
        if (locked)
          Material(
              child: Center(
                  child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: FilledButton(onPressed: unlock, child: const Text('🔐 افتح التطبيق'))))),
      ]);
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final host = TextEditingController(text: '192.168.1.1');
  final user = TextEditingController(text: 'admin');
  final pass = TextEditingController();
  Router? router;
  List<Device> devices = [];
  Map<String, String> names = {};
  bool busy = false;

  @override
  void initState() {
    super.initState();
    store.readAll().then((v) {
      if (!mounted) return;
      setState(() {
        names = v;
        host.text = v['host'] ?? host.text;
        user.text = v['user'] ?? user.text;
        pass.text = v['pass'] ?? '';
      });
    });
  }

  void say(String m) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(m, style: const TextStyle(fontSize: 20))));

  Future<void> run(Future<void> Function() job) async {
    setState(() => busy = true);
    try {
      await job();
    } catch (e) {
      say(e is String ? e : 'تعذر الاتصال. تأكد أنك على واي فاي البيت');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> connect() => run(() async {
        final r = Router(host.text.trim());
        await r.login(user.text.trim(), pass.text);
        final list = await r.devices();
        for (final e in {'host': host, 'user': user, 'pass': pass}.entries) {
          await store.write(key: e.key, value: e.value.text);
        }
        router = r;
        devices = list;
      });

  Future<String> ping(String h, int port) async {
    final t = Stopwatch()..start();
    try {
      (await Socket.connect(h, port, timeout: const Duration(seconds: 4))).destroy();
      return '${t.elapsedMilliseconds} مللي ثانية';
    } catch (_) {
      return 'لا يوجد رد';
    }
  }

  Future<void> check() => run(() async {
        final a = await ping(router!.host, 80), b = await ping('1.1.1.1', 443);
        say('الراوتر: $a\nالإنترنت: $b');
      });

  Future<bool> ask(String title, [Widget? body]) async =>
      await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(title: Text(title), content: body, actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء', style: TextStyle(fontSize: 20))),
                TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('موافق', style: TextStyle(fontSize: 20))),
              ])) ??
      false;

  Future<void> rename(Device d) async {
    final c = TextEditingController(text: names[d.mac] ?? d.name);
    if (await ask('اسم الجهاز', TextField(controller: c))) {
      await store.write(key: d.mac, value: c.text);
      setState(() => names[d.mac] = c.text);
    }
  }

  Widget field(TextEditingController c, String label, [bool secret = false]) => Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextField(
          controller: c,
          obscureText: secret,
          style: const TextStyle(fontSize: 22),
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder())));

  @override
  Widget build(BuildContext context) {
    final on = devices.where((d) => d.active).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('High Tech')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (busy) const LinearProgressIndicator(),
        if (router == null) ...[
          const Text('اكتب بيانات صفحة الراوتر', style: TextStyle(fontSize: 22)),
          const SizedBox(height: 16),
          field(host, 'عنوان الراوتر'),
          field(user, 'اسم المستخدم'),
          field(pass, 'كلمة السر', true),
          FilledButton(onPressed: busy ? null : connect, child: const Text('اتصال')),
        ] else ...[
          Text('${on.length} أجهزة متصلة الآن', style: const TextStyle(fontSize: 28)),
          const SizedBox(height: 12),
          for (final d in on)
            Card(
                child: ListTile(
                    leading: const Icon(Icons.devices, size: 36),
                    title: Text(names[d.mac] ?? (d.name.isEmpty ? 'جهاز غير معروف' : d.name),
                        style: const TextStyle(fontSize: 22)),
                    subtitle: Text(d.ip, textDirection: TextDirection.ltr),
                    trailing: const Icon(Icons.edit),
                    onTap: () => rename(d))),
          const SizedBox(height: 12),
          FilledButton(
              onPressed: busy ? null : () => run(() async => devices = await router!.devices()),
              child: const Text('🔄 تحديث القائمة')),
          const SizedBox(height: 12),
          FilledButton.tonal(onPressed: busy ? null : check, child: const Text('⚡ ليه النت بطيء؟')),
          const SizedBox(height: 12),
          FilledButton.tonal(
              onPressed: busy
                  ? null
                  : () async {
                      if (await ask('إعادة تشغيل الراوتر؟ النت هيفصل دقيقتين')) {
                        run(() async {
                          await router!.reboot();
                          router = null;
                          say('تم إرسال أمر إعادة التشغيل');
                        });
                      }
                    },
              child: const Text('إعادة تشغيل الراوتر')),
        ],
      ]),
    );
  }
}
