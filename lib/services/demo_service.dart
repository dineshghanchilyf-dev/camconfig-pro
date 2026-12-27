import '../models/cctv_models.dart';

class _DemoDeviceState {
  _DemoDeviceState({
    required this.network,
    required this.profiles,
    required this.imaging,
    required this.hostname,
    required this.osds,
  });

  NetworkConfig network;
  List<MediaProfile> profiles;
  ImagingSettings imaging;
  String hostname;
  List<OsdConfig> osds;
}

/// Stateful in-memory demo environment so technicians can try every feature
/// (IP change, NVR preview, video/image/OSD settings, time sync, reboot)
/// without needing physical cameras connected.
class DemoService {
  DemoService() {
    _seed();
  }

  final List<CctvDevice> _devices = [];
  final Map<String, _DemoDeviceState> _states = {};

  void _seed() {
    final now = DateTime.now();
    _devices.clear();
    _states.clear();

    final nvr = CctvDevice(
      id: 'demo_nvr_1',
      ip: '192.168.1.250',
      onvifPort: 80,
      httpPort: 80,
      name: 'CP Plus 8CH NVR (Main Office)',
      manufacturer: 'CP Plus',
      model: 'CP-UNR-4K2082-V3',
      firmwareVersion: 'V4.002.0000001.2',
      serialNumber: 'CPU2026NVR00881',
      hardwareId: 'HW-NVR-8CH',
      type: CctvDeviceType.nvr,
      discoverySource: DiscoverySource.demo,
      openPorts: const [80, 554, 37777, 443],
      username: 'admin',
      isDemo: true,
      isBookmarkedNvr: true,
      lastSeen: now,
    );

    final cam1 = CctvDevice(
      id: 'demo_cam_1',
      ip: '192.168.1.108',
      onvifPort: 80,
      httpPort: 80,
      name: 'Hikvision Bullet Cam (Main Gate)',
      manufacturer: 'Hikvision',
      model: 'DS-2CD1043G2-I',
      firmwareVersion: 'V5.7.15',
      serialNumber: 'HK2026IPC01081',
      hardwareId: 'HW-IPC-4MP',
      type: CctvDeviceType.camera,
      discoverySource: DiscoverySource.demo,
      openPorts: const [80, 554, 8000, 443],
      username: 'admin',
      isDemo: true,
      lastSeen: now,
    );

    final cam2 = CctvDevice(
      id: 'demo_cam_2',
      ip: '192.168.1.109',
      onvifPort: 80,
      httpPort: 80,
      name: 'Dahua Dome Cam (Reception)',
      manufacturer: 'Dahua',
      model: 'IPC-HDW1431T1-A',
      firmwareVersion: 'V2.820.0000000.48',
      serialNumber: 'DH2026DOM01092',
      hardwareId: 'HW-DOME-4MP',
      type: CctvDeviceType.camera,
      discoverySource: DiscoverySource.demo,
      openPorts: const [80, 554, 37777],
      username: 'admin',
      isDemo: true,
      lastSeen: now,
    );

    final cam3 = CctvDevice(
      id: 'demo_cam_3',
      ip: '192.168.1.110',
      onvifPort: 80,
      httpPort: 80,
      name: 'Uniview Outdoor Cam (Parking)',
      manufacturer: 'Uniview',
      model: 'IPC2122LB-SF28-A',
      firmwareVersion: 'IPC_Q1202-B0048P15',
      serialNumber: 'UNV2026PRK01103',
      hardwareId: 'HW-UNV-2MP',
      type: CctvDeviceType.camera,
      discoverySource: DiscoverySource.demo,
      openPorts: const [80, 554, 8899],
      username: 'admin',
      isDemo: true,
      lastSeen: now,
    );

    _devices.addAll([nvr, cam1, cam2, cam3]);

    _states[nvr.id] = _DemoDeviceState(
      network: NetworkConfig(
        interfaceToken: 'eth0',
        interfaceName: 'eth0',
        macAddress: 'C4:2F:90:AB:12:F0',
        dhcp: false,
        ipAddress: nvr.ip,
        prefixLength: 24,
        gateway: '192.168.1.1',
        dnsServers: const ['8.8.8.8', '1.1.1.1'],
      ),
      profiles: const [
        MediaProfile(
          token: 'ch1_main',
          name: 'CH1 Main Gate (Main)',
          videoSourceToken: 'vs_1',
          encoderToken: 'enc_ch1_main',
          encoding: 'H265',
          width: 2560,
          height: 1440,
          frameRateLimit: 25,
          bitrateLimit: 4096,
          govLength: 50,
          quality: 5,
          rtspUri: 'rtsp://192.168.1.250:554/cam/realmonitor?channel=1&subtype=0',
          snapshotUri: 'http://192.168.1.250/cgi-bin/snapshot.cgi?channel=1',
        ),
        MediaProfile(
          token: 'ch2_main',
          name: 'CH2 Reception (Main)',
          videoSourceToken: 'vs_2',
          encoderToken: 'enc_ch2_main',
          encoding: 'H265',
          width: 1920,
          height: 1080,
          frameRateLimit: 25,
          bitrateLimit: 2048,
          govLength: 50,
          quality: 4,
          rtspUri: 'rtsp://192.168.1.250:554/cam/realmonitor?channel=2&subtype=0',
          snapshotUri: 'http://192.168.1.250/cgi-bin/snapshot.cgi?channel=2',
        ),
        MediaProfile(
          token: 'ch3_main',
          name: 'CH3 Parking (Main)',
          videoSourceToken: 'vs_3',
          encoderToken: 'enc_ch3_main',
          encoding: 'H264',
          width: 1920,
          height: 1080,
          frameRateLimit: 20,
          bitrateLimit: 2048,
          govLength: 40,
          quality: 4,
          rtspUri: 'rtsp://192.168.1.250:554/cam/realmonitor?channel=3&subtype=0',
          snapshotUri: 'http://192.168.1.250/cgi-bin/snapshot.cgi?channel=3',
        ),
      ],
      imaging: const ImagingSettings(supported: false),
      hostname: 'MAIN-OFFICE-NVR',
      osds: const [],
    );

    for (final cam in [cam1, cam2, cam3]) {
      final is4mp = cam.model.contains('1043') || cam.model.contains('1431');
      final shortName = cam.name.split('(').last.replaceAll(')', '');
      _states[cam.id] = _DemoDeviceState(
        network: NetworkConfig(
          interfaceToken: 'eth0',
          interfaceName: 'eth0',
          macAddress: '44:19:B6:${cam.ip.split('.').last.padLeft(2, '0')}:4A:22',
          dhcp: cam.id == 'demo_cam_3',
          ipAddress: cam.ip,
          prefixLength: 24,
          gateway: '192.168.1.1',
          dnsServers: const ['8.8.8.8', '192.168.1.1'],
        ),
        profiles: [
          MediaProfile(
            token: 'Profile_1',
            name: 'Main Stream',
            videoSourceToken: 'VideoSource_1',
            encoderToken: 'VideoEncoder_1',
            encoding: 'H265',
            width: is4mp ? 2560 : 1920,
            height: is4mp ? 1440 : 1080,
            frameRateLimit: 25,
            bitrateLimit: is4mp ? 4096 : 2048,
            govLength: 50,
            quality: 5,
            rtspUri: 'rtsp://${cam.ip}:554/Streaming/Channels/101',
            snapshotUri: 'http://${cam.ip}/ISAPI/Streaming/channels/101/picture',
          ),
          MediaProfile(
            token: 'Profile_2',
            name: 'Sub Stream',
            videoSourceToken: 'VideoSource_1',
            encoderToken: 'VideoEncoder_2',
            encoding: 'H264',
            width: 640,
            height: 360,
            frameRateLimit: 15,
            bitrateLimit: 512,
            govLength: 30,
            quality: 3,
            rtspUri: 'rtsp://${cam.ip}:554/Streaming/Channels/102',
            snapshotUri: 'http://${cam.ip}/ISAPI/Streaming/channels/102/picture',
          ),
        ],
        imaging: const ImagingSettings(
          brightness: 52,
          contrast: 50,
          colorSaturation: 55,
          sharpness: 48,
          irCutFilter: 'AUTO',
          backlightMode: 'OFF',
          wdrMode: 'ON',
        ),
        hostname: 'CAM-${shortName.toUpperCase().replaceAll(' ', '-')}',
        osds: [
          OsdConfig(
            token: 'osd_title',
            text: shortName,
            videoSourceConfigToken: 'VideoSourceConfig_1',
            positionType: 'UpperLeft',
          ),
        ],
      );
    }
  }

  List<CctvDevice> get devices => List.unmodifiable(_devices);

  Future<DeviceOverviewData> loadOverview(CctvDevice device) async {
    await Future<void>.delayed(const Duration(milliseconds: 220));
    final state = _states[device.id];
    if (state == null) {
      return DeviceOverviewData(device: device, warnings: const ['Demo device not found.']);
    }
    return DeviceOverviewData(
      device: device,
      network: state.network,
      profiles: List.unmodifiable(state.profiles),
      imaging: state.imaging,
      hostname: state.hostname,
      osds: List.unmodifiable(state.osds),
      deviceTimeUtc: DateTime.now().toUtc(),
      warnings: const ['Demo Mode active — real camera par connect karne ke liye Demo Mode band karein.'],
    );
  }

  Future<EncoderOptions> getEncoderOptions(CctvDevice device, MediaProfile profile) async {
    await Future<void>.delayed(const Duration(milliseconds: 120));
    return const EncoderOptions(
      encodings: ['H264', 'H265', 'JPEG'],
      resolutions: [
        VideoResolution(width: 2560, height: 1440),
        VideoResolution(width: 1920, height: 1080),
        VideoResolution(width: 1280, height: 720),
        VideoResolution(width: 704, height: 576),
        VideoResolution(width: 640, height: 360),
      ],
      fpsMin: 1,
      fpsMax: 30,
      bitrateMin: 128,
      bitrateMax: 8192,
      govMin: 1,
      govMax: 150,
      qualityMin: 1,
      qualityMax: 6,
    );
  }

  Future<CctvDevice> applyNetworkConfig(CctvDevice device, NetworkConfig config) async {
    await Future<void>.delayed(const Duration(milliseconds: 350));
    final state = _states[device.id];
    final nextIp = config.dhcp ? device.ip : config.ipAddress;
    if (state != null) {
      state.network = config.copyWith(ipAddress: nextIp);
    }
    final idx = _devices.indexWhere((d) => d.id == device.id);
    final updated = device.copyWith(ip: nextIp, lastSeen: DateTime.now());
    if (idx >= 0) {
      _devices[idx] = updated;
    }
    return updated;
  }

  Future<void> applyEncoderConfig(CctvDevice device, MediaProfile profile) async {
    await Future<void>.delayed(const Duration(milliseconds: 280));
    final state = _states[device.id];
    if (state == null) return;
    final idx = state.profiles.indexWhere((p) => p.token == profile.token);
    if (idx >= 0) {
      state.profiles[idx] = profile;
    }
  }

  Future<void> applyImagingConfig(CctvDevice device, ImagingSettings settings) async {
    await Future<void>.delayed(const Duration(milliseconds: 250));
    final state = _states[device.id];
    if (state != null) {
      state.imaging = settings;
    }
  }

  Future<void> applyHostname(CctvDevice device, String hostname) async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final state = _states[device.id];
    if (state != null) {
      state.hostname = hostname.trim();
    }
  }

  Future<void> applyOsd(CctvDevice device, OsdConfig osd) async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final state = _states[device.id];
    if (state == null) return;
    final idx = state.osds.indexWhere((o) => o.token == osd.token);
    if (idx >= 0) {
      state.osds[idx] = osd;
    }
  }
}
