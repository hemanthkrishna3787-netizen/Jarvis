import 'dart:async';
import 'dart:collection';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'code_black_service.dart';
import 'edge_tts_service.dart';
import 'jarvis_tools_service.dart';
import 'system_control_service.dart';

/// Metadata for a single zero-touch air gesture entry displayed in the HUD.
class AirGestureDefinition {
  final String id;
  final String label;
  final String action;
  final String simLabel;

  const AirGestureDefinition({
    required this.id,
    required this.label,
    required this.action,
    required this.simLabel,
  });
}

/// 🖐️ Iron Man Zero-Touch Air Gestures Service
///
/// Enables touch-free phone control using the device's optical proximity
/// and accelerometer sensors. Supports single/double/triple/quad waves,
/// palm hovers, long hovers, wave+hold/hover+wave combos, and wrist shakes.
class AirGestureService extends ChangeNotifier {
  AirGestureService._();

  static final AirGestureService instance = AirGestureService._();
  static const MethodChannel _channel = MethodChannel('com.privateagent/accessibility');

  static const List<AirGestureDefinition> catalog = [
    AirGestureDefinition(
      id: 'wave',
      label: '👋 Quick Wave / Swipe Left',
      action: 'Next Media Track',
      simLabel: 'Wave',
    ),
    AirGestureDefinition(
      id: 'swipe_right',
      label: '👉 Swipe Right',
      action: 'Previous Media Track',
      simLabel: 'Swipe R',
    ),
    AirGestureDefinition(
      id: 'palm_hover',
      label: '✋ Palm Hover (1-3.5s)',
      action: 'Play / Pause Music',
      simLabel: 'Hover',
    ),
    AirGestureDefinition(
      id: 'double_wave',
      label: '✌️ Double Wave',
      action: 'Capture Screenshot',
      simLabel: '2× Wave',
    ),
    AirGestureDefinition(
      id: 'triple_wave',
      label: '🤟 Triple Wave',
      action: 'Toggle Flashlight',
      simLabel: '3× Wave',
    ),
    AirGestureDefinition(
      id: 'long_hover',
      label: '🛑 Long Hover (3.5-7s)',
      action: 'Toggle Mute / Silence',
      simLabel: 'Long Hold',
    ),
    AirGestureDefinition(
      id: 'wave_hold',
      label: '🔊 Wave + Hold',
      action: 'Volume Up (+15%)',
      simLabel: 'Vol +',
    ),
    AirGestureDefinition(
      id: 'hover_wave',
      label: '🔉 Hover + Wave',
      action: 'Volume Down (-15%)',
      simLabel: 'Vol -',
    ),
    AirGestureDefinition(
      id: 'air_shake',
      label: '📲 Air Shake Flick',
      action: 'Battery & Time Briefing',
      simLabel: 'Shake',
    ),
    AirGestureDefinition(
      id: 'quad_wave',
      label: '🛡️ Quad Wave (4×)',
      action: 'Arm Code Black Lockout',
      simLabel: '4× Lock',
    ),
  ];

  static const int _maxHistory = 10;

  bool _isEnabled = false;
  bool _torchOn = false;
  bool _isMuted = false;
  String _lastGesture = 'none';
  DateTime? _lastGestureTime;
  int _gestureCount = 0;
  String _statusMessage = 'Air Gestures offline';
  bool _voiceFeedback = true;
  final ListQueue<String> _recentGestures = ListQueue<String>();

  final ValueNotifier<String?> activeGestureBanner = ValueNotifier<String?>(null);
  Timer? _bannerTimer;

  bool get isEnabled => _isEnabled;
  bool get torchOn => _torchOn;
  bool get isMuted => _isMuted;
  String get lastGesture => _lastGesture;
  DateTime? get lastGestureTime => _lastGestureTime;
  int get gestureCount => _gestureCount;
  String get statusMessage => _statusMessage;
  bool get voiceFeedback => _voiceFeedback;
  List<String> get recentGestures => List.unmodifiable(_recentGestures);

  set voiceFeedback(bool val) {
    _voiceFeedback = val;
    notifyListeners();
  }

  /// Handles native air gesture call dispatched by [NativeBridgeService].
  Future<void> handleNativeCall(MethodCall call) async {
    if (call.method == 'onAirGesture') {
      final args = call.arguments;
      if (args is Map) {
        final gesture = (args['gesture'] ?? 'wave').toString();
        final duration = (args['durationMs'] as num?)?.toInt() ?? 100;
        await processGesture(gesture, durationMs: duration);
      }
    }
  }

  /// Toggles Air Gestures active state.
  Future<bool> toggleAirGestures() async {
    if (_isEnabled) {
      return stop();
    } else {
      return start();
    }
  }

  /// Arms optical proximity and accelerometer sensors for mid-air gestures.
  Future<bool> start() async {
    try {
      final res = await _channel.invokeMethod<bool>('startAirGestures');
      _isEnabled = res ?? true;
      _statusMessage = _isEnabled
          ? 'Proximity & motion matrix active (${catalog.length} gestures).'
          : 'Proximity sensor unavailable. Simulated gestures ready.';
      notifyListeners();
      if (_voiceFeedback) {
        unawaited(EdgeTtsService.instance.speak(
          'Zero-touch air gestures engaged, sir. All ${catalog.length} gestures standing by.',
        ));
      }
      return _isEnabled;
    } catch (_) {
      _isEnabled = true; // allow software simulation
      _statusMessage = 'Air Gestures active in software mode.';
      notifyListeners();
      return true;
    }
  }

  /// Disarms air gesture sensors.
  Future<bool> stop() async {
    try {
      await _channel.invokeMethod<bool>('stopAirGestures');
    } catch (_) {}
    _isEnabled = false;
    _statusMessage = 'Air Gestures offline';
    notifyListeners();
    if (_voiceFeedback) {
      unawaited(EdgeTtsService.instance.speak(
        'Air gesture sensors disengaged, sir.',
      ));
    }
    return false;
  }

  /// Processes an incoming gesture (native sensor or user simulation).
  Future<String> processGesture(String gesture, {int durationMs = 150}) async {
    final normalized = gesture.trim().toLowerCase();
    _lastGesture = normalized;
    _lastGestureTime = DateTime.now();
    _gestureCount++;
    try {
      await HapticFeedback.heavyImpact();
    } catch (_) {}

    String resultAction;

    switch (normalized) {
      case 'wave':
      case 'swipe_left':
      case 'swipe':
        resultAction = 'Next Media Track';
        await SystemControlService.instance.nextTrack();
        break;

      case 'swipe_right':
        resultAction = 'Previous Media Track';
        await SystemControlService.instance.previousTrack();
        break;

      case 'palm_hover':
      case 'hover':
        resultAction = 'Play / Pause Toggled';
        await SystemControlService.instance.togglePlayPause();
        break;

      case 'double_wave':
      case 'double':
        resultAction = 'Take Screenshot';
        await SystemControlService.instance.takeScreenshot();
        break;

      case 'triple_wave':
      case 'triple':
      case 'flashlight':
        _torchOn = !_torchOn;
        resultAction = _torchOn ? 'Flashlight ON' : 'Flashlight OFF';
        await JarvisToolsService.instance.setTorch(_torchOn);
        break;

      case 'long_hover':
      case 'long_hold':
      case 'mute':
        _isMuted = !_isMuted;
        resultAction = _isMuted ? 'Audio Muted' : 'Audio Unmuted';
        await SystemControlService.instance.setMuted(_isMuted);
        break;

      case 'wave_hold':
      case 'volume_up':
        resultAction = 'Volume Up (+15%)';
        await SystemControlService.instance.volumeUp();
        break;

      case 'hover_wave':
      case 'swipe_down':
      case 'volume_down':
        resultAction = 'Volume Down (-15%)';
        await SystemControlService.instance.volumeDown();
        break;

      case 'air_shake':
      case 'shake':
        final battery = await JarvisToolsService.instance.getBatteryStatus();
        final level = battery['level'] as int;
        final timeText = JarvisToolsService.instance.getCurrentDateTime();
        final battPart = level >= 0 ? 'Battery is at $level percent. ' : '';
        resultAction = 'Quick Briefing';
        if (_voiceFeedback) {
          unawaited(EdgeTtsService.instance.speak(
            '${battPart}Current time is $timeText, sir.',
          ));
        }
        break;

      case 'quad_wave':
      case 'lockdown':
        resultAction = 'Code Black Armed';
        await CodeBlackService.instance.arm();
        break;

      default:
        resultAction = 'Proximity Pulse Registered';
    }

    _statusMessage = 'Detected $normalized: $resultAction';
    _recentGestures.addFirst('${normalized.toUpperCase()} → $resultAction');
    while (_recentGestures.length > _maxHistory) {
      _recentGestures.removeLast();
    }
    activeGestureBanner.value =
        '🖐️ AIR GESTURE: ${normalized.toUpperCase().replaceAll('_', ' ')} ($resultAction)';
    _bannerTimer?.cancel();
    _bannerTimer = Timer(const Duration(milliseconds: 2500), () {
      activeGestureBanner.value = null;
    });
    notifyListeners();
    return resultAction;
  }

  /// Clears recent gesture log and counter (used in HUD/tests).
  void clearHistory() {
    _recentGestures.clear();
    _gestureCount = 0;
    _lastGesture = 'none';
    _lastGestureTime = null;
    notifyListeners();
  }

  /// Allows interactive simulation from the Air Gestures HUD.
  Future<String> simulateGesture(String gesture) async {
    return processGesture(gesture);
  }
}
