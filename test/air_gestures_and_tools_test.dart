import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:private_agent/services/air_gesture_service.dart';
import 'package:private_agent/services/code_black_service.dart';
import 'package:private_agent/services/jarvis_tools_service.dart';
import 'package:private_agent/services/network_firewall_service.dart';
import 'package:private_agent/services/settings_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.init();
    await NetworkFirewallService.instance.resetForTest();
    AirGestureService.instance.clearHistory();
    AirGestureService.instance.voiceFeedback = false;
  });

  group('AirGestureService expanded gesture suite', () {
    test('catalog exposes 10 distinct air gestures', () {
      expect(AirGestureService.catalog.length, 10);
      final ids = AirGestureService.catalog.map((g) => g.id).toSet();
      expect(ids.length, 10);
      expect(
        ids,
        containsAll([
          'wave',
          'swipe_right',
          'palm_hover',
          'double_wave',
          'triple_wave',
          'long_hover',
          'wave_hold',
          'hover_wave',
          'air_shake',
          'quad_wave',
        ]),
      );
    });

    test('triple_wave toggles flashlight, long_hover toggles mute, wave_hold/hover_wave adjust volume', () async {
      final svc = AirGestureService.instance;

      expect(await svc.processGesture('triple_wave'), 'Flashlight ON');
      expect(svc.torchOn, isTrue);
      expect(await svc.processGesture('triple_wave'), 'Flashlight OFF');
      expect(svc.torchOn, isFalse);

      expect(await svc.processGesture('long_hover'), 'Audio Muted');
      expect(svc.isMuted, isTrue);
      expect(await svc.processGesture('long_hover'), 'Audio Unmuted');
      expect(svc.isMuted, isFalse);

      expect(await svc.processGesture('wave_hold'), 'Volume Up (+15%)');
      expect(await svc.processGesture('hover_wave'), 'Volume Down (-15%)');
      expect(await svc.processGesture('air_shake'), 'Quick Briefing');
      expect(svc.gestureCount, 7);
      expect(svc.recentGestures.length, 7);
    });

    test('quad_wave arms Code Black lockout', () async {
      final svc = AirGestureService.instance;
      final black = CodeBlackService.instance;
      await black.disarm();

      expect(await svc.processGesture('quad_wave'), 'Code Black Armed');
      expect(black.isArmed, isTrue);

      await black.disarm();
      expect(black.isArmed, isFalse);
    });
  });

  group('JarvisToolsService expanded utility tools', () {
    JarvisToolsService tools() => JarvisToolsService.instance;

    test('safe math evaluator handles operators, parens, power, and percentages', () {
      expect(tools().evaluateMath('(2 + 3) * 4'), 20.0);
      expect(tools().evaluateMath('2 ^ 8'), 256.0);
      expect(tools().evaluateMath('25% of 600'), 150.0);
      expect(tools().evaluateMath('10 / 0'), isNull);
      expect(tools().evaluateMath('eval(1)'), isNull);
      expect(tools().evaluateMathSpoken('12 times 5'), contains('60'));
    });

    test('unit converter handles length, mass, temperature, data, and speed', () {
      expect(tools().convertUnits(1, 'km', 'm'), closeTo(1000.0, 1e-6));
      expect(tools().convertUnits(0, 'c', 'f'), closeTo(32.0, 1e-6));
      expect(tools().convertUnits(100, 'c', 'k'), closeTo(373.15, 1e-6));
      expect(tools().convertUnits(1, 'gb', 'mb'), closeTo(1024.0, 1e-6));
      expect(tools().convertUnits(10, 'kg', 'km'), isNull);
      expect(tools().convertUnitsSpoken('10 km to m'), contains('1000'));
    });

    test('world clock computes accurate offset times offline', () {
      final sampleUtc = DateTime.utc(2026, 12, 24, 12, 0);
      expect(tools().getWorldTime('India', utcNow: sampleUtc), contains('5:30 PM'));
      expect(tools().getWorldTime('Tokyo', utcNow: sampleUtc), contains('9:00 PM'));
      expect(tools().getWorldTime('London', utcNow: sampleUtc), contains('12:00 PM'));
    });

    test('password, UUID v4, hash, Base64, text stats, coin/dice, firewall status, and quote tools work', () {
      final t = tools();
      final pw = t.generateSecurePassword(length: 20);
      expect(pw.length, 20);
      expect(RegExp(r'[A-Z]').hasMatch(pw), isTrue);
      expect(RegExp(r'[a-z]').hasMatch(pw), isTrue);
      expect(RegExp(r'[0-9]').hasMatch(pw), isTrue);

      final uuid = t.generateUuidV4();
      expect(
        RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')
            .hasMatch(uuid),
        isTrue,
      );

      expect(t.hashText('jarvis', algorithm: 'sha256').length, 64);
      expect(t.hashText('jarvis', algorithm: 'md5').length, 32);

      final encoded = t.encodeDecodeBase64('hello jarvis');
      expect(encoded, isNotNull);
      expect(t.encodeDecodeBase64(encoded!, decode: true), 'hello jarvis');

      final stats = t.computeTextStats('hello world\nsecond line');
      expect(stats['words'], 4);
      expect(stats['lines'], 2);

      expect(t.flipCoin(), anyOf(contains('Heads'), contains('Tails')));
      expect(t.rollDice(sides: 6, count: 3), contains('Rolled 3 d6'));
      expect(t.getNetworkSecurityStatus(), contains('Outbound firewall'));
      expect(t.getRandomQuote(), isNotEmpty);
      expect(t.getAvailableToolsSummary(), contains('math calculator'));
    });
  });
}
