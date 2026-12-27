import 'package:flutter/foundation.dart';

import '../models/cctv_models.dart';
import 'demo_service.dart';
import 'network_utils.dart';
import 'onvif_discovery.dart';
import 'onvif_soap_client.dart';
import 'storage_service.dart';

class CctvController extends ChangeNotifier {
  CctvController({
    StorageService? storage,
    DemoService? demoService,
  })  : _storage = storage ?? StorageService(),
        _demo = demoService ?? DemoService();

  final StorageService _storage;
  final DemoService _demo;

  LocalWifiInfo? wifiInfo;
  bool isScanning = false;
  bool _cancelScan = false;
  String scanStatus = '';
  double scanProgress = 0;

  bool demoMode = false;
  bool allowSelfSignedLocal = true;

  final List<CctvDevice> _realDevices = [];
  // Session-only credentials (never written to disk in plaintext)
  final Map<String, ({String username, String password})> _sessionCreds = {};

  Future<void> init() async {
    demoMode = await _storage.loadDemoMode();
    allowSelfSignedLocal = await _storage.loadAllowSelfSigned();
    final saved = await _storage.loadSavedDevices();
    _realDevices
      ..clear()
      ..addAll(saved);
    await refreshWifiInfo();
    notifyListeners();
  }

  List<CctvDevice> get devices {
    final source = demoMode ? _demo.devices : _realDevices;
    return source.map((d) {
      final creds = _sessionCreds[d.id];
      if (creds != null && !d.isDemo) {
        return d.copyWith(username: creds.username, password: creds.password);
      }
      return d;
    }).toList();
  }

  List<CctvDevice> get nvrDevices =>
      devices.where((d) => d.type == CctvDeviceType.nvr || d.isBookmarkedNvr).toList();

  Set<String> get knownIps => {
        if (wifiInfo != null) wifiInfo!.localIp,
        ...devices.map((d) => d.ip),
      };

  Future<void> refreshWifiInfo() async {
    wifiInfo = await NetworkUtils.getLocalWifiInfo();
    notifyListeners();
  }

  Future<void> setDemoMode(bool enabled) async {
    demoMode = enabled;
    await _storage.saveDemoMode(enabled);
    notifyListeners();
  }

  Future<void> setAllowSelfSignedLocal(bool allow) async {
    allowSelfSignedLocal = allow;
    await _storage.saveAllowSelfSigned(allow);
    notifyListeners();
  }

  void cancelScan() {
    _cancelScan = true;
    scanStatus = 'Stopping scan...';
    notifyListeners();
  }

  Future<void> scanWifi({bool deepSubnetScan = true}) async {
    if (isScanning) return;
    _cancelScan = false;
    isScanning = true;
    scanProgress = 0.05;
    scanStatus = 'Wi-Fi check ho raha hai...';
    notifyListeners();

    try {
      if (demoMode) {
        scanStatus = 'Demo devices load ho rahe hain...';
        scanProgress = 0.5;
        notifyListeners();
        await Future<void>.delayed(const Duration(milliseconds: 450));
        scanStatus = 'Demo scan complete (${_demo.devices.length} devices)';
        scanProgress = 1.0;
        return;
      }

      wifiInfo = await NetworkUtils.getLocalWifiInfo();
      if (wifiInfo == null || !wifiInfo!.isPrivateWifi) {
        scanStatus = 'Wi-Fi connected nahi hai. Same Wi-Fi se connect karke retry karein.';
        scanProgress = 0;
        return;
      }

      final found = await OnvifDiscoveryService.scanSameWifi(
        wifi: wifiInfo!,
        deepSubnetScan: deepSubnetScan,
        isCancelled: () => _cancelScan,
        onStatus: (status, progress) {
          scanStatus = status;
          scanProgress = progress;
          notifyListeners();
        },
        onDeviceFound: (device) {
          _upsertRealDevice(device, persist: false);
          notifyListeners();
        },
      );

      for (final d in found) {
        _upsertRealDevice(d, persist: false);
      }
      await _storage.saveDevices(_realDevices);
      scanStatus = found.isEmpty
          ? 'Koi ONVIF device nahi mila. Manual IP add karein ya Demo Mode try karein.'
          : '${found.length} device(s) same Wi-Fi par mile.';
      scanProgress = 1.0;
    } finally {
      isScanning = false;
      notifyListeners();
    }
  }

  void _upsertRealDevice(CctvDevice incoming, {bool persist = true}) {
    final idx = _realDevices.indexWhere((d) => d.ip == incoming.ip || d.id == incoming.id);
    if (idx >= 0) {
      final existing = _realDevices[idx];
      final mergedPorts = {...existing.openPorts, ...incoming.openPorts}.toList()..sort();
      _realDevices[idx] = existing.copyWith(
        onvifPort: incoming.onvifPort,
        httpPort: incoming.httpPort,
        useHttps: incoming.useHttps,
        name: existing.discoverySource == DiscoverySource.manual && existing.name != 'IP Device'
            ? existing.name
            : (incoming.name != 'IP Device' ? incoming.name : existing.name),
        manufacturer:
            incoming.manufacturer != 'Unknown' ? incoming.manufacturer : existing.manufacturer,
        model: incoming.model.isNotEmpty ? incoming.model : existing.model,
        type: incoming.type != CctvDeviceType.unknown ? incoming.type : existing.type,
        discoverySource: incoming.discoverySource == DiscoverySource.wsDiscovery
            ? DiscoverySource.wsDiscovery
            : existing.discoverySource,
        openPorts: mergedPorts,
        xAddrs: incoming.xAddrs.isNotEmpty ? incoming.xAddrs : existing.xAddrs,
        scopes: incoming.scopes.isNotEmpty ? incoming.scopes : existing.scopes,
        isOnline: true,
        lastSeen: DateTime.now(),
      );
    } else {
      _realDevices.add(incoming);
    }
    if (persist) {
      _storage.saveDevices(_realDevices);
    }
  }

  Future<CctvDevice> addManualDevice({
    required String ip,
    int onvifPort = 80,
    int httpPort = 80,
    bool useHttps = false,
    String name = '',
    CctvDeviceType type = CctvDeviceType.unknown,
    String username = 'admin',
    String password = '',
    bool bookmarkNvr = false,
  }) async {
    final cleanIp = ip.trim();
    final id = '${cleanIp}_$onvifPort';
    final device = CctvDevice(
      id: id,
      ip: cleanIp,
      onvifPort: onvifPort,
      httpPort: httpPort,
      useHttps: useHttps,
      name: name.trim().isNotEmpty
          ? name.trim()
          : (type == CctvDeviceType.nvr ? 'NVR ($cleanIp)' : 'CCTV ($cleanIp)'),
      type: type,
      discoverySource: DiscoverySource.manual,
      username: username.trim().isNotEmpty ? username.trim() : 'admin',
      password: password,
      isBookmarkedNvr: bookmarkNvr || type == CctvDeviceType.nvr,
      openPorts: {onvifPort, httpPort}.toList()..sort(),
      lastSeen: DateTime.now(),
    );

    if (demoMode) {
      demoMode = false;
      await _storage.saveDemoMode(false);
    }

    _sessionCreds[device.id] = (username: device.username, password: device.password);
    _upsertRealDevice(device);
    notifyListeners();
    return device;
  }

  Future<void> removeDevice(CctvDevice device) async {
    if (device.isDemo) return;
    _realDevices.removeWhere((d) => d.id == device.id);
    _sessionCreds.remove(device.id);
    await _storage.saveDevices(_realDevices);
    notifyListeners();
  }

  Future<void> toggleNvrBookmark(CctvDevice device) async {
    if (device.isDemo) return;
    final idx = _realDevices.indexWhere((d) => d.id == device.id);
    if (idx < 0) return;
    final cur = _realDevices[idx];
    _realDevices[idx] = cur.copyWith(isBookmarkedNvr: !cur.isBookmarkedNvr);
    await _storage.saveDevices(_realDevices);
    notifyListeners();
  }

  void updateCredentials(CctvDevice device, String username, String password) {
    _sessionCreds[device.id] = (username: username.trim(), password: password);
    if (!device.isDemo) {
      final idx = _realDevices.indexWhere((d) => d.id == device.id);
      if (idx >= 0) {
        _realDevices[idx] = _realDevices[idx].copyWith(username: username.trim());
        _storage.saveDevices(_realDevices);
      }
    }
    notifyListeners();
  }

  CctvDevice resolveDevice(CctvDevice device) {
    final list = device.isDemo ? _demo.devices : _realDevices;
    final found = list.where((d) => d.id == device.id).firstOrNull ?? device;
    final creds = _sessionCreds[found.id];
    if (creds != null && !found.isDemo) {
      return found.copyWith(username: creds.username, password: creds.password);
    }
    return found;
  }

  OnvifSoapClient _clientFor(CctvDevice device) {
    return OnvifSoapClient(
      device: resolveDevice(device),
      allowSelfSignedLocal: allowSelfSignedLocal,
    );
  }

  Future<DeviceOverviewData> loadDeviceOverview(CctvDevice device) async {
    final resolved = resolveDevice(device);
    if (resolved.isDemo) {
      return _demo.loadOverview(resolved);
    }

    final client = _clientFor(resolved);
    final warnings = <String>[];
    var updatedDevice = resolved;
    var authError = false;

    try {
      updatedDevice = await client.probeDeviceBasicInfo();
      _upsertRealDevice(updatedDevice);
    } on OnvifException catch (e) {
      if (e.isAuthError) {
        authError = true;
      }
      warnings.add(e.message);
    }

    NetworkConfig? network;
    try {
      network = await client.getNetworkConfig();
    } on OnvifException catch (e) {
      if (e.isAuthError) authError = true;
      if (!authError) warnings.add('Network read: ${e.message}');
    }

    List<MediaProfile> profiles = const [];
    try {
      profiles = await client.getMediaProfiles();
    } on OnvifException catch (e) {
      if (e.isAuthError) authError = true;
      if (!authError) warnings.add('Stream profiles: ${e.message}');
    }

    ImagingSettings? imaging;
    final vsToken = profiles.isNotEmpty ? profiles.first.videoSourceToken : '';
    if (vsToken.isNotEmpty && !authError) {
      imaging = await client.getImagingSettings(vsToken);
    }

    String hostname = '';
    List<OsdConfig> osds = const [];
    DateTime? deviceTime;
    if (!authError) {
      hostname = await client.getHostname();
      osds = await client.getOsds();
      deviceTime = await client.getSystemDateAndTime();
    }

    notifyListeners();
    return DeviceOverviewData(
      device: updatedDevice,
      network: network,
      profiles: profiles,
      imaging: imaging,
      hostname: hostname,
      osds: osds,
      deviceTimeUtc: deviceTime,
      warnings: warnings,
      authError: authError,
    );
  }

  Future<EncoderOptions> loadEncoderOptions(CctvDevice device, MediaProfile profile) {
    final resolved = resolveDevice(device);
    if (resolved.isDemo) return _demo.getEncoderOptions(resolved, profile);
    return _clientFor(resolved).getVideoEncoderOptions(profile);
  }

  Future<Uint8List> fetchSnapshot(CctvDevice device, String snapshotUrl) {
    return _clientFor(device).fetchSnapshotBytes(snapshotUrl);
  }

  Future<({CctvDevice updatedDevice, bool rebootNeeded})> applyNetworkConfig(
    CctvDevice device,
    NetworkConfig config,
  ) async {
    final resolved = resolveDevice(device);
    if (resolved.isDemo) {
      final updated = await _demo.applyNetworkConfig(resolved, config);
      notifyListeners();
      return (updatedDevice: updated, rebootNeeded: false);
    }

    final rebootNeeded = await _clientFor(resolved).setNetworkConfig(config);
    final nextIp = config.dhcp ? resolved.ip : config.ipAddress.trim();
    final updated = resolved.copyWith(
      ip: nextIp,
      xAddrs: resolved.xAddrs
          .map((addr) {
            final uri = Uri.tryParse(addr);
            if (uri == null) return addr;
            return uri.replace(host: nextIp).toString();
          })
          .toList(),
      lastSeen: DateTime.now(),
    );

    final idx = _realDevices.indexWhere((d) => d.id == resolved.id);
    if (idx >= 0) {
      _realDevices[idx] = updated;
      await _storage.saveDevices(_realDevices);
    }
    notifyListeners();
    return (updatedDevice: updated, rebootNeeded: rebootNeeded);
  }

  Future<void> applyEncoderConfig(CctvDevice device, MediaProfile profile) async {
    final resolved = resolveDevice(device);
    if (resolved.isDemo) {
      await _demo.applyEncoderConfig(resolved, profile);
      return;
    }
    await _clientFor(resolved).setVideoEncoderConfiguration(profile);
  }

  Future<void> applyImagingConfig(
    CctvDevice device,
    String videoSourceToken,
    ImagingSettings settings,
  ) async {
    final resolved = resolveDevice(device);
    if (resolved.isDemo) {
      await _demo.applyImagingConfig(resolved, settings);
      return;
    }
    await _clientFor(resolved).setImagingSettings(videoSourceToken, settings);
  }

  Future<void> applyHostname(CctvDevice device, String hostname) async {
    final resolved = resolveDevice(device);
    if (resolved.isDemo) {
      await _demo.applyHostname(resolved, hostname);
      return;
    }
    await _clientFor(resolved).setHostname(hostname);
  }

  Future<void> applyOsd(CctvDevice device, OsdConfig osd) async {
    final resolved = resolveDevice(device);
    if (resolved.isDemo) {
      await _demo.applyOsd(resolved, osd);
      return;
    }
    await _clientFor(resolved).setOsdText(osd);
  }

  Future<void> syncTimeWithPhone(CctvDevice device) async {
    final resolved = resolveDevice(device);
    if (resolved.isDemo) {
      await Future<void>.delayed(const Duration(milliseconds: 220));
      return;
    }
    await _clientFor(resolved).setSystemDateAndTime(DateTime.now().toUtc());
  }

  Future<String> rebootDevice(CctvDevice device) async {
    final resolved = resolveDevice(device);
    if (resolved.isDemo) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      return 'Demo reboot simulated successfully.';
    }
    return _clientFor(resolved).reboot();
  }

  Future<void> clearAllSavedData() async {
    _realDevices.clear();
    _sessionCreds.clear();
    await _storage.clearAll();
    demoMode = false;
    notifyListeners();
  }
}
