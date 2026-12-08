import 'package:fl_clash/enum/enum.dart';

import 'task.dart';

const defaultLandingGroupName = 'Landing';

const _unset = Object();

class LandingProxySetting {
  final bool enabled;
  final int? selectedProxyId;

  const LandingProxySetting({this.enabled = false, this.selectedProxyId});

  LandingProxySetting copyWith({
    bool? enabled,
    Object? selectedProxyId = _unset,
  }) {
    return LandingProxySetting(
      enabled: enabled ?? this.enabled,
      selectedProxyId: identical(selectedProxyId, _unset)
          ? this.selectedProxyId
          : selectedProxyId as int?,
    );
  }

  factory LandingProxySetting.fromJson(Map<String, Object?> json) {
    final rawId = json['selectedProxyId'];
    final selectedId = switch (rawId) {
      int value => value,
      num value => value.toInt(),
      String value => int.tryParse(value),
      _ => null,
    };
    return LandingProxySetting(
      enabled: json['enabled'] == true,
      selectedProxyId: selectedId,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'enabled': enabled,
    'selectedProxyId': selectedProxyId,
  };

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is LandingProxySetting &&
            enabled == other.enabled &&
            selectedProxyId == other.selectedProxyId;
  }

  @override
  int get hashCode => Object.hash(enabled, selectedProxyId);
}

String _uniqueOutboundName(String base, Set<String> taken) {
  if (!taken.contains(base)) {
    return base;
  }
  final firstCandidate = '$base (Landing)';
  if (!taken.contains(firstCandidate)) {
    return firstCandidate;
  }
  var index = 2;
  while (taken.contains('$base (Landing $index)')) {
    index++;
  }
  return '$base (Landing $index)';
}

String _uniqueLandingGroupName(Set<String> taken) {
  if (!taken.contains(defaultLandingGroupName)) {
    return defaultLandingGroupName;
  }
  var index = 2;
  while (taken.contains('$defaultLandingGroupName $index')) {
    index++;
  }
  return '$defaultLandingGroupName $index';
}

String? _resolveDialerTarget(
  Map<dynamic, dynamic> rawConfig, {
  String? preferredDialer,
}) {
  final groupNames = <String>[];
  if (rawConfig['proxy-groups'] case final List groups) {
    for (final item in groups) {
      if (item case {'name': final String name}) {
        if (name.isNotEmpty && !RuleTarget.ruleTargets.contains(name)) {
          groupNames.add(name);
        }
      }
    }
  }
  final proxyNames = <String>[];
  if (rawConfig['proxies'] case final List proxies) {
    for (final item in proxies) {
      if (item case {'name': final String name}) {
        if (name.isNotEmpty && !RuleTarget.ruleTargets.contains(name)) {
          proxyNames.add(name);
        }
      }
    }
  }
  final validOutbounds = <String>{...groupNames, ...proxyNames};

  if (preferredDialer != null && validOutbounds.contains(preferredDialer)) {
    return preferredDialer;
  }

  final rawRules = [
    if (rawConfig['rules'] case final List rules)
      for (final rule in rules)
        if (rule != null) rule.toString(),
  ];
  final matchTarget = lastMatchTarget(rawRules);
  if (matchTarget != null && validOutbounds.contains(matchTarget)) {
    return matchTarget;
  }

  if (groupNames.isNotEmpty) {
    return groupNames.first;
  }
  if (proxyNames.isNotEmpty) {
    return proxyNames.first;
  }
  return null;
}

String rewriteRuleTargetForLanding(String ruleLine, String landingGroupName) {
  final trimmed = ruleLine.trim();
  if (trimmed.isEmpty) {
    return ruleLine;
  }
  final fields = trimmed.split(',').map((item) => item.trim()).toList();
  if (fields.length < 2) {
    return ruleLine;
  }
  final action = fields.first.toUpperCase();
  if (action == RuleAction.SUB_RULE.value) {
    return ruleLine;
  }
  final int targetIndex;
  if (action == RuleAction.MATCH.value) {
    targetIndex = 1;
  } else if (action == RuleAction.AND.value ||
      action == RuleAction.OR.value ||
      action == RuleAction.NOT.value) {
    targetIndex = fields.length - 1;
  } else if (fields.length >= 3) {
    targetIndex = 2;
  } else {
    return ruleLine;
  }
  final target = fields[targetIndex];
  if (target.isEmpty || RuleTarget.baseTargets.contains(target.toUpperCase())) {
    return ruleLine;
  }
  fields[targetIndex] = landingGroupName;
  return fields.join(',');
}

/// Injects [proxyDefinition] chained over the profile's existing outbound as
/// `dialer-proxy`, then rewrites non-direct/reject rules to route through it.
String? applyLandingProxyToConfig(
  Map<dynamic, dynamic> rawConfig, {
  required Map<String, dynamic> proxyDefinition,
  String? preferredDialer,
}) {
  final dialer = _resolveDialerTarget(
    rawConfig,
    preferredDialer: preferredDialer,
  );
  if (dialer == null) {
    return null;
  }

  final takenNames = <String>{
    ...RuleTarget.ruleTargets,
    ...outboundNamesOf(rawConfig),
  };
  final rawName = proxyDefinition['name']?.toString().trim() ?? '';
  final baseProxyName = rawName.isEmpty ? 'LandingNode' : rawName;
  final landingProxyName = _uniqueOutboundName(baseProxyName, takenNames);
  takenNames.add(landingProxyName);
  final landingGroupName = _uniqueLandingGroupName(takenNames);

  final landingProxy = <String, dynamic>{
    ...proxyDefinition,
    'name': landingProxyName,
    'dialer-proxy': dialer,
  };

  final proxies = rawConfig['proxies'] is List
      ? List<dynamic>.from(rawConfig['proxies'] as List)
      : <dynamic>[];
  proxies.add(landingProxy);
  rawConfig['proxies'] = proxies;

  final groups = rawConfig['proxy-groups'] is List
      ? List<dynamic>.from(rawConfig['proxy-groups'] as List)
      : <dynamic>[];
  final landingGroup = <String, dynamic>{
    'name': landingGroupName,
    'type': GroupType.Selector.value,
    'proxies': <String>[landingProxyName],
  };
  groups.insert(0, landingGroup);
  rawConfig['proxy-groups'] = groups;

  if (rawConfig['rules'] case final List rules) {
    rawConfig['rules'] = [
      for (final item in rules)
        rewriteRuleTargetForLanding(item.toString(), landingGroupName),
    ];
  }
  if (rawConfig['sub-rules'] case final Map subRules) {
    final updatedSubRules = <String, dynamic>{};
    for (final entry in subRules.entries) {
      final key = entry.key.toString();
      final value = entry.value;
      if (value is List) {
        updatedSubRules[key] = [
          for (final item in value)
            rewriteRuleTargetForLanding(item.toString(), landingGroupName),
        ];
      } else {
        updatedSubRules[key] = value;
      }
    }
    rawConfig['sub-rules'] = updatedSubRules;
  }

  return landingGroupName;
}
