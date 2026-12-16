import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum CustomRuleMode { domain, app }

class AddRulesView extends ConsumerStatefulWidget {
  const AddRulesView({super.key});

  @override
  ConsumerState<AddRulesView> createState() => _AddRulesViewState();
}

class _AddRulesViewState extends ConsumerState<AddRulesView> {
  CustomRuleMode _mode = CustomRuleMode.domain;
  final TextEditingController _inputController = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  @override
  void dispose() {
    _inputController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  int? get _profileId => ref.read(currentProfileProvider)?.id;

  void _apply() {
    ref
        .read(setupActionProvider.notifier)
        .applyProfileDebounce(silence: true, force: true);
  }

  void _handleAddRule() {
    final text = _inputController.text.trim();
    final appLocalizations = context.appLocalizations;
    final profileId = _profileId;
    if (profileId == null) {
      dialogs.showBanner(
        appLocalizations.addProfile,
        level: BannerLevel.warning,
      );
      return;
    }
    if (text.isEmpty) {
      dialogs.showBanner(
        appLocalizations.ruleInputEmpty,
        level: BannerLevel.warning,
      );
      return;
    }

    final action = _mode == CustomRuleMode.domain
        ? RuleAction.DOMAIN_SUFFIX
        : RuleAction.PROCESS_NAME;
    final rules = ref.read(profileRulesProvider(profileId)).value ?? const [];
    final alreadyExists = rules.any(
      (rule) =>
          rule.ruleAction == action &&
          rule.content?.toLowerCase() == text.toLowerCase() &&
          rule.ruleTarget?.toUpperCase() == RuleTarget.DIRECT.value,
    );
    if (alreadyExists) {
      dialogs.showBanner(
        appLocalizations.ruleAlreadyExists,
        level: BannerLevel.warning,
      );
      return;
    }

    final newRule = Rule(
      id: snowflake.id,
      ruleAction: action,
      content: text,
      ruleTarget: RuleTarget.DIRECT.value,
    );
    ref.read(profileRulesProvider(profileId).notifier).put(newRule);
    _apply();
    _inputController.clear();
    _focusNode.unfocus();
    setState(() {});
    dialogs.showBanner(
      appLocalizations.ruleAddedSuccess,
      level: BannerLevel.success,
    );
  }

  Future<void> _handlePickApp() async {
    final selected = await showNestedSheet<String>(
      context,
      builder: (_) => const _AppPickerSheet(),
    );
    if (selected != null && selected.isNotEmpty && mounted) {
      setState(() {
        _inputController.text = selected;
      });
    }
  }

  Future<void> _handleDeleteRule(Rule rule) async {
    final appLocalizations = context.appLocalizations;
    final profileId = _profileId;
    if (profileId == null) return;
    final res = await dialogs.showMessage(
      title: appLocalizations.tip,
      message: TextSpan(
        text: appLocalizations.deleteMultipTip(
          rule.content ?? rule.ruleAction.name,
        ),
      ),
      destructive: true,
      confirmText: appLocalizations.delete,
    );
    if (res == true && mounted) {
      ref.read(profileRulesProvider(profileId).notifier).delAll([rule.id]);
      _apply();
    }
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final profileId = ref.watch(currentProfileProvider)?.id;
    final allRules = profileId == null
        ? const <Rule>[]
        : ref.watch(profileRulesProvider(profileId)).value ?? const <Rule>[];
    final customRules = allRules.where((rule) {
      return (rule.ruleAction == RuleAction.DOMAIN_SUFFIX ||
              rule.ruleAction == RuleAction.DOMAIN ||
              rule.ruleAction == RuleAction.PROCESS_NAME) &&
          rule.ruleTarget?.toUpperCase() == RuleTarget.DIRECT.value;
    }).toList();

    return Scaffold(
      title: appLocalizations.addRules,
      body: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildEditorCard(context, profileId),
            _buildRulesHeader(context, customRules.length),
            Expanded(
              child: customRules.isEmpty
                  ? _buildEmptyRules(context)
                  : _buildRulesList(context, customRules),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEditorCard(BuildContext context, int? profileId) {
    final colorScheme = context.colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, context.contentTopPadding + 8, 16, 8),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: ShapeDecoration(
          color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
          shape: AppShape.all(AppCorner.lg).copyWith(
            side: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.4),
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildModeSelector(context),
            const SizedBox(height: 14),
            _buildRuleInput(context),
            if (_mode == CustomRuleMode.app) ...[
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TonalButton(
                  size: TonalButtonSize.bar,
                  glyph: AppGlyphs.appsList,
                  label: context.appLocalizations.ruleSelectAppTooltip,
                  onPressed: _handlePickApp,
                ),
              ),
            ],
            const SizedBox(height: 12),
            _buildActionRow(context, profileId),
          ],
        ),
      ),
    );
  }

  Widget _buildModeSelector(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return SegmentedControl<CustomRuleMode>(
      segments: [
        (CustomRuleMode.domain, appLocalizations.ruleDomain),
        (CustomRuleMode.app, appLocalizations.ruleApp),
      ],
      value: _mode,
      onChanged: (value) {
        setState(() {
          _mode = value;
          _inputController.clear();
        });
      },
    );
  }

  Widget _buildRuleInput(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    return TextField(
      controller: _inputController,
      focusNode: _focusNode,
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) => _handleAddRule(),
      decoration: InputDecoration(
        hintText: _mode == CustomRuleMode.domain
            ? appLocalizations.ruleDomainHint
            : appLocalizations.ruleProcessHint,
        prefixIcon: GlyphIcon(
          _mode == CustomRuleMode.domain ? AppGlyphs.link : AppGlyphs.appsList,
          size: 20,
          color: colorScheme.primary,
        ),
        suffixIcon: _inputController.text.isNotEmpty
            ? IconButton(
                tooltip: appLocalizations.clearText,
                onPressed: () {
                  setState(_inputController.clear);
                },
                icon: const GlyphIcon(AppGlyphs.close, size: 18),
              )
            : null,
      ),
    );
  }

  Widget _buildActionRow(BuildContext context, int? profileId) {
    final appLocalizations = context.appLocalizations;
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: ShapeDecoration(
            color: const Color(0xFF10B981).withValues(alpha: 0.15),
            shape: AppShape.all(AppCorner.sm).copyWith(
              side: BorderSide(
                color: const Color(0xFF10B981).withValues(alpha: 0.4),
              ),
            ),
          ),
          child: Text(
            appLocalizations.ruleActionDirectBadge,
            style: AppTextStyle.caption1
                .of(context, emphasized: true)
                .copyWith(color: const Color(0xFF10B981)),
          ),
        ),
        const Spacer(),
        FilledButton.icon(
          onPressed: profileId == null ? null : _handleAddRule,
          icon: const GlyphIcon(AppGlyphs.add, size: 18, fill: 1),
          label: Text(appLocalizations.add),
        ),
      ],
    );
  }

  Widget _buildRulesHeader(BuildContext context, int count) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          const Expanded(child: Divider()),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              '${appLocalizations.rules} ($count)',
              style: AppTextStyle.caption1
                  .of(context, emphasized: true)
                  .copyWith(color: colorScheme.onSurfaceVariant),
            ),
          ),
          const Expanded(child: Divider()),
        ],
      ),
    );
  }

  Widget _buildEmptyRules(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    return Center(
      child: Padding(
        padding: EdgeInsets.fromLTRB(24, 24, 24, 32 + context.bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GlyphIcon(
              AppGlyphs.rules,
              size: 44,
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
            ),
            const SizedBox(height: 12),
            Text(
              appLocalizations.noAddedRulesYet,
              textAlign: TextAlign.center,
              style: AppTextStyle.body
                  .of(context)
                  .copyWith(color: colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRulesList(BuildContext context, List<Rule> customRules) {
    return PrismListView(
      padding: EdgeInsets.fromLTRB(16, 8, 16, 16 + context.bottomInset),
      itemCount: customRules.length,
      gap: 8,
      itemBuilder: (context, index) =>
          _buildRuleTile(context, customRules[index]),
    );
  }

  Widget _buildRuleTile(BuildContext context, Rule rule) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final isProcess = rule.ruleAction == RuleAction.PROCESS_NAME;
    final typeLabel = isProcess
        ? appLocalizations.ruleApp
        : appLocalizations.ruleDomain;
    return Container(
      decoration: ShapeDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.25),
        shape: AppShape.all(AppCorner.md).copyWith(
          side: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.3),
          ),
        ),
      ),
      child: ListItem(
        leading: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: ShapeDecoration(
            color: (isProcess ? colorScheme.tertiary : colorScheme.primary)
                .withValues(alpha: 0.12),
            shape: AppShape.all(AppCorner.sm),
          ),
          child: Text(
            typeLabel,
            style: AppTextStyle.caption2
                .of(context, emphasized: true)
                .copyWith(
                  color: isProcess ? colorScheme.tertiary : colorScheme.primary,
                ),
          ),
        ),
        title: Text(
          rule.content ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyle.body.of(context, emphasized: true),
        ),
        subtitle: Text(
          rule.ruleAction.value,
          style: AppTextStyle.caption2
              .of(context)
              .copyWith(color: colorScheme.onSurfaceVariant),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              appLocalizations.ruleTargetDirect,
              style: AppTextStyle.custom(
                context,
                size: 10,
                leading: 14,
                weight: FontWeight.w700,
              ).copyWith(color: const Color(0xFF10B981)),
            ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: appLocalizations.delete,
              onPressed: () => _handleDeleteRule(rule),
              icon: GlyphIcon(
                AppGlyphs.delete,
                size: 20,
                color: colorScheme.error.withValues(alpha: 0.8),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AppPickerSheet extends ConsumerStatefulWidget {
  const _AppPickerSheet();

  @override
  ConsumerState<_AppPickerSheet> createState() => _AppPickerSheetState();
}

class _AppPickerSheetState extends ConsumerState<_AppPickerSheet> {
  final TextEditingController _searchController = TextEditingController();
  List<_AppItem> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadApps();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadApps() async {
    final list = <_AppItem>[];
    try {
      if (system.isAndroid) {
        final packages = await ref
            .read(systemActionProvider.notifier)
            .getPackages();
        for (final pkg in packages) {
          list.add(
            _AppItem(
              name: pkg.label.isNotEmpty ? pkg.label : pkg.packageName,
              identifier: pkg.packageName,
            ),
          );
        }
      } else {
        final processes = await _fetchDesktopProcesses();
        for (final process in processes) {
          list.add(_AppItem(name: process, identifier: process));
        }
      }
    } catch (error) {
      commonPrint.log('Error loading apps/processes: $error');
    }
    if (mounted) {
      setState(() {
        _items = list;
        _loading = false;
      });
    }
  }

  Future<List<String>> _fetchDesktopProcesses() async {
    final processSet = <String>{};
    try {
      if (Platform.isLinux || Platform.isMacOS) {
        final res = await Process.run('ps', ['-eo', 'comm']);
        if (res.exitCode == 0) {
          for (final line in (res.stdout as String).split('\n').skip(1)) {
            final name = line.trim();
            if (name.isNotEmpty && !name.startsWith('[')) {
              processSet.add(name);
            }
          }
        }
      } else if (Platform.isWindows) {
        final res = await Process.run('tasklist', ['/FO', 'CSV', '/NH']);
        if (res.exitCode == 0) {
          for (final line in (res.stdout as String).split('\n')) {
            final match = RegExp(r'^"([^"]+)"').firstMatch(line.trim());
            if (match != null) {
              processSet.add(match.group(1)!);
            }
          }
        }
      }
    } catch (error) {
      commonPrint.log('Failed to query processes via OS command: $error');
    }
    for (final req in ref.read(requestsProvider).list) {
      final proc = req.metadata.process;
      if (proc.isNotEmpty) {
        processSet.add(proc);
      }
    }
    return processSet.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final query = _searchController.text.trim().toLowerCase();
    final filtered = query.isEmpty
        ? _items
        : _items
              .where(
                (item) =>
                    item.name.toLowerCase().contains(query) ||
                    item.identifier.toLowerCase().contains(query),
              )
              .toList();
    return Scaffold(
      title: appLocalizations.selectAppTitle,
      body: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(16, context.contentTopPadding, 16, 8),
            child: TextField(
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: appLocalizations.searchAppHint,
                prefixIcon: const GlyphIcon(AppGlyphs.search, size: 20),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        tooltip: appLocalizations.clearText,
                        onPressed: () {
                          setState(_searchController.clear);
                        },
                        icon: const GlyphIcon(AppGlyphs.close, size: 18),
                      )
                    : null,
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: ActivityIndicator(size: 28))
                : filtered.isEmpty
                ? Center(
                    child: Text(
                      appLocalizations.noAddedRulesYet,
                      style: AppTextStyle.body
                          .of(context)
                          .copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  )
                : PrismListView(
                    padding: EdgeInsets.only(bottom: 16 + context.bottomInset),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final item = filtered[index];
                      return ListItem(
                        leading: const GlyphIcon(AppGlyphs.appsList),
                        title: Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          item.identifier,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyle.caption2
                              .of(context)
                              .copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                        onTap: () => context.safeNestedPop(item.identifier),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _AppItem {
  final String name;
  final String identifier;

  const _AppItem({required this.name, required this.identifier});
}
