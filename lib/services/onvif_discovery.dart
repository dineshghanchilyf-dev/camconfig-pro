import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:xml/xml.dart';

import '../models/cctv_models.dart';
import 'network_utils.dart';
import 'onvif_soap_client.dart';

class OnvifDiscoveryService {
  OnvifDiscoveryService._();

  static const String _multicastAddr = '239.255.255.250';
  static const int _wsDiscoveryPort = 3702;

  static String _uuidV4() {
    final rng = Random.secure();
    String hex(int n) => List.generate(n, (_) => rng.nextInt(16).toRadixString(16)).join();
    return '${hex(8)}-${hex(4)}-4${hex(3)}-${(8 + rng.nextInt(4)).toRadixString(16)}${hex(3)}-${hex(12)}';
  }

  static String buildProbeXml({String types = 'dn:NetworkVideoTransmitter'}) {
    return '''<?xml version="1.0" encoding="utf-8"?>
<e:Envelope xmlns:e="http://www.w3.org/2003/05/soap-envelope"
  xmlns:w="http://schemas.xmlsoap.org/ws/2004/08/addressing"
  xmlns:d="http://schemas.xmlsoap.org/ws/2005/04/discovery"
  xmlns:dn="http://www.onvif.org/ver10/network/wsdl"
  xmlns:tds="http://www.onvif.org/ver10/device/wsdl">
  <e:Header>
    <w:MessageID>uuid:${_uuidV4()}</w:MessageID>
    <w:To e:mustUnderstand="true">urn:schemas-xmlsoap-org:ws:2005:04:discovery</w:To>
    <w:Action a:mustUnderstand="true" xmlns:a="http://www.w3.org/2003/05/soap-envelope">http://schemas.xmlsoap.org/ws/2005/04/discovery/Probe</w:Action>
  </e:Header>
  <e:Body>
    <d:Probe>
      <d:Types>$types</d:Types>
    </d:Probe>
  </e:Body>
</e:Envelope>''';
  }

  /// Parses an ONVIF WS-Discovery ProbeMatch XML payload into a CctvDevice.
  static CctvDevice? parseProbeMatchXml(String xmlText, {String? fallbackIp}) {
    try {
      final doc = XmlDocument.parse(xmlText);
      final matchEl = doc.descendants
          .whereType<XmlElement>()
          .where((e) => e.name.local == 'ProbeMatch')
          .firstOrNull;
      if (matchEl == null) return null;

      String textOf(String local) {
        final el = matchEl.descendants.whereType<XmlElement>().where((e) => e.name.local == local).firstOrNull;
        return el?.innerText.trim() ?? '';
      }

      final xAddrsRaw = textOf('XAddrs');
      final typesRaw = textOf('Types');
      final scopesRaw = textOf('Scopes');
      final xAddrs = xAddrsRaw.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
      final scopes = scopesRaw.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();

      String? ip = fallbackIp;
      int onvifPort = 80;
      bool useHttps = false;
      for (final x in xAddrs) {
        final uri = Uri.tryParse(x);
        if (uri != null && uri.host.isNotEmpty && IpUtils.isValidIpv4(uri.host)) {
          ip = uri.host;
          useHttps = uri.scheme.toLowerCase() == 'https';
          onvifPort = uri.hasPort ? uri.port : (useHttps ? 443 : 80);
          break;
        }
      }
      if (ip == null || ip.isEmpty) return null;

      String? nameFromScope;
      String? hwFromScope;
      for (final scope in scopes) {
        final decoded = Uri.decodeComponent(scope);
        final lower = decoded.toLowerCase();
        if (lower.startsWith('onvif://www.onvif.org/name/')) {
          nameFromScope = decoded.substring('onvif://www.onvif.org/name/'.length).replaceAll('_', ' ');
        } else if (lower.startsWith('onvif://www.onvif.org/hardware/')) {
          hwFromScope = decoded.substring('onvif://www.onvif.org/hardware/'.length);
        }
      }

      final combined = '$typesRaw $scopesRaw ${nameFromScope ?? ''} ${hwFromScope ?? ''}'.toLowerCase();
      CctvDeviceType type = CctvDeviceType.camera;
      if (combined.contains('nvr') ||
          combined.contains('dvr') ||
          combined.contains('xvr') ||
          combined.contains('networkvideostorage') ||
          combined.contains('recorder')) {
        type = CctvDeviceType.nvr;
      }

      final displayName = (nameFromScope != null && nameFromScope.trim().isNotEmpty)
          ? nameFromScope.trim()
          : (hwFromScope != null && hwFromScope.trim().isNotEmpty ? hwFromScope.trim() : 'ONVIF Device');

      return CctvDevice(
        id: '${ip}_$onvifPort',
        ip: ip,
        onvifPort: onvifPort,
        httpPort: onvifPort == 8899 || onvifPort == 8080 ? 80 : onvifPort,
        useHttps: useHttps,
        name: displayName,
        model: hwFromScope ?? '',
        type: type,
        discoverySource: DiscoverySource.wsDiscovery,
        xAddrs: xAddrs,
        scopes: scopes,
        openPorts: [onvifPort],
        lastSeen: DateTime.now(),
      );
    } catch (_) {
      return null;
    }
  }

  /// Runs real UDP Multicast WS-Discovery on the same Wi-Fi network.
  static Future<List<CctvDevice>> discoverWsDiscovery({
    Duration timeout = const Duration(seconds: 3),
    void Function(CctvDevice device)? onDeviceFound,
  }) async {
    final devices = <String, CctvDevice>{};
    await MulticastLockHelper.acquire();
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0, reuseAddress: true);
      socket.broadcastEnabled = true;
      socket.multicastHops = 2;

      final target = InternetAddress(_multicastAddr);
      final probes = [
        utf8.encode(buildProbeXml(types: 'dn:NetworkVideoTransmitter')),
        utf8.encode(buildProbeXml(types: 'tds:Device')),
      ];

      final sub = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = socket?.receive();
        if (datagram == null) return;
        final xml = utf8.decode(datagram.data, allowMalformed: true);
        final parsed = parseProbeMatchXml(xml, fallbackIp: datagram.address.address);
        if (parsed != null && !devices.containsKey(parsed.ip)) {
          devices[parsed.ip] = parsed;
          onDeviceFound?.call(parsed);
        }
      });

      for (final p in probes) {
        socket.send(p, target, _wsDiscoveryPort);
      }

      // Send a second wave after 900ms for Wi-Fi cameras that sleep slightly
      await Future<void>.delayed(const Duration(milliseconds: 900));
      for (final p in probes) {
        socket.send(p, target, _wsDiscoveryPort);
      }

      final remaining = timeout - const Duration(milliseconds: 900);
      if (remaining > Duration.zero) {
        await Future<void>.delayed(remaining);
      }
      await sub.cancel();
    } catch (_) {
      // Some networks/emulators restrict multicast; caller runs subnet fallback.
    } finally {
      socket?.close();
      await MulticastLockHelper.release();
    }
    return devices.values.toList();
  }

  /// Combines WS-Discovery multicast + smart Wi-Fi /24 subnet port scan fallback.
  static Future<List<CctvDevice>> scanSameWifi({
    required LocalWifiInfo wifi,
    bool deepSubnetScan = true,
    void Function(String status, double progress)? onStatus,
    void Function(CctvDevice device)? onDeviceFound,
    bool Function()? isCancelled,
  }) async {
    final map = <String, CctvDevice>{};

    onStatus?.call('ONVIF multicast discovery chal raha hai...', 0.15);
    final wsDevices = await discoverWsDiscovery(
      timeout: const Duration(milliseconds: 2800),
      onDeviceFound: (device) {
        map[device.ip] = device;
        onDeviceFound?.call(device);
      },
    );
    for (final d in wsDevices) {
      map[d.ip] = d;
    }

    if (isCancelled?.call() == true || !deepSubnetScan) {
      onStatus?.call('Scan complete', 1.0);
      return map.values.toList();
    }

    onStatus?.call('Wi-Fi subnet ${wifi.cidrLabel} scan ho raha hai...', 0.3);
    final hosts = await NetworkUtils.scanSubnet(
      subnet24: wifi.subnetPrefix,
      ports: NetworkUtils.cctvProbePorts,
      concurrency: 28,
      timeout: const Duration(milliseconds: 350),
      isCancelled: isCancelled,
      onProgress: (done, total, found) {
        final pct = 0.3 + (done / total) * 0.65;
        onStatus?.call('Scanning ${wifi.subnetPrefix}.$done ($done/$total)...', pct);
        if (found != null && found.ip != wifi.localIp && !map.containsKey(found.ip)) {
          if (found.looksLikeCctv) {
            final guessedType = (found.openPorts.contains(37777) ||
                    found.openPorts.contains(8000) ||
                    found.openPorts.contains(34567)) &&
                !found.openPorts.contains(8899)
                ? CctvDeviceType.unknown
                : CctvDeviceType.camera;
            final candidate = CctvDevice(
              id: '${found.ip}_${found.openPorts.first}',
              ip: found.ip,
              onvifPort: found.openPorts.contains(8899)
                  ? 8899
                  : (found.openPorts.contains(80)
                      ? 80
                      : (found.openPorts.contains(8080) ? 8080 : found.openPorts.first)),
              httpPort: found.openPorts.contains(80)
                  ? 80
                  : (found.openPorts.contains(8080)
                      ? 8080
                      : (found.openPorts.contains(443) ? 443 : 80)),
              useHttps: !found.openPorts.contains(80) &&
                  !found.openPorts.contains(8080) &&
                  found.openPorts.contains(443),
              name: 'LAN CCTV (${found.ip})',
              type: guessedType,
              discoverySource: DiscoverySource.subnetScan,
              openPorts: found.openPorts,
              lastSeen: DateTime.now(),
            );
            map[candidate.ip] = candidate;
            onDeviceFound?.call(candidate);
          }
        }
      },
    );

    // Enrich existing WS-Discovery devices with open port info
    for (final h in hosts) {
      final existing = map[h.ip];
      if (existing != null) {
        final mergedPorts = {...existing.openPorts, ...h.openPorts}.toList()..sort();
        map[h.ip] = existing.copyWith(openPorts: mergedPorts);
      }
    }

    onStatus?.call('ONVIF device details check ho rahi hain...', 0.96);
    for (final entry in map.entries.toList()) {
      if (isCancelled?.call() == true) break;
      final d = entry.value;
      if (d.discoverySource == DiscoverySource.subnetScan) {
        try {
          final client = OnvifSoapClient(device: d, timeout: const Duration(milliseconds: 1200));
          final dt = await client.getSystemDateAndTime();
          if (dt != null) {
            map[entry.key] = d.copyWith(discoverySource: DiscoverySource.wsDiscovery);
          }
        } catch (_) {
          // Keep as subnetScan device
        }
      }
    }

    onStatus?.call('Scan complete (${map.length} devices found)', 1.0);
    return map.values.toList();
  }
}
