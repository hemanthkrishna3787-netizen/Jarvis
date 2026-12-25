import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:private_agent/services/floating_copilot_service.dart';
import 'package:private_agent/services/permission_manager_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const overlayChannel = MethodChannel('x-slayer/overlay_channel');
  const accessibilityChannel = MethodChannel('com.privateagent/accessibility');
  const permissionChannel =
      MethodChannel('flutter.baseflow.com/permissions/methods');

  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(overlayChannel, null);
    messenger.setMockMethodCallHandler(accessibilityChannel, null);
    messenger.setMockMethodCallHandler(permissionChannel, null);
  });

  group('FloatingCopilotService overlay hardening', () {
    test('returns false and records lastError when overlay plugin throws',
        () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(overlayChannel, (call) async {
        if (call.method == 'checkPermission') return true;
        if (call.method == 'isOverlayActive') return false;
        if (call.method == 'showOverlay') {
          throw PlatformException(code: 'OVERLAY_ERROR', message: 'boom');
        }
        return null;
      });

      final service = FloatingCopilotService.instance;
      final ok = await service.activateOverlay();

      expect(ok, isFalse);
      expect(service.isActive, isFalse);
      expect(service.lastError, contains('boom'));
    });

    test('re-checks permission after prompt and refuses launch if still denied',
        () async {
      final calls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(overlayChannel, (call) async {
        calls.add(call.method);
        if (call.method == 'checkPermission') return false;
        if (call.method == 'requestPermission') return false;
        return null;
      });

      final service = FloatingCopilotService.instance;
      final ok = await service.activateOverlay();

      expect(ok, isFalse);
      expect(service.isActive, isFalse);
      expect(service.lastError, contains('Floating Overlay (Appear on Top)'));
      expect(calls, equals(['checkPermission', 'requestPermission', 'checkPermission']));
      expect(calls, isNot(contains('showOverlay')));
    });

    test('skips showOverlay when overlay is already active', () async {
      final calls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(overlayChannel, (call) async {
        calls.add(call.method);
        if (call.method == 'checkPermission') return true;
        if (call.method == 'isOverlayActive') return true;
        return null;
      });

      final service = FloatingCopilotService.instance;
      final ok = await service.activateOverlay();

      expect(ok, isTrue);
      expect(service.isActive, isTrue);
      expect(service.lastError, isNull);
      expect(calls, equals(['checkPermission', 'isOverlayActive']));
    });
  });

  group('PermissionManagerService overlay and branding fixes', () {
    test('labels overlay consistently and uses JARVIS branding', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(permissionChannel, (call) async => 0);
      messenger.setMockMethodCallHandler(overlayChannel, (call) async {
        if (call.method == 'checkPermission') return true;
        return false;
      });
      messenger.setMockMethodCallHandler(accessibilityChannel, (call) async {
        if (call.method == 'isServiceEnabled') return true;
        if (call.method == 'isNotificationListenerEnabled') return false;
        return false;
      });

      await PermissionManagerService.instance.refresh();
      final perms = PermissionManagerService.instance.permissions;
      final overlay =
          perms.firstWhere((p) => p.type == AppPermissionType.overlay);
      final accessibility =
          perms.firstWhere((p) => p.type == AppPermissionType.accessibility);

      expect(overlay.title, 'Floating Overlay (Appear on Top)');
      expect(overlay.isGranted, isTrue);
      expect(accessibility.description, contains('JARVIS'));
      expect(accessibility.description, isNot(contains('PrivateAgent')));
    });

    test('does not double-open overlay settings when native intent succeeds',
        () async {
      final overlayCalls = <String>[];
      final accessibilityCalls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(permissionChannel, (call) async => 0);
      messenger.setMockMethodCallHandler(overlayChannel, (call) async {
        overlayCalls.add(call.method);
        if (call.method == 'checkPermission') return false;
        return true;
      });
      messenger.setMockMethodCallHandler(accessibilityChannel, (call) async {
        accessibilityCalls.add(call.method);
        if (call.method == 'openOverlaySettings') return true;
        return false;
      });

      final granted = await PermissionManagerService.instance
          .requestPermission(AppPermissionType.overlay);

      expect(granted, isFalse);
      expect(accessibilityCalls, contains('openOverlaySettings'));
      expect(overlayCalls, isNot(contains('requestPermission')));
    });

    test('falls back to plugin requestPermission when native intent fails',
        () async {
      final overlayCalls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(permissionChannel, (call) async => 0);
      messenger.setMockMethodCallHandler(overlayChannel, (call) async {
        overlayCalls.add(call.method);
        if (call.method == 'checkPermission') return true;
        if (call.method == 'requestPermission') return true;
        return false;
      });
      messenger.setMockMethodCallHandler(accessibilityChannel, (call) async {
        if (call.method == 'openOverlaySettings') {
          throw PlatformException(code: 'SETTINGS_UNAVAILABLE');
        }
        return false;
      });

      final granted = await PermissionManagerService.instance
          .requestPermission(AppPermissionType.overlay);

      expect(granted, isTrue);
      expect(overlayCalls, contains('requestPermission'));
    });
  });
}
