import 'dart:convert';
import 'dart:typed_data';

import 'package:cctv_config_app/models/cctv_models.dart';
import 'package:cctv_config_app/services/onvif_discovery.dart';
import 'package:cctv_config_app/services/onvif_soap_client.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('IpUtils', () {
    test('validates IPv4 addresses accurately', () {
      expect(IpUtils.isValidIpv4('192.168.1.108'), isTrue);
      expect(IpUtils.isValidIpv4('10.0.0.1'), isTrue);
      expect(IpUtils.isValidIpv4('255.255.255.0'), isTrue);
      expect(IpUtils.isValidIpv4('999.168.1.1'), isFalse);
      expect(IpUtils.isValidIpv4('192.168.1'), isFalse);
      expect(IpUtils.isValidIpv4('abc.def.ghi.jkl'), isFalse);
    });

    test('converts between prefix length and subnet mask', () {
      expect(IpUtils.prefixToSubnetMask(24), '255.255.255.0');
      expect(IpUtils.prefixToSubnetMask(16), '255.255.0.0');
      expect(IpUtils.subnetMaskToPrefix('255.255.255.0'), 24);
      expect(IpUtils.subnetMaskToPrefix('255.255.252.0'), 22);
      expect(IpUtils.subnetMaskToPrefix('255.0.255.0'), isNull);
    });

    test('checks same subnet and suggests free IP', () {
      expect(IpUtils.isSameSubnet('192.168.1.10', '192.168.1.250', 24), isTrue);
      expect(IpUtils.isSameSubnet('192.168.1.10', '192.168.2.10', 24), isFalse);
      expect(IpUtils.isPrivateIpv4('192.168.1.5'), isTrue);
      expect(IpUtils.isPrivateIpv4('8.8.8.8'), isFalse);

      final free = IpUtils.suggestFreeIp(
        subnet24: '192.168.1',
        usedIps: {'192.168.1.101', '192.168.1.102'},
        startHost: 101,
      );
      expect(free, '192.168.1.103');
    });
  });

  group('OnvifDiscoveryService', () {
    test('parses WS-Discovery ProbeMatch XML for NVR and Camera', () {
      const sampleXml = '''<?xml version="1.0" encoding="UTF-8"?>
<SOAP-ENV:Envelope xmlns:SOAP-ENV="http://www.w3.org/2003/05/soap-envelope"
  xmlns:d="http://schemas.xmlsoap.org/ws/2005/04/discovery">
  <SOAP-ENV:Body>
    <d:ProbeMatches>
      <d:ProbeMatch>
        <d:Types>dn:NetworkVideoTransmitter tds:Device</d:Types>
        <d:Scopes>onvif://www.onvif.org/name/CP_Plus_NVR onvif://www.onvif.org/hardware/CP-UNR-4K2082</d:Scopes>
        <d:XAddrs>http://192.168.1.250:8080/onvif/device_service</d:XAddrs>
      </d:ProbeMatch>
    </d:ProbeMatches>
  </SOAP-ENV:Body>
</SOAP-ENV:Envelope>''';

      final device = OnvifDiscoveryService.parseProbeMatchXml(sampleXml);
      expect(device, isNotNull);
      expect(device!.ip, '192.168.1.250');
      expect(device.onvifPort, 8080);
      expect(device.type, CctvDeviceType.nvr);
      expect(device.name, 'CP Plus NVR');
      expect(device.model, 'CP-UNR-4K2082');
      expect(device.discoverySource, DiscoverySource.wsDiscovery);
    });
  });

  group('OnvifSoapClient', () {
    test('builds valid WS-Security SHA-1 PasswordDigest header', () {
      final nonce = Uint8List.fromList(List.generate(16, (i) => i + 1));
      final ts = DateTime.utc(2026, 12, 27, 10, 0, 0);
      final header = OnvifSoapClient.buildSecurityHeader(
        username: 'admin',
        password: 'p@ss<&>"',
        timestampUtc: ts,
        nonceBytes: nonce,
      );

      final expectedDigest = base64Encode(
        sha1.convert([
          ...nonce,
          ...utf8.encode('2026-12-27T10:00:00Z'),
          ...utf8.encode('p@ss<&>"'),
        ]).bytes,
      );

      expect(header, contains(expectedDigest));
      expect(header, contains('2026-12-27T10:00:00Z'));
      expect(header, contains('<wsse:Username>admin</wsse:Username>'));
      expect(OnvifSoapClient.escapeXml('a<b>&"\''), 'a&lt;b&gt;&amp;&quot;&apos;');
    });

    test('parses HTTP Digest challenge header', () {
      final auth = OnvifSoapClient.buildHttpAuthHeader(
        challenge: 'Digest realm="IPC", nonce="abc123", qop="auth"',
        method: 'GET',
        uri: '/snapshot.jpg',
        username: 'admin',
        password: 'secret',
      );
      expect(auth, isNotNull);
      expect(auth, startsWith('Digest '));
      expect(auth, contains('username="admin"'));
      expect(auth, contains('realm="IPC"'));
      expect(auth, contains('nonce="abc123"'));
      expect(auth, contains('qop=auth'));
    });

    test('reads and sets network config via fake SOAP transport', () async {
      final capturedBodies = <String>[];
      final device = CctvDevice(
        id: 'test_1',
        ip: '192.168.1.108',
        username: 'admin',
        password: 'password123',
        lastSeen: DateTime.now(),
      );

      final client = OnvifSoapClient(
        device: device,
        customTransport: ({
          required uri,
          required body,
          required headers,
          required timeout,
          required allowSelfSignedLocal,
        }) async {
          capturedBodies.add(body);
          if (body.contains('GetSystemDateAndTime')) {
            return const SoapHttpResponse(
              statusCode: 200,
              body: '''<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope">
                <s:Body><tds:GetSystemDateAndTimeResponse xmlns:tds="http://www.onvif.org/ver10/device/wsdl">
                  <tds:SystemDateAndTime><tt:UTCDateTime xmlns:tt="http://www.onvif.org/ver10/schema">
                    <tt:Time><tt:Hour>10</tt:Hour><tt:Minute>0</tt:Minute><tt:Second>0</tt:Second></tt:Time>
                    <tt:Date><tt:Year>2026</tt:Year><tt:Month>12</tt:Month><tt:Day>27</tt:Day></tt:Date>
                  </tt:UTCDateTime></tds:SystemDateAndTime>
                </tds:GetSystemDateAndTimeResponse></s:Body></s:Envelope>''',
            );
          }
          if (body.contains('GetNetworkInterfaces')) {
            return const SoapHttpResponse(
              statusCode: 200,
              body: '''<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope">
                <s:Body><tds:GetNetworkInterfacesResponse xmlns:tds="http://www.onvif.org/ver10/device/wsdl">
                  <tds:NetworkInterfaces token="eth0">
                    <tt:Enabled xmlns:tt="http://www.onvif.org/ver10/schema">true</tt:Enabled>
                    <tt:Info xmlns:tt="http://www.onvif.org/ver10/schema">
                      <tt:Name>eth0</tt:Name>
                      <tt:HwAddress>AA:BB:CC:DD:EE:FF</tt:HwAddress>
                    </tt:Info>
                    <tt:IPv4 xmlns:tt="http://www.onvif.org/ver10/schema">
                      <tt:Config>
                        <tt:Manual><tt:Address>192.168.1.108</tt:Address><tt:PrefixLength>24</tt:PrefixLength></tt:Manual>
                        <tt:DHCP>false</tt:DHCP>
                      </tt:Config>
                    </tt:IPv4>
                  </tds:NetworkInterfaces>
                </tds:GetNetworkInterfacesResponse></s:Body></s:Envelope>''',
            );
          }
          if (body.contains('GetNetworkDefaultGateway')) {
            return const SoapHttpResponse(
              statusCode: 200,
              body: '''<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope">
                <s:Body><tds:GetNetworkDefaultGatewayResponse xmlns:tds="http://www.onvif.org/ver10/device/wsdl">
                  <tds:NetworkGateway><tt:IPv4Address xmlns:tt="http://www.onvif.org/ver10/schema">192.168.1.1</tt:IPv4Address></tds:NetworkGateway>
                </tds:GetNetworkDefaultGatewayResponse></s:Body></s:Envelope>''',
            );
          }
          if (body.contains('GetDNS')) {
            return const SoapHttpResponse(
              statusCode: 200,
              body: '''<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope">
                <s:Body><tds:GetDNSResponse xmlns:tds="http://www.onvif.org/ver10/device/wsdl">
                  <tds:DNSInformation><tt:DNSManual xmlns:tt="http://www.onvif.org/ver10/schema"><tt:IPv4Address>8.8.8.8</tt:IPv4Address></tt:DNSManual></tds:DNSInformation>
                </tds:GetDNSResponse></s:Body></s:Envelope>''',
            );
          }
          if (body.contains('SetNetworkInterfaces')) {
            return const SoapHttpResponse(
              statusCode: 200,
              body: '''<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope">
                <s:Body><tds:SetNetworkInterfacesResponse xmlns:tds="http://www.onvif.org/ver10/device/wsdl">
                  <tds:RebootNeeded>true</tds:RebootNeeded>
                </tds:SetNetworkInterfacesResponse></s:Body></s:Envelope>''',
            );
          }
          return const SoapHttpResponse(
            statusCode: 200,
            body: '<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope"><s:Body/></s:Envelope>',
          );
        },
      );

      final net = await client.getNetworkConfig();
      expect(net.ipAddress, '192.168.1.108');
      expect(net.prefixLength, 24);
      expect(net.macAddress, 'AA:BB:CC:DD:EE:FF');
      expect(net.gateway, '192.168.1.1');
      expect(net.dnsServers, ['8.8.8.8']);

      final rebootNeeded = await client.setNetworkConfig(
        net.copyWith(ipAddress: '192.168.1.120', gateway: '192.168.1.1'),
      );
      expect(rebootNeeded, isTrue);
      expect(capturedBodies.any((b) => b.contains('<tt:Address>192.168.1.120</tt:Address>')), isTrue);
      expect(capturedBodies.any((b) => b.contains('SetNetworkDefaultGateway')), isTrue);
      expect(capturedBodies.any((b) => b.contains('SetDNS')), isTrue);
    });

    test('surfaces auth errors cleanly on 401', () async {
      final client = OnvifSoapClient(
        device: CctvDevice(
          id: 'test_auth',
          ip: '192.168.1.108',
          username: 'admin',
          password: 'wrong',
          lastSeen: DateTime.now(),
        ),
        customTransport: ({
          required uri,
          required body,
          required headers,
          required timeout,
          required allowSelfSignedLocal,
        }) async {
          return const SoapHttpResponse(statusCode: 401, body: '');
        },
      );

      expect(
        () => client.getNetworkConfig(),
        throwsA(isA<OnvifException>().having((e) => e.isAuthError, 'isAuthError', isTrue)),
      );
    });
  });
}
