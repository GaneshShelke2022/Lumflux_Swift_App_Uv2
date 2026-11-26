// weather_service.dart - Lumflux Swift (Keetronics' app as received, 15-Oct-2026): the Home weather card's data - the
// phone's position, then open-meteo.com's current weather there; a fallback text when either is not there.
//
// 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-1): one fetch per [WeatherService.cacheFor] (15 minutes),
// whatever it brought - a failure (location off, no internet: a hotel phone indoors) is kept as well as a success, and
// a call while a fetch runs joins it. Home rebuilt the card - and so started a new fetch, up to 6 s of GPS plus 6 s of
// HTTP - at every mesh status (lumflux F1: dozens of overlapping attempts on the platform thread that also carries the
// mesh plugin's statuses, while the user watched the lamps change). The location permission is asked only when the
// user taps the card ([WeatherService.fetchCurrentWeather] askPermission), never from a build.
// 1.9.0 review fix (30-Oct-2026, review lumflux_190 L190-11): Home's 15-minute refresh passes force (the kept result is
// stamped when its fetch ended, so a plain call at the tick still found it fresh) - only the doc of force changed here.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

class WeatherData {
  final double tempC;
  final String condition;
  final IconData icon;
  final int humidity;
  final double windSpeedKmH;
  final String locationName;
  final bool isPermissionDenied;

  WeatherData({
    required this.tempC,
    required this.condition,
    required this.icon,
    required this.humidity,
    required this.windSpeedKmH,
    required this.locationName,
    this.isPermissionDenied = false,
  });
}

/// 1.9.0 (L-1): one weather fetch - [askPermission] true only from the user's tap on the card.
typedef WeatherFetch = Future<WeatherData> Function({required bool askPermission});

class WeatherService {
  /// 1.9.0 (L-1): how long a result - a success or a fallback - is kept.
  static const Duration cacheFor = Duration(minutes: 15);

  static WeatherData? _cache;
  static DateTime? _lastFetchTime;
  static Future<WeatherData>? _running;

  /// 1.9.0 (L-1): the fetch itself and the clock - the tests replace them.
  @visibleForTesting
  static WeatherFetch fetcher = _fetchFromDevice;
  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  /// 1.9.0 (L-1): fetches started since the start (or [resetForTest]).
  static int fetches = 0;

  /// 1.9.0 (L-1): calls of [fetchCurrentWeather] - the tests prove that a build makes none.
  @visibleForTesting
  static int calls = 0;

  /// 1.9.0: forgets the kept result and puts the real fetch and clock back (tests).
  @visibleForTesting
  static void resetForTest() {
    _cache = null;
    _lastFetchTime = null;
    _running = null;
    fetches = 0;
    calls = 0;
    fetcher = _fetchFromDevice;
    now = DateTime.now;
  }

  /// The current weather: the kept result while it is younger than [cacheFor], else one fetch (a call while it runs
  /// gets the same Future). [force]: a new fetch now (the user's tap on the card, Home's 15-minute refresh - a fetch
  /// that runs is still joined); [askPermission]: the fetch may ask for the location permission (only from that tap).
  static Future<WeatherData> fetchCurrentWeather({bool askPermission = false, bool force = false}) {
    calls++;
    final cached = _cache;
    final at = _lastFetchTime;
    if (!force && cached != null && at != null && now().difference(at) < cacheFor) return Future.value(cached);
    final running = _running;
    if (running != null) return running;
    fetches++;
    final job = _fetchAndKeep(askPermission).whenComplete(() => _running = null);
    _running = job;
    return job;
  }

  /// One fetch; its result - or the fallback, should the fetch throw - is kept for [cacheFor].
  static Future<WeatherData> _fetchAndKeep(bool askPermission) async {
    WeatherData data;
    try {
      data = await fetcher(askPermission: askPermission);
    } catch (e) {
      debugPrint('WeatherService error: $e');
      data = _fallbackData('Weather offline');
    }
    // 1.9.0 (L-1): a fallback is kept as well - no new attempt for 15 minutes
    _cache = data;
    _lastFetchTime = now();
    return data;
  }

  static Future<WeatherData> _fetchFromDevice({required bool askPermission}) async {
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return _fallbackData('Location disabled');
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        // 1.9.0 (L-1): asked only from the user's tap on the card - a build path never shows a system dialog
        if (!askPermission) return _fallbackData('Enable location for local weather', isDenied: true);
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          return _fallbackData('Enable location for local weather', isDenied: true);
        }
      }

      if (permission == LocationPermission.deniedForever) {
        return _fallbackData('Enable location in settings', isDenied: true);
      }

      final position = await Geolocator.getCurrentPosition(
        timeLimit: const Duration(seconds: 6),
      );

      final url = Uri.parse(
        'https://api.open-meteo.com/v1/forecast?latitude=${position.latitude}&longitude=${position.longitude}&current=temperature_2m,relative_humidity_2m,weather_code,wind_speed_10m',
      );

      final response = await http.get(url).timeout(const Duration(seconds: 6));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final current = data['current'];

        final double temp = (current['temperature_2m'] as num).toDouble();
        final int humidity = (current['relative_humidity_2m'] as num).toInt();
        final double wind = (current['wind_speed_10m'] as num).toDouble();
        final int code = (current['weather_code'] as num).toInt();

        final info = _interpretWeatherCode(code);

        return WeatherData(
          tempC: temp,
          condition: info.condition,
          icon: info.icon,
          humidity: humidity,
          windSpeedKmH: wind,
          locationName: 'Local Weather',
        );
      }
    } catch (e) {
      debugPrint('WeatherService error: $e');
    }

    return _fallbackData('Weather offline');
  }

  static WeatherData _fallbackData(String message, {bool isDenied = false}) {
    return WeatherData(
      tempC: 28.0,
      condition: message,
      icon: Icons.wb_sunny_outlined,
      humidity: 45,
      windSpeedKmH: 12.0,
      locationName: 'Default Region',
      isPermissionDenied: isDenied,
    );
  }

  static ({String condition, IconData icon}) _interpretWeatherCode(int code) {
    if (code == 0) {
      return (condition: 'Clear Sky', icon: Icons.wb_sunny_outlined);
    } else if (code >= 1 && code <= 3) {
      return (condition: 'Partly Cloudy', icon: Icons.cloud_outlined);
    } else if (code == 45 || code == 48) {
      return (condition: 'Foggy', icon: Icons.cloud_outlined);
    } else if ((code >= 51 && code <= 67) || (code >= 80 && code <= 82)) {
      return (condition: 'Rainy', icon: Icons.grain_outlined);
    } else if (code >= 71 && code <= 77) {
      return (condition: 'Snowy', icon: Icons.ac_unit_outlined);
    } else if (code >= 95) {
      return (condition: 'Thunderstorm', icon: Icons.thunderstorm_outlined);
    }
    return (condition: 'Clear Sky', icon: Icons.wb_sunny_outlined);
  }
}
