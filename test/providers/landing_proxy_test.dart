import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/landing_proxy.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:riverpod/riverpod.dart';
import 'package:yaml/yaml.dart';

import '../helpers/app_paths.dart';
import '../helpers/preferences.dart';

class _MockCoreHandlerInterface extends Mock implements CoreHandlerInterface {}

class _TestCustomProxies extends CustomProxies {
  final List<CustomProxy> items;

  _TestCustomProxies(this.items);

  @override
  Stream<List<CustomProxy>> build() => Stream.value(items);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    globalState.packageInfo = PackageInfo(
      appName: 'FlClash',
      packageName: 'com.follow.clash',
      version: '0.9.5',
      buildNumber: '1',
    );
  });

  setUp(() async {
    await mockPreferences();
  });

  test('notifier toggles while remembering selected proxy', () async {
    const proxy = CustomProxy(
      id: 10,
      definition: {'name': 'HomeISP', 'type': 'socks5', 'port': 1080},
    );
    final container = ProviderContainer(
      overrides: [
        customProxiesProvider.overrideWith(() => _TestCustomProxies([proxy])),
      ],
    );
    addTearDown(container.dispose);
    container.listen(customProxiesProvider, (_, _) {});
    container.listen(landingProxySelectionProvider, (_, _) {});

    await container.read(customProxiesProvider.future);
    expect(container.read(landingProxySelectionProvider), isNull);

    final notifier = container.read(landingProxyProvider.notifier);
    notifier.selectProxy(10);
    expect(container.read(landingProxySelectionProvider)?.name, 'HomeISP');

    notifier.setEnabled(false);
    expect(container.read(landingProxyProvider).selectedProxyId, 10);
    expect(container.read(landingProxySelectionProvider), isNull);

    notifier.setEnabled(true);
    expect(container.read(landingProxySelectionProvider)?.id, 10);

    notifier.clearSelection();
    expect(container.read(landingProxyProvider), const LandingProxySetting());
  });

  test('getProfile injects landing proxy into normal subscription', () async {
    final dir = Directory.systemTemp.createTempSync('landing-setup-');
    addTearDown(() => dir.deleteSync(recursive: true));
    await useAppPaths(dir);

    final core = _MockCoreHandlerInterface();
    when(() => core.readConfig(any())).thenAnswer(
      (_) async => <String, dynamic>{
        'proxies': [
          {'name': 'HK-1', 'type': 'ss', 'server': '1.1.1.1', 'port': 443},
        ],
        'proxy-groups': [
          {
            'name': 'Proxy',
            'type': 'select',
            'proxies': ['HK-1'],
          },
        ],
        'rule': ['GEOIP,CN,DIRECT', 'MATCH,Proxy'],
      },
    );

    const landing = CustomProxy(
      id: 7,
      definition: {
        'name': 'StaticUS',
        'type': 'socks5',
        'server': '9.9.9.9',
        'port': 1080,
      },
    );

    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
        setupActionProvider.overrideWith(SetupAction.new),
        customProxiesProvider.overrideWith(() => _TestCustomProxies([landing])),
        landingProxyProvider.overrideWith(
          () => LandingProxyNotifier(
            const LandingProxySetting(enabled: true, selectedProxyId: 7),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    const setupState = SetupState(
      profileId: 1,
      profileLastUpdateDate: null,
      profileType: ProfileType.url,
      rules: [],
      proxyGroups: [],
      addedRules: [],
      script: null,
      overrides: ProfileOverrides(),
    );

    final built = await container
        .read(setupActionProvider.notifier)
        .getProfile(
          setupState: setupState,
          patchConfig: const PatchClashConfig(),
        );

    expect(built.base, isNull);
    final profilePath = await appPath.getProfilePath('1');
    verify(() => core.readConfig(profilePath)).called(1);
    verifyNever(() => core.getProfileBase(any()));

    final yaml = loadYaml(built.yaml) as YamlMap;
    final proxies = yaml['proxies'] as YamlList;
    expect(proxies.last['name'], 'StaticUS');
    expect(proxies.last['dialer-proxy'], 'Proxy');
    expect((yaml['proxy-groups'] as YamlList).first['name'], 'Landing');
    expect(yaml['rules'], ['GEOIP,CN,DIRECT', 'MATCH,Landing']);
  });
}
