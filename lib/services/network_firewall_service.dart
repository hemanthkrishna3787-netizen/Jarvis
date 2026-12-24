import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'settings_service.dart';

/// Firewall filtering mode for unknown external HTTPS/WSS hosts.
enum FirewallMode {
  /// Blocks any outbound host not on the trusted/custom allowlist.
  strictAllowlist,

  /// Logs unknown HTTPS/WSS hosts without blocking them.
  /// Cleartext HTTP/WS (outside permitted loopback/LAN), dangerous schemes,
  /// and explicitly blocklisted domains are still blocked.
  monitorOnly,
}

/// Exception thrown when [NetworkFirewallService] blocks an outbound request.
class FirewallException extends http.ClientException {
  final String reason;

  FirewallException(this.reason, Uri uri)
      : super('Firewall blocked request to ${uri.host.isEmpty ? uri.toString() : uri.host}: $reason', uri);
}

/// Immutable result of inspecting an outbound URI.
class FirewallDecision {
  final bool allowed;
  final String reason;
  final String host;
  final String scheme;
  final int port;

  const FirewallDecision({
    required this.allowed,
    required this.reason,
    required this.host,
    required this.scheme,
    required this.port,
  });
}

/// Single firewall audit log entry.
class FirewallEvent {
  final DateTime timestamp;
  final String method;
  final String host;
  final String scheme;
  final int port;
  final bool allowed;
  final String reason;

  const FirewallEvent({
    required this.timestamp,
    required this.method,
    required this.host,
    required this.scheme,
    required this.port,
    required this.allowed,
    required this.reason,
  });
}

/// App-level outbound HTTPS firewall, domain filter, rate limiter, and audit logger.
///
/// Paired with Android's `network_security_config.xml`, this ensures JARVIS
/// enforces HTTPS/WSS, validates TLS certificates strictly, rejects untrusted
/// redirects and unapproved hosts, and prevents burst request flooding.
class NetworkFirewallService extends ChangeNotifier {
  NetworkFirewallService._();
  static final NetworkFirewallService instance = NetworkFirewallService._();

  static const _enabledKey = 'fw_enabled';
  static const _modeKey = 'fw_mode';
  static const _allowLoopbackHttpKey = 'fw_allow_loopback_http';
  static const _allowLanHttpKey = 'fw_allow_lan_http';
  static const _rateLimitEnabledKey = 'fw_rate_limit_enabled';
  static const _maxRpmKey = 'fw_max_rpm';
  static const _customAllowKey = 'fw_custom_allowlist';
  static const _customBlockKey = 'fw_custom_blocklist';

  static const int _maxEvents = 100;
  static const int _rateWindowSeconds = 60;

  /// Curated allowlist covering JARVIS's built-in HTTPS/WSS services.
  static const List<String> defaultTrustedDomains = [
    // AI Providers
    'api.deepseek.com',
    'api.openai.com',
    'generativelanguage.googleapis.com',
    'openrouter.ai',
    'integrate.api.nvidia.com',
    // Telegram Remote Bridge
    'api.telegram.org',
    // Studio Neural Voice (Edge-TTS over WSS)
    'speech.platform.bing.com',
    // News, Search & Weather
    'news.google.com',
    'www.bing.com',
    'en.wikipedia.org',
    'api.duckduckgo.com',
    'wttr.in',
    // Finance, Music, Airspace Radar & Commute
    'api.coingecko.com',
    'itunes.apple.com',
    'opensky-network.org',
    'api.wheretheiss.at',
    'router.project-osrm.org',
    'nominatim.openstreetmap.org',
    'www.youtube.com',
  ];

  bool _enabled = true;
  FirewallMode _mode = FirewallMode.strictAllowlist;
  bool _allowLoopbackHttp = true;
  bool _allowLanHttp = false;
  bool _rateLimitEnabled = true;
  int _maxRequestsPerMinute = 60;
  final List<String> _customAllowlist = [];
  final List<String> _customBlocklist = [];
  final ListQueue<FirewallEvent> _events = ListQueue<FirewallEvent>();
  final Map<String, ListQueue<DateTime>> _requestBuckets = {};

  int _allowedCount = 0;
  int _blockedCount = 0;
  String? _lastBlockedReason;
  bool _initialized = false;

  late final http.Client client = FirewallHttpClient();

  bool get enabled => _enabled;
  FirewallMode get mode => _mode;
  bool get allowLoopbackHttp => _allowLoopbackHttp;
  bool get allowLanHttp => _allowLanHttp;
  bool get rateLimitEnabled => _rateLimitEnabled;
  int get maxRequestsPerMinute => _maxRequestsPerMinute;
  List<String> get customAllowlist => List.unmodifiable(_customAllowlist);
  List<String> get customBlocklist => List.unmodifiable(_customBlocklist);
  List<FirewallEvent> get events => List.unmodifiable(_events);
  int get allowedCount => _allowedCount;
  int get blockedCount => _blockedCount;
  String? get lastBlockedReason => _lastBlockedReason;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    final prefs = await SharedPreferences.getInstance();
    _enabled = prefs.getBool(_enabledKey) ?? true;
    final rawMode = prefs.getString(_modeKey) ?? FirewallMode.strictAllowlist.name;
    _mode = FirewallMode.values.firstWhere(
      (m) => m.name == rawMode,
      orElse: () => FirewallMode.strictAllowlist,
    );
    _allowLoopbackHttp = prefs.getBool(_allowLoopbackHttpKey) ?? true;
    _allowLanHttp = prefs.getBool(_allowLanHttpKey) ?? false;
    _rateLimitEnabled = prefs.getBool(_rateLimitEnabledKey) ?? true;
    _maxRequestsPerMinute = (prefs.getInt(_maxRpmKey) ?? 60).clamp(5, 600);
    _customAllowlist
      ..clear()
      ..addAll(prefs.getStringList(_customAllowKey) ?? const []);
    _customBlocklist
      ..clear()
      ..addAll(prefs.getStringList(_customBlockKey) ?? const []);
    notifyListeners();
  }

  /// Resets in-memory counters, rate buckets, and optionally reloads settings.
  /// Intended for unit tests.
  @visibleForTesting
  Future<void> resetForTest() async {
    _initialized = false;
    _allowedCount = 0;
    _blockedCount = 0;
    _lastBlockedReason = null;
    _events.clear();
    _requestBuckets.clear();
    _customAllowlist.clear();
    _customBlocklist.clear();
    _enabled = true;
    _mode = FirewallMode.strictAllowlist;
    _allowLoopbackHttp = true;
    _allowLanHttp = false;
    _rateLimitEnabled = true;
    _maxRequestsPerMinute = 60;
    await init();
  }

  // ------------------------------------------------------------------
  // Configuration setters
  // ------------------------------------------------------------------

  Future<void> setEnabled(bool value) async {
    _enabled = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, value);
    notifyListeners();
  }

  Future<void> setMode(FirewallMode value) async {
    _mode = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_modeKey, value.name);
    notifyListeners();
  }

  Future<void> setAllowLoopbackHttp(bool value) async {
    _allowLoopbackHttp = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_allowLoopbackHttpKey, value);
    notifyListeners();
  }

  Future<void> setAllowLanHttp(bool value) async {
    _allowLanHttp = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_allowLanHttpKey, value);
    notifyListeners();
  }

  Future<void> setRateLimitEnabled(bool value) async {
    _rateLimitEnabled = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_rateLimitEnabledKey, value);
    notifyListeners();
  }

  Future<void> setMaxRequestsPerMinute(int value) async {
    _maxRequestsPerMinute = value.clamp(5, 600);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_maxRpmKey, _maxRequestsPerMinute);
    notifyListeners();
  }

  Future<bool> addAllowedDomain(String raw) async {
    final domain = normalizeDomain(raw);
    if (domain.isEmpty || _customAllowlist.contains(domain)) return false;
    _customAllowlist.add(domain);
    _customBlocklist.remove(domain);
    await _persistLists();
    notifyListeners();
    return true;
  }

  Future<void> removeAllowedDomain(String domain) async {
    if (_customAllowlist.remove(normalizeDomain(domain))) {
      await _persistLists();
      notifyListeners();
    }
  }

  Future<bool> addBlockedDomain(String raw) async {
    final domain = normalizeDomain(raw);
    if (domain.isEmpty || _customBlocklist.contains(domain)) return false;
    _customBlocklist.add(domain);
    _customAllowlist.remove(domain);
    await _persistLists();
    notifyListeners();
    return true;
  }

  Future<void> removeBlockedDomain(String domain) async {
    if (_customBlocklist.remove(normalizeDomain(domain))) {
      await _persistLists();
      notifyListeners();
    }
  }

  Future<void> _persistLists() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_customAllowKey, _customAllowlist);
    await prefs.setStringList(_customBlockKey, _customBlocklist);
  }

  void clearEvents() {
    _events.clear();
    notifyListeners();
  }

  void resetStats() {
    _allowedCount = 0;
    _blockedCount = 0;
    _lastBlockedReason = null;
    _requestBuckets.clear();
    notifyListeners();
  }

  // ------------------------------------------------------------------
  // URI inspection & rule evaluation
  // ------------------------------------------------------------------

  /// Evaluates [uri] against HTTPS, blocklist, allowlist, port, and rate rules.
  FirewallDecision inspectUri(
    Uri uri, {
    String method = 'GET',
    bool record = true,
    bool applyRateLimit = true,
    DateTime? now,
  }) {
    final scheme = uri.scheme.toLowerCase();
    final host = normalizeDomain(uri.host);
    final port = _effectivePort(uri, scheme);
    final ts = now ?? DateTime.now();

    FirewallDecision finish(bool allowed, String reason) {
      final decision = FirewallDecision(
        allowed: allowed,
        reason: reason,
        host: host.isEmpty ? uri.toString() : host,
        scheme: scheme,
        port: port,
      );
      if (record) {
        _recordEvent(
          FirewallEvent(
            timestamp: ts,
            method: method.toUpperCase(),
            host: decision.host,
            scheme: scheme,
            port: port,
            allowed: allowed,
            reason: reason,
          ),
        );
      }
      return decision;
    }

    // 1. Always forbid non-HTTP(S)/WS(S) schemes (e.g. file://, ftp://, data:).
    if (scheme != 'https' && scheme != 'wss' && scheme != 'http' && scheme != 'ws') {
      return finish(false, 'Unsupported or dangerous scheme "$scheme"');
    }

    if (host.isEmpty) {
      return finish(false, 'Missing target host');
    }

    final isLoopback = isLoopbackHost(host);
    final isLan = isPrivateLanHost(host);

    // 2. Always enforce explicit user blocklist.
    if (_matchesAnyDomain(host, _customBlocklist)) {
      return finish(false, 'Host is on custom blocklist');
    }

    // 3. Enforce HTTPS/WSS (cleartext permitted only for loopback/LAN if enabled).
    final isEncrypted = scheme == 'https' || scheme == 'wss';
    if (!isEncrypted) {
      if (isLoopback && _allowLoopbackHttp) {
        // Allowed for local on-device Ollama.
      } else if (isLan && _allowLanHttp) {
        // Allowed explicitly by user for local LAN services.
      } else {
        return finish(false, 'Cleartext ${scheme.toUpperCase()} blocked — HTTPS/WSS required');
      }
    }

    // If master firewall toggle is off, stop after basic scheme/blocklist/HTTPS rules.
    if (!_enabled) {
      return finish(true, 'Firewall bypassed (HTTPS/blocklist only)');
    }

    // 4. Rate limit per host.
    if (applyRateLimit && _rateLimitEnabled && !_consumeRateToken(host, ts)) {
      return finish(false, 'Rate limit exceeded ($_maxRequestsPerMinute req/min)');
    }

    // Collect dynamically trusted user-configured endpoints (AI base URL, Home Assistant).
    final dynamicAllowed = _dynamicTrustedHosts();

    // 5. Port validation (allow 443, Ollama 11434 on loopback, HA 8123 on LAN, and user-configured ports).
    if (!_isPortAllowed(port, scheme, host, isLoopback, isLan, dynamicAllowed.ports)) {
      return finish(false, 'Blocked non-standard outbound port $port');
    }

    // 6. Strict allowlist enforcement for external hosts.
    if (_mode == FirewallMode.strictAllowlist) {
      final isExplicitlyAllowed = _matchesAnyDomain(host, _customAllowlist) ||
          dynamicAllowed.hosts.contains(host);
      final isDefaultTrusted = _matchesAnyDomain(host, defaultTrustedDomains);

      if (isLoopback && _allowLoopbackHttp) {
        return finish(true, 'Allowed local loopback');
      }
      if (isLan && _allowLanHttp && isExplicitlyAllowed) {
        return finish(true, 'Allowed configured LAN host');
      }
      if (isIpLiteral(host) && !isExplicitlyAllowed) {
        return finish(false, 'Raw IP literal blocked in strict mode');
      }
      if (!isDefaultTrusted && !isExplicitlyAllowed) {
        return finish(false, 'Host not in trusted allowlist');
      }
      return finish(true, isDefaultTrusted ? 'Trusted allowlist' : 'Custom allowlist');
    }

    // Monitor-only mode: still enforces HTTPS, blocklist, and rate limits above.
    final isKnown = _matchesAnyDomain(host, defaultTrustedDomains) ||
        _matchesAnyDomain(host, _customAllowlist) ||
        dynamicAllowed.hosts.contains(host);
    return finish(true, isKnown ? 'Allowed (verified host)' : 'Monitor mode: unknown HTTPS host');
  }

  /// Inspects [uri] and throws [FirewallException] if blocked.
  void enforceUri(Uri uri, {String method = 'GET'}) {
    final decision = inspectUri(uri, method: method);
    if (!decision.allowed) {
      throw FirewallException(decision.reason, uri);
    }
  }

  /// Logs a rejected TLS certificate event from [JarvisHttpOverrides].
  void recordTlsRejection(String host, int port) {
    final normalized = normalizeDomain(host);
    _recordEvent(
      FirewallEvent(
        timestamp: DateTime.now(),
        method: 'TLS',
        host: normalized.isEmpty ? host : normalized,
        scheme: 'https',
        port: port,
        allowed: false,
        reason: 'Untrusted TLS certificate rejected',
      ),
    );
  }

  void _recordEvent(FirewallEvent event) {
    if (event.allowed) {
      _allowedCount++;
    } else {
      _blockedCount++;
      _lastBlockedReason = '${event.host}: ${event.reason}';
    }
    _events.addFirst(event);
    while (_events.length > _maxEvents) {
      _events.removeLast();
    }
    notifyListeners();
  }

  bool _consumeRateToken(String host, DateTime now) {
    final bucket = _requestBuckets.putIfAbsent(host, () => ListQueue<DateTime>());
    final cutoff = now.subtract(const Duration(seconds: _rateWindowSeconds));
    while (bucket.isNotEmpty && bucket.first.isBefore(cutoff)) {
      bucket.removeFirst();
    }
    if (bucket.length >= _maxRequestsPerMinute) {
      return false;
    }
    bucket.addLast(now);
    return true;
  }

  ({Set<String> hosts, Set<int> ports}) _dynamicTrustedHosts() {
    final hosts = <String>{};
    final ports = <int>{};
    final settings = SettingsService.instance;
    if (!settings.isReady) return (hosts: hosts, ports: ports);

    for (final raw in [settings.baseUrl, settings.homeAssistantUrl]) {
      final parsed = Uri.tryParse(raw.trim());
      if (parsed == null) continue;
      final h = normalizeDomain(parsed.host);
      if (h.isEmpty) continue;
      hosts.add(h);
      if (parsed.hasPort && parsed.port > 0) {
        ports.add(parsed.port);
      }
    }
    return (hosts: hosts, ports: ports);
  }

  bool _isPortAllowed(
    int port,
    String scheme,
    String host,
    bool isLoopback,
    bool isLan,
    Set<int> dynamicPorts,
  ) {
    if (port == 443) return true;
    if (port == 80 && ((isLoopback && _allowLoopbackHttp) || (isLan && _allowLanHttp))) {
      return true;
    }
    if (isLoopback && port == 11434) return true;
    if (isLan && port == 8123) return true;
    if (dynamicPorts.contains(port)) return true;
    if (_matchesAnyDomain(host, _customAllowlist)) return true;
    return false;
  }

  static int _effectivePort(Uri uri, String scheme) {
    if (uri.hasPort && uri.port > 0) return uri.port;
    if (scheme == 'https' || scheme == 'wss') return 443;
    if (scheme == 'http' || scheme == 'ws') return 80;
    return 0;
  }

  static String normalizeDomain(String raw) {
    var value = raw.trim().toLowerCase();
    if (value.isEmpty) return '';
    // Strip accidental scheme/path if the user pasted a full URL.
    if (value.contains('://')) {
      final parsed = Uri.tryParse(value);
      value = parsed?.host.toLowerCase() ?? value;
    } else if (value.contains('/')) {
      value = value.split('/').first;
    }
    if (value.startsWith('[') && value.endsWith(']')) {
      value = value.substring(1, value.length - 1);
    }
    // Strip port suffix for IPv4/hostnames (not bare IPv6 literals).
    final colonCount = ':'.allMatches(value).length;
    if (colonCount == 1 && !value.startsWith('[')) {
      value = value.split(':').first;
    }
    while (value.endsWith('.')) {
      value = value.substring(0, value.length - 1);
    }
    return value.trim();
  }

  static bool _matchesAnyDomain(String host, Iterable<String> rules) {
    for (final rawRule in rules) {
      final rule = normalizeDomain(rawRule);
      if (rule.isEmpty) continue;
      if (host == rule || host.endsWith('.$rule')) return true;
    }
    return false;
  }

  static bool isLoopbackHost(String host) {
    final h = normalizeDomain(host);
    return h == 'localhost' || h == '127.0.0.1' || h == '::1';
  }

  static bool isPrivateLanHost(String host) {
    final h = normalizeDomain(host);
    if (h.endsWith('.local')) return true;
    final addr = InternetAddress.tryParse(h);
    if (addr == null) return false;
    if (addr.isLoopback) return true;
    if (addr.type == InternetAddressType.IPv4) {
      final bytes = addr.rawAddress;
      if (bytes[0] == 10) return true;
      if (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31) return true;
      if (bytes[0] == 192 && bytes[1] == 168) return true;
      if (bytes[0] == 169 && bytes[1] == 254) return true;
    }
    if (addr.type == InternetAddressType.IPv6) {
      final b0 = addr.rawAddress[0];
      if ((b0 & 0xfe) == 0xfc) return true; // fc00::/7 unique local
      if (b0 == 0xfe && (addr.rawAddress[1] & 0xc0) == 0x80) return true; // fe80::/10
    }
    return false;
  }

  static bool isIpLiteral(String host) {
    return InternetAddress.tryParse(normalizeDomain(host)) != null;
  }
}

/// Drop-in [http.Client] wrapper that enforces [NetworkFirewallService] on every
/// request and redirect hop (stripping auth/cookie headers on cross-origin redirects).
class FirewallHttpClient extends http.BaseClient {
  final http.Client _inner;
  final NetworkFirewallService _firewall;
  static const int _maxRedirects = 5;

  FirewallHttpClient({
    http.Client? inner,
    NetworkFirewallService? firewall,
  })  : _inner = inner ?? http.Client(),
        _firewall = firewall ?? NetworkFirewallService.instance;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    _firewall.enforceUri(request.url, method: request.method);
    request.followRedirects = false;

    final response = await _inner.send(request);
    return _followSafeRedirects(request, response, 0);
  }

  Future<http.StreamedResponse> _followSafeRedirects(
    http.BaseRequest original,
    http.StreamedResponse response,
    int hop,
  ) async {
    final code = response.statusCode;
    final isRedirect = code == 301 || code == 302 || code == 303 || code == 307 || code == 308;
    if (!isRedirect) return response;

    final location = response.headers['location'];
    if (location == null || location.isEmpty) return response;
    if (hop >= _maxRedirects) {
      await response.stream.drain<void>();
      throw FirewallException('Too many redirects (>$_maxRedirects)', original.url);
    }

    final nextUri = original.url.resolve(location);
    await response.stream.drain<void>();

    // Inspect redirect target BEFORE connecting so redirects cannot bypass HTTPS/allowlist.
    _firewall.enforceUri(nextUri, method: 'REDIRECT');

    final isCrossOrigin = nextUri.scheme != original.url.scheme ||
        nextUri.host.toLowerCase() != original.url.host.toLowerCase() ||
        nextUri.port != original.url.port;

    final nextMethod = (code == 307 || code == 308) ? original.method : 'GET';
    if (nextMethod != 'GET' && nextMethod != 'HEAD') {
      // Do not replay potentially non-rewindable request streams across redirects.
      throw FirewallException('Blocked unsafe $code redirect for $nextMethod', nextUri);
    }

    final nextReq = http.Request(nextMethod, nextUri)..followRedirects = false;
    original.headers.forEach((k, v) {
      final lower = k.toLowerCase();
      if (lower == 'host' || lower == 'content-length' || lower == 'content-type') return;
      if (isCrossOrigin && (lower == 'authorization' || lower == 'cookie')) return;
      nextReq.headers[k] = v;
    });

    final nextResp = await _inner.send(nextReq);
    return _followSafeRedirects(nextReq, nextResp, hop + 1);
  }

  @override
  void close() {
    _inner.close();
  }
}

/// Global [HttpOverrides] ensuring untrusted/expired/self-signed TLS certificates
/// are always rejected and logged in [NetworkFirewallService].
class JarvisHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.badCertificateCallback = (X509Certificate cert, String host, int port) {
      NetworkFirewallService.instance.recordTlsRejection(host, port);
      return false;
    };
    return client;
  }
}
