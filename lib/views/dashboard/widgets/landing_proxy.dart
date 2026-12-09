import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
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

    final String subtitle;
    if (remembered != null) {
      final typeLabel = remembered.type.isEmpty ? '' : ' · ${remembered.type}';
      subtitle = isActive
          ? '${remembered.name}$typeLabel'
          : '${appLocalizations.disabled} · ${remembered.name}';
    } else if (proxies.isEmpty) {
      subtitle = appLocalizations.landingProxyEmpty;
    } else {
      subtitle = appLocalizations.disabled;
    }

    void handleSwitchChanged(bool value) {
      if (!value) {
        ref.read(landingProxyProvider.notifier).setEnabled(false);
        return;
      }
      if (remembered != null) {
        ref.read(landingProxyProvider.notifier).setEnabled(true);
        return;
      }
      showLandingProxyPicker(context, ref);
    }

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
            onChanged: handleSwitchChanged,
          ),
        ],
      ),
    );
  }
}

class LandingProxyAction extends ConsumerWidget {
  const LandingProxyAction({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final selection = ref.watch(landingProxySelectionProvider);
    return AppBarActionButton(
      data: IconButtonData(
        glyph: AppGlyphs.link,
        tooltip: selection == null
            ? appLocalizations.landingProxy
            : '${appLocalizations.landingProxy} · ${selection.name}',
        onPressed: () => showLandingProxyPicker(context, ref),
      ),
      icon: GlyphIcon(
        AppGlyphs.link,
        color: selection == null
            ? colorScheme.onSurfaceVariant
            : colorScheme.primary,
      ),
    );
  }
}
