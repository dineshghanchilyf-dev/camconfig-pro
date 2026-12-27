import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/cctv_models.dart';
import '../services/cctv_controller.dart';
import '../services/network_utils.dart';
import '../theme/app_theme.dart';
import '../widgets/common_widgets.dart';

class ToolsTab extends StatefulWidget {
  const ToolsTab({super.key, required this.controller});

  final CctvController controller;

  @override
  State<ToolsTab> createState() => _ToolsTabState();
}

class _ToolsTabState extends State<ToolsTab> {
  // Ping / Port check tool
  final _pingIpCtrl = TextEditingController(text: '192.168.1.1');
  bool _checkingHost = false;
  SubnetHostResult? _hostResult;
  String? _hostError;

  // Free IP Finder
  bool _findingFreeIp = false;
  String? _suggestedFreeIp;

  // RTSP URL Generator
  String _selectedBrand = 'Hikvision';
  final _rtspIpCtrl = TextEditingController(text: '192.168.1.108');
  final _rtspUserCtrl = TextEditingController(text: 'admin');
  final _rtspChannelCtrl = TextEditingController(text: '1');
  bool _subStream = false;

  static const Map<String, String> _brandRtspTemplates = {
    'Hikvision': 'rtsp://{USER}:<PASSWORD>@{IP}:554/Streaming/Channels/{CH}0{SUB1}',
    'CP Plus / Dahua': 'rtsp://{USER}:<PASSWORD>@{IP}:554/cam/realmonitor?channel={CH}&subtype={SUB0}',
    'Uniview (UNV)': 'rtsp://{USER}:<PASSWORD>@{IP}:554/unicast/c{CH}/s{SUB0}/live',
    'TP-Link Tapo': 'rtsp://{USER}:<PASSWORD>@{IP}:554/stream{SUB1}',
    'TP-Link VIGI': 'rtsp://{USER}:<PASSWORD>@{IP}:554/stream{SUB1}',
    'EZVIZ': 'rtsp://{USER}:<PASSWORD>@{IP}:554/h264/ch{CH}/main/av_stream',
    'XM / Generic': 'rtsp://{IP}:554/user={USER}&password=<PASSWORD>&channel={CH}&stream={SUB0}.sdp',
  };

  @override
  void initState() {
    super.initState();
    final wifi = widget.controller.wifiInfo;
    if (wifi != null) {
      _pingIpCtrl.text = wifi.defaultGateway;
      _rtspIpCtrl.text = '${wifi.subnetPrefix}.108';
    }
  }

  @override
  void dispose() {
    _pingIpCtrl.dispose();
    _rtspIpCtrl.dispose();
    _rtspUserCtrl.dispose();
    _rtspChannelCtrl.dispose();
    super.dispose();
  }

  String _generatedRtsp() {
    final tpl = _brandRtspTemplates[_selectedBrand] ?? _brandRtspTemplates['Hikvision']!;
    final ip = _rtspIpCtrl.text.trim().isEmpty ? '192.168.1.108' : _rtspIpCtrl.text.trim();
    final user = _rtspUserCtrl.text.trim().isEmpty ? 'admin' : _rtspUserCtrl.text.trim();
    final ch = int.tryParse(_rtspChannelCtrl.text.trim()) ?? 1;
    return tpl
        .replaceAll('{IP}', ip)
        .replaceAll('{USER}', user)
        .replaceAll('{CH}', '$ch')
        .replaceAll('{SUB0}', _subStream ? '1' : '0')
        .replaceAll('{SUB1}', _subStream ? '2' : '1');
  }

  Future<void> _checkHost() async {
    final ip = _pingIpCtrl.text.trim();
    if (!IpUtils.isValidIpv4(ip)) {
      setState(() {
        _hostError = 'Valid IPv4 address dalein.';
        _hostResult = null;
      });
      return;
    }
    setState(() {
      _checkingHost = true;
      _hostError = null;
      _hostResult = null;
    });
    final res = await NetworkUtils.probeHostPorts(ip);
    if (!mounted) return;
    setState(() {
      _checkingHost = false;
      _hostResult = res;
      if (res == null) {
        _hostError = '$ip par koi CCTV/Web port reachable nahi mila.';
      }
    });
  }

  Future<void> _findFreeIp() async {
    setState(() => _findingFreeIp = true);
    await widget.controller.refreshWifiInfo();
    final wifi = widget.controller.wifiInfo;
    if (wifi == null || !wifi.isPrivateWifi) {
      if (widget.controller.demoMode) {
        setState(() {
          _findingFreeIp = false;
          _suggestedFreeIp = IpUtils.suggestFreeIp(
            subnet24: '192.168.1',
            usedIps: widget.controller.knownIps,
          );
        });
        return;
      }
      if (!mounted) return;
      setState(() => _findingFreeIp = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pehle Wi-Fi se connect karein.')),
      );
      return;
    }

    final hosts = await NetworkUtils.scanSubnet(
      subnet24: wifi.subnetPrefix,
      ports: const [80, 554, 443],
      concurrency: 32,
      timeout: const Duration(milliseconds: 220),
    );
    final used = {
      wifi.localIp,
      wifi.defaultGateway,
      ...widget.controller.knownIps,
      ...hosts.map((h) => h.ip),
    };
    final free = IpUtils.suggestFreeIp(subnet24: wifi.subnetPrefix, usedIps: used);
    if (!mounted) return;
    setState(() {
      _findingFreeIp = false;
      _suggestedFreeIp = free;
    });
  }

  Future<void> _confirmClearData() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceElevated,
        title: const Text('Saara Saved Data Delete Karein?'),
        content: const Text(
          'Saved manual devices aur NVR bookmarks remove ho jayenge.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Clear Data'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.controller.clearAllSavedData();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Saved data clear ho gaya.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final rtsp = _generatedRtsp();

    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Technician Tools', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            Text(
              'IP Check, Free IP, RTSP & Ports',
              style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          // Host Port Scanner / Ping
          SectionCard(
            title: 'IP / Port Reachability Check',
            subtitle: 'Check karein kaunsa CCTV port open hai',
            icon: Icons.network_check,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _pingIpCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Target IP',
                          hintText: '192.168.1.108',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    ElevatedButton(
                      onPressed: _checkingHost ? null : _checkHost,
                      child: _checkingHost
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Check'),
                    ),
                  ],
                ),
                if (_hostResult != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.success.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.success.withValues(alpha: 0.45)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ONLINE • ${_hostResult!.responseMs} ms response',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.success,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Open Ports: ${_hostResult!.openPorts.join(', ')}',
                          style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_hostError != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _hostError!,
                    style: const TextStyle(fontSize: 12.5, color: AppColors.warning),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Free IP Finder
          SectionCard(
            title: 'Free Static IP Finder',
            subtitle: 'IP conflict se bachne ke liye khali IP dhundhein',
            icon: Icons.auto_fix_high,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Suggested Free IP',
                        style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 2),
                      SelectableText(
                        _suggestedFreeIp ?? 'Scan button dabayein',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          fontFamily: _suggestedFreeIp != null ? 'monospace' : null,
                          color: _suggestedFreeIp != null ? AppColors.primary : AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_suggestedFreeIp != null)
                  IconButton(
                    tooltip: 'Copy IP',
                    icon: const Icon(Icons.copy, size: 18),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: _suggestedFreeIp!));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Copied $_suggestedFreeIp')),
                      );
                    },
                  ),
                ElevatedButton(
                  onPressed: _findingFreeIp ? null : _findFreeIp,
                  child: _findingFreeIp
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Find IP'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Brand RTSP URL Generator
          SectionCard(
            title: 'RTSP URL Generator',
            subtitle: 'VLC / NVR me stream add karne ke liye',
            icon: Icons.link,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: _selectedBrand,
                  decoration: const InputDecoration(labelText: 'Camera / NVR Brand'),
                  items: _brandRtspTemplates.keys
                      .map((b) => DropdownMenuItem(value: b, child: Text(b)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _selectedBrand = v);
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _rtspIpCtrl,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(labelText: 'IP'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _rtspUserCtrl,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(labelText: 'User'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 64,
                      child: TextField(
                        controller: _rtspChannelCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(labelText: 'CH'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('Sub Stream (Low bandwidth)', style: TextStyle(fontSize: 13)),
                  value: _subStream,
                  onChanged: (v) => setState(() => _subStream = v),
                ),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: SelectableText(
                    rtsp,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      color: AppColors.secondary,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: rtsp));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('RTSP URL template copied!')),
                      );
                    },
                    icon: const Icon(Icons.copy, size: 17),
                    label: const Text('Copy RTSP URL'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Port Reference
          const SectionCard(
            title: 'Common CCTV Ports Reference',
            icon: Icons.table_chart_outlined,
            child: Column(
              children: [
                KeyValueRow(label: '80 / 8080', value: 'HTTP Web UI & standard ONVIF', monospace: true),
                KeyValueRow(label: '443', value: 'HTTPS Secure Web UI', monospace: true),
                KeyValueRow(label: '554', value: 'RTSP Live Video Stream', monospace: true),
                KeyValueRow(label: '8000', value: 'Hikvision / Prama SDK Port', monospace: true),
                KeyValueRow(label: '37777', value: 'CP Plus / Dahua TCP Port', monospace: true),
                KeyValueRow(label: '8899', value: 'ONVIF Alt Port (XM / Generic)', monospace: true),
                KeyValueRow(label: '34567', value: 'XM / NetIP Media Port', monospace: true),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Settings
          SectionCard(
            title: 'App Settings',
            icon: Icons.settings_outlined,
            child: Column(
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Allow Local Self-Signed HTTPS', style: TextStyle(fontSize: 13.5)),
                  subtitle: const Text(
                    'Sirf local LAN (192.168.x.x / 10.x.x.x) NVRs ke self-signed SSL certificates accept karein',
                    style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                  ),
                  value: widget.controller.allowSelfSignedLocal,
                  onChanged: (v) => widget.controller.setAllowSelfSignedLocal(v),
                ),
                const Divider(),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      side: BorderSide(color: AppColors.danger.withValues(alpha: 0.5)),
                    ),
                    onPressed: _confirmClearData,
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: const Text('Clear Saved Devices & Bookmarks'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
