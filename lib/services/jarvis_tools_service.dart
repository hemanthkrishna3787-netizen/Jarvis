import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/services.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import 'ai_service.dart';
import 'app_launcher_service.dart';
import 'app_usage_service.dart';
import 'network_firewall_service.dart';
import 'phone_storage_service.dart';
import 'screen_automation_service.dart';
import 'sentry_service.dart';
import 'sound_radar_service.dart';
import 'system_control_service.dart';
import 'system_diagnostics_service.dart';
import 'workflow_service.dart';

/// Real-time tools powering the J.A.R.V.I.S. intelligence core:
/// - Real-Time Breaking News (Google News Live RSS Feed)
/// - Live Web Search (DuckDuckGo & Wikipedia APIs)
/// - Real-Time Weather (wttr.in)
/// - Self-Evolving Workflows (Hermes Engine)
/// - Hardware Telemetry (Battery, Flashlight/Torch, Volume, Brightness)
/// - Temporal Computations (Exact Local & World Times)
/// - App Launching & Contact Dialer
class JarvisToolsService {
  JarvisToolsService._();
  static final JarvisToolsService instance = JarvisToolsService._();

  static const MethodChannel _channel =
      MethodChannel('com.privateagent/accessibility');

  final http.Client _client = FirewallHttpClient();

  // ------------------------------------------------------------------
  // 1. Live Breaking News (Google News & Bing News Multi-Feed)
  // ------------------------------------------------------------------

  /// Fetches real-time live breaking news headlines across categories or topics.
  Future<String> getLiveNews([String? topic]) async {
    final cleanTopic = topic?.trim() ?? '';
    final buffer = StringBuffer();

    // 1. Google News RSS
    try {
      final gUrl = cleanTopic.isEmpty
          ? Uri.parse('https://news.google.com/rss?hl=en-US&gl=US&ceid=US:en')
          : Uri.parse(
              'https://news.google.com/rss/search?q=${Uri.encodeComponent(cleanTopic)}&hl=en-US&gl=US&ceid=US:en',
            );

      final resp = await _client.get(
        gUrl,
        headers: {
          'User-Agent':
              'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
        },
      ).timeout(const Duration(seconds: 4));

      if (resp.statusCode == 200) {
        final xml = resp.body;
        final matches = RegExp(r'<item>[\s\S]*?<title>(.*?)</title>[\s\S]*?<pubDate>(.*?)</pubDate>')
            .allMatches(xml)
            .take(5)
            .map((m) {
              final t = (m.group(1) ?? '').replaceAll(RegExp(r'<[^>]*>'), '').trim();
              final pub = (m.group(2) ?? '').trim();
              return '- $t ($pub)';
            })
            .where((t) => t.isNotEmpty)
            .toList();

        if (matches.isNotEmpty) {
          buffer.writeln('GLOBAL WIRE HEADLINES:');
          for (final m in matches) {
            buffer.writeln(m
                .replaceAll('&amp;', '&')
                .replaceAll('&quot;', '"')
                .replaceAll('&#39;', "'")
                .replaceAll('&lt;', '<')
                .replaceAll('&gt;', '>'));
          }
        }
      }
    } catch (_) {}

    // 2. Bing News RSS (with full paragraph descriptions)
    try {
      final bQuery = cleanTopic.isEmpty ? 'top news headlines world' : cleanTopic;
      final bUrl = Uri.parse(
        'https://www.bing.com/news/search?q=${Uri.encodeComponent(bQuery)}&format=rss',
      );

      final resp = await _client.get(
        bUrl,
        headers: {
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
        },
      ).timeout(const Duration(seconds: 4));

      if (resp.statusCode == 200) {
        final xml = resp.body;
        final items = RegExp(r'<item>[\s\S]*?<title>(.*?)</title>[\s\S]*?<description>(.*?)</description>')
            .allMatches(xml)
            .take(4)
            .map((m) {
              final t = (m.group(1) ?? '').replaceAll(RegExp(r'<[^>]*>'), '').trim();
              final d = (m.group(2) ?? '').replaceAll(RegExp(r'<[^>]*>'), '').trim();
              return '- $t: $d';
            })
            .where((s) => s.length > 10)
            .toList();

        if (items.isNotEmpty) {
          if (buffer.isNotEmpty) buffer.writeln('');
          buffer.writeln('DETAILED NEWS BRIEFINGS:');
          for (final item in items) {
            buffer.writeln(item
                .replaceAll('&amp;', '&')
                .replaceAll('&quot;', '"')
                .replaceAll('&#39;', "'")
                .replaceAll('&lt;', '<')
                .replaceAll('&gt;', '>'));
          }
        }
      }
    } catch (_) {}

    if (buffer.isNotEmpty) {
      return buffer.toString().trim();
    }

    return 'Unable to retrieve live breaking news at this moment, sir.';
  }

  // ------------------------------------------------------------------
  // 2. Multi-Source Live Web Intelligence & Fact Engine
  // ------------------------------------------------------------------

  /// Performs an industrial multi-source live web query to fetch current information,
  /// real-time events, encyclopedic facts, or live news in the background.
  Future<String> searchWeb(String query) async {
    var clean = query.trim();
    if (clean.isEmpty) return 'No search query provided, sir.';

    // Strip leading conversational phrases
    clean = clean.replaceAll(
      RegExp(r'^(jarvis|search\s+for|look\s+up|google|find\s+out|tell\s+me\s+about|what\s+is|who\s+is|check\s+online\s+for)\s+', caseSensitive: false),
      '',
    ).trim();

    final lower = clean.toLowerCase();
    // Fast path: if the query is explicitly asking for today's news
    if (lower.contains('top news') ||
        lower.contains('breaking news') ||
        lower.contains('today headlines') ||
        lower.contains('what happened today')) {
      final topic = lower
          .replaceAll('news', '')
          .replaceAll('breaking', '')
          .replaceAll('headlines', '')
          .trim();
      return getLiveNews(topic.isNotEmpty ? topic : null);
    }

    final buffer = StringBuffer();
    final encoded = Uri.encodeComponent(clean);

    // Concurrently fetch Wikipedia Summary, Bing News RSS, and Google News RSS
    final results = await Future.wait([
      // 1. Wikipedia Search & Page Summary
      (() async {
        try {
          final sUrl = Uri.parse(
            'https://en.wikipedia.org/w/api.php?action=query&list=search&srsearch=$encoded&utf8=&format=json',
          );
          final resp = await _client.get(sUrl, headers: {'User-Agent': 'JARVIS-Assistant/1.0'}).timeout(const Duration(seconds: 4));
          if (resp.statusCode == 200) {
            final json = jsonDecode(resp.body);
            final searchList = json?['query']?['search'] as List?;
            if (searchList != null && searchList.isNotEmpty) {
              final topTitle = searchList.first['title']?.toString() ?? '';
              if (topTitle.isNotEmpty) {
                final pageUrl = Uri.parse(
                  'https://en.wikipedia.org/api/rest_v1/page/summary/${Uri.encodeComponent(topTitle.replaceAll(' ', '_'))}',
                );
                final pageResp = await _client.get(pageUrl, headers: {'User-Agent': 'JARVIS-Assistant/1.0'}).timeout(const Duration(seconds: 4));
                if (pageResp.statusCode == 200) {
                  final pageData = jsonDecode(pageResp.body);
                  final extract = pageData?['extract']?.toString() ?? '';
                  if (extract.isNotEmpty) {
                    return 'FACTUAL OVERVIEW ($topTitle):\n$extract';
                  }
                }
              }
            }
          }
        } catch (_) {}
        return null;
      })(),

      // 2. Bing News RSS (Titles & Summaries)
      (() async {
        try {
          final bUrl = Uri.parse('https://www.bing.com/news/search?q=$encoded&format=rss');
          final resp = await _client.get(bUrl, headers: {'User-Agent': 'Mozilla/5.0'}).timeout(const Duration(seconds: 4));
          if (resp.statusCode == 200) {
            final xml = resp.body;
            final items = RegExp(r'<item>[\s\S]*?<title>(.*?)</title>[\s\S]*?<description>(.*?)</description>')
                .allMatches(xml)
                .take(3)
                .map((m) {
                  final t = (m.group(1) ?? '').replaceAll(RegExp(r'<[^>]*>'), '').trim();
                  final d = (m.group(2) ?? '').replaceAll(RegExp(r'<[^>]*>'), '').trim();
                  return '- $t: $d';
                })
                .where((s) => s.length > 10)
                .toList();
            if (items.isNotEmpty) {
              return 'RECENT WEB NEWS & UPDATES:\n${items.join('\n')}';
            }
          }
        } catch (_) {}
        return null;
      })(),

      // 3. Google News RSS Headlines
      (() async {
        try {
          final gUrl = Uri.parse('https://news.google.com/rss/search?q=$encoded&hl=en-US&gl=US&ceid=US:en');
          final resp = await _client.get(gUrl, headers: {'User-Agent': 'Mozilla/5.0'}).timeout(const Duration(seconds: 4));
          if (resp.statusCode == 200) {
            final xml = resp.body;
            final titles = RegExp(r'<item>[\s\S]*?<title>(.*?)</title>')
                .allMatches(xml)
                .take(3)
                .map((m) => '- ${(m.group(1) ?? '').replaceAll(RegExp(r'<[^>]*>'), '').trim()}')
                .where((t) => t.length > 5)
                .toList();
            if (titles.isNotEmpty) {
              return 'LIVE ONLINE HEADLINES:\n${titles.join('\n')}';
            }
          }
        } catch (_) {}
        return null;
      })(),

      // 4. DuckDuckGo Instant Answer
      (() async {
        try {
          final ddgUrl = Uri.parse('https://api.duckduckgo.com/?q=$encoded&format=json&no_html=1&skip_disambig=1');
          final resp = await _client.get(ddgUrl).timeout(const Duration(seconds: 3));
          if (resp.statusCode == 200) {
            final data = jsonDecode(resp.body);
            if (data is Map) {
              final answer = data['Answer']?.toString() ?? '';
              final abstractText = data['AbstractText']?.toString() ?? '';
              if (answer.isNotEmpty) return 'DIRECT ANSWER: $answer';
              if (abstractText.isNotEmpty) return 'DIRECT ABSTRACT: $abstractText';
            }
          }
        } catch (_) {}
        return null;
      })(),
    ]);

    for (final r in results) {
      if (r != null && r.trim().isNotEmpty) {
        if (buffer.isNotEmpty) buffer.writeln('\n');
        buffer.write(r
            .replaceAll('&amp;', '&')
            .replaceAll('&quot;', '"')
            .replaceAll('&#39;', "'")
            .replaceAll('&lt;', '<')
            .replaceAll('&gt;', '>'));
      }
    }

    if (buffer.isNotEmpty) {
      return buffer.toString().trim();
    }

    return 'No verified live web records found for "$clean", sir.';
  }

  // ------------------------------------------------------------------
  // 3. Real-Time Meteorological Telemetry
  // ------------------------------------------------------------------

  /// Retrieves real-time weather and temperature for [location].
  Future<String> getWeather(String location) async {
    final loc = location.trim();
    try {
      final url = Uri.parse(
        'https://wttr.in/${Uri.encodeComponent(loc)}?format=%l:+%c+%t,+%C,+wind+%w,+humidity+%h',
      );
      final resp = await _client.get(url).timeout(
            const Duration(seconds: 6),
          );
      if (resp.statusCode == 200) {
        final body = resp.body.trim();
        if (body.isNotEmpty && !body.contains('Unknown location')) {
          return body;
        }
      }
    } catch (_) {}

    return 'Unable to retrieve meteorological telemetry for "$location".';
  }

  // ------------------------------------------------------------------
  // 4. Self-Evolving Workflows (Hermes Engine)
  // ------------------------------------------------------------------

  /// Executes an evolved workflow protocol on device hardware.
  Future<String?> triggerWorkflowIfMatched(String speech) async {
    final engine = WorkflowService.instance;
    final match = engine.findMatch(speech);
    if (match != null) {
      await engine.executeWorkflow(match);
      return match.spokenConfirmation;
    }
    return null;
  }

  // ------------------------------------------------------------------
  // 5. Hardware State (Battery, Torch, System)
  // ------------------------------------------------------------------

  /// Queries the Android battery service.
  Future<Map<String, dynamic>> getBatteryStatus() async {
    try {
      final result = await _channel
          .invokeMapMethod<String, dynamic>('getBatteryStatus');
      return {
        'level': result?['level'] as int? ?? -1,
        'isCharging': result?['isCharging'] as bool? ?? false,
      };
    } catch (_) {
      return {'level': -1, 'isCharging': false};
    }
  }

  /// Toggles device flashlight/torch.
  Future<bool> setTorch(bool enable) async {
    try {
      final result = await _channel.invokeMethod<bool>(
        'setTorch',
        {'enable': enable},
      );
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  // ------------------------------------------------------------------
  // 6. Temporal Diagnostics
  // ------------------------------------------------------------------

  /// Returns current local date and time in an articulate natural format.
  String getCurrentDateTime() {
    final now = DateTime.now();
    final dateStr = DateFormat('EEEE, MMMM d, y').format(now);
    final timeStr = DateFormat('h:mm a').format(now);
    return '$dateStr at $timeStr';
  }

  // ------------------------------------------------------------------
  // 7. Contacts & App Management
  // ------------------------------------------------------------------

  /// Launches an app by name or package identifier.
  Future<bool> launchApp(String appName) async {
    final launched = await AppLauncherService.instance.launch(appName);
    return launched != null;
  }

  /// Looks up a contact by name and initiates a dial.
  Future<String> callContact(String name) async {
    try {
      final contacts = await SystemControlService.instance.searchContacts(name);
      if (contacts.isNotEmpty) {
        final hit = contacts.first;
        if (hit.phone != null && hit.phone!.isNotEmpty) {
          await SystemControlService.instance.dial(hit.phone!);
          return 'Dialing ${hit.name} at ${hit.phone}, sir.';
        }
      }
    } catch (_) {}
    return 'Unable to locate phone coordinates for "$name", sir.';
  }

  // ------------------------------------------------------------------
  // 8. Complete System Health Diagnostics
  // ------------------------------------------------------------------

  /// Compiles a diagnostic summary of device hardware.
  Future<String> getSystemDiagnostics() async {
    final battery = await getBatteryStatus();
    final volume = await SystemControlService.instance.getVolume();
    final brightness = await SystemControlService.instance.getBrightness();
    final serviceOn = await ScreenAutomationService.instance.isServiceEnabled();

    final battLevel = battery['level'] as int;
    final isCharging = battery['isCharging'] as bool;

    final battText = battLevel >= 0
        ? '$battLevel% (${isCharging ? 'Charging' : 'Discharging'})'
        : 'Unknown';

    final volPercent = (volume * 100).round();
    final brightPercent =
        brightness != null ? '${(brightness * 100).round()}%' : 'Auto';

    return 'All systems nominal, sir. '
        'Battery is at $battText. '
        'Audio volume is at $volPercent%. '
        'Display brightness is at $brightPercent. '
        'Screen automation is ${serviceOn ? 'online' : 'offline'}.';
  }

  // ------------------------------------------------------------------
  // 9. Superpowers: Hardware Specs (No UI Taps / No Settings Navigation)
  // ------------------------------------------------------------------

  /// Direct hardware specs query: Android OS, RAM, ROM, Battery, and Thermals.
  Future<String> getHardwareSpecsSpoken() async {
    return SystemDiagnosticsService.instance.getDiagnosticsSpoken();
  }

  // ------------------------------------------------------------------
  // 10. Superpowers: Top Installed Apps (No UI Taps)
  // ------------------------------------------------------------------

  /// Lists launcher applications directly from PackageManager.
  Future<String> getInstalledAppsSpoken({int limit = 10}) async {
    return AppUsageService.instance.getInstalledAppsSpoken(limit: limit);
  }

  // ------------------------------------------------------------------
  // 11. Superpowers: App Usage & Screen Time (No UI Taps)
  // ------------------------------------------------------------------

  /// Direct app usage and screen time query via UsageStatsManager.
  Future<String> getTopUsedAppsSpoken() async {
    return AppUsageService.instance.getTopUsedAppsSpoken();
  }

  // ------------------------------------------------------------------
  // 12. Superpowers: Direct Storage & File System CRUD
  // ------------------------------------------------------------------

  /// Creates or appends to a file directly in storage (Download, Documents, etc.)
  Future<Map<String, dynamic>> createStorageFile({
    required String fileName,
    required String content,
    String folder = 'Download',
    bool append = false,
  }) async {
    return PhoneStorageService.instance.createFile(
      fileName: fileName,
      content: content,
      folder: folder,
      append: append,
    );
  }

  /// Reads a file directly from device storage.
  Future<Map<String, dynamic>> readStorageFile({
    required String fileName,
    String folder = 'Download',
  }) async {
    return PhoneStorageService.instance.readFile(
      fileName: fileName,
      folder: folder,
    );
  }

  /// Lists files in a given storage directory.
  Future<Map<String, dynamic>> listStorageFiles({String folder = 'Download'}) async {
    return PhoneStorageService.instance.listFiles(folder: folder);
  }

  /// Deletes a file directly from device storage.
  Future<Map<String, dynamic>> deleteStorageFile({
    required String fileName,
    String folder = 'Download',
  }) async {
    return PhoneStorageService.instance.deleteFile(
      fileName: fileName,
      folder: folder,
    );
  }

  // ------------------------------------------------------------------
  // 13. Superpowers: Tactical Sentry Mode Anti-Theft Watchdog
  // ------------------------------------------------------------------

  /// Arms the motion-sensor Sentry Watchdog.
  Future<bool> armSentry() async {
    return SentryService.instance.armSentry();
  }

  /// Disarms the Sentry Watchdog.
  Future<bool> disarmSentry() async {
    return SentryService.instance.disarmSentry();
  }

  // ------------------------------------------------------------------
  // 14. Superpowers: Acoustic Radar & Music Identification
  // ------------------------------------------------------------------

  /// Identifies music currently playing or queries song details.
  Future<String> identifyMusic([String? sampleOrHint]) async {
    return SoundRadarService.instance.identifyMusic(sampleOrHint);
  }

  /// Scans ambient physical sound environment.
  Future<String> scanAmbientEnvironment() async {
    return SoundRadarService.instance.scanAmbientEnvironment();
  }

  // ------------------------------------------------------------------
  // 15. Superpowers: Screen & Article Summarization (Floating Arc Reactor)
  // ------------------------------------------------------------------

  /// Dumps foreground screen text nodes (e.g. from Chrome or article reader),
  /// generates an articulate executive briefing, updates the Floating HUD,
  /// and returns the spoken summary.
  Future<String> summarizeForegroundScreen() async {
    try {
      final nodes = await ScreenAutomationService.instance.dumpScreen();
      final texts = nodes
          .map((n) => n.text.isNotEmpty ? n.text : n.contentDescription)
          .map((t) => t.trim())
          .where((t) => t.isNotEmpty)
          .toSet()
          .toList();

      if (texts.isEmpty) {
        return 'I could not detect any readable text on the current screen, sir.';
      }

      final joinedText = texts.take(40).join('\n');
      final summary = await AiService.instance.summarizeScreenContent(joinedText);

      // Broadcast summary to Floating Overlay HUD
      try {
        FlutterOverlayWindow.shareData(jsonEncode({
          'type': 'screen_summary',
          'title': 'Article Summary',
          'summary': summary,
        }));
      } catch (_) {}

      return summary;
    } catch (e) {
      return 'Unable to analyze the foreground screen article at this moment, sir.';
    }
  }

  // ------------------------------------------------------------------
  // 16. Safe Math & Percentage Evaluator (No eval / Zero Injection)
  // ------------------------------------------------------------------

  /// Evaluates arithmetic expressions (`+ - * / % ^`, parentheses, decimals)
  /// as well as percentage phrases such as `"25% of 600"`.
  double? evaluateMath(String raw) {
    var expr = raw.trim().toLowerCase();
    if (expr.isEmpty) return null;

    // Handle "25% of 600" / "15 percent of 200"
    final pctMatch = RegExp(
      r'^(-?\d+(?:\.\d+)?)\s*(?:%|percent)\s+of\s+(-?\d+(?:\.\d+)?)$',
    ).firstMatch(expr);
    if (pctMatch != null) {
      final pct = double.tryParse(pctMatch.group(1)!);
      final base = double.tryParse(pctMatch.group(2)!);
      if (pct != null && base != null) return (pct / 100.0) * base;
    }

    expr = expr
        .replaceAll('×', '*')
        .replaceAll('÷', '/')
        .replaceAll('−', '-')
        .replaceAll('plus', '+')
        .replaceAll('minus', '-')
        .replaceAll('times', '*')
        .replaceAll('multiplied by', '*')
        .replaceAll('divided by', '/')
        .replaceAll(' ', '');

    final parser = _MathParser(expr);
    final value = parser.parse();
    if (value == null || value.isNaN || value.isInfinite) return null;
    return value;
  }

  String evaluateMathSpoken(String expression) {
    final result = evaluateMath(expression);
    if (result == null) {
      return 'I could not safely parse the calculation "$expression", sir.';
    }
    final formatted = result == result.roundToDouble()
        ? result.toInt().toString()
        : result.toStringAsFixed(4).replaceAll(RegExp(r'\.?0+$'), '');
    return 'The result is $formatted, sir.';
  }

  // ------------------------------------------------------------------
  // 17. Unit Converter (Length, Weight, Temperature, Data, Speed, Time)
  // ------------------------------------------------------------------

  double? convertUnits(double value, String fromUnit, String toUnit) {
    final from = _normalizeUnit(fromUnit);
    final to = _normalizeUnit(toUnit);
    if (from == to) return value;

    // Temperature (non-linear)
    const tempUnits = {'c', 'f', 'k'};
    if (tempUnits.contains(from) && tempUnits.contains(to)) {
      final double c = switch (from) {
        'c' => value,
        'f' => (value - 32) * 5 / 9,
        _ => value - 273.15,
      };
      return switch (to) {
        'c' => c,
        'f' => c * 9 / 5 + 32,
        _ => c + 273.15,
      };
    }

    const categories = <Map<String, double>>[
      // Length (base: meter)
      {
        'mm': 0.001,
        'cm': 0.01,
        'm': 1.0,
        'km': 1000.0,
        'in': 0.0254,
        'ft': 0.3048,
        'yd': 0.9144,
        'mi': 1609.344,
      },
      // Weight / Mass (base: kilogram)
      {
        'mg': 0.000001,
        'g': 0.001,
        'kg': 1.0,
        'lb': 0.45359237,
        'oz': 0.028349523125,
      },
      // Data (base: byte, binary 1024)
      {
        'b': 1.0,
        'kb': 1024.0,
        'mb': 1048576.0,
        'gb': 1073741824.0,
        'tb': 1099511627776.0,
      },
      // Speed (base: m/s)
      {
        'mps': 1.0,
        'kmh': 1 / 3.6,
        'mph': 0.44704,
        'kn': 0.514444,
      },
      // Time (base: second)
      {
        's': 1.0,
        'min': 60.0,
        'hr': 3600.0,
        'day': 86400.0,
      },
    ];

    for (final map in categories) {
      if (map.containsKey(from) && map.containsKey(to)) {
        return value * map[from]! / map[to]!;
      }
    }
    return null;
  }

  String _normalizeUnit(String raw) {
    return switch (raw.trim().toLowerCase()) {
      'millimeter' || 'millimeters' || 'mm' => 'mm',
      'centimeter' || 'centimeters' || 'cm' => 'cm',
      'meter' || 'meters' || 'm' => 'm',
      'kilometer' || 'kilometers' || 'km' => 'km',
      'inch' || 'inches' || 'in' => 'in',
      'foot' || 'feet' || 'ft' => 'ft',
      'yard' || 'yards' || 'yd' => 'yd',
      'mile' || 'miles' || 'mi' => 'mi',
      'milligram' || 'milligrams' || 'mg' => 'mg',
      'gram' || 'grams' || 'g' => 'g',
      'kilogram' || 'kilograms' || 'kg' || 'kgs' => 'kg',
      'pound' || 'pounds' || 'lb' || 'lbs' => 'lb',
      'ounce' || 'ounces' || 'oz' => 'oz',
      'celsius' || 'centigrade' || 'c' => 'c',
      'fahrenheit' || 'f' => 'f',
      'kelvin' || 'k' => 'k',
      'byte' || 'bytes' || 'b' => 'b',
      'kilobyte' || 'kilobytes' || 'kb' => 'kb',
      'megabyte' || 'megabytes' || 'mb' => 'mb',
      'gigabyte' || 'gigabytes' || 'gb' => 'gb',
      'terabyte' || 'terabytes' || 'tb' => 'tb',
      'mps' || 'm/s' => 'mps',
      'kmh' || 'kph' || 'km/h' => 'kmh',
      'mph' || 'mi/h' => 'mph',
      'knot' || 'knots' || 'kn' => 'kn',
      'sec' || 'second' || 'seconds' || 's' => 's',
      'min' || 'minute' || 'minutes' => 'min',
      'hr' || 'hour' || 'hours' => 'hr',
      'day' || 'days' => 'day',
      _ => raw.trim().toLowerCase(),
    };
  }

  String convertUnitsSpoken(String query) {
    final m = RegExp(
      r'(-?\d+(?:\.\d+)?)\s*([a-zA-Z/]+)\s+(?:to|in|into)\s+([a-zA-Z/]+)',
    ).firstMatch(query.trim());
    if (m == null) {
      return 'Please specify a conversion like "10 km to miles" or "72 f to c", sir.';
    }
    final val = double.tryParse(m.group(1)!);
    final from = m.group(2)!;
    final to = m.group(3)!;
    if (val == null) return 'Invalid numeric value for conversion, sir.';
    final out = convertUnits(val, from, to);
    if (out == null) {
      return 'I cannot convert directly from $from to $to, sir.';
    }
    final formatted = out.toStringAsFixed(3).replaceAll(RegExp(r'\.?0+$'), '');
    return '$val $from is $formatted $to, sir.';
  }

  // ------------------------------------------------------------------
  // 18. World Clock (Instant Offline UTC-Offset Lookup)
  // ------------------------------------------------------------------

  static const Map<String, ({String label, int offsetMinutes})> _worldZones = {
    'india': (label: 'India (IST)', offsetMinutes: 330),
    'ist': (label: 'India (IST)', offsetMinutes: 330),
    'mumbai': (label: 'Mumbai (IST)', offsetMinutes: 330),
    'delhi': (label: 'New Delhi (IST)', offsetMinutes: 330),
    'bangalore': (label: 'Bengaluru (IST)', offsetMinutes: 330),
    'hyderabad': (label: 'Hyderabad (IST)', offsetMinutes: 330),
    'chennai': (label: 'Chennai (IST)', offsetMinutes: 330),
    'london': (label: 'London (GMT)', offsetMinutes: 0),
    'uk': (label: 'London (GMT)', offsetMinutes: 0),
    'gmt': (label: 'GMT', offsetMinutes: 0),
    'utc': (label: 'UTC', offsetMinutes: 0),
    'new york': (label: 'New York (EST)', offsetMinutes: -300),
    'nyc': (label: 'New York (EST)', offsetMinutes: -300),
    'est': (label: 'EST', offsetMinutes: -300),
    'toronto': (label: 'Toronto (EST)', offsetMinutes: -300),
    'chicago': (label: 'Chicago (CST)', offsetMinutes: -360),
    'san francisco': (label: 'San Francisco (PST)', offsetMinutes: -480),
    'los angeles': (label: 'Los Angeles (PST)', offsetMinutes: -480),
    'pst': (label: 'PST', offsetMinutes: -480),
    'dubai': (label: 'Dubai (GST)', offsetMinutes: 240),
    'singapore': (label: 'Singapore (SGT)', offsetMinutes: 480),
    'tokyo': (label: 'Tokyo (JST)', offsetMinutes: 540),
    'japan': (label: 'Tokyo (JST)', offsetMinutes: 540),
    'seoul': (label: 'Seoul (KST)', offsetMinutes: 540),
    'hong kong': (label: 'Hong Kong (HKT)', offsetMinutes: 480),
    'sydney': (label: 'Sydney (AEDT)', offsetMinutes: 660),
    'paris': (label: 'Paris (CET)', offsetMinutes: 60),
    'berlin': (label: 'Berlin (CET)', offsetMinutes: 60),
  };

  String? getWorldTime(String cityOrZone, {DateTime? utcNow}) {
    final key = cityOrZone.trim().toLowerCase();
    for (final entry in _worldZones.entries) {
      if (key.contains(entry.key)) {
        final base = (utcNow ?? DateTime.now().toUtc());
        final target = base.add(Duration(minutes: entry.value.offsetMinutes));
        final fmt = DateFormat('h:mm a, EEEE').format(target);
        return 'In ${entry.value.label}, it is $fmt, sir.';
      }
    }
    return null;
  }

  // ------------------------------------------------------------------
  // 19. Cryptographic Password, UUID v4 & Hashing Tools
  // ------------------------------------------------------------------

  String generateSecurePassword({int length = 16, bool includeSymbols = true}) {
    final safeLen = length.clamp(8, 64);
    const upper = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
    const lower = 'abcdefghijkmnopqrstuvwxyz';
    const digits = '23456789';
    const symbols = '!@#\$%^&*()-_=+';
    final pool = includeSymbols ? '$upper$lower$digits$symbols' : '$upper$lower$digits';
    final rng = Random.secure();

    final chars = <String>[
      upper[rng.nextInt(upper.length)],
      lower[rng.nextInt(lower.length)],
      digits[rng.nextInt(digits.length)],
      if (includeSymbols) symbols[rng.nextInt(symbols.length)],
    ];
    while (chars.length < safeLen) {
      chars.add(pool[rng.nextInt(pool.length)]);
    }
    chars.shuffle(rng);
    return chars.join();
  }

  String generateUuidV4() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40; // version 4
    bytes[8] = (bytes[8] & 0x3f) | 0x80; // variant 10
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    final h = bytes.map(hex).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20, 32)}';
  }

  String hashText(String input, {String algorithm = 'sha256'}) {
    final bytes = utf8.encode(input);
    return switch (algorithm.trim().toLowerCase()) {
      'md5' => crypto.md5.convert(bytes).toString(),
      'sha1' => crypto.sha1.convert(bytes).toString(),
      _ => crypto.sha256.convert(bytes).toString(),
    };
  }

  // ------------------------------------------------------------------
  // 20. Coin Flip & Dice Randomizer (Secure RNG)
  // ------------------------------------------------------------------

  String flipCoin() {
    final heads = Random.secure().nextBool();
    return 'It landed on ${heads ? 'Heads' : 'Tails'}, sir.';
  }

  String rollDice({int sides = 6, int count = 1}) {
    final s = sides.clamp(2, 100);
    final c = count.clamp(1, 10);
    final rng = Random.secure();
    final rolls = List<int>.generate(c, (_) => rng.nextInt(s) + 1);
    if (c == 1) {
      return 'You rolled a ${rolls.first} on a $s-sided die, sir.';
    }
    final total = rolls.reduce((a, b) => a + b);
    return 'Rolled $c d$s: ${rolls.join(', ')} (total $total), sir.';
  }

  // ------------------------------------------------------------------
  // 21. Clipboard, Text Stats & Base64 Helpers
  // ------------------------------------------------------------------

  Future<bool> copyToClipboard(String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<String> readClipboardSpoken() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      if (text.isEmpty) return 'Your clipboard is currently empty, sir.';
      final preview = text.length > 220 ? '${text.substring(0, 220)}...' : text;
      return 'Your clipboard contains: $preview';
    } catch (_) {
      return 'Unable to access the clipboard right now, sir.';
    }
  }

  Map<String, int> computeTextStats(String text) {
    final trimmed = text.trim();
    final words = trimmed.isEmpty
        ? 0
        : trimmed.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    final lines = text.isEmpty ? 0 : text.split('\n').length;
    final readSeconds = (words / 200.0 * 60).ceil();
    return {
      'words': words,
      'characters': text.length,
      'lines': lines,
      'readSeconds': readSeconds,
    };
  }

  String computeTextStatsSpoken(String text) {
    final s = computeTextStats(text);
    return 'That text has ${s['words']} words, ${s['characters']} characters, '
        '${s['lines']} lines, and takes roughly ${s['readSeconds']} seconds to read, sir.';
  }

  String? encodeDecodeBase64(String input, {bool decode = false}) {
    try {
      if (decode) {
        return utf8.decode(base64Decode(input.trim()));
      }
      return base64Encode(utf8.encode(input));
    } catch (_) {
      return null;
    }
  }

  // ------------------------------------------------------------------
  // 22. Live Firewall Status & Offline Quote Bank
  // ------------------------------------------------------------------

  String getNetworkSecurityStatus() {
    final fw = NetworkFirewallService.instance;
    final modeLabel = fw.mode == FirewallMode.strictAllowlist
        ? 'Strict Allowlist'
        : 'Monitor Only';
    final state = fw.enabled ? 'active in $modeLabel mode' : 'in HTTPS-only mode';
    final lastBlock = fw.lastBlockedReason != null
        ? ' Last blocked event: ${fw.lastBlockedReason}.'
        : '';
    return 'Outbound firewall is $state, sir. '
        '${fw.allowedCount} requests allowed and ${fw.blockedCount} blocked this session.'
        '$lastBlock';
  }

  static const List<String> _quotes = [
    'Simplicity is the ultimate sophistication. — Leonardo da Vinci',
    'We are what we repeatedly do. Excellence, then, is not an act, but a habit. — Will Durant',
    'Stay hungry, stay foolish. — Steve Jobs',
    'The best way to predict the future is to invent it. — Alan Kay',
    'Well done is better than well said. — Benjamin Franklin',
    'Premature optimization is the root of all evil. — Donald Knuth',
    'You have power over your mind — not outside events. Realize this, and you will find strength. — Marcus Aurelius',
  ];

  String getRandomQuote() {
    return _quotes[Random.secure().nextInt(_quotes.length)];
  }

  /// Summarizes available built-in tools for voice discovery.
  String getAvailableToolsSummary() {
    return 'I have live news, web search, weather, world clock, math calculator, '
        'unit converter, secure password and UUID generators, SHA-256 hashing, '
        'Base64 encoding, text stats, clipboard reader, coin flip and dice roller, '
        'system diagnostics, firewall status, flashlight, quotes, and file storage tools, sir.';
  }
}

/// Safe recursive-descent arithmetic parser (`+ - * / % ^`, parens, unary `-`).
class _MathParser {
  final String _input;
  int _pos = 0;

  _MathParser(this._input);

  double? parse() {
    if (_input.isEmpty) return null;
    try {
      final value = _parseAddSub();
      if (_pos != _input.length) return null;
      return value;
    } catch (_) {
      return null;
    }
  }

  double _parseAddSub() {
    var left = _parseMulDiv();
    while (_pos < _input.length) {
      final ch = _input[_pos];
      if (ch == '+') {
        _pos++;
        left += _parseMulDiv();
      } else if (ch == '-') {
        _pos++;
        left -= _parseMulDiv();
      } else {
        break;
      }
    }
    return left;
  }

  double _parseMulDiv() {
    var left = _parsePower();
    while (_pos < _input.length) {
      final ch = _input[_pos];
      if (ch == '*') {
        _pos++;
        left *= _parsePower();
      } else if (ch == '/') {
        _pos++;
        final rhs = _parsePower();
        if (rhs == 0) throw const FormatException('Division by zero');
        left /= rhs;
      } else if (ch == '%') {
        _pos++;
        final rhs = _parsePower();
        if (rhs == 0) throw const FormatException('Modulo by zero');
        left %= rhs;
      } else {
        break;
      }
    }
    return left;
  }

  double _parsePower() {
    final base = _parseUnary();
    if (_pos < _input.length && _input[_pos] == '^') {
      _pos++;
      return pow(base, _parsePower()).toDouble();
    }
    return base;
  }

  double _parseUnary() {
    if (_pos < _input.length && _input[_pos] == '+') {
      _pos++;
      return _parseUnary();
    }
    if (_pos < _input.length && _input[_pos] == '-') {
      _pos++;
      return -_parseUnary();
    }
    return _parsePrimary();
  }

  double _parsePrimary() {
    if (_pos < _input.length && _input[_pos] == '(') {
      _pos++;
      final val = _parseAddSub();
      if (_pos >= _input.length || _input[_pos] != ')') {
        throw const FormatException('Unclosed parenthesis');
      }
      _pos++;
      return val;
    }
    final start = _pos;
    while (_pos < _input.length &&
        (_input.codeUnitAt(_pos) >= 48 && _input.codeUnitAt(_pos) <= 57 ||
            _input[_pos] == '.')) {
      _pos++;
    }
    if (start == _pos) throw const FormatException('Expected number');
    return double.parse(_input.substring(start, _pos));
  }
}
