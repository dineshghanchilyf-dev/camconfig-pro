import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/cctv_models.dart';
import '../services/cctv_controller.dart';
import '../services/network_utils.dart';
import '../theme/app_theme.dart';
import '../widgets/common_widgets.dart';
import 'nvr_browser_screen.dart';

class DeviceDetailScreen extends StatefulWidget {
  const DeviceDetailScreen({
    super.key,
    required this.controller,
    required this.device,
    this.initialTab = 0,
  });

  final CctvController controller;
  final CctvDevice device;
  final int initialTab;

  @override
  State<DeviceDetailScreen> createState() => _DeviceDetailScreenState();
}

class _DeviceDetailScreenState extends State<DeviceDetailScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late CctvDevice _device;

  bool _loading = true;
  bool _busy = false;
  DeviceOverviewData? _overview;
  Uint8List? _snapshotBytes;
  bool _loadingSnapshot = false;

  // Network (IP Badlein) state
  NetworkConfig? _netConfig;
  bool _dhcp = false;
  final _ipCtrl = TextEditingController();
  final _maskCtrl = TextEditingController(text: '255.255.255.0');
  final _gwCtrl = TextEditingController();
  final _dnsCtrl = TextEditingController(text: '8.8.8.8');
  final _netFormKey = GlobalKey<FormState>();

  // Camera Encoder state
  List<MediaProfile> _profiles = [];
  int _selectedProfileIdx = 0;
  EncoderOptions _encoderOptions = const EncoderOptions();
  MediaProfile? _editProfile;

  // Image & OSD state
  ImagingSettings _imaging = const ImagingSettings(supported: false);
  final _hostnameCtrl = TextEditingController();
  List<OsdConfig> _osds = [];
  final Map<String, TextEditingController> _osdControllers = {};

  @override
  void initState() {
    super.initState();
    _device = widget.controller.resolveDevice(widget.device);
    _tabController = TabController(
      length: 4,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 3),
    );
    _loadAll();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _ipCtrl.dispose();
    _maskCtrl.dispose();
    _gwCtrl.dispose();
    _dnsCtrl.dispose();
    _hostnameCtrl.dispose();
    for (final c in _osdControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _syncNetworkFields(NetworkConfig config) {
    _netConfig = config;
    _dhcp = config.dhcp;
    _ipCtrl.text = config.ipAddress;
    _maskCtrl.text = config.subnetMask;
    _gwCtrl.text = config.gateway.isNotEmpty
        ? config.gateway
        : IpUtils.defaultGatewayFor(config.ipAddress);
    _dnsCtrl.text = config.dnsServers.isNotEmpty ? config.dnsServers.first : '8.8.8.8';
  }

  Future<void> _loadAll() async {
    setState(() => _loading = true);
    final data = await widget.controller.loadDeviceOverview(_device);
    if (!mounted) return;

    _device = data.device;
    _overview = data;
    _profiles = List.from(data.profiles);
    _imaging = data.imaging ?? const ImagingSettings(supported: false);
    _hostnameCtrl.text = data.hostname;
    _osds = List.from(data.osds);
    for (final c in _osdControllers.values) {
      c.dispose();
    }
    _osdControllers.clear();
    for (final osd in _osds) {
      _osdControllers[osd.token] = TextEditingController(text: osd.text);
    }

    if (data.network != null) {
      _syncNetworkFields(data.network!);
    } else {
      _syncNetworkFields(
        NetworkConfig(
          interfaceToken: 'eth0',
          interfaceName: 'eth0',
          dhcp: false,
          ipAddress: _device.ip,
          prefixLength: 24,
          gateway: IpUtils.defaultGatewayFor(_device.ip),
          dnsServers: const ['8.8.8.8'],
        ),
      );
    }

    if (_profiles.isNotEmpty) {
      _selectedProfileIdx = 0;
      _editProfile = _profiles.first;
      final opts = await widget.controller.loadEncoderOptions(_device, _profiles.first);
      if (mounted) {
        _encoderOptions = opts;
      }
    } else {
      _editProfile = null;
    }

    if (!mounted) return;
    setState(() => _loading = false);
  }

  Future<void> _promptLogin() async {
    final creds = await showCredentialsDialog(
      context,
      deviceName: _device.name,
      initialUsername: _device.username,
      initialPassword: _device.password,
    );
    if (creds == null) return;
    widget.controller.updateCredentials(_device, creds.username, creds.password);
    _device = widget.controller.resolveDevice(_device);
    await _loadAll();
  }

  Future<void> _refreshSnapshot() async {
    if (_profiles.isEmpty || _profiles.first.snapshotUri.isEmpty) {
      _showSnack('Snapshot URL available nahi hai.');
      return;
    }
    if (_device.isDemo) {
      _showSnack('Demo Mode me live snapshot simulate nahi hota; real camera par live image dikhegi.');
      return;
    }
    setState(() => _loadingSnapshot = true);
    try {
      final bytes = await widget.controller.fetchSnapshot(_device, _profiles.first.snapshotUri);
      if (!mounted) return;
      setState(() => _snapshotBytes = bytes);
    } catch (e) {
      if (mounted) _showSnack('Snapshot failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _loadingSnapshot = false);
    }
  }

  Future<void> _suggestFreeIp() async {
    final prefix = IpUtils.subnetPrefix24(_ipCtrl.text.trim()) ??
        widget.controller.wifiInfo?.subnetPrefix ??
        '192.168.1';
    final free = IpUtils.suggestFreeIp(
      subnet24: prefix,
      usedIps: widget.controller.knownIps,
    );
    if (free != null) {
      setState(() {
        _dhcp = false;
        _ipCtrl.text = free;
        if (_gwCtrl.text.trim().isEmpty) {
          _gwCtrl.text = '$prefix.1';
        }
      });
      _showSnack('Suggested free IP: $free');
    } else {
      _showSnack('Is subnet par koi free IP nahi mila.', isError: true);
    }
  }

  Future<void> _applyNetwork() async {
    if (!_dhcp && !_netFormKey.currentState!.validate()) return;
    final prefix = IpUtils.subnetMaskToPrefix(_maskCtrl.text.trim()) ?? 24;
    final newIp = _ipCtrl.text.trim();

    // Warn if switching to a different subnet from phone Wi-Fi
    final wifi = widget.controller.wifiInfo;
    if (!_dhcp && wifi != null && wifi.isPrivateWifi && !IpUtils.isSameSubnet(newIp, wifi.localIp, prefix)) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.surfaceElevated,
          title: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: AppColors.warning),
              SizedBox(width: 8),
              Expanded(child: Text('Alag Subnet Warning')),
            ],
          ),
          content: Text(
            'Aapka phone ${wifi.localIp} par hai aur naya IP $newIp alag subnet me hai. Apply karne ke baad same Wi-Fi se camera open nahi hoga jab tak router/IP range match na ho.\n\nPhir bhi apply karein?',
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.warning),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Haan, Apply Karein'),
            ),
          ],
        ),
      );
      if (proceed != true) return;
    }

    final base = _netConfig ??
        NetworkConfig(
          interfaceToken: 'eth0',
          interfaceName: 'eth0',
          dhcp: _dhcp,
          ipAddress: _device.ip,
          prefixLength: 24,
        );

    final updatedConfig = base.copyWith(
      dhcp: _dhcp,
      ipAddress: _dhcp ? _device.ip : newIp,
      prefixLength: prefix,
      gateway: _gwCtrl.text.trim(),
      dnsServers: _dnsCtrl.text.trim().isNotEmpty ? [_dnsCtrl.text.trim()] : const [],
    );

    setState(() => _busy = true);
    try {
      final res = await widget.controller.applyNetworkConfig(_device, updatedConfig);
      _device = res.updatedDevice;
      _netConfig = updatedConfig;
      if (!mounted) return;
      _showSnack(
        res.rebootNeeded
            ? 'IP updated (${_device.ip})! Camera reboot ho sakta hai.'
            : 'IP settings save ho gayi (${_dhcp ? 'DHCP' : _device.ip})!',
      );
      setState(() {});
    } catch (e) {
      if (mounted) _showSnack('IP change failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _selectProfile(int idx) async {
    setState(() {
      _selectedProfileIdx = idx;
      _editProfile = _profiles[idx];
    });
    final opts = await widget.controller.loadEncoderOptions(_device, _profiles[idx]);
    if (mounted) {
      setState(() => _encoderOptions = opts);
    }
  }

  Future<void> _applyEncoder() async {
    final profile = _editProfile;
    if (profile == null) return;
    setState(() => _busy = true);
    try {
      await widget.controller.applyEncoderConfig(_device, profile);
      _profiles[_selectedProfileIdx] = profile;
      if (mounted) _showSnack('${profile.name} video settings save ho gayi!');
    } catch (e) {
      if (mounted) _showSnack('Save failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _applyImaging() async {
    final vsToken = _profiles.isNotEmpty ? _profiles.first.videoSourceToken : '';
    if (vsToken.isEmpty) {
      _showSnack('VideoSource token nahi mila.', isError: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.controller.applyImagingConfig(_device, vsToken, _imaging);
      if (mounted) _showSnack('Image / Night Vision settings save ho gayi!');
    } catch (e) {
      if (mounted) _showSnack('Image settings failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _applyHostnameAndOsd() async {
    setState(() => _busy = true);
    try {
      if (_hostnameCtrl.text.trim().isNotEmpty) {
        await widget.controller.applyHostname(_device, _hostnameCtrl.text.trim());
      }
      for (final osd in _osds) {
        final ctrl = _osdControllers[osd.token];
        if (ctrl != null && ctrl.text.trim() != osd.text) {
          await widget.controller.applyOsd(_device, osd.copyWith(text: ctrl.text.trim()));
        }
      }
      if (mounted) _showSnack('Camera Name / OSD save ho gaya!');
    } catch (e) {
      if (mounted) _showSnack('OSD / Name save failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _syncTime() async {
    setState(() => _busy = true);
    try {
      await widget.controller.syncTimeWithPhone(_device);
      if (mounted) _showSnack('Camera time phone se sync ho gaya!');
    } catch (e) {
      if (mounted) _showSnack('Time sync failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmReboot() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceElevated,
        title: const Text('Device Reboot Karein?'),
        content: Text(
          '${_device.name} (${_device.ip}) 30-90 seconds ke liye offline hoga.',
          style: const TextStyle(color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Reboot Now'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _busy = true);
    try {
      final msg = await widget.controller.rebootDevice(_device);
      if (mounted) _showSnack(msg.isNotEmpty ? msg : 'Reboot command bhej di gayi.');
    } catch (e) {
      if (mounted) _showSnack('Reboot failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pingCurrentIp() async {
    setState(() => _busy = true);
    final res = await NetworkUtils.probeHostPorts(_device.ip, ports: [_device.onvifPort, 80, 554]);
    if (!mounted) return;
    setState(() => _busy = false);
    if (res != null) {
      _showSnack('${_device.ip} ONLINE (${res.responseMs} ms) • Ports: ${res.openPorts.join(', ')}');
    } else {
      _showSnack('${_device.ip} abhi reachable nahi hai.', isError: true);
    }
  }

  void _showSnack(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? const Color(0xFF3B151A) : AppColors.surfaceElevated,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isNvr = _device.type == CctvDeviceType.nvr;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _device.name,
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              '${_device.ip} • ${_device.brandHint}',
              style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Login Credentials',
            icon: const Icon(Icons.key_outlined),
            onPressed: _promptLogin,
          ),
          IconButton(
            tooltip: isNvr ? 'Open NVR Web Panel' : 'Open Web UI',
            icon: const Icon(Icons.open_in_browser),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => NvrBrowserScreen(device: _device)),
            ),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: AppColors.primary,
          labelColor: AppColors.primary,
          unselectedLabelColor: AppColors.textSecondary,
          labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
          tabs: const [
            Tab(icon: Icon(Icons.info_outline, size: 18), text: 'Overview'),
            Tab(icon: Icon(Icons.lan_outlined, size: 18), text: 'IP Badlein'),
            Tab(icon: Icon(Icons.videocam_outlined, size: 18), text: 'Camera'),
            Tab(icon: Icon(Icons.tune, size: 18), text: 'Image'),
          ],
        ),
      ),
      body: Stack(
        children: [
          _loading
              ? const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: AppColors.primary),
                      SizedBox(height: 12),
                      Text(
                        'ONVIF device se details load ho rahi hain...',
                        style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                      ),
                    ],
                  ),
                )
              : TabBarView(
                  controller: _tabController,
                  children: [
                    _buildOverviewTab(),
                    _buildNetworkTab(),
                    _buildCameraTab(),
                    _buildImageOsdTab(),
                  ],
                ),
          if (_busy)
            Container(
              color: Colors.black.withValues(alpha: 0.45),
              child: const Center(
                child: CircularProgressIndicator(color: AppColors.primary),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildOverviewTab() {
    final overview = _overview;
    final isNvr = _device.type == CctvDeviceType.nvr;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        if (overview != null && overview.authError)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.danger.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.danger.withValues(alpha: 0.5)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.lock_outline, color: AppColors.danger, size: 19),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Camera Login Required',
                        style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.danger),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  'Settings read aur change karne ke liye ONVIF username/password enter karein.',
                  style: TextStyle(fontSize: 12.5, color: AppColors.textPrimary),
                ),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  onPressed: _promptLogin,
                  icon: const Icon(Icons.login, size: 17),
                  label: const Text('Username / Password Dalein'),
                ),
              ],
            ),
          ),
        if (overview != null && overview.warnings.isNotEmpty)
          ...overview.warnings.map(
            (w) => Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.warning.withValues(alpha: 0.35)),
              ),
              child: Text(
                w,
                style: const TextStyle(fontSize: 12, color: AppColors.warning),
              ),
            ),
          ),

        // Quick Action Row
        SectionCard(
          title: 'Quick Actions',
          icon: Icons.bolt,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => NvrBrowserScreen(device: _device)),
                ),
                icon: const Icon(Icons.open_in_browser, size: 17),
                label: Text(isNvr ? 'Open NVR Panel' : 'Open Web UI'),
              ),
              OutlinedButton.icon(
                onPressed: () => _tabController.animateTo(1),
                icon: const Icon(Icons.lan_outlined, size: 17),
                label: const Text('IP Badlein'),
              ),
              OutlinedButton.icon(
                onPressed: _syncTime,
                icon: const Icon(Icons.schedule, size: 17),
                label: const Text('Sync Time'),
              ),
              OutlinedButton.icon(
                onPressed: _refreshSnapshot,
                icon: const Icon(Icons.photo_camera_outlined, size: 17),
                label: const Text('Snapshot'),
              ),
              OutlinedButton.icon(
                onPressed: _loadAll,
                icon: const Icon(Icons.refresh, size: 17),
                label: const Text('Reload'),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.danger,
                  side: BorderSide(color: AppColors.danger.withValues(alpha: 0.5)),
                ),
                onPressed: _confirmReboot,
                icon: const Icon(Icons.restart_alt, size: 17),
                label: const Text('Reboot'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Snapshot Preview
        if (_snapshotBytes != null || _loadingSnapshot)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: SectionCard(
              title: 'Live Snapshot Preview',
              icon: Icons.image_outlined,
              trailing: IconButton(
                icon: const Icon(Icons.refresh, size: 18),
                onPressed: _refreshSnapshot,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: _loadingSnapshot
                    ? const SizedBox(
                        height: 160,
                        child: Center(child: CircularProgressIndicator()),
                      )
                    : Image.memory(_snapshotBytes!, fit: BoxFit.cover, width: double.infinity),
              ),
            ),
          ),

        // Device Details
        SectionCard(
          title: 'Device Information',
          icon: Icons.memory,
          child: Column(
            children: [
              KeyValueRow(label: 'Type', value: isNvr ? 'NVR / DVR' : 'IP Camera'),
              KeyValueRow(label: 'IP Address', value: _device.ip, monospace: true),
              KeyValueRow(label: 'ONVIF Port', value: '${_device.onvifPort}', monospace: true),
              KeyValueRow(label: 'Web Port', value: '${_device.httpPort}', monospace: true),
              KeyValueRow(label: 'Manufacturer', value: _device.manufacturer),
              KeyValueRow(label: 'Model', value: _device.model),
              KeyValueRow(label: 'Firmware', value: _device.firmwareVersion),
              KeyValueRow(label: 'Serial No.', value: _device.serialNumber, monospace: true),
              KeyValueRow(label: 'MAC Address', value: _netConfig?.macAddress ?? '', monospace: true),
              KeyValueRow(label: 'Open Ports', value: _device.openPorts.join(', '), monospace: true),
              KeyValueRow(
                label: 'Device Time',
                value: overview?.deviceTimeUtc != null
                    ? overview!.deviceTimeUtc!.toLocal().toString().split('.').first
                    : '—',
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // RTSP Streams
        SectionCard(
          title: 'Streams & Channels (${_profiles.length})',
          subtitle: 'RTSP live URL copy karke VLC ya NVR me use karein',
          icon: Icons.stream,
          child: _profiles.isEmpty
              ? const Text(
                  'Koi media stream profile nahi mila. Login check karein ya reload karein.',
                  style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                )
              : Column(
                  children: _profiles.map((p) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.background,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  p.name,
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                ),
                              ),
                              StatusPill(
                                label: '${p.resolution.label} • ${p.encoding}',
                                color: AppColors.primary,
                              ),
                            ],
                          ),
                          if (p.rtspUri.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  child: SelectableText(
                                    p.rtspUri,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontFamily: 'monospace',
                                      color: AppColors.secondary,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.copy, size: 16),
                                  onPressed: () {
                                    Clipboard.setData(ClipboardData(text: p.rtspUri));
                                    _showSnack('RTSP URL copied!');
                                  },
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }

  Widget _buildNetworkTab() {
    final wifi = widget.controller.wifiInfo;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        SectionCard(
          title: 'IP Address & Network Config',
          subtitle: 'Same Wi-Fi se Static IP ya DHCP set karein',
          icon: Icons.lan_outlined,
          trailing: _netConfig?.interfaceName.isNotEmpty == true
              ? StatusPill(label: _netConfig!.interfaceName, color: AppColors.primary)
              : null,
          child: Form(
            key: _netFormKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (wifi != null && wifi.isPrivateWifi)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.wifi, size: 18, color: AppColors.success),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Phone Wi-Fi: ${wifi.localIp}  •  Subnet: ${wifi.cidrLabel}',
                            style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                          ),
                        ),
                      ],
                    ),
                  ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('DHCP (Auto IP)', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text(
                    'OFF rakh kar manually Static IP set karein (CCTV ke liye Static best hai)',
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                  value: _dhcp,
                  onChanged: (v) => setState(() => _dhcp = v),
                ),
                const SizedBox(height: 10),
                if (!_dhcp) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _ipCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'New IP Address *',
                            hintText: '192.168.1.108',
                            prefixIcon: Icon(Icons.public, size: 18),
                          ),
                          validator: (v) {
                            if (v == null || !IpUtils.isValidIpv4(v)) {
                              return 'Valid IPv4 dalein';
                            }
                            return null;
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: OutlinedButton.icon(
                          onPressed: _suggestFreeIp,
                          icon: const Icon(Icons.auto_fix_high, size: 17),
                          label: const Text('Free IP'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _maskCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Subnet Mask',
                      hintText: '255.255.255.0',
                      prefixIcon: Icon(Icons.grid_view, size: 18),
                    ),
                    validator: (v) {
                      if (v == null || IpUtils.subnetMaskToPrefix(v) == null) {
                        return 'Valid subnet mask dalein';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _gwCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Default Gateway (Router IP)',
                      hintText: '192.168.1.1',
                      prefixIcon: Icon(Icons.router_outlined, size: 18),
                    ),
                    validator: (v) {
                      if (v != null && v.trim().isNotEmpty && !IpUtils.isValidIpv4(v)) {
                        return 'Valid gateway IP dalein';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _dnsCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Primary DNS',
                      hintText: '8.8.8.8',
                      prefixIcon: Icon(Icons.dns_outlined, size: 18),
                    ),
                    validator: (v) {
                      if (v != null && v.trim().isNotEmpty && !IpUtils.isValidIpv4(v)) {
                        return 'Valid DNS IP dalein';
                      }
                      return null;
                    },
                  ),
                ],
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _applyNetwork,
                        icon: const Icon(Icons.save_outlined, size: 18),
                        label: const Text('Apply IP Settings'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _pingCurrentIp,
                      icon: const Icon(Icons.network_ping, size: 18),
                      label: const Text('Ping'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text(
                  'Note: IP badalne ke baad kuch cameras 10–30 second me reboot hote hain. App automatically naya IP save kar lega.',
                  style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCameraTab() {
    if (_profiles.isEmpty || _editProfile == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.videocam_off_outlined, size: 42, color: AppColors.textMuted),
              const SizedBox(height: 12),
              const Text(
                'Video Stream Settings Load Nahi Hui',
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              const Text(
                'Device login credentials verify karein aur reload dabayein.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 14),
              ElevatedButton.icon(
                onPressed: _promptLogin,
                icon: const Icon(Icons.key_outlined),
                label: const Text('Enter Login'),
              ),
            ],
          ),
        ),
      );
    }

    final p = _editProfile!;
    final opts = _encoderOptions;
    final fpsMin = opts.fpsMin.toDouble();
    final fpsMax = opts.fpsMax > opts.fpsMin ? opts.fpsMax.toDouble() : fpsMin + 1;
    final brMin = opts.bitrateMin.toDouble();
    final brMax = opts.bitrateMax > opts.bitrateMin ? opts.bitrateMax.toDouble() : brMin + 128;
    final govMin = opts.govMin.toDouble();
    final govMax = opts.govMax > opts.govMin ? opts.govMax.toDouble() : govMin + 10;
    final qMin = opts.qualityMin;
    final qMax = opts.qualityMax > opts.qualityMin ? opts.qualityMax : qMin + 1;

    final encodingList = opts.encodings.contains(p.encoding)
        ? opts.encodings
        : [p.encoding, ...opts.encodings];
    final resList = opts.resolutions.contains(p.resolution)
        ? opts.resolutions
        : [p.resolution, ...opts.resolutions];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        SectionCard(
          title: 'Video & Stream Settings',
          subtitle: 'Resolution, Codec, FPS aur Bitrate badlein',
          icon: Icons.videocam_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<int>(
                initialValue: _selectedProfileIdx,
                decoration: const InputDecoration(labelText: 'Stream / Channel Profile'),
                items: List.generate(
                  _profiles.length,
                  (i) => DropdownMenuItem(value: i, child: Text(_profiles[i].name)),
                ),
                onChanged: (idx) {
                  if (idx != null) _selectProfile(idx);
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: p.encoding,
                      decoration: const InputDecoration(labelText: 'Codec'),
                      items: encodingList
                          .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _editProfile = p.copyWith(encoding: v));
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<VideoResolution>(
                      initialValue: p.resolution,
                      decoration: const InputDecoration(labelText: 'Resolution'),
                      items: resList
                          .map((r) => DropdownMenuItem(value: r, child: Text(r.label)))
                          .toList(),
                      onChanged: (r) {
                        if (r != null) {
                          setState(() => _editProfile = p.copyWith(width: r.width, height: r.height));
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _LabeledSlider(
                label: 'Frame Rate (FPS)',
                valueText: '${p.frameRateLimit} fps',
                value: p.frameRateLimit.toDouble().clamp(fpsMin, fpsMax),
                min: fpsMin,
                max: fpsMax,
                divisions: (fpsMax - fpsMin).round().clamp(1, 60),
                onChanged: (v) => setState(() => _editProfile = p.copyWith(frameRateLimit: v.round())),
              ),
              _LabeledSlider(
                label: 'Bitrate Limit',
                valueText: '${p.bitrateLimit} kbps',
                value: p.bitrateLimit.toDouble().clamp(brMin, brMax),
                min: brMin,
                max: brMax,
                divisions: 32,
                onChanged: (v) => setState(() => _editProfile = p.copyWith(bitrateLimit: (v / 64).round() * 64)),
              ),
              _LabeledSlider(
                label: 'GOP / I-Frame Interval',
                valueText: '${p.govLength}',
                value: p.govLength.toDouble().clamp(govMin, govMax),
                min: govMin,
                max: govMax,
                divisions: 30,
                onChanged: (v) => setState(() => _editProfile = p.copyWith(govLength: v.round())),
              ),
              _LabeledSlider(
                label: 'Quality',
                valueText: p.quality.toStringAsFixed(1),
                value: p.quality.clamp(qMin, qMax),
                min: qMin,
                max: qMax,
                divisions: ((qMax - qMin) * 2).round().clamp(1, 20),
                onChanged: (v) => setState(() => _editProfile = p.copyWith(quality: v)),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _applyEncoder,
                  icon: const Icon(Icons.save_outlined, size: 18),
                  label: const Text('Save Video Settings'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildImageOsdTab() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        SectionCard(
          title: 'Image & Night Vision (IR)',
          subtitle: 'Brightness, Contrast, Sharpness aur IR Cut Mode',
          icon: Icons.wb_sunny_outlined,
          child: !_imaging.supported
              ? const Text(
                  'Is device (jaise kuch NVRs) par ONVIF Imaging settings direct supported nahi hain. Direct camera select karein ya NVR Web Panel kholein.',
                  style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _LabeledSlider(
                      label: 'Brightness',
                      valueText: '${_imaging.brightness.round()}%',
                      value: _imaging.brightness.clamp(0, 100),
                      min: 0,
                      max: 100,
                      divisions: 100,
                      onChanged: (v) => setState(() => _imaging = _imaging.copyWith(brightness: v)),
                    ),
                    _LabeledSlider(
                      label: 'Contrast',
                      valueText: '${_imaging.contrast.round()}%',
                      value: _imaging.contrast.clamp(0, 100),
                      min: 0,
                      max: 100,
                      divisions: 100,
                      onChanged: (v) => setState(() => _imaging = _imaging.copyWith(contrast: v)),
                    ),
                    _LabeledSlider(
                      label: 'Color Saturation',
                      valueText: '${_imaging.colorSaturation.round()}%',
                      value: _imaging.colorSaturation.clamp(0, 100),
                      min: 0,
                      max: 100,
                      divisions: 100,
                      onChanged: (v) => setState(() => _imaging = _imaging.copyWith(colorSaturation: v)),
                    ),
                    _LabeledSlider(
                      label: 'Sharpness',
                      valueText: '${_imaging.sharpness.round()}%',
                      value: _imaging.sharpness.clamp(0, 100),
                      min: 0,
                      max: 100,
                      divisions: 100,
                      onChanged: (v) => setState(() => _imaging = _imaging.copyWith(sharpness: v)),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Night Vision / IR Cut Filter',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(value: 'AUTO', label: Text('Auto')),
                          ButtonSegment(value: 'ON', label: Text('Day (Color)')),
                          ButtonSegment(value: 'OFF', label: Text('Night (IR)')),
                        ],
                        selected: {_imaging.irCutFilter},
                        onSelectionChanged: (s) =>
                            setState(() => _imaging = _imaging.copyWith(irCutFilter: s.first)),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('WDR (Wide Dynamic Range)'),
                      value: _imaging.wdrMode == 'ON',
                      onChanged: (v) =>
                          setState(() => _imaging = _imaging.copyWith(wdrMode: v ? 'ON' : 'OFF')),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('Backlight Compensation (BLC)'),
                      value: _imaging.backlightMode == 'ON',
                      onChanged: (v) => setState(
                        () => _imaging = _imaging.copyWith(backlightMode: v ? 'ON' : 'OFF'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: _applyImaging,
                        icon: const Icon(Icons.save_outlined, size: 18),
                        label: const Text('Save Image Settings'),
                      ),
                    ),
                  ],
                ),
        ),
        const SizedBox(height: 14),
        SectionCard(
          title: 'Camera Name & OSD',
          subtitle: 'Hostname aur screen par dikhne wala naam badlein',
          icon: Icons.text_fields,
          child: Column(
            children: [
              TextField(
                controller: _hostnameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Device Hostname',
                  hintText: 'CAM-MAIN-GATE',
                ),
              ),
              ..._osds.map((osd) {
                final ctrl = _osdControllers[osd.token]!;
                return Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: TextField(
                    controller: ctrl,
                    decoration: InputDecoration(
                      labelText: 'OSD Overlay (${osd.positionType})',
                      hintText: 'Main Gate',
                    ),
                  ),
                );
              }),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _applyHostnameAndOsd,
                  icon: const Icon(Icons.save_outlined, size: 18),
                  label: const Text('Save Name / OSD'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LabeledSlider extends StatelessWidget {
  const _LabeledSlider({
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
            Text(
              valueText,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                fontFamily: 'monospace',
                color: AppColors.primary,
              ),
            ),
          ],
        ),
        Slider(
          value: value,
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
