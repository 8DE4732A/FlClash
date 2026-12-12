import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/landing_proxy.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/widgets/card.dart';
import 'package:fl_clash/views/dashboard/widgets/landing_proxy.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/host_scaffold.dart';
import '../../helpers/preferences.dart';
import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';

class _TestCustomProxies extends CustomProxies {
  final List<CustomProxy> initial;

  _TestCustomProxies(this.initial);

  @override
  Stream<List<CustomProxy>> build() => Stream.value(initial);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ProviderContainer? container;

  const sampleProxies = [
    CustomProxy(
      id: 1,
      definition: {'name': 'StaticUS', 'type': 'socks5', 'port': 1080},
    ),
    CustomProxy(
      id: 2,
      definition: {'name': 'StaticJP', 'type': 'http', 'port': 8080},
    ),
  ];

  setUp(() async {
    await mockPreferences();
  });

  tearDown(() {
    container?.dispose();
    container = null;
  });

  Future<ProviderContainer> pumpCard(
    WidgetTester tester, {
    List<CustomProxy> proxies = sampleProxies,
    LandingProxySetting initial = const LandingProxySetting(),
    Widget child = const LandingProxyCard(),
    Size size = const Size(400, 800),
    DashboardDensity density = DashboardDensity.mobile,
  }) async {
    final scoped = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        customProxiesProvider.overrideWith(() => _TestCustomProxies(proxies)),
        landingProxyProvider.overrideWith(() => LandingProxyNotifier(initial)),
      ],
    );
    container = scoped;
    globalState.container = scoped;
    scoped.read(viewSizeProvider.notifier).value = size;

    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: scoped,
        child: TestApp(
          child: DashboardDensityScope(
            density: density,
            scale: 1,
            child: HostScaffold(body: ListView(children: [child])),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return scoped;
  }

  testWidgets('toggles remembered proxy and picks node from sheet', (
    tester,
  ) async {
    final scoped = await pumpCard(tester);

    expect(find.text(currentAppLocalizations.landingProxy), findsOneWidget);
    expect(find.text(currentAppLocalizations.disabled), findsOneWidget);

    await tester.tap(find.text(currentAppLocalizations.landingProxy));
    await tester.pumpAndSettle();

    expect(find.text('StaticUS'), findsOneWidget);
    expect(find.text('StaticJP'), findsOneWidget);

    await tester.tap(find.text('StaticUS'));
    await tester.pumpAndSettle();

    expect(
      scoped.read(landingProxyProvider),
      const LandingProxySetting(enabled: true, selectedProxyId: 1),
    );
    expect(find.text('StaticUS · socks5'), findsOneWidget);

    await tester.tap(find.byType(DashboardSwitch));
    await tester.pumpAndSettle();

    expect(
      scoped.read(landingProxyProvider),
      const LandingProxySetting(enabled: false, selectedProxyId: 1),
    );
    expect(
      find.text('${currentAppLocalizations.disabled} · StaticUS'),
      findsOneWidget,
    );

    await tester.tap(find.byType(DashboardSwitch));
    await tester.pumpAndSettle();

    expect(
      scoped.read(landingProxyProvider),
      const LandingProxySetting(enabled: true, selectedProxyId: 1),
    );

    await tester.tap(find.text(currentAppLocalizations.landingProxy));
    await tester.pumpAndSettle();
    await tester.tap(find.text(currentAppLocalizations.none));
    await tester.pumpAndSettle();

    expect(scoped.read(landingProxyProvider).enabled, isFalse);
  });

  testWidgets('switch opens picker when no proxy was selected yet', (
    tester,
  ) async {
    final scoped = await pumpCard(tester);

    await tester.tap(find.byType(DashboardSwitch));
    await tester.pumpAndSettle();

    expect(find.text('StaticJP'), findsOneWidget);
    await tester.tap(find.text('StaticJP'));
    await tester.pumpAndSettle();

    expect(
      scoped.read(landingProxyProvider),
      const LandingProxySetting(enabled: true, selectedProxyId: 2),
    );
  });

  testWidgets('shows empty hint when no custom proxies exist', (tester) async {
    await pumpCard(tester, proxies: const []);

    expect(
      find.text(currentAppLocalizations.landingProxyEmpty),
      findsOneWidget,
    );
  });

  testWidgets('desktop tile picks node and toggles remembered state', (
    tester,
  ) async {
    final scoped = await pumpCard(
      tester,
      size: const Size(1200, 900),
      density: DashboardDensity.standard,
      child: const SizedBox(height: 64, child: LandingProxyTile()),
    );

    expect(find.text(currentAppLocalizations.landingProxy), findsOneWidget);
    expect(find.text(currentAppLocalizations.disabled), findsOneWidget);

    await tester.tap(find.text(currentAppLocalizations.landingProxy));
    await tester.pumpAndSettle();

    await tester.tap(find.text('StaticJP'));
    await tester.pumpAndSettle();

    expect(
      scoped.read(landingProxyProvider),
      const LandingProxySetting(enabled: true, selectedProxyId: 2),
    );
    expect(find.text('StaticJP · http'), findsOneWidget);

    await tester.tap(find.byType(DashboardSwitch));
    await tester.pumpAndSettle();

    expect(
      scoped.read(landingProxyProvider),
      const LandingProxySetting(enabled: false, selectedProxyId: 2),
    );
    expect(
      find.text('${currentAppLocalizations.disabled} · StaticJP'),
      findsOneWidget,
    );
  });

  testWidgets('compact desktop tile hides subtitle to stay single-line', (
    tester,
  ) async {
    await pumpCard(
      tester,
      size: const Size(960, 700),
      density: DashboardDensity.compact,
      initial: const LandingProxySetting(enabled: true, selectedProxyId: 1),
      child: const SizedBox(height: 56, child: LandingProxyTile()),
    );

    expect(find.text(currentAppLocalizations.landingProxy), findsOneWidget);
    expect(find.text('StaticUS · socks5'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
