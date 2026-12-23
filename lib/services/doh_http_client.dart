import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

class _CachedDnsEntry {
  final String ip;
  final DateTime expiresAt;
  const _CachedDnsEntry(this.ip, this.expiresAt);
}

/// Drop-in HTTP helper for SkulEdu that:
/// 1. Tries standard OS DNS first.
/// 2. Automatically falls back to DNS-over-HTTPS (8.8.8.8 -> 1.1.1.1) when an
///    ISP/hotspot DNS fails to resolve the API domain (e.g. errno = 11001).
/// 3. Preserves strict TLS SNI + certificate verification via SecureSocket.secure.
/// 4. Formats raw network exceptions into plain-English messages.
class DohHttpClient {
  static const Duration _cacheTtl = Duration(minutes: 10);
  static final Map<String, _CachedDnsEntry> _dnsCache = {};

  static bool isDnsError(Object error) {
    final lower = error.toString().toLowerCase();
    return lower.contains('failed host lookup') ||
        lower.contains('no such host is known') ||
        lower.contains('errno = 11001') ||
        lower.contains('name or service not known') ||
        lower.contains('nodename nor servname') ||
        lower.contains('unknown host') ||
        lower.contains('could not resolve host') ||
        lower.contains('could not translate host name');
  }

  /// Converts technical Dart/network exceptions into calm, plain-English copy.
  static String friendlyErrorMessage(Object error) {
    final raw = error.toString().replaceFirst('Exception: ', '').trim();
    final lower = raw.toLowerCase();

    if (isDnsError(error)) {
      return 'Could not reach the SkulEdu server due to a network DNS issue. Check your internet connection or try switching between Wi-Fi and mobile data.';
    }
    if (lower.contains('timeoutexception') || lower.contains('timed out')) {
      return 'The server is taking too long to respond (it may be waking up). Wait 15 seconds and try again.';
    }
    if (lower.contains('handshakeexception') ||
        lower.contains('certificate_verify_failed')) {
      return 'Could not establish a secure connection. Check that your device date and time are correct, then try again.';
    }
    if (lower.contains('connection refused') ||
        lower.contains('connection reset') ||
        lower.contains('connection closed') ||
        lower.contains('network is unreachable') ||
        lower.contains('socketexception') ||
        lower.contains('clientexception')) {
      return 'Could not connect to the SkulEdu server. Check your internet connection and try again.';
    }
    if (lower.contains('<!doctype') ||
        lower.contains('formatexception') ||
        lower.contains('http 502') ||
        lower.contains('http 503') ||
        lower.contains('http 504')) {
      return 'The server is waking up or temporarily busy. Wait 15 seconds and try again.';
    }
    return raw;
  }

  static Future<http.Response> get(
    Uri uri, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 60),
  }) {
    return _sendWithDohFallback(
      uri: uri,
      timeout: timeout,
      execute: (client) => client.get(uri, headers: headers).timeout(timeout),
    );
  }

  static Future<http.Response> post(
    Uri uri, {
    Map<String, String>? headers,
    Object? body,
    Duration timeout = const Duration(seconds: 60),
  }) {
    return _sendWithDohFallback(
      uri: uri,
      timeout: timeout,
      execute: (client) =>
          client.post(uri, headers: headers, body: body).timeout(timeout),
    );
  }
  static Future<http.Response> put(
    Uri uri, {
    Map<String, String>? headers,
    Object? body,
    Duration timeout = const Duration(seconds: 60),
  }) {
    return _sendWithDohFallback(
      uri: uri,
      timeout: timeout,
      execute: (client) =>
          client.put(uri, headers: headers, body: body).timeout(timeout),
    );
  }
  static Future<http.Response> _sendWithDohFallback({
    required Uri uri,
    required Duration timeout,
    required Future<http.Response> Function(http.Client client) execute,
  }) async {
    final host = uri.host.trim().toLowerCase();

    // If we already know a working DoH IP for this host, use it directly first.
    final cachedIp = _getCachedIp(host);
    if (cachedIp != null) {
      try {
        return await _executeWithResolvedIp(host, cachedIp, execute);
      } catch (e) {
        _dnsCache.remove(host);
        if (!isDnsError(e)) rethrow;
      }
    }

    // Fast path: try normal OS DNS.
    final standardClient = http.Client();
    try {
      return await execute(standardClient);
    } catch (e) {
      if (!isDnsError(e) || host.isEmpty || InternetAddress.tryParse(host) != null) {
        rethrow;
      }
    } finally {
      standardClient.close();
    }

    // Fallback: resolve via DNS-over-HTTPS using literal IPs (bypasses broken ISP DNS).
    final resolvedIp = await _resolveIpv4ViaDoh(host);
    if (resolvedIp == null) {
      throw Exception(
        'Could not reach the SkulEdu server due to a network DNS issue. Check your internet connection or try switching between Wi-Fi and mobile data.',
      );
    }

    _dnsCache[host] = _CachedDnsEntry(
      resolvedIp,
      DateTime.now().add(_cacheTtl),
    );

    try {
      return await _executeWithResolvedIp(host, resolvedIp, execute);
    } catch (e) {
      _dnsCache.remove(host);
      rethrow;
    }
  }

  static String? _getCachedIp(String host) {
    final entry = _dnsCache[host];
    if (entry == null) return null;
    if (DateTime.now().isAfter(entry.expiresAt)) {
      _dnsCache.remove(host);
      return null;
    }
    return entry.ip;
  }

  static Future<http.Response> _executeWithResolvedIp(
    String targetHost,
    String resolvedIp,
    Future<http.Response> Function(http.Client client) execute,
  ) async {
    final httpClient = HttpClient();
    httpClient.connectionTimeout = const Duration(seconds: 15);
    httpClient.connectionFactory = (
      Uri requestUri,
      String? proxyHost,
      int? proxyPort,
    ) async {
      final port = requestUri.hasPort && requestUri.port > 0
          ? requestUri.port
          : (requestUri.scheme == 'https' ? 443 : 80);

      if (requestUri.host.toLowerCase() == targetHost) {
        final ip = InternetAddress(resolvedIp);
        if (requestUri.scheme == 'https') {
          var cancelled = false;
          Socket? rawSocket;
          final socketFuture = () async {
            final socket = await Socket.connect(
              ip,
              port,
              timeout: const Duration(seconds: 15),
            );
            rawSocket = socket;
            if (cancelled) {
              socket.destroy();
              throw const SocketException('Connection cancelled');
            }
            try {
              // Full TLS SNI + hostname verification against the real domain.
              return await SecureSocket.secure(socket, host: requestUri.host);
            } catch (_) {
              socket.destroy();
              rethrow;
            }
          }();
          return ConnectionTask.fromSocket(socketFuture, () {
            cancelled = true;
            rawSocket?.destroy();
          });
        }
        return Socket.startConnect(ip, port);
      }

      if (requestUri.scheme == 'https') {
        return SecureSocket.startConnect(requestUri.host, port);
      }
      return Socket.startConnect(requestUri.host, port);
    };

    final ioClient = IOClient(httpClient);
    try {
      return await execute(ioClient);
    } finally {
      ioClient.close();
    }
  }

  static Future<String?> _resolveIpv4ViaDoh(String host) async {
    final encoded = Uri.encodeQueryComponent(host);
    final providers = <Uri>[
      Uri.parse('https://8.8.8.8/resolve?name=$encoded&type=A'),
      Uri.parse('https://1.1.1.1/dns-query?name=$encoded&type=A'),
    ];

    for (final provider in providers) {
      final client = http.Client();
      try {
        final resp = await client.get(
          provider,
          headers: const {'Accept': 'application/dns-json'},
        ).timeout(const Duration(seconds: 6));

        if (resp.statusCode != 200) continue;
        final decoded = jsonDecode(resp.body);
        if (decoded is! Map) continue;
        final answers = decoded['Answer'];
        if (answers is! List) continue;

        for (final entry in answers) {
          if (entry is! Map) continue;
          if (entry['type'] != 1) continue; // IPv4 A record only
          final candidate = (entry['data'] ?? '').toString().trim();
          final parsed = InternetAddress.tryParse(candidate);
          if (parsed != null && parsed.type == InternetAddressType.IPv4) {
            return candidate;
          }
        }
      } catch (_) {
        // Try next DoH provider.
      } finally {
        client.close();
      }
    }
    return null;
  }
}