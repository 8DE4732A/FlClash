import 'package:fl_clash/common/common.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LandingProxySetting', () {
    test('round-trips through json and preferences', () async {
      await mockPreferences();
      final initial = await preferences.getLandingProxySetting();
      expect(initial, const LandingProxySetting());

      const saved = LandingProxySetting(enabled: true, selectedProxyId: 42);
      await preferences.saveLandingProxySetting(saved);
      expect(await preferences.getLandingProxySetting(), saved);

      const rawJson = {'enabled': true, 'selectedProxyId': '99'};
      final parsed = LandingProxySetting.fromJson(rawJson);
      const exp1 = LandingProxySetting(enabled: true, selectedProxyId: 99);
      expect(parsed, exp1);

      final disabled = saved.copyWith(enabled: false);
      const exp2 = LandingProxySetting(enabled: false, selectedProxyId: 42);
      expect(disabled, exp2);

      final cleared = saved.copyWith(selectedProxyId: null);
      const exp3 = LandingProxySetting(enabled: true, selectedProxyId: null);
      expect(cleared, exp3);
    });
  });

  group('rewriteRuleTargetForLanding', () {
    String rw(String rule) => rewriteRuleTargetForLanding(rule, 'Landing');

    test('rewrites proxy targets while keeping base targets and sub-rule', () {
      expect(rw('DOMAIN,example.com,Proxy'), 'DOMAIN,example.com,Landing');
      const cidr = 'IP-CIDR,1.2.3.4/32,Netflix,no-resolve';
      expect(rw(cidr), 'IP-CIDR,1.2.3.4/32,Landing,no-resolve');
      const andRule = 'AND,((DOMAIN,a.com),(NETWORK,tcp)),Proxy';
      expect(rw(andRule), 'AND,((DOMAIN,a.com),(NETWORK,tcp)),Landing');
      expect(rw('MATCH,Proxy'), 'MATCH,Landing');
      expect(rw('GEOIP,CN,DIRECT,no-resolve'), 'GEOIP,CN,DIRECT,no-resolve');
      expect(rw('RULE-SET,ads,REJECT'), 'RULE-SET,ads,REJECT');
      expect(rw('SUB-RULE,(NETWORK,tcp),SubA'), 'SUB-RULE,(NETWORK,tcp),SubA');
    });
  });

  group('applyLandingProxyToConfig', () {
    test('chains over MATCH target and rewrites rules and sub-rules', () {
      final hk = {'name': 'HK-1', 'type': 'ss', 'server': '1.1.1.1'};
      final proxyGroup = {
        'name': 'Proxy',
        'type': 'select',
        'proxies': ['HK-1', 'DIRECT'],
      };
      final mediaGroup = {
        'name': 'Media',
        'type': 'select',
        'proxies': ['Proxy', 'HK-1'],
      };
      final rules = [
        'GEOSITE,netflix,Media',
        'GEOIP,cn,DIRECT,no-resolve',
        'MATCH,Proxy',
      ];
      final subA = ['DOMAIN-SUFFIX,google.com,Proxy', 'DOMAIN,cn.com,DIRECT'];
      final config = <String, dynamic>{
        'proxies': [hk],
        'proxy-groups': [proxyGroup, mediaGroup],
        'rules': rules,
        'sub-rules': {'SubA': subA},
      };
      const def = <String, dynamic>{
        'name': 'StaticUS',
        'type': 'socks5',
        'server': '8.8.8.8',
        'port': 1080,
      };

      final groupName = applyLandingProxyToConfig(config, proxyDefinition: def);

      expect(groupName, 'Landing');
      final proxies = config['proxies'] as List;
      expect(proxies, hasLength(2));
      expect(proxies.last['name'], 'StaticUS');
      expect(proxies.last['dialer-proxy'], 'Proxy');

      final groups = config['proxy-groups'] as List;
      expect(groups.first['name'], 'Landing');
      expect(groups.first['type'], 'select');
      expect(groups.first['proxies'], ['StaticUS']);

      final wantRules = [
        'GEOSITE,netflix,Landing',
        'GEOIP,cn,DIRECT,no-resolve',
        'MATCH,Landing',
      ];
      expect(config['rules'], wantRules);
      final subRules = config['sub-rules'] as Map;
      final wantSubA = [
        'DOMAIN-SUFFIX,google.com,Landing',
        'DOMAIN,cn.com,DIRECT',
      ];
      expect(subRules['SubA'], wantSubA);
    });

    test('avoids name collisions and returns null without outbounds', () {
      final emptyRules = ['MATCH,DIRECT'];
      final emptyCfg = <String, dynamic>{'rules': emptyRules};
      const def = {'name': 'StaticUS', 'type': 'socks5'};
      final res = applyLandingProxyToConfig(emptyCfg, proxyDefinition: def);
      expect(res, isNull);

      final existingProxy = {'name': 'StaticUS', 'type': 'socks5'};
      final existingGroup = {
        'name': 'Landing',
        'type': 'select',
        'proxies': ['StaticUS'],
      };
      final collidingRules = ['MATCH,Landing'];
      final colliding = <String, dynamic>{
        'proxies': [existingProxy],
        'proxy-groups': [existingGroup],
        'rules': collidingRules,
      };
      final g = applyLandingProxyToConfig(colliding, proxyDefinition: def);
      expect(g, 'Landing 2');
      final proxies = colliding['proxies'] as List;
      expect(proxies.last['name'], 'StaticUS (Landing)');
      expect(proxies.last['dialer-proxy'], 'Landing');
    });
  });
}
