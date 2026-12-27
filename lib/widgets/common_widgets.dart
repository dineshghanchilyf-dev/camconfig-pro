import 'package:material_ui/material_ui.dart';

import '../models/cctv_models.dart';
import '../theme/app_theme.dart';

class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }
}

class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.trailing,
    required this.child,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (icon != null) ...[
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, size: 18, color: AppColors.primary),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 14),
            child,
          ],
        ),
      ),
    );
  }
}

class KeyValueRow extends StatelessWidget {
  const KeyValueRow({
    super.key,
    required this.label,
    required this.value,
    this.monospace = false,
  });

  final String label;
  final String value;
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
          ),
          Expanded(
            child: SelectableText(
              value.isEmpty ? '—' : value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
                fontFamily: monospace ? 'monospace' : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<({String username, String password})?> showCredentialsDialog(
  BuildContext context, {
  required String deviceName,
  required String initialUsername,
  String initialPassword = '',
}) {
  final userCtrl = TextEditingController(text: initialUsername.isNotEmpty ? initialUsername : 'admin');
  final passCtrl = TextEditingController(text: initialPassword);
  var obscure = true;

  return showDialog<({String username, String password})>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        backgroundColor: AppColors.surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: AppColors.border),
        ),
        title: Row(
          children: [
            const Icon(Icons.lock_outline, color: AppColors.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Login — $deviceName',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Camera/NVR ka ONVIF username aur password dalein (sirf is session me memory me rahega).',
                style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: userCtrl,
                decoration: const InputDecoration(
                  labelText: 'Username',
                  prefixIcon: Icon(Icons.person_outline, size: 18),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: passCtrl,
                obscureText: obscure,
                decoration: InputDecoration(
                  labelText: 'Password',
                  prefixIcon: const Icon(Icons.key_outlined, size: 18),
                  suffixIcon: IconButton(
                    icon: Icon(obscure ? Icons.visibility_off : Icons.visibility, size: 18),
                    onPressed: () => setState(() => obscure = !obscure),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop((
              username: userCtrl.text.trim().isNotEmpty ? userCtrl.text.trim() : 'admin',
              password: passCtrl.text,
            )),
            child: const Text('Save & Connect'),
          ),
        ],
      ),
    ),
  );
}

class ManualDeviceFormResult {
  const ManualDeviceFormResult({
    required this.ip,
    required this.onvifPort,
    required this.httpPort,
    required this.useHttps,
    required this.name,
    required this.type,
    required this.username,
    required this.password,
  });

  final String ip;
  final int onvifPort;
  final int httpPort;
  final bool useHttps;
  final String name;
  final CctvDeviceType type;
  final String username;
  final String password;
}

Future<ManualDeviceFormResult?> showAddDeviceDialog(
  BuildContext context, {
  String? suggestedIp,
  CctvDeviceType initialType = CctvDeviceType.camera,
}) {
  final formKey = GlobalKey<FormState>();
  final ipCtrl = TextEditingController(text: suggestedIp ?? '');
  final nameCtrl = TextEditingController();
  final onvifPortCtrl = TextEditingController(text: '80');
  final httpPortCtrl = TextEditingController(text: '80');
  final userCtrl = TextEditingController(text: 'admin');
  final passCtrl = TextEditingController();
  var deviceType = initialType;
  var useHttps = false;
  var obscure = true;

  return showDialog<ManualDeviceFormResult>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        backgroundColor: AppColors.surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: AppColors.border),
        ),
        title: const Row(
          children: [
            Icon(Icons.add_circle_outline, color: AppColors.primary),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Manual Device Add Karein',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedButton<CctvDeviceType>(
                  segments: const [
                    ButtonSegment(
                      value: CctvDeviceType.camera,
                      label: Text('Camera'),
                      icon: Icon(Icons.videocam_outlined, size: 16),
                    ),
                    ButtonSegment(
                      value: CctvDeviceType.nvr,
                      label: Text('NVR / DVR'),
                      icon: Icon(Icons.dns_outlined, size: 16),
                    ),
                  ],
                  selected: {deviceType == CctvDeviceType.nvr ? CctvDeviceType.nvr : CctvDeviceType.camera},
                  onSelectionChanged: (s) => setState(() => deviceType = s.first),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: ipCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'IP Address *',
                    hintText: 'e.g. 192.168.1.108',
                    prefixIcon: Icon(Icons.lan_outlined, size: 18),
                  ),
                  validator: (val) {
                    if (val == null || !IpUtils.isValidIpv4(val)) {
                      return 'Sahi IPv4 address dalein';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Name (optional)',
                    hintText: 'e.g. Main Gate Camera',
                    prefixIcon: Icon(Icons.label_outline, size: 18),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: onvifPortCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'ONVIF Port'),
                        validator: (v) {
                          final p = int.tryParse(v ?? '');
                          if (p == null || p < 1 || p > 65535) return '1-65535';
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: httpPortCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Web Port'),
                        validator: (v) {
                          final p = int.tryParse(v ?? '');
                          if (p == null || p < 1 || p > 65535) return '1-65535';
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
                  title: const Text('Use HTTPS (SSL)', style: TextStyle(fontSize: 13)),
                  value: useHttps,
                  onChanged: (v) => setState(() {
                    useHttps = v;
                    if (v && httpPortCtrl.text == '80') httpPortCtrl.text = '443';
                    if (!v && httpPortCtrl.text == '443') httpPortCtrl.text = '80';
                  }),
                ),
                const SizedBox(height: 6),
                TextFormField(
                  controller: userCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Username',
                    prefixIcon: Icon(Icons.person_outline, size: 18),
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: passCtrl,
                  obscureText: obscure,
                  decoration: InputDecoration(
                    labelText: 'Password (optional)',
                    prefixIcon: const Icon(Icons.key_outlined, size: 18),
                    suffixIcon: IconButton(
                      icon: Icon(obscure ? Icons.visibility_off : Icons.visibility, size: 18),
                      onPressed: () => setState(() => obscure = !obscure),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Tip: Common ONVIF ports: 80 (Hikvision/Dahua/CP Plus), 8080, ya 8899 (XM/Generic).',
                  style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.of(ctx).pop(
                ManualDeviceFormResult(
                  ip: ipCtrl.text.trim(),
                  onvifPort: int.parse(onvifPortCtrl.text.trim()),
                  httpPort: int.parse(httpPortCtrl.text.trim()),
                  useHttps: useHttps,
                  name: nameCtrl.text.trim(),
                  type: deviceType,
                  username: userCtrl.text.trim(),
                  password: passCtrl.text,
                ),
              );
            },
            child: const Text('Add Device'),
          ),
        ],
      ),
    ),
  );
}
