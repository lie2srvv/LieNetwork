import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class DonatorItem {
  final int rank;
  final String name;
  final String amount;
  final String avatarUrl;
  final String? title;

  const DonatorItem({
    required this.rank,
    required this.name,
    required this.amount,
    required this.avatarUrl,
    this.title,
  });

  Map<String, dynamic> toJson() => {
    'rank': rank,
    'name': name,
    'amount': amount,
    'avatarUrl': avatarUrl,
    'title': title,
  };

  factory DonatorItem.fromJson(Map<String, dynamic> json) => DonatorItem(
    rank: json['rank'] as int? ?? 1,
    name: json['name'] as String? ?? '',
    amount: json['amount'] as String? ?? '',
    avatarUrl: json['avatarUrl'] as String? ?? '',
    title: json['title'] as String?,
  );
}

class DonatorsView extends ConsumerStatefulWidget {
  const DonatorsView({super.key});

  @override
  ConsumerState<DonatorsView> createState() => _DonatorsViewState();
}

class _DonatorsViewState extends ConsumerState<DonatorsView> {
  static const _defaultDonators = [
    DonatorItem(
      rank: 1,
      name: '@glebpozdner',
      amount: '2360₽',
      avatarUrl: 'https://vpn.lie2srvv.com/top1.png',
      title: 'Царь Доната',
    ),
    DonatorItem(
      rank: 2,
      name: '@Ite_ph_ps',
      amount: '1250₽',
      avatarUrl: 'https://vpn.lie2srvv.com/top2.png',
    ),
    DonatorItem(
      rank: 3,
      name: '@Lllirap',
      amount: '907₽',
      avatarUrl: 'https://vpn.lie2srvv.com/top3.png',
    ),
  ];

  List<DonatorItem> _donators = _defaultDonators;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _fetchDonators();
  }

  Future<void> _fetchDonators() async {
    if (_isLoading) return;
    if (mounted) {
      setState(() {
        _isLoading = true;
      });
    }
    try {
      final response = await request.dio.get<String>(
        'https://vpn.lie2srvv.com/',
      );
      final parsed = _parseDonatorsHtml(response.data ?? '');
      if (parsed.isNotEmpty && mounted) {
        setState(() {
          _donators = parsed;
        });
      }
    } catch (error) {
      commonPrint.log('Failed to fetch donators: $error');
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  List<DonatorItem> _parseDonatorsHtml(String html) {
    try {
      final hofRegex = RegExp(
        r'id=["\x27]hall-of-fame["\x27]|Зал\s+[Сс]лавы',
        caseSensitive: false,
      );
      final hofMatch = hofRegex.firstMatch(html);
      if (hofMatch == null) return [];
      final startIndex = hofMatch.start;
      final sectionEnd = html.indexOf('</section>', startIndex);
      final hofSection = sectionEnd != -1
          ? html.substring(startIndex, sectionEnd)
          : html.substring(
              startIndex,
              (startIndex + 25000).clamp(0, html.length),
            );
      final items = <DonatorItem>[];

      final throneIndex = hofSection.indexOf('throne-card');
      if (throneIndex != -1) {
        final throneEnd = hofSection.indexOf('grid', throneIndex);
        final throneHtml = throneEnd != -1
            ? hofSection.substring(throneIndex, throneEnd)
            : hofSection.substring(throneIndex);
        final titleMatch = RegExp(
          r'<span[^>]*uppercase[^>]*>([^<]+)</span>',
        ).firstMatch(throneHtml);
        final title = titleMatch?.group(1)?.trim() ?? 'Царь Доната';
        final nameMatch =
            RegExp(
              r'<span[^>]*font-bold[^>]*>([^<]+)</span>',
            ).firstMatch(throneHtml) ??
            RegExp(r'>\s*(@[^\s<]+)\s*<').firstMatch(throneHtml);
        final name = nameMatch?.group(1)?.trim();
        final amtMatch = RegExp(
          r'>\s*(\d[\d\s]*[₽\w]+)\s*<',
        ).firstMatch(throneHtml);
        final amt = amtMatch?.group(1)?.trim();
        final avMatch = RegExp(
          r'<img[^>]*src=["\x27]([^"\x27]+)["\x27]',
        ).firstMatch(throneHtml);
        var avatar = avMatch?.group(1)?.trim() ?? 'top1.png';
        if (!avatar.startsWith('http')) {
          avatar =
              'https://vpn.lie2srvv.com/${avatar.replaceAll(RegExp(r'^\.?\/'), '')}';
        }
        if (name != null && amt != null) {
          items.add(
            DonatorItem(
              rank: 1,
              title: title,
              name: name,
              amount: amt,
              avatarUrl: avatar,
            ),
          );
        }
      }
      if (items.isEmpty) {
        items.add(_defaultDonators[0]);
      }

      final cardChunks = hofSection.split(
        RegExp(r'<div[^>]*class=["\x27][^"\x27]*liquid-glass'),
      );
      if (cardChunks.length > 1) {
        for (var i = 1; i < cardChunks.length; i++) {
          final chunk = cardChunks[i];
          final rankMatch = RegExp(
            r'rank-badge[^>]*>(\d+)</span>',
          ).firstMatch(chunk);
          final rank = rankMatch != null
              ? int.tryParse(rankMatch.group(1) ?? '') ?? (i + 1)
              : (i + 1);
          final nameMatch =
              RegExp(
                r'<span[^>]*font-semibold[^>]*>([^<]+)</span>',
              ).firstMatch(chunk) ??
              RegExp(r'>\s*(@[^\s<]+)\s*<').firstMatch(chunk);
          final name = nameMatch?.group(1)?.trim();
          final amtMatch =
              RegExp(
                r'<span[^>]*font-mono[^>]*>([^<]+)</span>',
              ).firstMatch(chunk) ??
              RegExp(r'>\s*(\d[\d\s]*[₽\w]+)\s*<').firstMatch(chunk);
          final amt = amtMatch?.group(1)?.trim();
          final avMatch = RegExp(
            r'<img[^>]*src=["\x27]([^"\x27]+)["\x27]',
          ).firstMatch(chunk);
          var avatar = avMatch?.group(1)?.trim() ?? 'top$rank.png';
          if (!avatar.startsWith('http')) {
            avatar =
                'https://vpn.lie2srvv.com/${avatar.replaceAll(RegExp(r'^\.?\/'), '')}';
          }
          if (name != null && amt != null) {
            items.add(
              DonatorItem(
                rank: rank,
                name: name,
                amount: amt,
                avatarUrl: avatar,
              ),
            );
          }
        }
      }
      if (!items.any((e) => e.rank == 2)) {
        items.add(_defaultDonators[1]);
      }
      if (!items.any((e) => e.rank == 3)) {
        items.add(_defaultDonators[2]);
      }
      items.sort((a, b) => a.rank.compareTo(b.rank));
      return items;
    } catch (error) {
      commonPrint.log('Error parsing donators html: $error');
      return [];
    }
  }

  Widget _avatar(
    String url,
    String name,
    double size, {
    required Color fallback,
  }) {
    return SizedBox.square(
      dimension: size,
      child: ClipOval(
        child: Image.network(
          url,
          key: ValueKey('${url}_$name'),
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => Center(
            child: GlyphIcon(
              AppGlyphs.account,
              size: size * 0.6,
              color: fallback,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTop1Card(BuildContext context, DonatorItem item) {
    final colorScheme = context.colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: ShapeDecoration(
        gradient: LinearGradient(
          colors: [
            const Color(0xFFF59E0B).withValues(alpha: 0.18),
            const Color(0xFFD97706).withValues(alpha: 0.08),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        shape: AppShape.all(AppCorner.xl).copyWith(
          side: BorderSide(
            color: const Color(0xFFF59E0B).withValues(alpha: 0.4),
            width: 1.5,
          ),
        ),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const GlyphIcon(
                AppGlyphs.star,
                color: Color(0xFFFACC15),
                size: 20,
              ),
              const SizedBox(width: 6),
              Text(
                item.title ?? context.appLocalizations.tsarOfDonations,
                style: AppTextStyle.caption1
                    .of(context, emphasized: true)
                    .copyWith(
                      color: const Color(0xFFFACC15),
                      letterSpacing: 1.2,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFFFACC15), width: 3),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFFACC15).withValues(alpha: 0.35),
                  blurRadius: 18,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: _avatar(
              item.avatarUrl,
              item.name,
              74,
              fallback: const Color(0xFFFACC15),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            item.name,
            style: AppTextStyle.title2.of(context, emphasized: true),
          ),
          const SizedBox(height: 4),
          Text(
            item.amount,
            style: AppTextStyle.custom(
              context,
              size: 18,
              leading: 22,
              weight: FontWeight.w700,
            ).copyWith(color: const Color(0xFFFDE68A)),
          ),
          if (item.title != null) ...[
            const SizedBox(height: 4),
            Text(
              item.title!,
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: colorScheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRankCard(
    BuildContext context,
    DonatorItem item, {
    required bool isSilver,
  }) {
    final colorScheme = context.colorScheme;
    final badgeColor = isSilver
        ? const Color(0xFFE2E8F0)
        : const Color(0xFFF97316);
    final badgeBg = isSilver
        ? const Color(0xFF94A3B8).withValues(alpha: 0.25)
        : const Color(0xFFEA580C).withValues(alpha: 0.25);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: ShapeDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        shape: AppShape.all(AppCorner.lg).copyWith(
          side: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.25),
          ),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: badgeColor.withValues(alpha: 0.6),
                width: 2,
              ),
            ),
            child: _avatar(item.avatarUrl, item.name, 40, fallback: badgeColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.subheadline.of(context, emphasized: true),
                ),
                const SizedBox(height: 2),
                Text(
                  item.amount,
                  style: AppTextStyle.caption1
                      .of(context, emphasized: true)
                      .copyWith(color: colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: badgeBg,
              border: Border.all(color: badgeColor.withValues(alpha: 0.5)),
            ),
            child: Text(
              '${item.rank}',
              style: AppTextStyle.caption1
                  .of(context, emphasized: true)
                  .copyWith(color: badgeColor),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final top1 = _donators.firstWhere(
      (e) => e.rank == 1,
      orElse: () => _defaultDonators[0],
    );
    final otherDonators = _donators.where((e) => e.rank > 1).toList()
      ..sort((a, b) => a.rank.compareTo(b.rank));
    return Scaffold(
      title: appLocalizations.donators,
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.sync,
          tooltip: appLocalizations.refresh,
          isLoading: _isLoading,
          onPressed: _fetchDonators,
        ),
      ],
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          context.contentTopPadding,
          16,
          32 + context.bottomInset,
        ),
        children: [
          _buildTop1Card(context, top1),
          const SizedBox(height: 14),
          for (final item in otherDonators)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _buildRankCard(context, item, isSilver: item.rank == 2),
            ),
          const SizedBox(height: 18),
          Center(
            child: TonalButton(
              size: TonalButtonSize.bar,
              glyph: AppGlyphs.send,
              label: appLocalizations.supportProject,
              onPressed: () {
                dialogs.openUrl('https://t.me/liesubbot');
              },
            ),
          ),
        ],
      ),
    );
  }
}
