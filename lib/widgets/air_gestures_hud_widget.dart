import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/air_gesture_service.dart';

/// 🖐️ Air Gestures Holographic Control HUD
///
/// Displays real-time optical proximity & motion wave telemetry, full gesture
/// reference matrix, voice-feedback toggle, recent history, and test triggers.
class AirGesturesHudWidget extends StatefulWidget {
  const AirGesturesHudWidget({super.key});

  @override
  State<AirGesturesHudWidget> createState() => _AirGesturesHudWidgetState();
}

class _AirGesturesHudWidgetState extends State<AirGesturesHudWidget>
    with SingleTickerProviderStateMixin {
  final AirGestureService _service = AirGestureService.instance;
  late AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const cyan = Color(0xFF00E5FF);

    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.85,
          ),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF050E18).withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: cyan.withValues(alpha: 0.35), width: 1.4),
            boxShadow: [
              BoxShadow(
                color: cyan.withValues(alpha: 0.18),
                blurRadius: 30,
                spreadRadius: 2,
              ),
            ],
          ),
          child: ListenableBuilder(
            listenable: _service,
            builder: (context, _) {
              final isArmed = _service.isEnabled;

              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Header
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: cyan.withValues(alpha: 0.15),
                            border: Border.all(color: cyan.withValues(alpha: 0.5)),
                          ),
                          child: const Icon(Icons.pan_tool_outlined, color: cyan, size: 20),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'IRON MAN AIR GESTURES',
                                style: TextStyle(
                                  color: cyan,
                                  fontFamily: 'monospace',
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.4,
                                ),
                              ),
                              Text(
                                isArmed
                                    ? 'SENSORS ACTIVE • ${_service.gestureCount} DETECTED'
                                    : 'SENSORS STANDBY • ${AirGestureService.catalog.length} GESTURES',
                                style: TextStyle(
                                  color: isArmed ? const Color(0xFF00E676) : Colors.white54,
                                  fontFamily: 'monospace',
                                  fontSize: 9.5,
                                  letterSpacing: 0.8,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Toggle voice feedback',
                          icon: Icon(
                            _service.voiceFeedback ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                            color: _service.voiceFeedback ? cyan : Colors.white38,
                            size: 19,
                          ),
                          onPressed: () {
                            _service.voiceFeedback = !_service.voiceFeedback;
                          },
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, color: Colors.white54, size: 20),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),

                    const SizedBox(height: 16),

                    // Animated Proximity Wave Radar
                    AnimatedBuilder(
                      animation: _pulseController,
                      builder: (context, child) {
                        final wave = _pulseController.value;
                        return Container(
                          height: 112,
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: Colors.black38,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: cyan.withValues(alpha: 0.2)),
                          ),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              if (isArmed) ...[
                                Container(
                                  width: 48 + (wave * 88),
                                  height: 48 + (wave * 88),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: cyan.withValues(alpha: (1.0 - wave) * 0.45),
                                      width: 1.5,
                                    ),
                                  ),
                                ),
                                Container(
                                  width: 28 + (wave * 58),
                                  height: 28 + (wave * 58),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: cyan.withValues(alpha: (1.0 - wave) * 0.65),
                                      width: 1.5,
                                    ),
                                  ),
                                ),
                              ],
                              Icon(
                                Icons.front_hand,
                                color: isArmed ? cyan : Colors.white24,
                                size: 40,
                              ),
                              Positioned(
                                bottom: 8,
                                left: 10,
                                right: 10,
                                child: Text(
                                  _service.statusMessage,
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontFamily: 'monospace',
                                    fontSize: 9.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),

                    const SizedBox(height: 16),

                    // Complete Gestures Reference Matrix
                    for (final g in AirGestureService.catalog) ...[
                      _gestureRow(g.label, g.action),
                      const SizedBox(height: 6),
                    ],

                    const SizedBox(height: 14),

                    // Simulation Pods
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      alignment: WrapAlignment.center,
                      children: [
                        for (final g in AirGestureService.catalog)
                          _simButton(g.simLabel, () => _service.simulateGesture(g.id)),
                      ],
                    ),

                    if (_service.recentGestures.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.black26,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: cyan.withValues(alpha: 0.16)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'RECENT EVENTS',
                                  style: TextStyle(
                                    color: cyan,
                                    fontFamily: 'monospace',
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1.0,
                                  ),
                                ),
                                InkWell(
                                  onTap: _service.clearHistory,
                                  child: const Text(
                                    'CLEAR',
                                    style: TextStyle(
                                      color: Colors.white54,
                                      fontFamily: 'monospace',
                                      fontSize: 9.5,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            for (final entry in _service.recentGestures.take(4))
                              Padding(
                                padding: const EdgeInsets.only(bottom: 2),
                                child: Text(
                                  entry,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontFamily: 'monospace',
                                    fontSize: 9.5,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 16),

                    // Arm / Disarm Toggle Button
                    SizedBox(
                      width: double.infinity,
                      height: 44,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: isArmed
                              ? const Color(0xFFEF5350).withValues(alpha: 0.8)
                              : cyan.withValues(alpha: 0.25),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(
                              color: isArmed ? Colors.redAccent : cyan,
                              width: 1.2,
                            ),
                          ),
                        ),
                        onPressed: () {
                          HapticFeedback.mediumImpact();
                          _service.toggleAirGestures();
                        },
                        icon: Icon(isArmed ? Icons.power_settings_new : Icons.sensors),
                        label: Text(
                          isArmed ? 'DISARM AIR SENSORS' : 'ARM AIR SENSORS',
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _gestureRow(String gesture, String action) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              gesture,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontFamily: 'monospace',
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            action,
            style: const TextStyle(
              color: Color(0xFF00E5FF),
              fontFamily: 'monospace',
              fontSize: 9.8,
            ),
          ),
        ],
      ),
    );
  }

  Widget _simButton(String label, VoidCallback onPressed) {
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        foregroundColor: const Color(0xFF00E5FF),
        side: BorderSide(color: const Color(0xFF00E5FF).withValues(alpha: 0.4)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        minimumSize: const Size(0, 30),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: () {
        HapticFeedback.lightImpact();
        onPressed();
      },
      child: Text(
        label,
        style: const TextStyle(fontFamily: 'monospace', fontSize: 9.5),
      ),
    );
  }
}
