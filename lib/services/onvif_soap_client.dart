import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:xml/xml.dart';

import '../models/cctv_models.dart';

class OnvifException implements Exception {
  OnvifException(this.message, {this.statusCode, this.isAuthError = false, this.faultReason});

  final String message;
  final int? statusCode;
  final bool isAuthError;
  final String? faultReason;

  @override
  String toString() => message;
}

class SoapHttpResponse {
  const SoapHttpResponse({
    required this.statusCode,
    required this.body,
    this.headers = const {},
  });

  final int statusCode;
  final String body;
  final Map<String, String> headers;
}

typedef SoapPostTransport = Future<SoapHttpResponse> Function({
  required Uri uri,
  required String body,
  required Map<String, String> headers,
  required Duration timeout,
  required bool allowSelfSignedLocal,
});

/// Real universal ONVIF SOAP client (WS-Security UsernameToken digest auth).
class OnvifSoapClient {
  OnvifSoapClient({
    required this.device,
    this.timeout = const Duration(seconds: 7),
    this.allowSelfSignedLocal = false,
    SoapPostTransport? customTransport,
  }) : _transport = customTransport ?? _defaultHttpPost;

  final CctvDevice device;
  final Duration timeout;
  final bool allowSelfSignedLocal;
  final SoapPostTransport _transport;

  Duration _clockOffset = Duration.zero;
  bool _clockSynced = false;
  ServiceEndpoints? _cachedEndpoints;

  static Future<SoapHttpResponse> _defaultHttpPost({
    required Uri uri,
    required String body,
    required Map<String, String> headers,
    required Duration timeout,
    required bool allowSelfSignedLocal,
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    if (allowSelfSignedLocal && uri.scheme == 'https' && IpUtils.isPrivateIpv4(uri.host)) {
      client.badCertificateCallback = (_, host, _) => host == uri.host && IpUtils.isPrivateIpv4(host);
    }
    try {
      final request = await client.postUrl(uri).timeout(timeout);
      headers.forEach(request.headers.set);
      final encoded = utf8.encode(body);
      request.contentLength = encoded.length;
      request.add(encoded);
      final response = await request.close().timeout(timeout);
      final bytes = await response.fold<List<int>>(
        <int>[],
        (acc, chunk) => acc..addAll(chunk),
      );
      final responseHeaders = <String, String>{};
      response.headers.forEach((name, values) {
        if (values.isNotEmpty) {
          responseHeaders[name.toLowerCase()] = values.join(', ');
        }
      });
      return SoapHttpResponse(
        statusCode: response.statusCode,
        body: utf8.decode(bytes, allowMalformed: true),
        headers: responseHeaders,
      );
    } on SocketException catch (e) {
      throw OnvifException('Device unreachable (${e.message}). Check same Wi-Fi & IP.');
    } on HttpException catch (e) {
      throw OnvifException('HTTP error: ${e.message}');
    } on HandshakeException {
      throw OnvifException(
        'HTTPS certificate untrusted. Enable local self-signed SSL or switch to HTTP port 80.',
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Fetches snapshot bytes using HTTP Basic or Digest auth if requested by camera.
  Future<Uint8List> fetchSnapshotBytes(String snapshotUrl) async {
    final uri = Uri.parse(snapshotUrl);
    final client = HttpClient()..connectionTimeout = timeout;
    if (allowSelfSignedLocal && uri.scheme == 'https' && IpUtils.isPrivateIpv4(uri.host)) {
      client.badCertificateCallback = (_, host, _) => host == uri.host && IpUtils.isPrivateIpv4(host);
    }
    try {
      var req = await client.getUrl(uri).timeout(timeout);
      var res = await req.close().timeout(timeout);
      if (res.statusCode == 401 && device.username.isNotEmpty) {
        final wwwAuth = res.headers.value(HttpHeaders.wwwAuthenticateHeader) ?? '';
        await res.drain<void>();
        final authHeader = buildHttpAuthHeader(
          challenge: wwwAuth,
          method: 'GET',
          uri: uri.hasQuery ? '${uri.path}?${uri.query}' : uri.path,
          username: device.username,
          password: device.password,
        );
        if (authHeader != null) {
          req = await client.getUrl(uri).timeout(timeout);
          req.headers.set(HttpHeaders.authorizationHeader, authHeader);
          res = await req.close().timeout(timeout);
        }
      }
      if (res.statusCode == 401) {
        throw OnvifException('Snapshot auth failed (401). Check username/password.', statusCode: 401, isAuthError: true);
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw OnvifException('Snapshot failed (HTTP ${res.statusCode})', statusCode: res.statusCode);
      }
      final bytes = await res.fold<List<int>>(<int>[], (acc, c) => acc..addAll(c));
      return Uint8List.fromList(bytes);
    } finally {
      client.close(force: true);
    }
  }

  /// Builds WS-Security UsernameToken PasswordDigest header (Base64(SHA1(nonce + created + password))).
  static String buildSecurityHeader({
    required String username,
    required String password,
    DateTime? timestampUtc,
    Uint8List? nonceBytes,
  }) {
    if (username.trim().isEmpty) return '';
    final random = Random.secure();
    final nonce = nonceBytes ?? Uint8List.fromList(List.generate(16, (_) => random.nextInt(256)));
    final nonceB64 = base64Encode(nonce);
    final created = (timestampUtc ?? DateTime.now().toUtc()).toUtc().toIso8601String();
    final createdClean = created.contains('.') ? '${created.split('.').first}Z' : created;
    final digestInput = <int>[
      ...nonce,
      ...utf8.encode(createdClean),
      ...utf8.encode(password),
    ];
    final passwordDigest = base64Encode(sha1.convert(digestInput).bytes);

    return '''
  <s:Header>
    <wsse:Security s:mustUnderstand="1" xmlns:wsse="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-secext-1.0.xsd" xmlns:wsu="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-utility-1.0.xsd">
      <wsse:UsernameToken>
        <wsse:Username>${escapeXml(username)}</wsse:Username>
        <wsse:Password Type="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-username-token-profile-1.0#PasswordDigest">$passwordDigest</wsse:Password>
        <wsse:Nonce EncodingType="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-soap-message-security-1.0#Base64Binary">$nonceB64</wsse:Nonce>
        <wsu:Created>$createdClean</wsu:Created>
      </wsse:UsernameToken>
    </wsse:Security>
  </s:Header>''';
  }

  static String? buildHttpAuthHeader({
    required String challenge,
    required String method,
    required String uri,
    required String username,
    required String password,
  }) {
    final trimmed = challenge.trim();
    if (trimmed.toLowerCase().startsWith('basic')) {
      final token = base64Encode(utf8.encode('$username:$password'));
      return 'Basic $token';
    }
    if (!trimmed.toLowerCase().startsWith('digest')) return null;

    String? param(String key) {
      final reg = RegExp('$key=("([^"]+)"|([^,\\s]+))', caseSensitive: false);
      final match = reg.firstMatch(trimmed);
      return match?.group(2) ?? match?.group(3);
    }

    final realm = param('realm') ?? '';
    final nonce = param('nonce') ?? '';
    final qopRaw = param('qop') ?? '';
    final opaque = param('opaque');
    if (nonce.isEmpty) return null;

    String md5Hex(String s) => md5.convert(utf8.encode(s)).toString();

    final ha1 = md5Hex('$username:$realm:$password');
    final ha2 = md5Hex('$method:$uri');
    final qop = qopRaw.split(',').map((e) => e.trim()).contains('auth') ? 'auth' : '';
    final cnonce = md5Hex('${DateTime.now().microsecondsSinceEpoch}:${Random().nextInt(99999)}').substring(0, 16);
    const nc = '00000001';

    final response = qop.isNotEmpty
        ? md5Hex('$ha1:$nonce:$nc:$cnonce:$qop:$ha2')
        : md5Hex('$ha1:$nonce:$ha2');

    final parts = <String>[
      'username="$username"',
      'realm="$realm"',
      'nonce="$nonce"',
      'uri="$uri"',
      'response="$response"',
      if (qop.isNotEmpty) 'qop=$qop',
      if (qop.isNotEmpty) 'nc=$nc',
      if (qop.isNotEmpty) 'cnonce="$cnonce"',
      if (opaque != null && opaque.isNotEmpty) 'opaque="$opaque"',
    ];
    return 'Digest ${parts.join(', ')}';
  }

  static String escapeXml(String input) {
    return input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  String _buildEnvelope(String bodyXml, {required bool authenticate}) {
    final header = authenticate
        ? buildSecurityHeader(
            username: device.username,
            password: device.password,
            timestampUtc: DateTime.now().toUtc().add(_clockOffset),
          )
        : '';
    return '''<?xml version="1.0" encoding="utf-8"?>
<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope"
  xmlns:tds="http://www.onvif.org/ver10/device/wsdl"
  xmlns:trt="http://www.onvif.org/ver10/media/wsdl"
  xmlns:timg="http://www.onvif.org/ver20/imaging/wsdl"
  xmlns:tt="http://www.onvif.org/ver10/schema">
$header
  <s:Body>
$bodyXml
  </s:Body>
</s:Envelope>''';
  }

  Future<XmlDocument> _sendSoap({
    required String url,
    required String action,
    required String bodyXml,
    bool authenticate = true,
    bool syncClockFirst = true,
  }) async {
    if (authenticate && syncClockFirst && !_clockSynced) {
      await _trySyncClockOffset();
    }

    final uri = Uri.parse(url);
    final envelope = _buildEnvelope(bodyXml, authenticate: authenticate);
    final headers = <String, String>{
      'Content-Type': 'application/soap+xml; charset=utf-8; action="$action"',
    };

    var res = await _transport(
      uri: uri,
      body: envelope,
      headers: headers,
      timeout: timeout,
      allowSelfSignedLocal: allowSelfSignedLocal,
    );

    if (res.statusCode == 401 && authenticate && device.username.isNotEmpty) {
      final challenge = res.headers['www-authenticate'] ?? '';
      final authHeader = buildHttpAuthHeader(
        challenge: challenge,
        method: 'POST',
        uri: uri.hasQuery ? '${uri.path}?${uri.query}' : uri.path,
        username: device.username,
        password: device.password,
      );
      if (authHeader != null) {
        res = await _transport(
          uri: uri,
          body: envelope,
          headers: {...headers, 'Authorization': authHeader},
          timeout: timeout,
          allowSelfSignedLocal: allowSelfSignedLocal,
        );
      }
    }

    XmlDocument? doc;
    try {
      doc = XmlDocument.parse(res.body);
    } catch (_) {
      doc = null;
    }

    final faultReason = doc != null ? _extractSoapFault(doc) : null;
    if (res.statusCode == 401 ||
        (faultReason != null &&
            (faultReason.toLowerCase().contains('not authorized') ||
                faultReason.toLowerCase().contains('unauthorized') ||
                faultReason.toLowerCase().contains('sender not authorized') ||
                faultReason.toLowerCase().contains('failedauthentication')))) {
      throw OnvifException(
        'Login failed (wrong username/password ya ONVIF user disabled).',
        statusCode: res.statusCode,
        isAuthError: true,
        faultReason: faultReason,
      );
    }

    if (res.statusCode < 200 || res.statusCode >= 300 || faultReason != null) {
      throw OnvifException(
        faultReason ?? 'ONVIF request failed (HTTP ${res.statusCode})',
        statusCode: res.statusCode,
        faultReason: faultReason,
      );
    }

    if (doc == null) {
      throw OnvifException('Invalid XML response from device.');
    }
    return doc;
  }

  Future<void> _trySyncClockOffset() async {
    _clockSynced = true;
    try {
      final dt = await getSystemDateAndTime();
      if (dt != null) {
        _clockOffset = dt.difference(DateTime.now().toUtc());
      }
    } catch (_) {
      _clockOffset = Duration.zero;
    }
  }

  Future<DateTime?> getSystemDateAndTime() async {
    try {
      final doc = await _sendSoap(
        url: device.deviceServiceUrl,
        action: 'http://www.onvif.org/ver10/device/wsdl/GetSystemDateAndTime',
        bodyXml: '    <tds:GetSystemDateAndTime/>',
        authenticate: false,
        syncClockFirst: false,
      );
      final utcEl = _firstByLocalName(doc, 'UTCDateTime');
      if (utcEl == null) return null;
      final year = _childInt(utcEl, 'Year');
      final month = _childInt(utcEl, 'Month');
      final day = _childInt(utcEl, 'Day');
      final hour = _childInt(utcEl, 'Hour') ?? 0;
      final minute = _childInt(utcEl, 'Minute') ?? 0;
      final second = _childInt(utcEl, 'Second') ?? 0;
      if (year == null || month == null || day == null) return null;
      return DateTime.utc(year, month, day, hour, minute, second);
    } catch (_) {
      return null;
    }
  }

  Future<void> setSystemDateAndTime(DateTime utcTime) async {
    final t = utcTime.toUtc();
    await _sendSoap(
      url: device.deviceServiceUrl,
      action: 'http://www.onvif.org/ver10/device/wsdl/SetSystemDateAndTime',
      bodyXml: '''    <tds:SetSystemDateAndTime>
      <tds:DateTimeType>Manual</tds:DateTimeType>
      <tds:DaylightSavings>false</tds:DaylightSavings>
      <tds:UTCDateTime>
        <tt:Time>
          <tt:Hour>${t.hour}</tt:Hour>
          <tt:Minute>${t.minute}</tt:Minute>
          <tt:Second>${t.second}</tt:Second>
        </tt:Time>
        <tt:Date>
          <tt:Year>${t.year}</tt:Year>
          <tt:Month>${t.month}</tt:Month>
          <tt:Day>${t.day}</tt:Day>
        </tt:Date>
      </tds:UTCDateTime>
    </tds:SetSystemDateAndTime>''',
    );
    _clockOffset = Duration.zero;
  }

  Future<CctvDevice> probeDeviceBasicInfo() async {
    try {
      final doc = await _sendSoap(
        url: device.deviceServiceUrl,
        action: 'http://www.onvif.org/ver10/device/wsdl/GetDeviceInformation',
        bodyXml: '    <tds:GetDeviceInformation/>',
        authenticate: device.username.isNotEmpty && device.password.isNotEmpty,
      );
      final manufacturer = _textByLocalName(doc, 'Manufacturer');
      final model = _textByLocalName(doc, 'Model');
      final firmware = _textByLocalName(doc, 'FirmwareVersion');
      final serial = _textByLocalName(doc, 'SerialNumber');
      final hwId = _textByLocalName(doc, 'HardwareId');

      final inferredType = _inferDeviceType('$manufacturer $model ${device.scopes.join(' ')}');
      return device.copyWith(
        manufacturer: manufacturer.isNotEmpty ? manufacturer : device.manufacturer,
        model: model.isNotEmpty ? model : device.model,
        name: model.isNotEmpty
            ? (manufacturer.isNotEmpty ? '$manufacturer $model' : model)
            : device.name,
        firmwareVersion: firmware.isNotEmpty ? firmware : device.firmwareVersion,
        serialNumber: serial.isNotEmpty ? serial : device.serialNumber,
        hardwareId: hwId.isNotEmpty ? hwId : device.hardwareId,
        type: inferredType != CctvDeviceType.unknown ? inferredType : device.type,
        isOnline: true,
        lastSeen: DateTime.now(),
      );
    } on OnvifException {
      rethrow;
    }
  }

  Future<ServiceEndpoints> getCapabilities() async {
    if (_cachedEndpoints != null) return _cachedEndpoints!;
    String? mediaUrl;
    String? imagingUrl;
    try {
      final doc = await _sendSoap(
        url: device.deviceServiceUrl,
        action: 'http://www.onvif.org/ver10/device/wsdl/GetCapabilities',
        bodyXml: '''    <tds:GetCapabilities>
      <tds:Category>All</tds:Category>
    </tds:GetCapabilities>''',
        authenticate: device.username.isNotEmpty,
      );
      final mediaEl = _firstByLocalName(doc, 'Media');
      mediaUrl = mediaEl != null ? _textByLocalName(mediaEl, 'XAddr') : null;
      final imagingEl = _firstByLocalName(doc, 'Imaging');
      imagingUrl = imagingEl != null ? _textByLocalName(imagingEl, 'XAddr') : null;
    } catch (_) {
      // Fallback to standard paths below
    }

    final baseUri = Uri.parse(device.deviceServiceUrl);
    final origin = '${baseUri.scheme}://${baseUri.host}:${baseUri.hasPort ? baseUri.port : (baseUri.scheme == 'https' ? 443 : 80)}';
    _cachedEndpoints = ServiceEndpoints(
      deviceUrl: device.deviceServiceUrl,
      mediaUrl: _rewriteHostIfNeeded(mediaUrl, origin) ?? '$origin/onvif/media_service',
      imagingUrl: _rewriteHostIfNeeded(imagingUrl, origin) ?? '$origin/onvif/imaging_service',
    );
    return _cachedEndpoints!;
  }

  String? _rewriteHostIfNeeded(String? xAddr, String origin) {
    if (xAddr == null || xAddr.trim().isEmpty) return null;
    final parsed = Uri.tryParse(xAddr.trim());
    if (parsed == null) return null;
    final originUri = Uri.parse(origin);
    if (parsed.host != originUri.host || parsed.port != originUri.port) {
      return parsed.replace(scheme: originUri.scheme, host: originUri.host, port: originUri.port).toString();
    }
    return parsed.toString();
  }

  Future<NetworkConfig> getNetworkConfig() async {
    final ifaceDoc = await _sendSoap(
      url: device.deviceServiceUrl,
      action: 'http://www.onvif.org/ver10/device/wsdl/GetNetworkInterfaces',
      bodyXml: '    <tds:GetNetworkInterfaces/>',
    );

    final ifaceEl = _firstByLocalName(ifaceDoc, 'NetworkInterfaces');
    if (ifaceEl == null) {
      throw OnvifException('Camera did not return NetworkInterfaces.');
    }

    final token = ifaceEl.getAttribute('token') ?? 'eth0';
    final enabled = _textByLocalName(ifaceEl, 'Enabled').toLowerCase() != 'false';
    final infoEl = _firstByLocalName(ifaceEl, 'Info');
    final name = infoEl != null ? _textByLocalName(infoEl, 'Name') : token;
    final mac = infoEl != null ? _textByLocalName(infoEl, 'HwAddress') : '';
    final mtu = infoEl != null ? (_childInt(infoEl, 'MTU') ?? 1500) : 1500;

    final ipv4El = _firstByLocalName(ifaceEl, 'IPv4');
    final configEl = ipv4El != null ? _firstByLocalName(ipv4El, 'Config') : null;
    final dhcp = configEl != null && _textByLocalName(configEl, 'DHCP').toLowerCase() == 'true';

    final addrEl = configEl != null
        ? (_firstByLocalName(configEl, 'FromDHCP') ?? _firstByLocalName(configEl, 'Manual'))
        : null;
    final ip = addrEl != null ? _textByLocalName(addrEl, 'Address') : device.ip;
    final prefix = addrEl != null ? (_childInt(addrEl, 'PrefixLength') ?? 24) : 24;

    var gateway = '';
    try {
      final gwDoc = await _sendSoap(
        url: device.deviceServiceUrl,
        action: 'http://www.onvif.org/ver10/device/wsdl/GetNetworkDefaultGateway',
        bodyXml: '    <tds:GetNetworkDefaultGateway/>',
      );
      gateway = _textByLocalName(gwDoc, 'IPv4Address');
    } catch (_) {
      gateway = IpUtils.defaultGatewayFor(ip.isNotEmpty ? ip : device.ip);
    }

    final dnsList = <String>[];
    try {
      final dnsDoc = await _sendSoap(
        url: device.deviceServiceUrl,
        action: 'http://www.onvif.org/ver10/device/wsdl/GetDNS',
        bodyXml: '    <tds:GetDNS/>',
      );
      for (final el in dnsDoc.descendants.whereType<XmlElement>()) {
        if (el.name.local == 'IPv4Address' && el.innerText.trim().isNotEmpty) {
          dnsList.add(el.innerText.trim());
        }
      }
    } catch (_) {
      // Optional
    }

    return NetworkConfig(
      interfaceToken: token,
      interfaceName: name.isNotEmpty ? name : token,
      macAddress: mac,
      enabled: enabled,
      dhcp: dhcp,
      ipAddress: ip.isNotEmpty ? ip : device.ip,
      prefixLength: prefix.clamp(1, 32),
      gateway: gateway,
      dnsServers: dnsList,
      mtu: mtu,
    );
  }

  /// Changes the device IP address / DHCP mode using ONVIF SetNetworkInterfaces.
  Future<bool> setNetworkConfig(NetworkConfig config) async {
    final ipv4Xml = config.dhcp
        ? '''        <tt:IPv4>
          <tt:Enabled>true</tt:Enabled>
          <tt:DHCP>true</tt:DHCP>
        </tt:IPv4>'''
        : '''        <tt:IPv4>
          <tt:Enabled>true</tt:Enabled>
          <tt:Manual>
            <tt:Address>${escapeXml(config.ipAddress)}</tt:Address>
            <tt:PrefixLength>${config.prefixLength.clamp(1, 32)}</tt:PrefixLength>
          </tt:Manual>
          <tt:DHCP>false</tt:DHCP>
        </tt:IPv4>''';

    final doc = await _sendSoap(
      url: device.deviceServiceUrl,
      action: 'http://www.onvif.org/ver10/device/wsdl/SetNetworkInterfaces',
      bodyXml: '''    <tds:SetNetworkInterfaces>
      <tds:InterfaceToken>${escapeXml(config.interfaceToken)}</tds:InterfaceToken>
      <tds:NetworkInterface>
        <tt:Enabled>true</tt:Enabled>
$ipv4Xml
      </tds:NetworkInterface>
    </tds:SetNetworkInterfaces>''',
    );

    final rebootNeeded = _textByLocalName(doc, 'RebootNeeded').toLowerCase() == 'true';

    // Best-effort gateway & DNS update before camera flips IP
    if (!config.dhcp && config.gateway.trim().isNotEmpty) {
      try {
        await _sendSoap(
          url: device.deviceServiceUrl,
          action: 'http://www.onvif.org/ver10/device/wsdl/SetNetworkDefaultGateway',
          bodyXml: '''    <tds:SetNetworkDefaultGateway>
      <tds:IPv4Address>${escapeXml(config.gateway.trim())}</tds:IPv4Address>
    </tds:SetNetworkDefaultGateway>''',
        );
      } catch (_) {
        // Device may already be switching IP
      }
    }

    if (!config.dhcp && config.dnsServers.isNotEmpty) {
      try {
        final dnsXml = config.dnsServers
            .where((e) => IpUtils.isValidIpv4(e))
            .map(
              (ip) => '''      <tds:DNSManual>
        <tt:Type>IPv4</tt:Type>
        <tt:IPv4Address>${escapeXml(ip)}</tt:IPv4Address>
      </tds:DNSManual>''',
            )
            .join('\n');
        if (dnsXml.isNotEmpty) {
          await _sendSoap(
            url: device.deviceServiceUrl,
            action: 'http://www.onvif.org/ver10/device/wsdl/SetDNS',
            bodyXml: '''    <tds:SetDNS>
      <tds:FromDHCP>false</tds:FromDHCP>
$dnsXml
    </tds:SetDNS>''',
          );
        }
      } catch (_) {
        // Optional
      }
    }

    return rebootNeeded;
  }

  Future<String> getHostname() async {
    try {
      final doc = await _sendSoap(
        url: device.deviceServiceUrl,
        action: 'http://www.onvif.org/ver10/device/wsdl/GetHostname',
        bodyXml: '    <tds:GetHostname/>',
      );
      return _textByLocalName(doc, 'Name');
    } catch (_) {
      return '';
    }
  }

  Future<void> setHostname(String hostname) async {
    await _sendSoap(
      url: device.deviceServiceUrl,
      action: 'http://www.onvif.org/ver10/device/wsdl/SetHostname',
      bodyXml: '''    <tds:SetHostname>
      <tds:Name>${escapeXml(hostname.trim())}</tds:Name>
    </tds:SetHostname>''',
    );
  }

  Future<List<MediaProfile>> getMediaProfiles() async {
    final endpoints = await getCapabilities();
    final mediaUrl = endpoints.mediaUrl ?? device.deviceServiceUrl;
    final doc = await _sendSoap(
      url: mediaUrl,
      action: 'http://www.onvif.org/ver10/media/wsdl/GetProfiles',
      bodyXml: '    <trt:GetProfiles/>',
    );

    final profiles = <MediaProfile>[];
    for (final pEl in doc.descendants.whereType<XmlElement>().where((e) => e.name.local == 'Profiles')) {
      final token = pEl.getAttribute('token') ?? '';
      if (token.isEmpty) continue;
      final name = _directChildText(pEl, 'Name');
      final vsEl = _firstByLocalName(pEl, 'VideoSourceConfiguration');
      final vsToken = vsEl != null ? _textByLocalName(vsEl, 'SourceToken') : '';
      final veEl = _firstByLocalName(pEl, 'VideoEncoderConfiguration');
      final veToken = veEl?.getAttribute('token') ?? '';
      final veName = veEl != null ? _directChildText(veEl, 'Name') : '';
      final encoding = veEl != null ? _textByLocalName(veEl, 'Encoding') : 'H264';
      final quality = veEl != null ? (double.tryParse(_textByLocalName(veEl, 'Quality')) ?? 4.0) : 4.0;
      final resEl = veEl != null ? _firstByLocalName(veEl, 'Resolution') : null;
      final width = resEl != null ? (_childInt(resEl, 'Width') ?? 1920) : 1920;
      final height = resEl != null ? (_childInt(resEl, 'Height') ?? 1080) : 1080;
      final rcEl = veEl != null ? _firstByLocalName(veEl, 'RateControl') : null;
      final fps = rcEl != null ? (_childInt(rcEl, 'FrameRateLimit') ?? 25) : 25;
      final bitrate = rcEl != null ? (_childInt(rcEl, 'BitrateLimit') ?? 2048) : 2048;
      final encInterval = rcEl != null ? (_childInt(rcEl, 'EncodingInterval') ?? 1) : 1;
      final h264El = veEl != null ? (_firstByLocalName(veEl, 'H264') ?? _firstByLocalName(veEl, 'H265')) : null;
      final gov = h264El != null ? (_childInt(h264El, 'GovLength') ?? 50) : 50;
      final profileType = h264El != null ? _textByLocalName(h264El, 'H264Profile') : '';
      final sessionTimeout = veEl != null ? _textByLocalName(veEl, 'SessionTimeout') : 'PT60S';

      var rtspUri = '';
      var snapshotUri = '';
      try {
        rtspUri = await getStreamUri(token, mediaUrl: mediaUrl);
      } catch (_) {}
      try {
        snapshotUri = await getSnapshotUri(token, mediaUrl: mediaUrl);
      } catch (_) {}

      profiles.add(
        MediaProfile(
          token: token,
          name: name.isNotEmpty ? name : token,
          videoSourceToken: vsToken,
          encoderToken: veToken,
          encoderName: veName.isNotEmpty ? veName : name,
          encoding: encoding.isNotEmpty ? encoding : 'H264',
          width: width,
          height: height,
          frameRateLimit: fps,
          bitrateLimit: bitrate,
          govLength: gov,
          encodingInterval: encInterval,
          quality: quality,
          sessionTimeout: sessionTimeout.isNotEmpty ? sessionTimeout : 'PT60S',
          rtspUri: rtspUri,
          snapshotUri: snapshotUri,
          profileType: profileType,
        ),
      );
    }

    return profiles;
  }

  Future<String> getStreamUri(String profileToken, {String? mediaUrl}) async {
    final endpoints = await getCapabilities();
    final url = mediaUrl ?? endpoints.mediaUrl ?? device.deviceServiceUrl;
    final doc = await _sendSoap(
      url: url,
      action: 'http://www.onvif.org/ver10/media/wsdl/GetStreamUri',
      bodyXml: '''    <trt:GetStreamUri>
      <trt:StreamSetup>
        <tt:Stream>RTP-Unicast</tt:Stream>
        <tt:Transport>
          <tt:Protocol>RTSP</tt:Protocol>
        </tt:Transport>
      </trt:StreamSetup>
      <trt:ProfileToken>${escapeXml(profileToken)}</trt:ProfileToken>
    </trt:GetStreamUri>''',
    );
    return _textByLocalName(doc, 'Uri');
  }

  Future<String> getSnapshotUri(String profileToken, {String? mediaUrl}) async {
    final endpoints = await getCapabilities();
    final url = mediaUrl ?? endpoints.mediaUrl ?? device.deviceServiceUrl;
    final doc = await _sendSoap(
      url: url,
      action: 'http://www.onvif.org/ver10/media/wsdl/GetSnapshotUri',
      bodyXml: '''    <trt:GetSnapshotUri>
      <trt:ProfileToken>${escapeXml(profileToken)}</trt:ProfileToken>
    </trt:GetSnapshotUri>''',
    );
    return _textByLocalName(doc, 'Uri');
  }

  Future<EncoderOptions> getVideoEncoderOptions(MediaProfile profile) async {
    try {
      final endpoints = await getCapabilities();
      final mediaUrl = endpoints.mediaUrl ?? device.deviceServiceUrl;
      final doc = await _sendSoap(
        url: mediaUrl,
        action: 'http://www.onvif.org/ver10/media/wsdl/GetVideoEncoderConfigurationOptions',
        bodyXml: '''    <trt:GetVideoEncoderConfigurationOptions>
      <trt:ConfigurationToken>${escapeXml(profile.encoderToken)}</trt:ConfigurationToken>
      <trt:ProfileToken>${escapeXml(profile.token)}</trt:ProfileToken>
    </trt:GetVideoEncoderConfigurationOptions>''',
      );

      final encodings = <String>{};
      final resolutions = <VideoResolution>[];
      int fpsMin = 1, fpsMax = 30;
      int brMin = 128, brMax = 8192;
      int govMin = 1, govMax = 150;
      double qMin = 1, qMax = 6;

      final qEl = _firstByLocalName(doc, 'QualityRange');
      if (qEl != null) {
        qMin = double.tryParse(_textByLocalName(qEl, 'Min')) ?? qMin;
        qMax = double.tryParse(_textByLocalName(qEl, 'Max')) ?? qMax;
      }

      if (_firstByLocalName(doc, 'H264') != null) encodings.add('H264');
      if (_firstByLocalName(doc, 'H265') != null) encodings.add('H265');
      if (_firstByLocalName(doc, 'JPEG') != null) encodings.add('JPEG');
      if (encodings.isEmpty) encodings.add(profile.encoding);

      for (final resEl in doc.descendants.whereType<XmlElement>().where((e) => e.name.local == 'ResolutionsAvailable')) {
        final w = _childInt(resEl, 'Width');
        final h = _childInt(resEl, 'Height');
        if (w != null && h != null) {
          final vr = VideoResolution(width: w, height: h);
          if (!resolutions.contains(vr)) resolutions.add(vr);
        }
      }
      if (!resolutions.contains(profile.resolution)) {
        resolutions.insert(0, profile.resolution);
      }

      final frEl = _firstByLocalName(doc, 'FrameRateRange');
      if (frEl != null) {
        fpsMin = _childInt(frEl, 'Min') ?? fpsMin;
        fpsMax = _childInt(frEl, 'Max') ?? fpsMax;
      }

      final govEl = _firstByLocalName(doc, 'GovLengthRange');
      if (govEl != null) {
        govMin = _childInt(govEl, 'Min') ?? govMin;
        govMax = _childInt(govEl, 'Max') ?? govMax;
      }

      final brEl = _firstByLocalName(doc, 'BitrateRange');
      if (brEl != null) {
        brMin = _childInt(brEl, 'Min') ?? brMin;
        brMax = _childInt(brEl, 'Max') ?? brMax;
      }

      return EncoderOptions(
        encodings: encodings.toList(),
        resolutions: resolutions,
        fpsMin: fpsMin,
        fpsMax: max(fpsMin, fpsMax),
        bitrateMin: brMin,
        bitrateMax: max(brMin, brMax),
        govMin: govMin,
        govMax: max(govMin, govMax),
        qualityMin: qMin,
        qualityMax: max(qMin, qMax),
      );
    } catch (_) {
      return const EncoderOptions();
    }
  }

  Future<void> setVideoEncoderConfiguration(MediaProfile profile) async {
    final endpoints = await getCapabilities();
    final mediaUrl = endpoints.mediaUrl ?? device.deviceServiceUrl;
    final codecBlock = profile.encoding.toUpperCase() == 'H264'
        ? '''        <tt:H264>
          <tt:GovLength>${profile.govLength}</tt:GovLength>
          <tt:H264Profile>${profile.profileType.isNotEmpty ? escapeXml(profile.profileType) : 'Main'}</tt:H264Profile>
        </tt:H264>'''
        : '';

    await _sendSoap(
      url: mediaUrl,
      action: 'http://www.onvif.org/ver10/media/wsdl/SetVideoEncoderConfiguration',
      bodyXml: '''    <trt:SetVideoEncoderConfiguration>
      <trt:Configuration token="${escapeXml(profile.encoderToken)}">
        <tt:Name>${escapeXml(profile.encoderName.isNotEmpty ? profile.encoderName : profile.name)}</tt:Name>
        <tt:UseCount>1</tt:UseCount>
        <tt:Encoding>${escapeXml(profile.encoding)}</tt:Encoding>
        <tt:Resolution>
          <tt:Width>${profile.width}</tt:Width>
          <tt:Height>${profile.height}</tt:Height>
        </tt:Resolution>
        <tt:Quality>${profile.quality.toStringAsFixed(1)}</tt:Quality>
        <tt:RateControl>
          <tt:FrameRateLimit>${profile.frameRateLimit}</tt:FrameRateLimit>
          <tt:EncodingInterval>${profile.encodingInterval}</tt:EncodingInterval>
          <tt:BitrateLimit>${profile.bitrateLimit}</tt:BitrateLimit>
        </tt:RateControl>
$codecBlock
        <tt:SessionTimeout>${escapeXml(profile.sessionTimeout)}</tt:SessionTimeout>
      </trt:Configuration>
      <trt:ForcePersistence>true</trt:ForcePersistence>
    </trt:SetVideoEncoderConfiguration>''',
    );
  }

  Future<ImagingSettings> getImagingSettings(String videoSourceToken) async {
    if (videoSourceToken.isEmpty) {
      return const ImagingSettings(supported: false);
    }
    try {
      final endpoints = await getCapabilities();
      final imagingUrl = endpoints.imagingUrl ?? device.deviceServiceUrl;
      final doc = await _sendSoap(
        url: imagingUrl,
        action: 'http://www.onvif.org/ver20/imaging/wsdl/GetImagingSettings',
        bodyXml: '''    <timg:GetImagingSettings>
      <timg:VideoSourceToken>${escapeXml(videoSourceToken)}</timg:VideoSourceToken>
    </timg:GetImagingSettings>''',
      );

      final imgEl = _firstByLocalName(doc, 'ImagingSettings') ?? doc.rootElement;
      final brightness = double.tryParse(_textByLocalName(imgEl, 'Brightness')) ?? 50;
      final contrast = double.tryParse(_textByLocalName(imgEl, 'Contrast')) ?? 50;
      final sat = double.tryParse(_textByLocalName(imgEl, 'ColorSaturation')) ?? 50;
      final sharp = double.tryParse(_textByLocalName(imgEl, 'Sharpness')) ?? 50;
      final ir = _textByLocalName(imgEl, 'IrCutFilter');
      final blcEl = _firstByLocalName(imgEl, 'BacklightCompensation');
      final blcMode = blcEl != null ? _textByLocalName(blcEl, 'Mode') : 'OFF';
      final wdrEl = _firstByLocalName(imgEl, 'WideDynamicRange');
      final wdrMode = wdrEl != null ? _textByLocalName(wdrEl, 'Mode') : 'OFF';

      return ImagingSettings(
        brightness: brightness.clamp(0, 100),
        contrast: contrast.clamp(0, 100),
        colorSaturation: sat.clamp(0, 100),
        sharpness: sharp.clamp(0, 100),
        irCutFilter: const {'AUTO', 'ON', 'OFF'}.contains(ir.toUpperCase()) ? ir.toUpperCase() : 'AUTO',
        backlightMode: blcMode.toUpperCase() == 'ON' ? 'ON' : 'OFF',
        wdrMode: wdrMode.toUpperCase() == 'ON' ? 'ON' : 'OFF',
        supported: true,
      );
    } catch (_) {
      return const ImagingSettings(supported: false);
    }
  }

  Future<void> setImagingSettings(String videoSourceToken, ImagingSettings settings) async {
    final endpoints = await getCapabilities();
    final imagingUrl = endpoints.imagingUrl ?? device.deviceServiceUrl;
    await _sendSoap(
      url: imagingUrl,
      action: 'http://www.onvif.org/ver20/imaging/wsdl/SetImagingSettings',
      bodyXml: '''    <timg:SetImagingSettings>
      <timg:VideoSourceToken>${escapeXml(videoSourceToken)}</timg:VideoSourceToken>
      <timg:ImagingSettings>
        <tt:BacklightCompensation>
          <tt:Mode>${settings.backlightMode}</tt:Mode>
        </tt:BacklightCompensation>
        <tt:Brightness>${settings.brightness.round()}</tt:Brightness>
        <tt:ColorSaturation>${settings.colorSaturation.round()}</tt:ColorSaturation>
        <tt:Contrast>${settings.contrast.round()}</tt:Contrast>
        <tt:IrCutFilter>${settings.irCutFilter}</tt:IrCutFilter>
        <tt:Sharpness>${settings.sharpness.round()}</tt:Sharpness>
        <tt:WideDynamicRange>
          <tt:Mode>${settings.wdrMode}</tt:Mode>
        </tt:WideDynamicRange>
      </timg:ImagingSettings>
      <timg:ForcePersistence>true</timg:ForcePersistence>
    </timg:SetImagingSettings>''',
    );
  }

  Future<List<OsdConfig>> getOsds() async {
    try {
      final endpoints = await getCapabilities();
      final mediaUrl = endpoints.mediaUrl ?? device.deviceServiceUrl;
      final doc = await _sendSoap(
        url: mediaUrl,
        action: 'http://www.onvif.org/ver10/media/wsdl/GetOSDs',
        bodyXml: '    <trt:GetOSDs/>',
      );
      final osds = <OsdConfig>[];
      for (final el in doc.descendants.whereType<XmlElement>().where((e) => e.name.local == 'OSDs')) {
        final token = el.getAttribute('token') ?? '';
        final type = _textByLocalName(el, 'Type');
        if (token.isEmpty || (type.isNotEmpty && type.toLowerCase() != 'text')) continue;
        final textString = _firstByLocalName(el, 'TextString');
        final plainText = textString != null ? _textByLocalName(textString, 'PlainText') : '';
        final vsToken = _textByLocalName(el, 'VideoSourceConfigurationToken');
        final posEl = _firstByLocalName(el, 'Position');
        final posType = posEl != null ? _textByLocalName(posEl, 'Type') : 'UpperLeft';
        if (textString != null) {
          osds.add(
            OsdConfig(
              token: token,
              text: plainText,
              videoSourceConfigToken: vsToken,
              positionType: posType.isNotEmpty ? posType : 'UpperLeft',
            ),
          );
        }
      }
      return osds;
    } catch (_) {
      return const [];
    }
  }

  Future<void> setOsdText(OsdConfig osd) async {
    final endpoints = await getCapabilities();
    final mediaUrl = endpoints.mediaUrl ?? device.deviceServiceUrl;
    await _sendSoap(
      url: mediaUrl,
      action: 'http://www.onvif.org/ver10/media/wsdl/SetOSD',
      bodyXml: '''    <trt:SetOSD>
      <trt:OSD token="${escapeXml(osd.token)}">
        <tt:VideoSourceConfigurationToken>${escapeXml(osd.videoSourceConfigToken)}</tt:VideoSourceConfigurationToken>
        <tt:Type>Text</tt:Type>
        <tt:Position>
          <tt:Type>${escapeXml(osd.positionType)}</tt:Type>
        </tt:Position>
        <tt:TextString>
          <tt:Type>Plain</tt:Type>
          <tt:PlainText>${escapeXml(osd.text)}</tt:PlainText>
        </tt:TextString>
      </trt:OSD>
    </trt:SetOSD>''',
    );
  }

  Future<String> reboot() async {
    final doc = await _sendSoap(
      url: device.deviceServiceUrl,
      action: 'http://www.onvif.org/ver10/device/wsdl/SystemReboot',
      bodyXml: '    <tds:SystemReboot/>',
    );
    return _textByLocalName(doc, 'Message');
  }

  static CctvDeviceType _inferDeviceType(String text) {
    final lower = text.toLowerCase();
    if (lower.contains('nvr') ||
        lower.contains('dvr') ||
        lower.contains('xvr') ||
        lower.contains('recorder') ||
        lower.contains('ds-7') ||
        lower.contains('cp-unr') ||
        lower.contains('networkvideostorage')) {
      return CctvDeviceType.nvr;
    }
    if (lower.contains('cam') ||
        lower.contains('ipc') ||
        lower.contains('bullet') ||
        lower.contains('dome') ||
        lower.contains('ptz') ||
        lower.contains('ds-2') ||
        lower.contains('networkvideotransmitter')) {
      return CctvDeviceType.camera;
    }
    return CctvDeviceType.unknown;
  }

  static String? _extractSoapFault(XmlDocument doc) {
    final fault = _firstByLocalName(doc, 'Fault');
    if (fault == null) return null;
    final text = _textByLocalName(fault, 'Text');
    if (text.isNotEmpty) return text;
    final faultString = _textByLocalName(fault, 'faultstring');
    if (faultString.isNotEmpty) return faultString;
    final subcode = _textByLocalName(fault, 'Value');
    return subcode.isNotEmpty ? subcode : 'SOAP Fault';
  }

  static XmlElement? _firstByLocalName(XmlNode node, String localName) {
    for (final el in node.descendants.whereType<XmlElement>()) {
      if (el.name.local == localName) return el;
    }
    return null;
  }

  static String _textByLocalName(XmlNode node, String localName) {
    return _firstByLocalName(node, localName)?.innerText.trim() ?? '';
  }

  static String _directChildText(XmlElement parent, String localName) {
    for (final child in parent.children.whereType<XmlElement>()) {
      if (child.name.local == localName) return child.innerText.trim();
    }
    return '';
  }

  static int? _childInt(XmlNode node, String localName) {
    return int.tryParse(_textByLocalName(node, localName));
  }
}
