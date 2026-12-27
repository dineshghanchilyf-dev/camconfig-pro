import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../models/cctv_models.dart';
import '../theme/app_theme.dart';
import '../widgets/common_widgets.dart';

/// In-app NVR/Camera Web UI opener with HTTP/HTTPS toggle, port switcher,
/// external browser fallback, and clear Demo preview when Demo Mode is active.
class NvrBrowserScreen extends StatefulWidget {
  const NvrBrowserScreen({
    super.key,
    required this.device,
  });

  final CctvDevice device;

  @override
  State<NvrBrowserScreen> createState() => _NvrBrowserScreenState();
}

class _NvrBrowserScreenState extends State<NvrBrowserScreen> {
  late bool _useHttps;
  late int _port;
  late TextEditingController _urlCtrl;
  WebViewController? _webController;
  int _progress = 0;
  String? _errorText;
  bool _canGoBack = false;
  bool _canGoForward = false;

  @override
  void initState() {
    super.initState();
    _useHttps = widget.device.useHttps;
    _port = widget.device.httpPort;
    _urlCtrl = TextEditingController(text: _currentUrl);

    if (!widget.device.isDemo) {
      _initWebView();
    }
  }

  String get _currentUrl {
    final scheme = _useHttps ? 'https' : 'http';
    final isDefault = (_useHttps && _port == 443) || (!_useHttps && _port == 80);
    return isDefault ? '$scheme://${widget.device.ip}/' : '$scheme://${widget.device.ip}:$_port/';
  }

  void _initWebView() {
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(AppColors.background)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (progress) {
            if (!mounted) return;
            setState(() => _progress = progress);
          },
          onPageStarted: (url) {
            if (!mounted) return;
            setState(() {
              _errorText = null;
              _urlCtrl.text = url;
            });
          },
          onPageFinished: (url) async {
            if (!mounted) return;
            final back = await _webController?.canGoBack() ?? false;
            final fwd = await _webController?.canGoForward() ?? false;
            if (!mounted) return;
            setState(() {
              _urlCtrl.text = url;
              _canGoBack = back;
              _canGoForward = fwd;
            });
          },
          onWebResourceError: (error) {
            if (!mounted) return;
            if (error.isForMainFrame ?? true) {
              setState(() => _errorText = error.description);
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(_currentUrl));

    _webController = controller;
  }

  void _loadUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;
    final normalized = trimmed.startsWith('http://') || trimmed.startsWith('https://')
        ? trimmed
        : '${_useHttps ? 'https' : 'http'}://$trimmed';
    final uri = Uri.tryParse(normalized);
    if (uri == null) return;
    _urlCtrl.text = uri.toString();
    setState(() => _errorText = null);
    if (!widget.device.isDemo) {
      _webController?.loadRequest(uri);
    }
  }

  Future<void> _openExternal() async {
    final uri = Uri.tryParse(_urlCtrl.text.trim().isNotEmpty ? _urlCtrl.text.trim() : _currentUrl);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('External browser open nahi ho saka.')),
      );
    }
  }

  void _switchPort(int newPort, {bool? https}) {
    setState(() {
      _port = newPort;
      if (https != null) _useHttps = https;
    });
    _loadUrl(_currentUrl);
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.device;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              d.name,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              'NVR / Web Panel • ${d.ip}',
              style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Open in Chrome / External Browser',
            icon: const Icon(Icons.open_in_browser),
            onPressed: _openExternal,
          ),
          IconButton(
            tooltip: 'Reload',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              if (!d.isDemo) {
                setState(() => _errorText = null);
                _webController?.reload();
              }
            },
          ),
        ],
      ),
      body: Column(
        children: [
          // URL Bar & quick controls
          Container(
            color: AppColors.surface,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: _canGoBack ? () => _webController?.goBack() : null,
                      icon: const Icon(Icons.arrow_back_ios_new, size: 17),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: _canGoForward ? () => _webController?.goForward() : null,
                      icon: const Icon(Icons.arrow_forward_ios, size: 17),
                    ),
                    Expanded(
                      child: SizedBox(
                        height: 40,
                        child: TextField(
                          controller: _urlCtrl,
                          textInputAction: TextInputAction.go,
                          style: const TextStyle(fontSize: 12.5, fontFamily: 'monospace'),
                          decoration: InputDecoration(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            suffixIcon: IconButton(
                              icon: const Icon(Icons.copy, size: 16),
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: _urlCtrl.text));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('URL copied!')),
                                );
                              },
                            ),
                          ),
                          onSubmitted: _loadUrl,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ActionChip(
                        label: Text(_useHttps ? 'HTTPS' : 'HTTP'),
                        avatar: Icon(
                          _useHttps ? Icons.https : Icons.http,
                          size: 16,
                          color: _useHttps ? AppColors.success : AppColors.warning,
                        ),
                        onPressed: () => _switchPort(
                          _useHttps && _port == 443 ? 80 : (!_useHttps && _port == 80 ? 443 : _port),
                          https: !_useHttps,
                        ),
                      ),
                      const SizedBox(width: 6),
                      for (final p in [80, 8080, 443, 81])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(':$p'),
                            selected: _port == p,
                            onSelected: (_) => _switchPort(p, https: p == 443 ? true : (p == 80 ? false : _useHttps)),
                          ),
                        ),
                      if (d.username.isNotEmpty)
                        ActionChip(
                          avatar: const Icon(Icons.person_outline, size: 15),
                          label: Text('Copy "${d.username}"'),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: d.username));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Username copied!')),
                            );
                          },
                        ),
                      if (d.password.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        ActionChip(
                          avatar: const Icon(Icons.key_outlined, size: 15),
                          label: const Text('Copy Password'),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: d.password));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Password copied!')),
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (!d.isDemo && _progress > 0 && _progress < 100)
            LinearProgressIndicator(
              value: _progress / 100,
              minHeight: 2.5,
              color: AppColors.primary,
              backgroundColor: AppColors.border,
            ),
          Expanded(
            child: d.isDemo
                ? _DemoNvrPanel(device: d, currentUrl: _urlCtrl.text, onOpenExternal: _openExternal)
                : _errorText != null
                    ? _WebErrorView(
                        url: _urlCtrl.text,
                        error: _errorText!,
                        onRetry: () => _loadUrl(_urlCtrl.text),
                        onSwitchHttps: () => _switchPort(_useHttps ? 80 : 443, https: !_useHttps),
                        onOpenExternal: _openExternal,
                      )
                    : WebViewWidget(controller: _webController!),
          ),
        ],
      ),
    );
  }
}

class _WebErrorView extends StatelessWidget {
  const _WebErrorView({
    required this.url,
    required this.error,
    required this.onRetry,
    required this.onSwitchHttps,
    required this.onOpenExternal,
  });

  final String url;
  final String error;
  final VoidCallback onRetry;
  final VoidCallback onSwitchHttps;
  final VoidCallback onOpenExternal;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.wifi_off_rounded, size: 38, color: AppColors.warning),
            ),
            const SizedBox(height: 16),
            const Text(
              'NVR / Web Panel Open Nahi Hua',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              '$url\n$error',
              style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 14),
            const Text(
              'Check karein:\n• Phone aur NVR same Wi-Fi / LAN router par hain\n• Web port 80 / 8080 / 443 sahi hai\n• Kuch purane NVR Chrome me better khulte hain',
              style: TextStyle(fontSize: 12.5, color: AppColors.textMuted, height: 1.5),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                ElevatedButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Retry'),
                ),
                OutlinedButton.icon(
                  onPressed: onSwitchHttps,
                  icon: const Icon(Icons.swap_horiz, size: 18),
                  label: const Text('Try HTTP/HTTPS'),
                ),
                OutlinedButton.icon(
                  onPressed: onOpenExternal,
                  icon: const Icon(Icons.open_in_browser, size: 18),
                  label: const Text('Open in Chrome'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DemoNvrPanel extends StatelessWidget {
  const _DemoNvrPanel({
    required this.device,
    required this.currentUrl,
    required this.onOpenExternal,
  });

  final CctvDevice device;
  final String currentUrl;
  final VoidCallback onOpenExternal;

  @override
  Widget build(BuildContext context) {
    final channels = [
      ('CH 1', 'Main Gate', true, '2560×1440 • H.265'),
      ('CH 2', 'Reception', true, '1920×1080 • H.265'),
      ('CH 3', 'Parking', true, '1920×1080 • H.264'),
      ('CH 4', 'Back Door', false, 'No Signal'),
    ];
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.primary.withValues(alpha: 0.4)),
          ),
          child: Row(
            children: [
              const Icon(Icons.info_outline, color: AppColors.primary, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Demo NVR Preview ($currentUrl). Real NVR par live web login interface yahan khulega.',
                  style: const TextStyle(fontSize: 12, color: AppColors.textPrimary),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: 1.25,
          ),
          itemCount: channels.length,
          itemBuilder: (_, i) {
            final (ch, title, online, info) = channels[i];
            return Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF070C17),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: online ? AppColors.border : AppColors.danger.withValues(alpha: 0.45)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      StatusPill(
                        label: ch,
                        color: online ? AppColors.success : AppColors.danger,
                      ),
                      if (online)
                        const Row(
                          children: [
                            Icon(Icons.fiber_manual_record, size: 9, color: AppColors.danger),
                            SizedBox(width: 3),
                            Text('REC', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.danger)),
                          ],
                        ),
                    ],
                  ),
                  Center(
                    child: Icon(
                      online ? Icons.videocam_outlined : Icons.videocam_off_outlined,
                      size: 32,
                      color: online ? AppColors.primary.withValues(alpha: 0.7) : AppColors.textMuted,
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                      Text(info, style: const TextStyle(fontSize: 10.5, color: AppColors.textMuted)),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'Quick NVR Web Info',
          icon: Icons.dns_outlined,
          child: Column(
            children: [
              KeyValueRow(label: 'Model', value: device.model),
              KeyValueRow(label: 'Web URL', value: currentUrl, monospace: true),
              KeyValueRow(label: 'Ports Open', value: device.openPorts.join(', '), monospace: true),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: onOpenExternal,
                  icon: const Icon(Icons.open_in_browser, size: 18),
                  label: const Text('External Browser me Kholein'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
