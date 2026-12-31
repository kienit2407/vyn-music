import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/design_system.dart';
import '../../domain/entities/settings_tab.dart';
import '../controllers/settings_controller.dart';
import '../providers/settings_providers.dart';
import '../widgets/settings_common_widgets.dart';
import '../widgets/settings_core_panes.dart';

/// Settings Hub screen (`/settings`, `vyn://settings`) — Phase 11 Commit [46].
///
/// - Adaptive: foldable vertical hinge split, wide tablet/desktop master-detail
///   (260px category rail + readable detail pane), and phone list/detail stack.
/// - Cold-start safe Back button, pure `EditableText` search capsule with clear.
/// - Zero Material/Cupertino imports; zero `playbackPositionProvider` coupling.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({
    super.key,
    this.onBack,
    this.onOpenAudioDsp,
    this.onOpenDownloads,
    this.onOpenCached,
    this.onOpenNowPlaying,
  });

  final VoidCallback? onBack;
  final VoidCallback? onOpenAudioDsp;
  final VoidCallback? onOpenDownloads;
  final VoidCallback? onOpenCached;
  final VoidCallback? onOpenNowPlaying;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late final TextEditingController _searchController;
  late final FocusNode _searchFocusNode;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: ref.read(settingsControllerProvider).searchQuery,
    );
    _searchFocusNode = FocusNode();
  }

  @override
  void dispose() {
    _searchFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    ref.read(settingsControllerProvider.notifier).setSearchQuery(value);
  }

  void _clearSearch() {
    _searchController.clear();
    ref.read(settingsControllerProvider.notifier).setSearchQuery('');
    _searchFocusNode.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final parentTheme = VynTheme.of(context);
    // Capture SafeArea origin BEFORE SafeArea removes padding from child MediaQuery
    // so global displayFeatures align pixel-perfectly inside SafeArea.
    final safePadding = MediaQuery.paddingOf(context);
    final safeOrigin = Offset(safePadding.left, safePadding.top);

    return ColoredBox(
      key: const Key('screen-settings'),
      color: parentTheme.colors.background,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final hinge = VynHingeGeometry.fromContext(
              context,
              constraints,
              containerOrigin: safeOrigin,
            );
            final layoutClass = hinge.layoutClass;
            final theme = parentTheme.withTabletMetrics(layoutClass.isTablet);
            final isRtl = Directionality.of(context) == TextDirection.rtl;
            final uiState = ref.watch(settingsControllerProvider);
            final controller = ref.read(settingsControllerProvider.notifier);

            final topBar = _SettingsTopBar(
              theme: theme,
              title: uiState.mobileShowingDetail &&
                      constraints.maxWidth < 680.0
                  ? SettingsTabCatalog.of(uiState.selectedTab).title
                  : 'Settings',
              onBack: widget.onBack,
              searchController: _searchController,
              searchFocusNode: _searchFocusNode,
              hasQuery: uiState.searchQuery.isNotEmpty,
              onSearchChanged: _onSearchChanged,
              onSearchClear: _clearSearch,
            );

            final categoriesPane = _SettingsCategoryList(
              theme: theme,
              uiState: uiState,
              onSelect: controller.selectTab,
            );

            final detailPane = _SettingsDetailHost(
              theme: theme,
              uiState: uiState,
              onBackToList: controller.backToCategoryList,
              onOpenAudioDsp:
                  widget.onOpenAudioDsp ?? () {},
              onOpenDownloads:
                  widget.onOpenDownloads ?? () {},
              onOpenCached: widget.onOpenCached ?? () {},
              onOpenNowPlaying: widget.onOpenNowPlaying ?? () {},
              showMobileBack: constraints.maxWidth < 680.0,
            );

            final Widget body;
            final useVerticalHingeSplit = hinge.hasVerticalSplit &&
                hinge.leftPaneWidth >= 200.0 &&
                hinge.rightPaneWidth >= 200.0;

            if (useVerticalHingeSplit) {
              // Physical hinge-aligned split: swap physical left/right under RTL
              // so nothing ever crosses the hinge dead-zone.
              final physicalLeft = isRtl ? detailPane : categoriesPane;
              final physicalRight = isRtl ? categoriesPane : detailPane;
              body = Row(
                textDirection: TextDirection.ltr,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: hinge.leftPaneWidth, child: physicalLeft),
                  SizedBox(
                    key: const Key('vyn-hinge-spacer'),
                    width: hinge.hingeWidth,
                  ),
                  SizedBox(width: hinge.rightPaneWidth, child: physicalRight),
                ],
              );
            } else if (constraints.maxWidth >= 680.0) {
              // Wide tablet / desktop: 2-pane master-detail.
              body = Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 260.0,
                    child: categoriesPane,
                  ),
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.topStart,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: layoutClass.maxReadableWidth,
                        ),
                        child: detailPane,
                      ),
                    ),
                  ),
                ],
              );
            } else {
              // Phone: category list or detail view.
              body = uiState.mobileShowingDetail ? detailPane : categoriesPane;
            }

            return VynTheme(
              data: theme,
              child: DefaultTextStyle(
                style: theme.typography.body,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    topBar,
                    Expanded(child: body),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SettingsTopBar extends StatelessWidget {
  const _SettingsTopBar({
    required this.theme,
    required this.title,
    required this.onBack,
    required this.searchController,
    required this.searchFocusNode,
    required this.hasQuery,
    required this.onSearchChanged,
    required this.onSearchClear,
  });

  final VynThemeData theme;
  final String title;
  final VoidCallback? onBack;
  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final bool hasQuery;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onSearchClear;

  @override
  Widget build(BuildContext context) {
    final titleInk = vynSettingsReadableInk(
      theme.colors.textPrimary,
      [theme.colors.background, theme.colors.surface],
      theme,
    );

    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        theme.spacing.md,
        8,
        theme.spacing.md,
        8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              VynPressable(
                key: const Key('settings-back-button'),
                semanticLabel: 'Back',
                borderRadius: 999,
                onPressed: onBack,
                child: VynIcon.id(
                  VynIconId.chevronLeft,
                  size: 22,
                  color: titleInk,
                  excludeFromSemantics: true,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ExcludeSemantics(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.pageTitle.copyWith(
                      color: titleInk,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _SettingsSearchBar(
            theme: theme,
            controller: searchController,
            focusNode: searchFocusNode,
            hasQuery: hasQuery,
            onChanged: onSearchChanged,
            onClear: onSearchClear,
          ),
        ],
      ),
    );
  }
}

class _SettingsSearchBar extends StatelessWidget {
  const _SettingsSearchBar({
    required this.theme,
    required this.controller,
    required this.focusNode,
    required this.hasQuery,
    required this.onChanged,
    required this.onClear,
  });

  final VynThemeData theme;
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool hasQuery;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final effectiveBg = VynContrastUtils.alphaBlend(
      theme.colors.glassTint,
      theme.colors.background,
    );
    final placeholderColor = VynContrastUtils.ensureContrast(
      theme.colors.textSecondary,
      effectiveBg,
      minRatio: theme.highContrast ? 7.0 : 4.5,
    );
    final inputTextColor = VynContrastUtils.ensureContrast(
      theme.colors.textPrimary,
      effectiveBg,
      minRatio: theme.highContrast ? 7.0 : 4.5,
    );
    final minHeight = VynTouchTarget.minForContext(context);

    return VynGlassSurface(
      key: const Key('settings-search-input'),
      role: VynGlassRole.searchCapsule,
      borderRadius: BorderRadius.circular(999),
      padding: const EdgeInsetsDirectional.fromSTEB(12, 2, 6, 2),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: minHeight),
        child: Row(
          children: [
            VynIcon.id(
              VynIconId.search,
              size: 18.0,
              color: placeholderColor,
              excludeFromSemantics: true,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Stack(
                alignment: AlignmentDirectional.centerStart,
                children: [
                  if (!hasQuery)
                    ExcludeSemantics(
                      child: Text(
                        'Search settings',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.body.copyWith(
                          color: placeholderColor,
                        ),
                      ),
                    ),
                  Semantics(
                    label: 'Search settings',
                    textField: true,
                    child: EditableText(
                      controller: controller,
                      focusNode: focusNode,
                      autofocus: false,
                      maxLines: 1,
                      textInputAction: TextInputAction.search,
                      keyboardAppearance: theme.colors.brightness,
                      selectionColor: theme.colors.accent.withValues(
                        alpha: 0.30,
                      ),
                      style: theme.typography.body.copyWith(
                        color: inputTextColor,
                      ),
                      cursorColor: theme.colors.accent,
                      backgroundCursorColor: theme.colors.surfaceElevated,
                      onChanged: onChanged,
                    ),
                  ),
                ],
              ),
            ),
            if (hasQuery)
              VynPressable(
                key: const Key('settings-search-clear'),
                semanticLabel: 'Clear settings search',
                borderRadius: 999.0,
                onPressed: onClear,
                child: VynIcon.id(
                  VynIconId.x,
                  size: 18.0,
                  color: inputTextColor,
                  excludeFromSemantics: true,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SettingsCategoryList extends StatelessWidget {
  const _SettingsCategoryList({
    required this.theme,
    required this.uiState,
    required this.onSelect,
  });

  final VynThemeData theme;
  final SettingsUiState uiState;
  final ValueChanged<SettingsTabKind> onSelect;

  @override
  Widget build(BuildContext context) {
    final matches = SettingsTabCatalog.filter(uiState.searchQuery);
    final groups = <SettingsCategoryGroup, List<SettingsTabDescriptor>>{};
    for (final spec in matches) {
      groups.putIfAbsent(spec.group, () => []).add(spec);
    }

    return SingleChildScrollView(
      padding: EdgeInsetsDirectional.fromSTEB(
        theme.spacing.md,
        4,
        theme.spacing.md,
        24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (matches.isEmpty)
            const SettingsInlineBanner(
              key: Key('settings-search-empty'),
              message: 'No settings match your search.',
              tone: SettingsBannerTone.info,
            )
          else
            for (final group in SettingsCategoryGroup.values)
              if (groups.containsKey(group)) ...[
                SettingsSectionHeading(title: group.displayName),
                for (final spec in groups[group]!)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6.0),
                    child: _CategoryTile(
                      theme: theme,
                      spec: spec,
                      selected: uiState.selectedTab == spec.kind,
                      onSelect: onSelect,
                    ),
                  ),
              ],
        ],
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.theme,
    required this.spec,
    required this.selected,
    required this.onSelect,
  });

  final VynThemeData theme;
  final SettingsTabDescriptor spec;
  final bool selected;
  final ValueChanged<SettingsTabKind> onSelect;

  @override
  Widget build(BuildContext context) {
    final iconId =
        VynIconId.fromAssetId(spec.iconAssetId) ?? VynIconId.settings;
    final titleInk = vynSettingsInk(
      theme,
      theme.colors.textPrimary,
      onAccentMuted: true,
    );
    final subtitleInk = vynSettingsInk(
      theme,
      theme.colors.textSecondary,
      onAccentMuted: true,
    );

    return VynPressable(
      key: Key('settings-tab-${spec.kind.name}'),
      semanticLabel: spec.title,
      selected: selected,
      borderRadius: theme.radii.panel.clamp(10.0, 18.0),
      padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 10.0),
      onPressed: () => onSelect(spec.kind),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: selected
              ? theme.colors.accentMuted
              : const Color(0x00000000),
          borderRadius: BorderRadius.circular(
            theme.radii.panel.clamp(10.0, 18.0),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 2.0),
          child: ExcludeSemantics(
            child: Row(
              children: [
                VynIcon.id(
                  iconId,
                  variant: selected
                      ? VynIconVariant.selected
                      : VynIconVariant.outline,
                  size: 22.0,
                  color: selected
                      ? vynSettingsInk(
                          theme,
                          theme.colors.accent,
                          onAccentMuted: true,
                        )
                      : titleInk,
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        spec.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.body.copyWith(
                          color: titleInk,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        spec.subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.caption.copyWith(
                          color: subtitleInk,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!spec.isAvailableOnMobile) ...[
                  const SizedBox(width: 8),
                  ExcludeSemantics(
                    child: Text(
                      'N/A',
                      style: theme.typography.caption.copyWith(
                        color: subtitleInk,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SettingsDetailHost extends StatelessWidget {
  const _SettingsDetailHost({
    required this.theme,
    required this.uiState,
    required this.onBackToList,
    required this.onOpenAudioDsp,
    required this.onOpenDownloads,
    required this.onOpenCached,
    required this.onOpenNowPlaying,
    required this.showMobileBack,
  });

  final VynThemeData theme;
  final SettingsUiState uiState;
  final VoidCallback onBackToList;
  final VoidCallback onOpenAudioDsp;
  final VoidCallback onOpenDownloads;
  final VoidCallback onOpenCached;
  final VoidCallback onOpenNowPlaying;
  final bool showMobileBack;

  @override
  Widget build(BuildContext context) {
    final spec = SettingsTabCatalog.of(uiState.selectedTab);
    final titleInk = vynSettingsReadableInk(
      theme.colors.textPrimary,
      [theme.colors.background, theme.colors.surface],
      theme,
    );

    return SingleChildScrollView(
      padding: EdgeInsetsDirectional.fromSTEB(
        theme.spacing.md,
        4,
        theme.spacing.md,
        32,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showMobileBack) ...[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: VynPressable(
                key: const Key('settings-mobile-back-to-list'),
                semanticLabel: 'Back to categories',
                borderRadius: 999.0,
                onPressed: onBackToList,
                child: ExcludeSemantics(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      VynIcon.id(
                        VynIconId.chevronLeft,
                        size: 18.0,
                        color: titleInk,
                        excludeFromSemantics: true,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Back to categories',
                          style: theme.typography.body.copyWith(
                            color: titleInk,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ] else ...[
            ExcludeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    spec.title,
                    style: theme.typography.sectionTitle.copyWith(
                      color: titleInk,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    spec.subtitle,
                    style: theme.typography.bodySmall.copyWith(
                      color: vynSettingsInk(
                        theme,
                        theme.colors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
          SettingsDetailPane(
            tab: uiState.selectedTab,
            onOpenAudioDsp: onOpenAudioDsp,
            onOpenDownloads: onOpenDownloads,
            onOpenCached: onOpenCached,
            onOpenNowPlaying: onOpenNowPlaying,
          ),
        ],
      ),
    );
  }
}