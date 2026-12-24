import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:private_agent/services/network_firewall_service.dart';
import 'package:private_agent/services/settings_service.dart';

void main() {
  late NetworkFirewallService fw;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.init();
    fw = NetworkFirewallService.instance;
    await fw.resetForTest();
  });

  group('NetworkFirewallService HTTPS & scheme rules', () {
    test('blocks cleartext HTTP and WS on external hosts', () {
      final httpDecision = fw.inspectUri(Uri.parse('http://api.openai.com/v1/models'));
      expect(httpDecision.allowed, isFalse);
      expect(httpDecision.reason, contains('Cleartext HTTP'));

      final wsDecision = fw.inspectUri(Uri.parse('ws://speech.platform.bing.com/test'));
      expect(wsDecision.allowed, isFalse);
      expect(wsDecision.reason, contains('Cleartext WS'));
    });

    test('blocks dangerous schemes like file:// and ftp://', () {
      expect(fw.inspectUri(Uri.parse('file:///etc/passwd')).allowed, isFalse);
      expect(fw.inspectUri(Uri.parse('ftp://example.com/file')).allowed, isFalse);
    });

    test('permits loopback HTTP for local Ollama only when enabled', () async {
      final ollama = Uri.parse('http://127.0.0.1:11434/v1/chat/completions');
      expect(fw.inspectUri(ollama).allowed, isTrue);

      await fw.setAllowLoopbackHttp(false);
      expect(fw.inspectUri(ollama).allowed, isFalse);
    });

    test('blocks private LAN HTTP by default', () {
      final ha = Uri.parse('http://192.168.1.50:8123/api/');
      expect(fw.inspectUri(ha).allowed, isFalse);
    });
  });

  group('Allowlist, blocklist, IP literal, and mode rules', () {
    test('allows trusted HTTPS hosts and subdomains, blocks unknown hosts', () {
      expect(fw.inspectUri(Uri.parse('https://api.openai.com/v1/chat/completions')).allowed, isTrue);
      expect(fw.inspectUri(Uri.parse('https://api.wheretheiss.at/v1/satellites/25544')).allowed, isTrue);
      expect(fw.inspectUri(Uri.parse('https://sub.en.wikipedia.org/wiki/Test')).allowed, isTrue);
      expect(fw.inspectUri(Uri.parse('https://other.wikipedia.org/wiki/Test')).allowed, isFalse);

      final unknown = fw.inspectUri(Uri.parse('https://evil-exfil.example/collect'));
      expect(unknown.allowed, isFalse);
      expect(unknown.reason, contains('allowlist'));
    });

    test('blocks raw public IP literals in strict mode', () {
      final decision = fw.inspectUri(Uri.parse('https://1.2.3.4/payload'));
      expect(decision.allowed, isFalse);
      expect(decision.reason, contains('IP literal'));
    });

    test('custom allowlist and blocklist normalize URLs and blocklist wins', () async {
      expect(await fw.addAllowedDomain('https://custom.example.org:443/path'), isTrue);
      expect(fw.customAllowlist, contains('custom.example.org'));
      expect(fw.inspectUri(Uri.parse('https://custom.example.org/data')).allowed, isTrue);

      expect(await fw.addBlockedDomain('custom.example.org'), isTrue);
      expect(fw.customAllowlist, isNot(contains('custom.example.org')));
      expect(fw.inspectUri(Uri.parse('https://custom.example.org/data')).allowed, isFalse);
    });

    test('monitor mode allows unknown HTTPS hosts but blocks cleartext and blocklist', () async {
      await fw.setMode(FirewallMode.monitorOnly);
      await fw.addBlockedDomain('blocked.example.com');

      expect(fw.inspectUri(Uri.parse('https://new-site.example.com/ok')).allowed, isTrue);
      expect(fw.inspectUri(Uri.parse('http://new-site.example.com/bad')).allowed, isFalse);
      expect(fw.inspectUri(Uri.parse('https://blocked.example.com/bad')).allowed, isFalse);
    });

    test('blocks non-standard outbound ports on unconfigured hosts', () {
      final decision = fw.inspectUri(Uri.parse('https://api.openai.com:9443/v1'));
      expect(decision.allowed, isFalse);
      expect(decision.reason, contains('port 9443'));
    });
  });

  group('Rate limiter and audit log', () {
    test('enforces per-host sliding-window rate limit', () async {
      await fw.setMaxRequestsPerMinute(5);
      final base = DateTime.utc(2026, 12, 24, 12, 0, 0);
      final uri = Uri.parse('https://api.openai.com/v1/models');

      for (var i = 0; i < 5; i++) {
        expect(fw.inspectUri(uri, now: base.add(Duration(seconds: i))).allowed, isTrue);
      }
      final throttled = fw.inspectUri(uri, now: base.add(const Duration(seconds: 6)));
      expect(throttled.allowed, isFalse);
      expect(throttled.reason, contains('Rate limit'));

      // Window rolls forward cleanly after 60 seconds.
      expect(fw.inspectUri(uri, now: base.add(const Duration(seconds: 61))).allowed, isTrue);
    });
  });

  group('FirewallHttpClient redirect protection', () {
    test('blocks 302 redirect downgrade to cleartext HTTP', () async {
      final mock = MockClient((req) async {
        return http.Response(
          '',
          302,
          headers: {'location': 'http://api.openai.com/insecure'},
        );
      });
      final client = FirewallHttpClient(inner: mock, firewall: fw);

      await expectLater(
        client.get(Uri.parse('https://api.openai.com/start')),
        throwsA(isA<FirewallException>()),
      );
    });

    test('strips Authorization and Cookie headers on cross-origin redirect', () async {
      Map<String, String>? secondHeaders;
      final mock = MockClient((req) async {
        if (req.url.host == 'api.openai.com') {
          return http.Response(
            '',
            302,
            headers: {'location': 'https://en.wikipedia.org/wiki/Redirected'},
          );
        }
        secondHeaders = Map<String, String>.from(req.headers);
        return http.Response('ok', 200);
      });
      final client = FirewallHttpClient(inner: mock, firewall: fw);

      final res = await client.get(
        Uri.parse('https://api.openai.com/start'),
        headers: {
          'Authorization': 'Bearer secret-token',
          'Cookie': 'session=abc',
          'User-Agent': 'JARVIS',
        },
      );
      expect(res.statusCode, 200);
      expect(secondHeaders, isNotNull);
      expect(secondHeaders!.keys.map((k) => k.toLowerCase()), isNot(contains('authorization')));
      expect(secondHeaders!.keys.map((k) => k.toLowerCase()), isNot(contains('cookie')));
      expect(secondHeaders!['User-Agent'], 'JARVIS');
    });
  });
}
