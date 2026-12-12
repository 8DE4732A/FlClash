import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/views/profiles/custom/custom_proxies.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/shapes/shapes.dart';

import 'card.dart';

const _noneProxyId = -1;

typedef _TileMetrics = ({
  EdgeInsets padding,
  double titleStart,
  double radius,
  double icon,
  bool subtitle,
});

_TileMetrics _tileMetricsOf(DashboardDensity density) => density.isCompact
    ? (
        padding: const EdgeInsets.fromLTRB(10, 0, 12, 0),
        titleStart: dashboardCardPadding(density).left,
        radius: dashboardCardRadius(density),
        icon: 36,
        subtitle: false,
      )
    : (
        padding: const EdgeInsets.fromLTRB(12, 0, 16, 0),
        titleStart: dashboardCardPadding(density).left,
        radius: dashboardCardRadius(density),
        icon: 40,
        subtitle: true,
      );

CustomProxy? _findProxyById(List<CustomProxy> proxies, int? id) {
  if (id == null) {
    return null;
  }
  for (final proxy in proxies) {
    if (proxy.id == id) {
      return proxy;
    }
  }
  return null;
}

String _landingProxySubtitle(
  AppLocalizations appLocalizations, {
  required CustomProxy? remembered,
  required bool isActive,
  required bool hasAny,
}) {
  if (remembered != null) {
    final typeLabel = remembered.type.isEmpty ? '' : ' · ${remembered.type}';
    return isActive
        ? '${remembered.name}$typeLabel'
        : '${appLocalizations.disabled} · ${remembered.name}';
  }
  if (!hasAny) {
    return appLocalizations.landingProxyEmpty;
  }
  return appLocalizations.disabled;
}

Future<void> _openCustomProxies(BuildContext context) {
  return showNestedSheet<void>(
    context,
    builder: (_) => const CustomProxiesView(),
  );
}

Future<void> showLandingProxyPicker(BuildContext context, WidgetRef ref) async {
  final initialProxies =
      ref.read(customProxiesProvider).value ?? const <CustomProxy>[];
  if (initialProxies.isEmpty) {
    await _openCustomProxies(context);
    return;
  }
  final res = await showNestedSheet<int>(
    context,
    builder: (sheetContext) => Consumer(
      builder: (_, ref, _) {
        final appLocalizations = sheetContext.appLocalizations;
        final proxies =
            ref.watch(customProxiesProvider).value ?? const <CustomProxy>[];
        final byId = <int, CustomProxy>{
          for (final proxy in proxies) proxy.id: proxy,
        };
        return SelectionSheet<int>(
          title: appLocalizations.landingProxy,
          primaryAction: IconButtonData(
            glyph: AppGlyphs.compose,
            tooltip: appLocalizations.proxies,
            onPressed: () => _openCustomProxies(sheetContext),
          ),
          sections: [
            const SelectionSection(items: [_noneProxyId]),
            if (proxies.isNotEmpty)
              SelectionSection(
                label: appLocalizations.proxies,
                items: [for (final proxy in proxies) proxy.id],
                subtitleBuilder: (_, id) => byId[id]?.type,
              ),
          ],
          labelBuilder: (id) => id == _noneProxyId
              ? appLocalizations.none
              : (byId[id]?.name ?? ''),
          selectedOf: (ref) {
            final setting = ref.watch(landingProxyProvider);
            final selectedId = setting.selectedProxyId;
            if (!setting.enabled ||
                selectedId == null ||
                !byId.containsKey(selectedId)) {
              return _noneProxyId;
            }
            return selectedId;
          },
          onSelected: (id) => Navigator.of(sheetContext).pop(id),
        );
      },
    ),
  );
  if (res == null || !context.mounted) {
    return;
  }
  final notifier = ref.read(landingProxyProvider.notifier);
  if (res == _noneProxyId) {
    notifier.setEnabled(false);
  } else {
    notifier.selectProxy(res);
  }
}

void _handleSwitchChanged(
  BuildContext context,
  WidgetRef ref, {
  required bool value,
  required bool hasRemembered,
}) {
  if (!value) {
    ref.read(landingProxyProvider.notifier).setEnabled(false);
    return;
  }
  if (hasRemembered) {
    ref.read(landingProxyProvider.notifier).setEnabled(true);
    return;
  }
  showLandingProxyPicker(context, ref);
}

class LandingProxyCard extends ConsumerWidget {
  const LandingProxyCard({super.key});

  static const _iconSize = 48.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final colors = DashboardColors.of(context);
    final setting = ref.watch(landingProxyProvider);
    final proxies =
        ref.watch(customProxiesProvider).value ?? const <CustomProxy>[];
    final remembered = _findProxyById(proxies, setting.selectedProxyId);
    final isActive = setting.enabled && remembered != null;
    final subtitle = _landingProxySubtitle(
      appLocalizations,
      remembered: remembered,
      isActive: isActive,
      hasAny: proxies.isNotEmpty,
    );

    return DashboardCard(
      semanticLabel: appLocalizations.landingProxy,
      padding: dashboardCardPadding(
        DashboardDensityScope.of(context),
      ).copyWith(top: 16, bottom: 16),
      onTap: () => showLandingProxyPicker(context, ref),
      child: Row(
        spacing: 14,
        children: [
          ShapeBadge(
            shape: isActive
                ? MaterialShapes.cookie6Sided
                : MaterialShapes.circle,
            color: isActive ? colorScheme.primary : colors.tone,
            size: _iconSize,
            child: GlyphIcon(
              AppGlyphs.link,
              size: 22,
              color: isActive
                  ? colorScheme.onPrimary
                  : colorScheme.onSurfaceVariant,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  appLocalizations.landingProxy,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.callout.of(context, emphasized: true),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          DashboardSwitch(
            value: isActive,
            semanticLabel: appLocalizations.landingProxy,
            onChanged: (value) => _handleSwitchChanged(
              context,
              ref,
              value: value,
              hasRemembered: remembered != null,
            ),
          ),
        ],
      ),
    );
  }
}

class LandingProxyTile extends ConsumerWidget {
  const LandingProxyTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final density = DashboardDensityScope.of(context);
    final metrics = _tileMetricsOf(density);
    final appLocalizations = context.appLocalizations;
    final setting = ref.watch(landingProxyProvider);
    final proxies =
        ref.watch(customProxiesProvider).value ?? const <CustomProxy>[];
    final remembered = _findProxyById(proxies, setting.selectedProxyId);
    final isActive = setting.enabled && remembered != null;
    final title = appLocalizations.landingProxy;
    final subtitle = metrics.subtitle
        ? _landingProxySubtitle(
            appLocalizations,
            remembered: remembered,
            isActive: isActive,
            hasAny: proxies.isNotEmpty,
          )
        : null;

    return DashboardCard(
      padding: EdgeInsets.zero,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final showIcon = DashboardSwitchRow.iconFits(
            context,
            width: constraints.maxWidth,
            iconSize: metrics.icon,
            padding: metrics.padding,
            titles: [title],
          );
          return DashboardSwitchRow(
            glyph: AppGlyphs.link,
            title: title,
            subtitle: subtitle,
            value: isActive,
            iconSize: metrics.icon,
            padding: showIcon
                ? metrics.padding
                : metrics.padding.copyWith(left: metrics.titleStart),
            radius: metrics.radius,
            color: Colors.transparent,
            showIcon: showIcon,
            onTap: () => showLandingProxyPicker(context, ref),
            onChanged: (value) => _handleSwitchChanged(
              context,
              ref,
              value: value,
              hasRemembered: remembered != null,
            ),
          );
        },
      ),
    );
  }
}
