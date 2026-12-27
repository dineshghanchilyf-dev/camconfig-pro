import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/cctv_models.dart';

class StorageService {
  static const String _savedDevicesKey = 'saved_cctv_devices_v1';
  static const String _demoModeKey = 'demo_mode_enabled_v1';
  static const String _allowSelfSignedKey = 'allow_self_signed_local_v1';

  Future<List<CctvDevice>> loadSavedDevices() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_savedDevicesKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(CctvDevice.fromJson)
          .where((d) => d.ip.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveDevices(List<CctvDevice> devices) async {
    final prefs = await SharedPreferences.getInstance();
    final clean = devices.where((d) => !d.isDemo).map((d) => d.toJson()).toList();
    await prefs.setString(_savedDevicesKey, jsonEncode(clean));
  }

  Future<bool> loadDemoMode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_demoModeKey) ?? false;
  }

  Future<void> saveDemoMode(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_demoModeKey, enabled);
  }

  Future<bool> loadAllowSelfSigned() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_allowSelfSignedKey) ?? true;
  }

  Future<void> saveAllowSelfSigned(bool allow) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_allowSelfSignedKey, allow);
  }

  Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_savedDevicesKey);
    await prefs.remove(_demoModeKey);
  }
}
