import 'package:material_ui/material_ui.dart';

import '../models/cctv_models.dart';
import '../services/cctv_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/common_widgets.dart';
import 'device_detail_screen.dart';
import 'nvr_browser_screen.dart';

class NvrTab extends StatefulWidget {
  const NvrTab({super.key, required this.controller});

  final CctvController controller;

  @override
  State<NvrTab> createState() => _NvrTabState();
}

class _NvrTabState extends State<NvrTab> {
  final _formKey = GlobalKey<FormState>();
  final _ipCtrl = TextEditingController();
  final _portCtrl = TextEditingController(text: '80');
  final _nameCtrl = TextEditingController();
  bool _useHttps = false;

  @override
  void dispose() {
    _ipCtrl.dispose();
    _portCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _quickOpen({bool saveBookmark = true}) async {
    if (!_formKey.currentState!.validate()) return;
    final ip = _ipCtrl.text.trim();
    final port = int.parse(_portCtrl.text.trim());
    final name = _nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : 'NVR ($ip)';

    CctvDevice target;
    if (saveBookmark) {
      target = await widget.controller.addManualDevice(
        ip: ip,
        onvifPort: port,
        httpPort: port,
        useHttps: _useHttps,
        name: name,
        type: CctvDeviceType.nvr,
        bookmarkNvr: true,
      );
    } else {
      target = CctvDevice(
        id: 'temp_${ip}_$port',
        ip: ip,
        onvifPort: port,
        httpPort: port,
        useHttps: _useHttps,
        name: name,
        type: CctvDeviceType.nvr,
        lastSeen: DateTime.now(),
      );
    }

    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => NvrBrowserScreen(device: target)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final nvrs = widget.controller.nvrDevices;
    final wifi = widget.controller.wifiInfo;

    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Quick NVR', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            Text(
              'NVR / DVR Web Panel Seedha Kholein',
              style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          SectionCard(
            title: 'Direct NVR Opener',
            subtitle: 'Same Wi-Fi par kisi bhi NVR/DVR ka IP dalein',
            icon: Icons.open_in_browser,
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  TextFormField(
                    controller: _ipCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'NVR IP Address',
                      hintText: wifi != null ? '${wifi.subnetPrefix}.250' : '192.168.1.250',
                      prefixIcon: const Icon(Icons.dns_outlined, size: 18),
                    ),
                    validator: (v) {
                      if (v == null || !IpUtils.isValidIpv4(v)) {
                        return 'Valid IPv4 dalein (e.g. 192.168.1.250)';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextFormField(
                          controller: _nameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Label (optional)',
                            hintText: 'Office NVR',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: _portCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Web Port'),
                          validator: (v) {
                            final p = int.tryParse(v ?? '');
                            if (p == null || p < 1 || p > 65535) return 'Invalid';
                            return null;
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('HTTPS use karein (SSL)', style: TextStyle(fontSize: 13)),
                    value: _useHttps,
                    onChanged: (v) => setState(() {
                      _useHttps = v;
                      if (v && _portCtrl.text == '80') _portCtrl.text = '443';
                      if (!v && _portCtrl.text == '443') _portCtrl.text = '80';
                    }),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () => _quickOpen(saveBookmark: true),
                          icon: const Icon(Icons.launch, size: 18),
                          label: const Text('Open & Save NVR'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () => _quickOpen(saveBookmark: false),
                        child: const Text('Open Only'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: 'Detected & Saved NVRs (${nvrs.length})',
            subtitle: 'Ek tap me NVR panel ya settings kholein',
            icon: Icons.bookmarks_outlined,
            child: nvrs.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: Text(
                        'Abhi koi NVR saved nahi hai. Upar IP daal kar save karein ya Devices tab se scan karein.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                      ),
                    ),
                  )
                : Column(
                    children: nvrs.map((nvr) {
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.background,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.dns_rounded, color: AppColors.secondary, size: 22),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        nvr.name,
                                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                      ),
                                      Text(
                                        '${nvr.webUrl} • ${nvr.brandHint}',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: AppColors.textSecondary,
                                          fontFamily: 'monospace',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (nvr.isDemo)
                                  const StatusPill(label: 'Demo', color: AppColors.warning),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: ElevatedButton.icon(
                                    onPressed: () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => NvrBrowserScreen(
                                          device: widget.controller.resolveDevice(nvr),
                                        ),
                                      ),
                                    ),
                                    icon: const Icon(Icons.open_in_browser, size: 17),
                                    label: const Text('NVR Kholein'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                OutlinedButton.icon(
                                  onPressed: () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => DeviceDetailScreen(
                                        controller: widget.controller,
                                        device: nvr,
                                      ),
                                    ),
                                  ),
                                  icon: const Icon(Icons.settings_outlined, size: 17),
                                  label: const Text('Config'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
          ),
        ],
      ),
    );
  }
}
