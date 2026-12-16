import 'dart:convert';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:test/test.dart';

import '../helpers/concord_config.dart';

PatchClashConfig _decode(Map<String, Object?> json) {
  return PatchClashConfig.fromJson(
    jsonDecode(jsonEncode(json)) as Map<String, Object?>,
  );
}

void main() {
  test('DnsOverrideKey names every key of the core DNS section', () {
    expect(DnsOverrideKey.values.map((key) => key.path).toSet(), {
      for (final key in concordKeys('dns'))
        if (key != DnsOverrideKey.fallbackFilterSection &&
            key != 'append-system')
          key,
      for (final key in concordKeys('dns.fallback-filter'))
        '${DnsOverrideKey.fallbackFilterSection}.$key',
    });
  });

  test('the model defaults match the core\'s', () {
    final core = concordDefaults('dns');

    expect(core['enable'], defaultDns.enable);
    expect(core['ipv6'], defaultDns.ipv6);
    expect(core['use-hosts'], defaultDns.useHosts);
    expect(core['use-system-hosts'], defaultDns.useSystemHosts);
    expect(core['ipv6-timeout'], defaultDns.ipv6Timeout);
    expect(core['fake-ip-ttl'], defaultDns.fakeIpTtl);
    final filter = core['fallback-filter']! as Map;
    expect(filter['geoip'], defaultDns.fallbackFilter.geoip);
    expect(filter['geoip-code'], defaultDns.fallbackFilter.geoipCode);
    expect(core['enhanced-mode'], 'redir-host');
    expect(defaultDns.enhancedMode, DnsMode.redirHost);
    expect(core['fake-ip-filter-mode'], 'blacklist');
    expect(defaultDns.fakeIpFilterMode, FakeIpFilterMode.blacklist);
    expect(core['fake-ip-range'], defaultDns.fakeIpRange);
    expect(core['fake-ip-filter'], defaultDns.fakeIpFilter);
    expect(core['default-nameserver'], defaultDns.defaultNameserver);
    expect(core['nameserver'], defaultDns.nameserver);
    expect(core['listen'], isEmpty);
    expect(core['fake-ip-range6'], isEmpty);
    expect(
      defaultDns.overrideJson({
        DnsOverrideKey.listen,
        DnsOverrideKey.fakeIpRange6,
        DnsOverrideKey.fallbackFilterGeoipCode,
      }),
      {
        'listen': '',
        'fake-ip-range6': '',
        'fallback-filter': {'geoip-code': ''},
      },
    );
  });

  group('Dns.overrideJson', () {
    test('emits only the selected keys in model order', () {
      const dns = Dns(listen: ':53', nameserver: ['1.1.1.1']);
      final json = dns.overrideJson({
        DnsOverrideKey.nameserver,
        DnsOverrideKey.listen,
      });

      expect(json.keys.toList(), ['listen', 'nameserver']);
      expect(json['nameserver'], ['1.1.1.1']);
      expect(json['listen'], ':53');
    });

    test('nests fallback filter keys and splits policy servers', () {
      const dns = Dns(
        nameserverPolicy: {'geosite:cn': 'a, b', 'x.com': '1.1.1.1'},
        fallbackFilter: FallbackFilter(geoipCode: 'US'),
      );
      final json = dns.overrideJson({
        DnsOverrideKey.nameserverPolicy,
        DnsOverrideKey.fallbackFilterGeoipCode,
      });

      expect(json['fallback-filter'], {'geoip-code': 'US'});
      expect(json['nameserver-policy'], {
        'geosite:cn': ['a', 'b'],
        'x.com': '1.1.1.1',
      });
    });

    test('is empty without keys', () {
      expect(const Dns().overrideJson({}), isEmpty);
    });
  });

  group('mergeDnsOverride', () {
    test('keeps the fallback filter keys the override does not name', () {
      final merged = mergeDnsOverride(
        {
          'enable': true,
          'fallback-filter': {
            'geoip': false,
            'domain': ['keep.me'],
          },
        },
        {
          'fallback-filter': {'geoip': true},
        },
      );

      expect(merged['enable'], true);
      expect(merged['fallback-filter'], {
        'geoip': true,
        'domain': ['keep.me'],
      });
    });

    test('replaces policy maps whole', () {
      final merged = mergeDnsOverride(
        {
          'nameserver-policy': {'a.com': '9.9.9.9', 'b.com': '8.8.8.8'},
        },
        {
          'nameserver-policy': {'a.com': '1.1.1.1'},
        },
      );

      expect(merged['nameserver-policy'], {'a.com': '1.1.1.1'});
    });

    test('replaces lists whole', () {
      final merged = mergeDnsOverride(
        {
          'nameserver': ['9.9.9.9', '8.8.8.8'],
        },
        {
          'nameserver': ['1.1.1.1'],
        },
      );

      expect(merged['nameserver'], ['1.1.1.1']);
    });
  });

  group('PatchClashConfig.dnsOverrideKeys', () {
    test('round-trips as key paths', () {
      const config = PatchClashConfig(
        dnsOverrideKeys: {
          DnsOverrideKey.fallbackFilterGeoip,
          DnsOverrideKey.nameserver,
        },
      );
      final json = config.toJson();

      expect(json['dns-override-keys'], [
        'fallback-filter.geoip',
        'nameserver',
      ]);
      expect(_decode(json).dnsOverrideKeys, config.dnsOverrideKeys);
    });

    test('a fresh config overrides nothing', () {
      expect(const PatchClashConfig().dnsOverrideKeys, isEmpty);
    });

    test('the baseline a profile without DNS is given stays minimal', () {
      expect(baselineDns.overrideJson(baselineDnsOverrideKeys), {
        'enable': true,
        'enhanced-mode': 'fake-ip',
        'nameserver': baselineDns.nameserver,
      });
    });

    test('the baseline and defaults avoid Chinese resolvers', () {
      expect(
        baselineDns.nameserver,
        contains('https://94.140.15.15/dns-query'),
      );
      expect(
        baselineDns.nameserver.any(
          (server) =>
              server.contains('doh.pub') || server.contains('alidns.com'),
        ),
        isFalse,
      );
      expect(baselineDns.nameserver, [
        'https://94.140.15.15/dns-query',
        'https://dns.adguard-dns.com/dns-query',
      ]);
    });

    test('old Chinese or LieNet DNS migrates to safe resolvers', () {
      for (final json in [
        <String, Object?>{
          'nameserver': [
            'https://doh.pub/dns-query',
            'https://dns.alidns.com/dns-query',
          ],
          'default-nameserver': ['223.5.5.5'],
          'proxy-server-nameserver': ['https://doh.pub/dns-query'],
          'fallback': ['tls://8.8.4.4', 'tls://1.1.1.1'],
        },
        <String, Object?>{
          'nameserver': [
            '77.88.8.8',
            '1.1.1.1',
            'https://dns.google/dns-query',
            'https://1.1.1.1/dns-query',
          ],
          'default-nameserver': ['77.88.8.8', '1.1.1.1', '8.8.8.8'],
          'proxy-server-nameserver': ['77.88.8.8', '1.1.1.1'],
          'fallback': ['tls://8.8.4.4', 'tls://1.1.1.1'],
          'direct-nameserver': ['77.88.8.8', '1.1.1.1'],
        },
      ]) {
        final dns = Dns.safeDnsFromJson(json);
        expect(dns.nameserver, baselineDns.nameserver);
        expect(dns.defaultNameserver, [
          '114.114.114.114',
          '223.5.5.5',
          '9.9.9.9',
        ]);
        expect(dns.proxyServerNameserver, baselineDns.nameserver);
        expect(dns.fallback, isEmpty);
        expect(dns.directNameserver, [
          '114.114.114.114',
          '223.5.5.5',
          '9.9.9.9',
        ]);
      }
    });

    test('a custom DNS without legacy resolvers is kept', () {
      final dns = Dns.safeDnsFromJson({
        'nameserver': ['https://192.0.2.53/dns-query'],
        'default-nameserver': ['192.0.2.1'],
        'fallback': ['192.0.2.2'],
        'proxy-server-nameserver': ['192.0.2.3'],
        'direct-nameserver': ['192.0.2.4'],
      });
      expect(dns.nameserver, ['https://192.0.2.53/dns-query']);
      expect(dns.defaultNameserver, ['192.0.2.1']);
      expect(dns.fallback, ['192.0.2.2']);
      expect(dns.proxyServerNameserver, ['192.0.2.3']);
      expect(dns.directNameserver, ['192.0.2.4']);
    });

    test('mixed legacy and custom DNS keeps the custom resolvers', () {
      final mixed = Dns.safeDnsFromJson({
        'nameserver': [
          'https://doh.pub/dns-query',
          'https://dns.example/dns-query#Proxy 2',
        ],
        'default-nameserver': ['77.88.8.8', '192.0.2.1'],
        'proxy-server-nameserver': ['192.0.2.3'],
        'fallback': ['tls://8.8.4.4', '192.0.2.4'],
        'direct-nameserver': ['77.88.8.8', '192.0.2.5'],
      });
      expect(mixed.nameserver, [
        'https://dns.example/dns-query#Proxy 2',
        ...baselineDns.nameserver,
      ]);
      expect(mixed.defaultNameserver, [
        '192.0.2.1',
        '114.114.114.114',
        '223.5.5.5',
        '9.9.9.9',
      ]);
      expect(mixed.proxyServerNameserver, ['192.0.2.3']);
      expect(mixed.fallback, ['192.0.2.4']);
      expect(mixed.directNameserver, [
        '192.0.2.5',
        ...['114.114.114.114', '223.5.5.5', '9.9.9.9'],
      ]);
    });

    test('core default nameserver with legacy fields still migrates', () {
      final dns = Dns.safeDnsFromJson({
        'nameserver': ['https://doh.pub/dns-query', 'tls://223.5.5.5:853'],
        'fallback': ['tls://8.8.4.4'],
        'direct-nameserver': ['77.88.8.8'],
      });
      expect(dns.nameserver, baselineDns.nameserver);
      expect(dns.fallback, isEmpty);
      expect(dns.directNameserver, ['114.114.114.114', '223.5.5.5', '9.9.9.9']);
    });

    test('custom ports and legacy AliDNS DoT are classified precisely', () {
      final custom = Dns.safeDnsFromJson({
        'nameserver': ['https://1.1.1.1:8443/dns-query', 'udp://8.8.8.8:5353'],
      });
      expect(custom.nameserver, [
        'https://1.1.1.1:8443/dns-query',
        'udp://8.8.8.8:5353',
      ]);

      final alidns = Dns.safeDnsFromJson({
        'nameserver': ['tls://223.5.5.5', 'https://223.5.5.5/dns-query'],
      });
      expect(alidns.nameserver, baselineDns.nameserver);

      final legacyV4 = Dns.safeDnsFromJson({
        'nameserver': ['https://1.0.0.1/dns-query', '8.8.8.8'],
      });
      expect(legacyV4.nameserver, baselineDns.nameserver);

      final mixedPort = Dns.safeDnsFromJson({
        'nameserver': [
          'https://1.1.1.1:8443/dns-query',
          'https://doh.pub/dns-query',
        ],
      });
      expect(mixedPort.nameserver, [
        'https://1.1.1.1:8443/dns-query',
        ...baselineDns.nameserver,
      ]);

      final mixedBootstrap = Dns.safeDnsFromJson({
        'nameserver': ['https://doh.pub/dns-query'],
        'default-nameserver': ['8.8.8.8', '77.88.8.8', '192.0.2.1'],
      });
      expect(mixedBootstrap.defaultNameserver, [
        '8.8.8.8',
        '192.0.2.1',
        '114.114.114.114',
        '223.5.5.5',
        '9.9.9.9',
      ]);
    });

    test('proxy-suffixed and default DNS are kept unchanged', () {
      final custom = Dns.safeDnsFromJson({
        'nameserver': [
          'https://dns.example/dns-query#Renamed',
          'tls://1.1.1.1#Proxy 2',
        ],
      });
      expect(custom.nameserver, [
        'https://dns.example/dns-query#Renamed',
        'tls://1.1.1.1#Proxy 2',
      ]);
      expect(custom.defaultNameserver, defaultDns.defaultNameserver);

      final proxied = Dns.safeDnsFromJson({
        'nameserver': ['1.1.1.1#Proxy 1'],
      });
      expect(proxied.nameserver, ['1.1.1.1#Proxy 1']);

      final defaults = Dns.safeDnsFromJson(defaultDns.toJson());
      expect(defaults, defaultDns);
    });

    test('a config saved before the key set keeps the keys it overrode', () {
      final json = const PatchClashConfig().toJson()
        ..remove('dns-override-keys');
      final config = _decode(json);

      expect(config.dnsOverrideKeys, hasLength(20));
      expect(
        config.dnsOverrideKeys,
        contains(DnsOverrideKey.fallbackFilterDomain),
      );
      expect(
        config.dnsOverrideKeys,
        isNot(contains(DnsOverrideKey.directNameserver)),
      );
      expect(config.dns.nameserver, baselineDns.nameserver);
      expect(config.dns.defaultNameserver, [
        '114.114.114.114',
        '223.5.5.5',
        '9.9.9.9',
      ]);
    });

    test('a saved empty key set wins over edited values', () {
      final json = const PatchClashConfig(dns: Dns(ipv6: true)).toJson();
      json['dns-override-keys'] = <String>[];

      expect(_decode(json).dnsOverrideKeys, isEmpty);
    });

    test('a key this build does not know is dropped, not the config', () {
      final json = const PatchClashConfig(mixedPort: 7899).toJson();
      json['dns-override-keys'] = ['nameserver', 'key-from-a-newer-build'];
      final config = _decode(json);

      expect(config.dnsOverrideKeys, {DnsOverrideKey.nameserver});
      expect(config.mixedPort, 7899);
    });
  });

  group('Dns.applyOverrideYaml', () {
    const dns = Dns(
      ipv6: true,
      nameserverPolicy: {'geosite:cn': 'a, b'},
      fallbackFilter: FallbackFilter(geoipCode: 'US'),
    );
    const keys = {
      DnsOverrideKey.ipv6,
      DnsOverrideKey.nameserverPolicy,
      DnsOverrideKey.fallbackFilterGeoipCode,
    };

    test('round-trips the raw document', () {
      final result = dns.applyOverrideYaml(dns.overrideYaml(keys));

      expect(result.keys, keys);
      expect(result.dns, dns);
    });

    test('names the keys the document lists and keeps other values', () {
      final result = dns.applyOverrideYaml('''
nameserver:
  - 1.1.1.1
fallback-filter:
  geoip: false
''');

      expect(result.keys, {
        DnsOverrideKey.nameserver,
        DnsOverrideKey.fallbackFilterGeoip,
      });
      expect(result.dns.nameserver, ['1.1.1.1']);
      expect(result.dns.fallbackFilter.geoip, isFalse);
      expect(result.dns.fallbackFilter.geoipCode, 'US');
      expect(result.dns.ipv6, isTrue);
    });

    test('an empty document clears the key set', () {
      final result = dns.applyOverrideYaml('');

      expect(result.keys, isEmpty);
      expect(result.dns, dns);
    });

    test('reads the keys the core added and their enums', () {
      final result = dns.applyOverrideYaml('''
ipv6-timeout: 300
cache-algorithm: arc
fake-ip-filter-mode: whitelist
direct-nameserver-follow-policy: true
proxy-server-nameserver-policy:
  node.example: [1.1.1.1, 8.8.8.8]
''');

      expect(result.dns.ipv6Timeout, 300);
      expect(result.dns.cacheAlgorithm, DnsCacheAlgorithm.arc);
      expect(result.dns.fakeIpFilterMode, FakeIpFilterMode.whitelist);
      expect(result.dns.directNameserverFollowPolicy, isTrue);
      expect(result.dns.proxyServerNameserverPolicy, {
        'node.example': '1.1.1.1, 8.8.8.8',
      });
      expect(
        result.dns.overrideJson({DnsOverrideKey.proxyServerNameserverPolicy}),
        {
          'proxy-server-nameserver-policy': {
            'node.example': ['1.1.1.1', '8.8.8.8'],
          },
        },
      );
    });

    test('rejects unknown keys and values the model cannot hold', () {
      expect(
        () => dns.applyOverrideYaml('bogus-key: 1'),
        throwsFormatException,
      );
      expect(
        () => dns.applyOverrideYaml('fake-ip-filter-mode: sometimes'),
        throwsA(anything),
      );
      expect(
        () => dns.applyOverrideYaml('fallback-filter:\n  geo: true'),
        throwsFormatException,
      );
      expect(() => dns.applyOverrideYaml('ipv6: maybe'), throwsA(anything));
      expect(() => dns.applyOverrideYaml('- ipv6'), throwsFormatException);
    });
  });

  test('ProfileOverrides names the rule sets its picked policies match', () {
    const overrides = ProfileOverrides(
      dns: Dns(
        nameserverPolicy: {
          'rule-set:cn,private': '223.5.5.5',
          'geosite:gfw': '8.8.8.8',
        },
        proxyServerNameserverPolicy: {'RULE-SET:proxy': '1.1.1.1'},
      ),
      dnsOverrideKeys: {DnsOverrideKey.nameserverPolicy},
    );

    expect(overrides.ruleSets, {'cn', 'private'});
    expect(
      overrides
          .copyWith(
            dnsOverrideKeys: {
              DnsOverrideKey.nameserverPolicy,
              DnsOverrideKey.proxyServerNameserverPolicy,
            },
          )
          .ruleSets,
      {'cn', 'private', 'proxy'},
    );
    expect(overrides.copyWith(dnsOverrideKeys: {}).ruleSets, isEmpty);
  });

  test('a custom profile resolves unless it turns DNS off, and runs NTP and '
      'sniffing only once it turns them on', () {
    const fresh = ProfileOverrides();
    expect(fresh.customDnsEnabled, isTrue);
    expect(fresh.customNtpEnabled, isFalse);
    expect(fresh.customSnifferEnabled, isFalse);

    final picked = fresh.copyWith(
      dns: const Dns(enable: false),
      ntp: const Ntp(enable: true),
      sniffer: const Sniffer(enable: true),
    );
    expect(picked.customDnsEnabled, isTrue);
    expect(picked.customNtpEnabled, isFalse);
    expect(picked.customSnifferEnabled, isFalse);

    final on = picked.copyWith(
      dnsOverrideKeys: {DnsOverrideKey.enable},
      ntpOverrideKeys: {NtpOverrideKey.enable},
      snifferOverrideKeys: {SnifferOverrideKey.enable},
    );
    expect(on.customDnsEnabled, isFalse);
    expect(on.customNtpEnabled, isTrue);
    expect(on.customSnifferEnabled, isTrue);
  });

  group('ProxyProviderOptions', () {
    test('writes nothing until an option is set', () {
      expect(const ProxyProviderOptions().definition, isEmpty);
      expect(const ProxyProviderOptions(filter: 'HK').definition, {
        'filter': 'HK',
      });
    });

    test('a health check always names a url, so the core runs it', () {
      const options = ProxyProviderOptions(
        healthCheck: ProviderHealthCheck(timeout: 3000, lazy: false),
      );

      expect(options.definition, {
        'health-check': {
          'enable': true,
          'url': 'https://www.gstatic.com/generate_204',
          'timeout': 3000,
          'lazy': false,
        },
      });
    });

    test('text options left empty write nothing', () {
      const options = ProxyProviderOptions(
        healthCheck: ProviderHealthCheck(url: '', expectedStatus: ''),
        proxyOverride: ProviderOverride(
          additionalPrefix: '',
          additionalSuffix: '',
        ),
      );

      expect(options.definition, isEmpty);
      expect(options.copyWith.healthCheck(timeout: 3000).definition, {
        'health-check': {
          'enable': true,
          'url': 'https://www.gstatic.com/generate_204',
          'timeout': 3000,
        },
      });
    });

    test('writes only the overrides that are set, as the core names them', () {
      const options = ProxyProviderOptions(
        proxyOverride: ProviderOverride(
          additionalPrefix: 'HK-',
          udp: false,
          ipVersion: IpVersion.ipv4Prefer,
        ),
      );

      expect(options.definition, {
        'override': {
          'additional-prefix': 'HK-',
          'udp': false,
          'ip-version': 'ipv4-prefer',
        },
      });
    });

    test('survives a round trip through the profile overrides', () {
      const overrides = ProfileOverrides(
        proxyProviders: {
          'sub': ProxyProviderOptions(
            healthCheck: ProviderHealthCheck(url: 'https://example.com'),
            proxyOverride: ProviderOverride(
              skipCertVerify: true,
              ipVersion: IpVersion.ipv6Prefer,
            ),
          ),
        },
      );

      final decoded = ProfileOverrides.fromJson(
        jsonDecode(jsonEncode(overrides.toJson())) as Map<String, Object?>,
      );

      expect(decoded, overrides);
    });
  });
}
