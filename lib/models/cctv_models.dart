import 'dart:math';

enum CctvDeviceType { camera, nvr, unknown }

enum DiscoverySource { wsDiscovery, subnetScan, manual, demo }

class IpUtils {
  IpUtils._();

  static final RegExp _ipv4Regex = RegExp(
    r'^((25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)\.){3}(25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)$',
  );

  static bool isValidIpv4(String value) => _ipv4Regex.hasMatch(value.trim());

  static int? ipToInt(String ip) {
    if (!isValidIpv4(ip)) return null;
    final parts = ip.trim().split('.').map(int.parse).toList();
    return (parts[0] << 24) | (parts[1] << 16) | (parts[2] << 8) | parts[3];
  }

  static String intToIp(int value) {
    return '${(value >> 24) & 0xFF}.${(value >> 16) & 0xFF}.${(value >> 8) & 0xFF}.${value & 0xFF}';
  }

  static String prefixToSubnetMask(int prefixLength) {
    final clamped = prefixLength.clamp(0, 32);
    final mask = clamped == 0 ? 0 : (0xFFFFFFFF << (32 - clamped)) & 0xFFFFFFFF;
    return intToIp(mask);
  }

  static int? subnetMaskToPrefix(String mask) {
    final intVal = ipToInt(mask);
    if (intVal == null) return null;
    var seenZero = false;
    var prefix = 0;
    for (var i = 31; i >= 0; i--) {
      final bit = (intVal >> i) & 1;
      if (bit == 1) {
        if (seenZero) return null; // Non-contiguous mask
        prefix++;
      } else {
        seenZero = true;
      }
    }
    return prefix;
  }

  static String? subnetPrefix24(String ip) {
    if (!isValidIpv4(ip)) return null;
    final parts = ip.trim().split('.');
    return '${parts[0]}.${parts[1]}.${parts[2]}';
  }

  static bool isSameSubnet(String ipA, String ipB, int prefixLength) {
    final a = ipToInt(ipA);
    final b = ipToInt(ipB);
    if (a == null || b == null) return false;
    final clamped = prefixLength.clamp(0, 32);
    if (clamped == 0) return true;
    final mask = (0xFFFFFFFF << (32 - clamped)) & 0xFFFFFFFF;
    return (a & mask) == (b & mask);
  }

  static bool isPrivateIpv4(String ip) {
    final parts = ip.trim().split('.').map(int.tryParse).toList();
    if (parts.length != 4 || parts.any((e) => e == null)) return false;
    final a = parts[0]!;
    final b = parts[1]!;
    return a == 10 || (a == 172 && b >= 16 && b <= 31) || (a == 192 && b == 168);
  }

  static String? suggestFreeIp({
    required String subnet24,
    required Set<String> usedIps,
    int startHost = 101,
    int endHost = 240,
  }) {
    final normalized = usedIps.map((e) => e.trim()).toSet();
    for (var host = startHost; host <= endHost; host++) {
      final candidate = '$subnet24.$host';
      if (!normalized.contains(candidate)) return candidate;
    }
    for (var host = 2; host < startHost; host++) {
      final candidate = '$subnet24.$host';
      if (!normalized.contains(candidate)) return candidate;
    }
    return null;
  }

  static String defaultGatewayFor(String ip) {
    final prefix = subnetPrefix24(ip);
    if (prefix == null) return '192.168.1.1';
    return '$prefix.1';
  }
}

class LocalWifiInfo {
  const LocalWifiInfo({
    required this.localIp,
    required this.subnetPrefix,
    required this.interfaceName,
    required this.isPrivateWifi,
  });

  final String localIp;
  final String subnetPrefix;
  final String interfaceName;
  final bool isPrivateWifi;

  String get defaultGateway => '$subnetPrefix.1';
  String get cidrLabel => '$subnetPrefix.0/24';
}

class CctvDevice {
  const CctvDevice({
    required this.id,
    required this.ip,
    this.onvifPort = 80,
    this.httpPort = 80,
    this.useHttps = false,
    this.name = 'IP Device',
    this.manufacturer = 'Unknown',
    this.model = '',
    this.firmwareVersion = '',
    this.serialNumber = '',
    this.hardwareId = '',
    this.type = CctvDeviceType.unknown,
    this.discoverySource = DiscoverySource.manual,
    this.openPorts = const [],
    this.xAddrs = const [],
    this.scopes = const [],
    this.username = 'admin',
    this.password = '',
    this.isDemo = false,
    this.isOnline = true,
    this.isBookmarkedNvr = false,
    required this.lastSeen,
  });

  final String id;
  final String ip;
  final int onvifPort;
  final int httpPort;
  final bool useHttps;
  final String name;
  final String manufacturer;
  final String model;
  final String firmwareVersion;
  final String serialNumber;
  final String hardwareId;
  final CctvDeviceType type;
  final DiscoverySource discoverySource;
  final List<int> openPorts;
  final List<String> xAddrs;
  final List<String> scopes;
  final String username;
  final String password;
  final bool isDemo;
  final bool isOnline;
  final bool isBookmarkedNvr;
  final DateTime lastSeen;

  String get deviceServiceUrl {
    if (xAddrs.isNotEmpty) {
      final first = xAddrs.first;
      final parsed = Uri.tryParse(first);
      if (parsed != null && parsed.hasScheme && parsed.host.isNotEmpty) {
        return first;
      }
    }
    final scheme = useHttps ? 'https' : 'http';
    return '$scheme://$ip:$onvifPort/onvif/device_service';
  }

  String get webUrl {
    final scheme = useHttps ? 'https' : 'http';
    final isDefaultPort = (useHttps && httpPort == 443) || (!useHttps && httpPort == 80);
    return isDefaultPort ? '$scheme://$ip/' : '$scheme://$ip:$httpPort/';
  }

  String get brandHint {
    final lower = '$manufacturer $model $name ${scopes.join(' ')}'.toLowerCase();
    if (lower.contains('hikvision') || lower.contains('prama')) return 'Hikvision / Prama';
    if (lower.contains('cp plus') || lower.contains('cpplus') || lower.contains('orange')) return 'CP Plus';
    if (lower.contains('dahua') || lower.contains('imou')) return 'Dahua / Imou';
    if (lower.contains('uniview') || lower.contains('unv')) return 'Uniview';
    if (lower.contains('tp-link') || lower.contains('tapo') || lower.contains('vigi')) return 'TP-Link';
    if (lower.contains('ezviz')) return 'EZVIZ';
    if (lower.contains('honeywell')) return 'Honeywell';
    if (openPorts.contains(8000)) return 'Hikvision-type (8000)';
    if (openPorts.contains(37777)) return 'Dahua / CP Plus-type (37777)';
    if (openPorts.contains(34567)) return 'XM / Generic NVR (34567)';
    if (manufacturer.trim().isNotEmpty && manufacturer != 'Unknown') return manufacturer;
    return 'ONVIF Universal';
  }

  String get sourceLabel {
    switch (discoverySource) {
      case DiscoverySource.wsDiscovery:
        return 'ONVIF';
      case DiscoverySource.subnetScan:
        return 'Wi-Fi Scan';
      case DiscoverySource.manual:
        return 'Manual';
      case DiscoverySource.demo:
        return 'Demo';
    }
  }

  CctvDevice copyWith({
    String? id,
    String? ip,
    int? onvifPort,
    int? httpPort,
    bool? useHttps,
    String? name,
    String? manufacturer,
    String? model,
    String? firmwareVersion,
    String? serialNumber,
    String? hardwareId,
    CctvDeviceType? type,
    DiscoverySource? discoverySource,
    List<int>? openPorts,
    List<String>? xAddrs,
    List<String>? scopes,
    String? username,
    String? password,
    bool? isDemo,
    bool? isOnline,
    bool? isBookmarkedNvr,
    DateTime? lastSeen,
  }) {
    return CctvDevice(
      id: id ?? this.id,
      ip: ip ?? this.ip,
      onvifPort: onvifPort ?? this.onvifPort,
      httpPort: httpPort ?? this.httpPort,
      useHttps: useHttps ?? this.useHttps,
      name: name ?? this.name,
      manufacturer: manufacturer ?? this.manufacturer,
      model: model ?? this.model,
      firmwareVersion: firmwareVersion ?? this.firmwareVersion,
      serialNumber: serialNumber ?? this.serialNumber,
      hardwareId: hardwareId ?? this.hardwareId,
      type: type ?? this.type,
      discoverySource: discoverySource ?? this.discoverySource,
      openPorts: openPorts ?? this.openPorts,
      xAddrs: xAddrs ?? this.xAddrs,
      scopes: scopes ?? this.scopes,
      username: username ?? this.username,
      password: password ?? this.password,
      isDemo: isDemo ?? this.isDemo,
      isOnline: isOnline ?? this.isOnline,
      isBookmarkedNvr: isBookmarkedNvr ?? this.isBookmarkedNvr,
      lastSeen: lastSeen ?? this.lastSeen,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'ip': ip,
        'onvifPort': onvifPort,
        'httpPort': httpPort,
        'useHttps': useHttps,
        'name': name,
        'manufacturer': manufacturer,
        'model': model,
        'firmwareVersion': firmwareVersion,
        'serialNumber': serialNumber,
        'hardwareId': hardwareId,
        'type': type.name,
        'discoverySource': discoverySource.name,
        'openPorts': openPorts,
        'xAddrs': xAddrs,
        'scopes': scopes,
        'username': username,
        'isBookmarkedNvr': isBookmarkedNvr,
        'lastSeen': lastSeen.toIso8601String(),
      };

  factory CctvDevice.fromJson(Map<String, dynamic> json) {
    final typeName = json['type']?.toString() ?? 'unknown';
    final sourceName = json['discoverySource']?.toString() ?? 'manual';
    return CctvDevice(
      id: json['id']?.toString() ?? '${json['ip']}_${json['onvifPort'] ?? 80}',
      ip: json['ip']?.toString() ?? '',
      onvifPort: (json['onvifPort'] as num?)?.toInt() ?? 80,
      httpPort: (json['httpPort'] as num?)?.toInt() ?? 80,
      useHttps: json['useHttps'] == true,
      name: json['name']?.toString() ?? 'IP Device',
      manufacturer: json['manufacturer']?.toString() ?? 'Unknown',
      model: json['model']?.toString() ?? '',
      firmwareVersion: json['firmwareVersion']?.toString() ?? '',
      serialNumber: json['serialNumber']?.toString() ?? '',
      hardwareId: json['hardwareId']?.toString() ?? '',
      type: CctvDeviceType.values.firstWhere(
        (e) => e.name == typeName,
        orElse: () => CctvDeviceType.unknown,
      ),
      discoverySource: DiscoverySource.values.firstWhere(
        (e) => e.name == sourceName,
        orElse: () => DiscoverySource.manual,
      ),
      openPorts: (json['openPorts'] as List<dynamic>?)
              ?.map((e) => (e as num).toInt())
              .toList() ??
          const [],
      xAddrs: (json['xAddrs'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      scopes: (json['scopes'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      username: json['username']?.toString() ?? 'admin',
      password: '',
      isBookmarkedNvr: json['isBookmarkedNvr'] == true,
      lastSeen: DateTime.tryParse(json['lastSeen']?.toString() ?? '') ?? DateTime.now(),
    );
  }
}

class NetworkConfig {
  const NetworkConfig({
    required this.interfaceToken,
    required this.interfaceName,
    this.macAddress = '',
    this.enabled = true,
    required this.dhcp,
    required this.ipAddress,
    required this.prefixLength,
    this.gateway = '',
    this.dnsServers = const [],
    this.mtu = 1500,
  });

  final String interfaceToken;
  final String interfaceName;
  final String macAddress;
  final bool enabled;
  final bool dhcp;
  final String ipAddress;
  final int prefixLength;
  final String gateway;
  final List<String> dnsServers;
  final int mtu;

  String get subnetMask => IpUtils.prefixToSubnetMask(prefixLength);

  NetworkConfig copyWith({
    String? interfaceToken,
    String? interfaceName,
    String? macAddress,
    bool? enabled,
    bool? dhcp,
    String? ipAddress,
    int? prefixLength,
    String? gateway,
    List<String>? dnsServers,
    int? mtu,
  }) {
    return NetworkConfig(
      interfaceToken: interfaceToken ?? this.interfaceToken,
      interfaceName: interfaceName ?? this.interfaceName,
      macAddress: macAddress ?? this.macAddress,
      enabled: enabled ?? this.enabled,
      dhcp: dhcp ?? this.dhcp,
      ipAddress: ipAddress ?? this.ipAddress,
      prefixLength: prefixLength ?? this.prefixLength,
      gateway: gateway ?? this.gateway,
      dnsServers: dnsServers ?? this.dnsServers,
      mtu: mtu ?? this.mtu,
    );
  }
}

class VideoResolution {
  const VideoResolution({required this.width, required this.height});

  final int width;
  final int height;

  String get label => '${width}x$height';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is VideoResolution && other.width == width && other.height == height);

  @override
  int get hashCode => Object.hash(width, height);
}

class MediaProfile {
  const MediaProfile({
    required this.token,
    required this.name,
    this.videoSourceToken = '',
    this.encoderToken = '',
    this.encoderName = '',
    this.encoding = 'H264',
    this.width = 1920,
    this.height = 1080,
    this.frameRateLimit = 25,
    this.bitrateLimit = 2048,
    this.govLength = 50,
    this.encodingInterval = 1,
    this.quality = 4,
    this.sessionTimeout = 'PT60S',
    this.rtspUri = '',
    this.snapshotUri = '',
    this.profileType = '',
  });

  final String token;
  final String name;
  final String videoSourceToken;
  final String encoderToken;
  final String encoderName;
  final String encoding;
  final int width;
  final int height;
  final int frameRateLimit;
  final int bitrateLimit;
  final int govLength;
  final int encodingInterval;
  final double quality;
  final String sessionTimeout;
  final String rtspUri;
  final String snapshotUri;
  final String profileType;

  VideoResolution get resolution => VideoResolution(width: width, height: height);

  MediaProfile copyWith({
    String? token,
    String? name,
    String? videoSourceToken,
    String? encoderToken,
    String? encoderName,
    String? encoding,
    int? width,
    int? height,
    int? frameRateLimit,
    int? bitrateLimit,
    int? govLength,
    int? encodingInterval,
    double? quality,
    String? sessionTimeout,
    String? rtspUri,
    String? snapshotUri,
    String? profileType,
  }) {
    return MediaProfile(
      token: token ?? this.token,
      name: name ?? this.name,
      videoSourceToken: videoSourceToken ?? this.videoSourceToken,
      encoderToken: encoderToken ?? this.encoderToken,
      encoderName: encoderName ?? this.encoderName,
      encoding: encoding ?? this.encoding,
      width: width ?? this.width,
      height: height ?? this.height,
      frameRateLimit: frameRateLimit ?? this.frameRateLimit,
      bitrateLimit: bitrateLimit ?? this.bitrateLimit,
      govLength: govLength ?? this.govLength,
      encodingInterval: encodingInterval ?? this.encodingInterval,
      quality: quality ?? this.quality,
      sessionTimeout: sessionTimeout ?? this.sessionTimeout,
      rtspUri: rtspUri ?? this.rtspUri,
      snapshotUri: snapshotUri ?? this.snapshotUri,
      profileType: profileType ?? this.profileType,
    );
  }
}

class EncoderOptions {
  const EncoderOptions({
    this.encodings = const ['H264', 'H265'],
    this.resolutions = const [
      VideoResolution(width: 2560, height: 1440),
      VideoResolution(width: 1920, height: 1080),
      VideoResolution(width: 1280, height: 720),
      VideoResolution(width: 704, height: 576),
      VideoResolution(width: 640, height: 360),
    ],
    this.fpsMin = 1,
    this.fpsMax = 30,
    this.bitrateMin = 128,
    this.bitrateMax = 8192,
    this.govMin = 1,
    this.govMax = 150,
    this.qualityMin = 1,
    this.qualityMax = 6,
  });

  final List<String> encodings;
  final List<VideoResolution> resolutions;
  final int fpsMin;
  final int fpsMax;
  final int bitrateMin;
  final int bitrateMax;
  final int govMin;
  final int govMax;
  final double qualityMin;
  final double qualityMax;

  double clampQuality(double value) => value.clamp(qualityMin, max(qualityMin + 1, qualityMax));
}

class ImagingSettings {
  const ImagingSettings({
    this.brightness = 50,
    this.contrast = 50,
    this.colorSaturation = 50,
    this.sharpness = 50,
    this.irCutFilter = 'AUTO',
    this.backlightMode = 'OFF',
    this.wdrMode = 'OFF',
    this.supported = true,
  });

  final double brightness;
  final double contrast;
  final double colorSaturation;
  final double sharpness;
  final String irCutFilter; // AUTO, ON, OFF
  final String backlightMode; // ON, OFF
  final String wdrMode; // ON, OFF
  final bool supported;

  ImagingSettings copyWith({
    double? brightness,
    double? contrast,
    double? colorSaturation,
    double? sharpness,
    String? irCutFilter,
    String? backlightMode,
    String? wdrMode,
    bool? supported,
  }) {
    return ImagingSettings(
      brightness: brightness ?? this.brightness,
      contrast: contrast ?? this.contrast,
      colorSaturation: colorSaturation ?? this.colorSaturation,
      sharpness: sharpness ?? this.sharpness,
      irCutFilter: irCutFilter ?? this.irCutFilter,
      backlightMode: backlightMode ?? this.backlightMode,
      wdrMode: wdrMode ?? this.wdrMode,
      supported: supported ?? this.supported,
    );
  }
}

class OsdConfig {
  const OsdConfig({
    required this.token,
    required this.text,
    required this.videoSourceConfigToken,
    this.positionType = 'UpperLeft',
  });

  final String token;
  final String text;
  final String videoSourceConfigToken;
  final String positionType;

  OsdConfig copyWith({String? text}) {
    return OsdConfig(
      token: token,
      text: text ?? this.text,
      videoSourceConfigToken: videoSourceConfigToken,
      positionType: positionType,
    );
  }
}

class ServiceEndpoints {
  const ServiceEndpoints({
    required this.deviceUrl,
    this.mediaUrl,
    this.imagingUrl,
  });

  final String deviceUrl;
  final String? mediaUrl;
  final String? imagingUrl;
}

class DeviceOverviewData {
  const DeviceOverviewData({
    required this.device,
    this.network,
    this.profiles = const [],
    this.imaging,
    this.hostname = '',
    this.osds = const [],
    this.deviceTimeUtc,
    this.warnings = const [],
    this.authError = false,
  });

  final CctvDevice device;
  final NetworkConfig? network;
  final List<MediaProfile> profiles;
  final ImagingSettings? imaging;
  final String hostname;
  final List<OsdConfig> osds;
  final DateTime? deviceTimeUtc;
  final List<String> warnings;
  final bool authError;
}

class SubnetHostResult {
  const SubnetHostResult({
    required this.ip,
    required this.openPorts,
    required this.responseMs,
  });

  final String ip;
  final List<int> openPorts;
  final int responseMs;

  bool get looksLikeCctv =>
      openPorts.any((p) => const {554, 8000, 37777, 34567, 8899}.contains(p));
}
