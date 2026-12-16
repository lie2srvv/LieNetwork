import 'dart:convert';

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
  static const _donorsUrl = 'https://connect.liesub.link/top-donors.json';
  static const _donorsBaseUrl = 'https://connect.liesub.link';

  static const _defaultDonators = [
    DonatorItem(
      rank: 1,
      name: '@glebpozdnerr',
      amount: '2360₽',
      avatarUrl: '$_donorsBaseUrl/avatar/glebpozdnerr.jpg',
      title: 'Царь Доната',
    ),
    DonatorItem(
      rank: 2,
      name: '@lte_i',
      amount: '1850₽',
      avatarUrl: '$_donorsBaseUrl/avatar/lte_i.jpg',
    ),
    DonatorItem(
      rank: 3,
      name: '@lllirap',
      amount: '1307₽',
      avatarUrl: '$_donorsBaseUrl/avatar/lllirap.jpg',
    ),
    DonatorItem(
      rank: 4,
      name: '@zyklonbbb',
      amount: '243₽',
      avatarUrl: '$_donorsBaseUrl/avatar/zyklonbbb.jpg',
    ),
    DonatorItem(
      rank: 5,
      name: '@sek1iii',
      amount: '100₽',
      avatarUrl: '$_donorsBaseUrl/avatar/sek1iii.jpg',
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
      final response = await request.dio.get<dynamic>(_donorsUrl);
      final data = response.data;
      final decoded = data is String ? jsonDecode(data) : data;
      final parsed = _parseDonatorsJson(decoded);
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

  String? _avatarUrlOf(Object? raw, String name) {
    final value = raw?.toString().trim() ?? '';
    if (value.isNotEmpty) {
      final uri = Uri.tryParse(value);
      if (uri != null) {
        if (uri.hasScheme) return value;
        return Uri.parse('$_donorsBaseUrl/').resolve(value).toString();
      }
    }
    final handle = name.replaceFirst(RegExp(r'^@'), '');
    if (handle.isEmpty) return null;
    return '$_donorsBaseUrl/avatar/$handle.jpg';
  }

  String _amountOf(Object? raw) {
    if (raw is num) return '${raw.toInt()}₽';
    final text = raw?.toString().trim() ?? '';
    if (text.isEmpty) return '';
    final digits = text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isNotEmpty) return '${int.parse(digits)}₽';
    return text;
  }

  List<DonatorItem> _parseDonatorsJson(Object? data) {
    try {
      if (data is! Map) return [];
      final rawDonors = data['donors'];
      if (rawDonors is! List) return [];
      final items = <DonatorItem>[];
      for (var index = 0; index < rawDonors.length; index++) {
        final raw = rawDonors[index];
        if (raw is! Map) continue;
        final name = raw['name']?.toString().trim() ?? '';
        final amount = _amountOf(raw['amount']);
        if (name.isEmpty || amount.isEmpty) continue;
        final rankValue = raw['rank'];
        final rank = rankValue is num
            ? rankValue.toInt()
            : int.tryParse(rankValue?.toString() ?? '') ?? (index + 1);
        final avatarUrl = _avatarUrlOf(raw['avatar'], name) ?? '';
        items.add(
          DonatorItem(
            rank: rank,
            name: name,
            amount: amount,
            avatarUrl: avatarUrl,
          ),
        );
      }
      items.sort((a, b) => a.rank.compareTo(b.rank));
      return items;
    } catch (error) {
      commonPrint.log('Error parsing donators json: $error');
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
