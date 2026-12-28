import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:segue/core/net/net_proxy.dart';

/// A stand-in HTTP proxy on this machine: answers every request itself
/// and remembers what it was asked and with which login.
class _FakeProxy {
  late HttpServer _s;
  final asked = <String>[];
  final logins = <String?>[];

  Future<void> start() async {
    _s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _s.listen((req) async {
      asked.add(req.uri.toString());
      logins.add(req.headers.value('proxy-authorization'));
      req.response.write('via proxy');
      await req.response.close();
    });
  }

  int get port => _s.port;
  Future<void> stop() => _s.close(force: true);
}

void main() {
  setUpAll(NetProxy.install);
  tearDown(() => NetProxy.use(null));

  group('what the user types', () {
    test('host:port, with a scheme, with a login', () {
      expect(NetProxy.parse('1.2.3.4:3128').toString(), 'http://1.2.3.4:3128');
      expect(NetProxy.parse(' http://proxy.example:8080 ')!.port, 8080);
      final p = NetProxy.parse('http://me:p%40ss@proxy.example:8080')!;
      expect(p.userInfo, 'me:p%40ss');
    });

    test('not a proxy: empty, no port, another kind', () {
      expect(NetProxy.parse(''), isNull);
      expect(NetProxy.parse('   '), isNull);
      expect(NetProxy.parse('proxy.example'), isNull);
      expect(NetProxy.parse('socks5://proxy.example:1080'), isNull);
    });
  });

  test('this device and the home network never go through it', () {
    NetProxy.use(NetProxy.parse('proxy.example:3128'));
    for (final local in [
      '127.0.0.1', // the stream proxies
      'localhost',
      '192.168.1.20', // another device, for sync
      '10.0.0.5',
      '172.20.1.1',
      '100.101.1.2', // Tailscale
      'my-mac.local',
      '::1',
      'fd12::1',
    ]) {
      expect(
        NetProxy.route(Uri(scheme: 'http', host: local)),
        'DIRECT',
        reason: local,
      );
    }
    for (final out in ['www.youtube.com', '142.250.1.1', '172.32.0.1']) {
      expect(
        NetProxy.route(Uri.parse('https://$out/')),
        'PROXY proxy.example:3128',
        reason: out,
      );
    }
  });

  test('switched off: straight to the internet', () {
    NetProxy.use(null);
    expect(NetProxy.route(Uri.parse('https://www.youtube.com/')), 'DIRECT');
    expect(NetProxy.forMpv, '');
  });

  test('requests of the app really go through it, login included', () async {
    final proxy = _FakeProxy();
    await proxy.start();
    addTearDown(proxy.stop);
    NetProxy.use(NetProxy.parse('http://me:secret@127.0.0.1:${proxy.port}'));
    // package:http, as the sources use, made after the proxy was set.
    final c = http.Client();
    addTearDown(c.close);
    final res = await c.get(Uri.parse('http://music.example/watch?v=1'));
    expect(res.body, 'via proxy');
    expect(proxy.asked.single, 'http://music.example/watch?v=1');
    expect(
      proxy.logins.single,
      'Basic ${base64.encode(utf8.encode('me:secret'))}',
    );
    // libmpv gets the same proxy.
    expect(NetProxy.forMpv, 'http://me:secret@127.0.0.1:${proxy.port}');
  });

  test('turned off later: the same client goes direct again', () async {
    final proxy = _FakeProxy();
    await proxy.start();
    addTearDown(proxy.stop);
    final direct = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => direct.close(force: true));
    direct.listen((r) {
      r.response.write('direct');
      r.response.close();
    });
    NetProxy.use(NetProxy.parse('127.0.0.1:${proxy.port}'));
    final c = http.Client();
    addTearDown(c.close);
    expect((await c.get(Uri.parse('http://music.example/'))).body, 'via proxy');
    NetProxy.use(null);
    // A local address (the stream proxy) is never sent to the proxy.
    expect(
      (await c.get(Uri.parse('http://127.0.0.1:${direct.port}/'))).body,
      'direct',
    );
    expect(proxy.asked, hasLength(1));
  });
}
