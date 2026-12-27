import 'package:flutter_test/flutter_test.dart';
import 'package:omdashare/transports/lan/hotspot_connector.dart';

void main() {
  group('Standard Wi-Fi QR codec', () {
    test('encodes and parses DIRECT- Wi-Fi Direct credentials', () {
      final encoded = HotspotConnector.encodeWifiQrPayload(
        ssid: 'DIRECT-2m-OmdaJ1QA',
        password: '48291753',
      );
      expect(encoded, 'WIFI:T:WPA;S:DIRECT-2m-OmdaJ1QA;P:48291753;;');

      final parsed = HotspotConnector.parseWifiQrPayload(encoded);
      expect(parsed, isNotNull);
      expect(parsed!['type'], 'omda_p2p_group');
      expect(parsed['ssid'], 'DIRECT-2m-OmdaJ1QA');
      expect(parsed['password'], '48291753');
      expect(parsed['ip'], '192.168.49.1');
      expect(parsed['port'], 53318);
      expect(parsed['fromWifiQr'], isTrue);
    });

    test('encodes and parses hotspot credentials with special characters', () {
      const ssid = 'Omda;Hotspot:1,test\\"';
      const pass = 'ab;cd:ef\\,12';
      final encoded = HotspotConnector.encodeWifiQrPayload(
        ssid: ssid,
        password: pass,
        hidden: true,
      );
      final parsed = HotspotConnector.parseWifiQrPayload(encoded);
      expect(parsed, isNotNull);
      expect(parsed!['type'], 'omda_hotspot');
      expect(parsed['ssid'], ssid);
      expect(parsed['password'], pass);
      expect(parsed['ip'], '192.168.43.1');
    });

    test('handles open networks and rejects invalid payloads', () {
      final encoded = HotspotConnector.encodeWifiQrPayload(
        ssid: 'OmdaOpen',
        password: '',
      );
      expect(encoded, 'WIFI:T:nopass;S:OmdaOpen;;');
      final parsed = HotspotConnector.parseWifiQrPayload(encoded);
      expect(parsed, isNotNull);
      expect(parsed!['password'], '');

      expect(HotspotConnector.parseWifiQrPayload('{"type":"omda"}'), isNull);
      expect(HotspotConnector.parseWifiQrPayload('WIFI:T:WPA;P:12345678;;'), isNull);
    });
  });

  group('HotspotConnector.filterLanIps', () {
    test('removes loopback and ephemeral P2P/hotspot subnets', () {
      final filtered = HotspotConnector.filterLanIps([
        '127.0.0.1',
        '0.0.0.0',
        '192.168.49.1',
        '192.168.49.251',
        '192.168.43.1',
        '192.168.137.1',
        '192.168.1.5',
        '192.168.1.5',
        '10.0.0.12',
      ]);
      expect(filtered, ['192.168.1.5', '10.0.0.12']);
    });
  });
}
