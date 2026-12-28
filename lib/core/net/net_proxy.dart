import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';

/// The user's own HTTP proxy, for networks where YouTube (or another
/// source) is blocked: every request of the app goes through it, except
/// to this device and the home network (sync, the local stream proxies).
///
/// Set once at start ([install]), changed any time ([use]): each new
/// connection asks where to go.
class NetProxy {
  NetProxy._();

  static Uri? _proxy;

  /// The proxy in use, null: straight to the internet.
  static Uri? get current => _proxy;

  /// Reads what the user typed: "host:port", "http://host:port", with or
  /// without "user:password@". Null if it isn't a proxy address.
  static Uri? parse(String? text) {
    final t = text?.trim() ?? '';
    if (t.isEmpty) return null;
    final u = Uri.tryParse(t.contains('://') ? t : 'http://$t');
    if (u == null || u.host.isEmpty || !u.hasPort) return null;
    if (u.scheme != 'http' && u.scheme != 'https') return null;
    return u;
  }

  static bool _installed = false;

  /// From now on every HttpClient made asks [route] for each request.
  static void install() {
    if (_installed) return;
    _installed = true;
    HttpOverrides.global = _Overrides();
  }

  /// Starts using [proxy] (null: none). Also for libmpv, which makes its
  /// own connections for streams it opens directly.
  static void use(Uri? proxy) {
    _proxy = proxy;
    _setNoProxyEnv();
  }

  /// "PROXY host:port" or "DIRECT", as HttpClient.findProxy wants.
  @visibleForTesting
  static String route(Uri url) {
    final p = _proxy;
    if (p == null || isLocal(url.host)) return 'DIRECT';
    // HttpClient takes the login in the route itself and sends it up
    // front (no round trip for a 407 first).
    final login = p.userInfo.isEmpty
        ? ''
        : '${Uri.decodeComponent(p.userInfo)}@';
    return 'PROXY $login${p.host}:${p.port}';
  }

  /// This device and the home network never go through the proxy.
  @visibleForTesting
  static bool isLocal(String host) {
    final h = host.toLowerCase();
    if (h == 'localhost' || h.endsWith('.local') || h == '::1') return true;
    final ip = InternetAddress.tryParse(h);
    if (ip == null) return false;
    if (ip.isLoopback || ip.isLinkLocal) return true;
    if (ip.type == InternetAddressType.IPv4) {
      final b = ip.rawAddress;
      return b[0] == 10 ||
          (b[0] == 172 && b[1] >= 16 && b[1] < 32) ||
          (b[0] == 192 && b[1] == 168) ||
          (b[0] == 100 && b[1] >= 64 && b[1] < 128); // CGNAT, Tailscale
    }
    // fc00::/7: private IPv6.
    return (ip.rawAddress[0] & 0xfe) == 0xfc;
  }

  /// The proxy for libmpv's "http-proxy" option ('' for none).
  static String get forMpv => _proxy == null
      ? ''
      : Uri(
          scheme: 'http',
          userInfo: _proxy!.userInfo,
          host: _proxy!.host,
          port: _proxy!.port,
        ).toString();

  /// libmpv (FFmpeg) sends everything through "http-proxy", the local
  /// stream proxies at 127.0.0.1 too, unless no_proxy names them. FFmpeg
  /// reads the variable on each connection, so setting it here is enough.
  static void _setNoProxyEnv() {
    if (kIsWeb) return;
    const value = '127.0.0.1,localhost,::1';
    try {
      if (Platform.isWindows) {
        // Each C runtime keeps its own copy of the environment.
        for (final lib in ['ucrtbase.dll', 'msvcrt.dll']) {
          try {
            final put = DynamicLibrary.open(lib)
                .lookupFunction<
                  Int32 Function(Pointer<Utf8>, Pointer<Utf8>),
                  int Function(Pointer<Utf8>, Pointer<Utf8>)
                >('_putenv_s');
            using((a) {
              put(
                'no_proxy'.toNativeUtf8(allocator: a),
                value.toNativeUtf8(allocator: a),
              );
            });
          } catch (_) {}
        }
        return;
      }
      final setenv = DynamicLibrary.process()
          .lookupFunction<
            Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Int32),
            int Function(Pointer<Utf8>, Pointer<Utf8>, int)
          >('setenv');
      using((a) {
        setenv(
          'no_proxy'.toNativeUtf8(allocator: a),
          value.toNativeUtf8(allocator: a),
          1,
        );
      });
    } catch (e) {
      debugPrint('no_proxy: $e');
    }
  }
}

class _Overrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final c = super.createHttpClient(context);
    c.findProxy = NetProxy.route;
    return c;
  }
}
