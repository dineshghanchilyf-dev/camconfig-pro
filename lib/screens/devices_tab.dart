import 'package:material_ui/material_ui.dart';

import '../models/cctv_models.dart';
import '../services/cctv_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/common_widgets.dart';
import 'device_detail_screen.dart';
import 'nvr_browser_screen.dart';

enum _DeviceFilter { all, camera, nvr }

class DevicesTab extends StatefulWidget {
  const DevicesTab({super.key, required this.controller});

  final CctvController controller;

  @override
  State<DevicesTab> createState() => _DevicesTabState();
}

class _DevicesTabState extends State<DevicesTab> {
  _DeviceFilter _filter = _DeviceFilter.all;
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<CctvDevice> _applyFilter(List<CctvDevice> items) {
    return items.where((d) {
      if (_filter == _DeviceFilter.camera && d.type == CctvDeviceType.nvr) return false;
      if (_filter == _DeviceFilter.nvr && d.type != CctvDeviceType.nvr && !d.isBookmarkedNvr) {
        return false;
      }
      if (_query.isEmpty) return true;
      final hay = '${d.name} ${d.ip} ${d.manufacturer} ${d.model} ${d.brandHint}'.toLowerCase();
      return hay.contains(_query.toLowerCase());
    }).toList();
  }

  Future<void> _openManualAdd() async {
    final wifi = widget.controller.wifiInfo;
    final suggested = wifi != null ? '${wifi.subnetPrefix}.' : '192.168.1.';
    final result = await showAddDeviceDialog(context, suggestedIp: suggested);
    if (result == null) return;
    final added = await widget.controller.addManualDevice(
      ip: result.ip,
      onvifPort: result.onvifPort,
      httpPort: result.httpPort,
      useHttps: result.useHttps,
      name: result.name,
      type: result.type,
      username: result.username,
      password: result.password,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${added.name} add ho gaya.')),
    );
  }

  void _openConfig(CctvDevice device, {int initialTab = 0}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DeviceDetailScreen(
          controller: widget.controller,
          device: device,
          initialTab: initialTab,
        ),
      ),
    );
  }

  void _openWebPanel(CctvDevice device) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NvrBrowserScreen(device: widget.controller.resolveDevice(device)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final allDevices = ctrl.devices;
    final filtered = _applyFilter(allDevices);
    final wifi = ctrl.wifiInfo;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.videocam, color: AppColors.primary, size: 20),
            ),
            const SizedBox(width: 10),
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'CamConfig Pro',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
                Text(
                  'CCTV & NVR Same Wi-Fi Tool',
                  style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                ),
              ],
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilterChip(
              label: const Text('Demo', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              selected: ctrl.demoMode,
              selectedColor: AppColors.warning.withValues(alpha: 0.25),
              checkmarkColor: AppColors.warning,
              side: BorderSide(
                color: ctrl.demoMode ? AppColors.warning : AppColors.border,
              ),
              onSelected: (v) => ctrl.setDemoMode(v),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.primary,
        foregroundColor: const Color(0xFF04101A),
        onPressed: _openManualAdd,
        icon: const Icon(Icons.add),
        label: const Text('Add IP', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: RefreshIndicator(
        onRefresh: () => ctrl.scanWifi(),
        color: AppColors.primary,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          children: [
            // Wi-Fi Status & Scan Banner
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: ctrl.demoMode
                      ? [
                          AppColors.warning.withValues(alpha: 0.14),
                          AppColors.surface,
                        ]
                      : [
                          AppColors.primary.withValues(alpha: 0.16),
                          AppColors.surface,
                        ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: ctrl.demoMode
                      ? AppColors.warning.withValues(alpha: 0.45)
                      : AppColors.primary.withValues(alpha: 0.4),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        ctrl.demoMode
                            ? Icons.science_outlined
                            : (wifi?.isPrivateWifi == true ? Icons.wifi : Icons.wifi_off),
                        color: ctrl.demoMode
                            ? AppColors.warning
                            : (wifi?.isPrivateWifi == true ? AppColors.success : AppColors.danger),
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          ctrl.demoMode
                              ? 'Demo / Practice Mode ON'
                              : (wifi?.isPrivateWifi == true
                                  ? 'Connected: ${wifi!.localIp} (${wifi.cidrLabel})'
                                  : 'Wi-Fi Not Detected — Same Wi-Fi se connect karein'),
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      if (!ctrl.demoMode)
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: 'Refresh Wi-Fi',
                          onPressed: ctrl.refreshWifiInfo,
                          icon: const Icon(Icons.sync, size: 18, color: AppColors.textSecondary),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    ctrl.demoMode
                        ? 'Simulated CCTV & NVR dikh rahe hain. Real cameras scan karne ke liye upar "Demo" band karein.'
                        : (ctrl.scanStatus.isNotEmpty
                            ? ctrl.scanStatus
                            : 'ONVIF multicast + smart subnet scan se saare cameras aur NVRs auto-discover karein.'),
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                  if (ctrl.isScanning) ...[
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: ctrl.scanProgress > 0 ? ctrl.scanProgress : null,
                        minHeight: 5,
                        color: AppColors.primary,
                        backgroundColor: AppColors.border,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: ctrl.isScanning ? ctrl.cancelScan : () => ctrl.scanWifi(),
                          icon: Icon(
                            ctrl.isScanning ? Icons.stop_rounded : Icons.radar_rounded,
                            size: 18,
                          ),
                          label: Text(ctrl.isScanning ? 'Stop Scan' : 'Scan Same Wi-Fi'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: ctrl.isScanning
                            ? null
                            : () => ctrl.scanWifi(deepSubnetScan: false),
                        icon: const Icon(Icons.bolt, size: 17),
                        label: const Text('Fast ONVIF'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Search & Filter
            TextField(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: 'Search IP, name, brand (e.g. 192.168.1, Hikvision)...',
                prefixIcon: const Icon(Icons.search, size: 18),
                suffixIcon: _query.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _query = '');
                        },
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                ChoiceChip(
                  label: Text('All (${allDevices.length})'),
                  selected: _filter == _DeviceFilter.all,
                  onSelected: (_) => setState(() => _filter = _DeviceFilter.all),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: Text(
                    'Cameras (${allDevices.where((d) => d.type != CctvDeviceType.nvr).length})',
                  ),
                  selected: _filter == _DeviceFilter.camera,
                  onSelected: (_) => setState(() => _filter = _DeviceFilter.camera),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: Text(
                    'NVRs (${allDevices.where((d) => d.type == CctvDeviceType.nvr || d.isBookmarkedNvr).length})',
                  ),
                  selected: _filter == _DeviceFilter.nvr,
                  onSelected: (_) => setState(() => _filter = _DeviceFilter.nvr),
                ),
              ],
            ),
            const SizedBox(height: 14),

            if (filtered.isEmpty)
              _EmptyDevicesCard(
                demoMode: ctrl.demoMode,
                onScan: () => ctrl.scanWifi(),
                onAddManual: _openManualAdd,
                onEnableDemo: () => ctrl.setDemoMode(true),
              )
            else
              ...filtered.map(
                (device) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _DeviceCard(
                    device: device,
                    onConfigure: () => _openConfig(device, initialTab: 0),
                    onChangeIp: () => _openConfig(device, initialTab: 1),
                    onOpenNvr: () => _openWebPanel(device),
                    onDelete: device.isDemo
                        ? null
                        : () => ctrl.removeDevice(device),
                    onToggleBookmark: device.isDemo
                        ? null
                        : () => ctrl.toggleNvrBookmark(device),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({
    required this.device,
    required this.onConfigure,
    required this.onChangeIp,
    required this.onOpenNvr,
    this.onDelete,
    this.onToggleBookmark,
  });

  final CctvDevice device;
  final VoidCallback onConfigure;
  final VoidCallback onChangeIp;
  final VoidCallback onOpenNvr;
  final VoidCallback? onDelete;
  final VoidCallback? onToggleBookmark;

  @override
  Widget build(BuildContext context) {
    final isNvr = device.type == CctvDeviceType.nvr;
    final accent = isNvr ? AppColors.secondary : AppColors.primary;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  isNvr ? Icons.dns_rounded : Icons.videocam_rounded,
                  color: accent,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      device.name,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Text(
                          device.ip,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            fontFamily: 'monospace',
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '• Port ${device.onvifPort}',
                          style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        StatusPill(
                          label: isNvr ? 'NVR / DVR' : 'IP Camera',
                          color: accent,
                        ),
                        StatusPill(
                          label: device.brandHint,
                          color: AppColors.textSecondary,
                        ),
                        StatusPill(
                          label: device.sourceLabel,
                          color: device.isDemo ? AppColors.warning : AppColors.success,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, color: AppColors.textSecondary),
                onSelected: (value) {
                  if (value == 'bookmark') onToggleBookmark?.call();
                  if (value == 'delete') onDelete?.call();
                },
                itemBuilder: (_) => [
                  if (onToggleBookmark != null)
                    PopupMenuItem(
                      value: 'bookmark',
                      child: Text(
                        device.isBookmarkedNvr ? 'Remove from Quick NVR' : 'Pin to Quick NVR',
                      ),
                    ),
                  if (onDelete != null)
                    const PopupMenuItem(
                      value: 'delete',
                      child: Text('Delete Device', style: TextStyle(color: AppColors.danger)),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                  onPressed: onConfigure,
                  icon: const Icon(Icons.tune, size: 16),
                  label: const Text('Settings'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                  onPressed: onChangeIp,
                  icon: const Icon(Icons.lan_outlined, size: 16),
                  label: const Text('IP Badlein'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                    side: BorderSide(color: accent.withValues(alpha: 0.6)),
                    foregroundColor: accent,
                  ),
                  onPressed: onOpenNvr,
                  icon: const Icon(Icons.open_in_browser, size: 16),
                  label: Text(isNvr ? 'Open NVR' : 'Web UI'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EmptyDevicesCard extends StatelessWidget {
  const _EmptyDevicesCard({
    required this.demoMode,
    required this.onScan,
    required this.onAddManual,
    required this.onEnableDemo,
  });

  final bool demoMode;
  final VoidCallback onScan;
  final VoidCallback onAddManual;
  final VoidCallback onEnableDemo;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.radar_rounded, size: 36, color: AppColors.primary),
          ),
          const SizedBox(height: 14),
          const Text(
            'Abhi Koi Camera / NVR List me Nahi Hai',
            style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          const Text(
            'Phone ko camera/NVR wale same Wi-Fi se connect karein aur "Scan Same Wi-Fi" dabayein, ya manual IP add karein.',
            style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: [
              ElevatedButton.icon(
                onPressed: onScan,
                icon: const Icon(Icons.wifi_find, size: 18),
                label: const Text('Scan Wi-Fi'),
              ),
              OutlinedButton.icon(
                onPressed: onAddManual,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Manual IP Add'),
              ),
              if (!demoMode)
                TextButton.icon(
                  onPressed: onEnableDemo,
                  icon: const Icon(Icons.science_outlined, size: 17, color: AppColors.warning),
                  label: const Text(
                    'Demo Mode Try Karein',
                    style: TextStyle(color: AppColors.warning),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
