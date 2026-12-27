import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../models/cctv_models.dart';

class MulticastLockHelper {
  static const MethodChannel _channel = MethodChannel('com.camconfig.cctv/multicast');

  static Future<void> acquire() async {
    try {
      await _channel.invokeMethod<bool>('acquire');
    } on MissingPluginException {
      // Non-Android / unit test environment
    } on PlatformException {
      // Ignore if device restricts multicast lock
    }
  }

  static Future<void> release() async {
    try {
      await _channel.invokeMethod<bool>('release');
    } on MissingPluginException {
      // Non-Android / unit test environment
    } on PlatformException {
      // Ignore
    }
  }
}

class NetworkUtils {
  NetworkUtils._();

  static const List<int> cctvProbePorts = [80, 554, 8000, 8080, 37777, 8899, 443, 34567];
  static const List<int> quickScanPorts = [80, 554, 8000, 8080, 37777, 8899];

  /// Detects the phone's active local Wi-Fi / LAN IPv4 address.
  static Future<LocalWifiInfo?> getLocalWifiInfo() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: false,
      );

      final candidates = <LocalWifiInfo>[];
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          final ip = addr.address;
          final prefix = IpUtils.subnetPrefix24(ip);
          if (prefix == null) continue;
          candidates.add(
            LocalWifiInfo(
              localIp: ip,
              subnetPrefix: prefix,
              interfaceName: iface.name,
              isPrivateWifi: IpUtils.isPrivateIpv4(ip),
            ),
          );
        }
      }

      if (candidates.isEmpty) return null;

      // Prefer wlan / wifi / eth private LAN interfaces over cellular rmnet/ccmni
      candidates.sort((a, b) {
        int score(LocalWifiInfo info) {
          var s = 0;
          final name = info.interfaceName.toLowerCase();
          if (name.contains('wlan') || name.contains('wifi') || name.contains('en')) s += 50;
          if (name.contains('eth') || name.contains('ap')) s += 35;
          if (info.isPrivateWifi) s += 30;
          if (info.localIp.startsWith('192.168.')) s += 20;
          if (name.contains('rmnet') || name.contains('ccmni') || name.contains('tun')) s -= 60;
          return s;
        }

        return score(b).compareTo(score(a));
      });

      return candidates.first;
    } catch (_) {
      return null;
    }
  }

  /// Checks whether a TCP port is reachable and returns round-trip ms or null.
  static Future<int?> probePort(
    String host,
    int port, {
    Duration timeout = const Duration(milliseconds: 450),
  }) async {
    final stopwatch = Stopwatch()..start();
    Socket? socket;
    try {
      socket = await Socket.connect(host, port, timeout: timeout);
      stopwatch.stop();
      return stopwatch.elapsedMilliseconds;
    } catch (_) {
      return null;
    } finally {
      socket?.destroy();
    }
  }

  /// Checks multiple CCTV ports on a single host and returns open ports.
  static Future<SubnetHostResult?> probeHostPorts(
    String host, {
    List<int> ports = cctvProbePorts,
    Duration timeout = const Duration(milliseconds: 380),
  }) async {
    final futures = ports.map((port) async {
      final ms = await probePort(host, port, timeout: timeout);
      return (port: port, ms: ms);
    }).toList();

    final results = await Future.wait(futures);
    final openPorts = <int>[];
    int? bestMs;
    for (final r in results) {
      if (r.ms != null) {
        openPorts.add(r.port);
        if (bestMs == null || r.ms! < bestMs) {
          bestMs = r.ms;
        }
      }
    }
    if (openPorts.isEmpty) return null;
    openPorts.sort();
    return SubnetHostResult(
      ip: host,
      openPorts: openPorts,
      responseMs: bestMs ?? 0,
    );
  }

  /// Scans a /24 subnet with bounded concurrency so phones stay snappy.
  static Future<List<SubnetHostResult>> scanSubnet({
    required String subnet24,
    List<int> ports = quickScanPorts,
    int concurrency = 28,
    Duration timeout = const Duration(milliseconds: 350),
    void Function(int done, int total, SubnetHostResult? found)? onProgress,
    bool Function()? isCancelled,
  }) async {
    const total = 254;
    final found = <SubnetHostResult>[];
    var nextHost = 1;
    var done = 0;

    Future<void> worker() async {
      while (true) {
        if (isCancelled?.call() == true) break;
        final host = nextHost;
        if (host > total) break;
        nextHost++;

        final ip = '$subnet24.$host';
        final result = await probeHostPorts(ip, ports: ports, timeout: timeout);
        done++;
        if (result != null) {
          found.add(result);
        }
        onProgress?.call(done, total, result);
      }
    }

    final workerCount = concurrency.clamp(1, 64);
    await Future.wait(List.generate(workerCount, (_) => worker()));
    found.sort((a, b) {
      final aLast = int.tryParse(a.ip.split('.').last) ?? 0;
      final bLast = int.tryParse(b.ip.split('.').last) ?? 0;
      return aLast.compareTo(bLast);
    });
    return found;
  }
}
