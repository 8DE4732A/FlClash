import 'dart:async';

import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:riverpod/riverpod.dart';

import 'database.dart';

class LandingProxySelection {
  final int id;
  final String name;
  final String type;
  final Map<String, dynamic> definition;

  const LandingProxySelection({
    required this.id,
    required this.name,
    required this.type,
    required this.definition,
  });

  static const _mapEquality = MapEquality<String, dynamic>();

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is LandingProxySelection &&
            id == other.id &&
            name == other.name &&
            type == other.type &&
            _mapEquality.equals(definition, other.definition);
  }

  @override
  int get hashCode =>
      Object.hash(id, name, type, _mapEquality.hash(definition));
}

class LandingProxyNotifier extends Notifier<LandingProxySetting> {
  LandingProxyNotifier([this._initial = const LandingProxySetting()]);

  final LandingProxySetting _initial;

  @override
  LandingProxySetting build() => _initial;

  void _update(LandingProxySetting next) {
    if (state == next) {
      return;
    }
    state = next;
    unawaited(preferences.saveLandingProxySetting(next));
  }

  void setEnabled(bool enabled) {
    _update(state.copyWith(enabled: enabled));
  }

  void selectProxy(int proxyId) {
    _update(LandingProxySetting(enabled: true, selectedProxyId: proxyId));
  }

  void clearSelection() {
    _update(const LandingProxySetting());
  }
}

final landingProxyProvider =
    NotifierProvider<LandingProxyNotifier, LandingProxySetting>(
      LandingProxyNotifier.new,
    );

final landingProxySelectionProvider = Provider<LandingProxySelection?>((ref) {
  final setting = ref.watch(landingProxyProvider);
  final selectedId = setting.selectedProxyId;
  if (!setting.enabled || selectedId == null) {
    return null;
  }
  final proxies = ref.watch(customProxiesProvider).value;
  if (proxies == null) {
    return null;
  }
  for (final proxy in proxies) {
    if (proxy.id == selectedId) {
      return LandingProxySelection(
        id: proxy.id,
        name: proxy.name,
        type: proxy.type,
        definition: proxy.definition,
      );
    }
  }
  return null;
});
