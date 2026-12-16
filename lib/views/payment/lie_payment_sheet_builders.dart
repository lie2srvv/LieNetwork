part of 'lie_payment_sheet.dart';

extension _LiePaymentSheetBuilders on _LiePaymentSheetState {
  Widget _buildHeader(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: ShapeDecoration(
            color: colorScheme.primary.withValues(alpha: 0.15),
            shape: AppShape.all(AppCorner.lg),
          ),
          child: GlyphIcon(
            AppGlyphs.bolt,
            color: colorScheme.primary,
            size: 24,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Быстрая оплата картой или СБП',
                style: AppTextStyle.subheadline.of(context, emphasized: true),
              ),
              const SizedBox(height: 2),
              Text(
                'LiePay',
                style: AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPending(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: ShapeDecoration(
            color: context.raisedSurfaceLevel.colorOf(colorScheme),
            shape: AppShape.xl,
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: ActivityIndicator(
                    size: 32,
                    color: colorScheme.primary,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Ожидаем подтверждения оплаты...',
                  textAlign: TextAlign.center,
                  style: AppTextStyle.headline
                      .of(context, emphasized: true)
                      .copyWith(color: colorScheme.primary),
                ),
                const SizedBox(height: 6),
                Text(
                  'Завершите перевод в открывшемся окне браузера. Подписка автоматически применится здесь сразу после оплаты.',
                  textAlign: TextAlign.center,
                  style: AppTextStyle.footnote
                      .of(context)
                      .copyWith(
                        color: colorScheme.onSurfaceVariant,
                        height: 1.4,
                      ),
                ),
                const SizedBox(height: 16),
                if (_paymentUrl != null) ...[
                  FilledButton.icon(
                    onPressed: () => _launchPayment(_paymentUrl!),
                    icon: const GlyphIcon(
                      AppGlyphs.openExternal,
                      size: 18,
                      fill: 1,
                    ),
                    label: const Text('Открыть оплату'),
                  ),
                  const SizedBox(height: 10),
                ],
                OutlinedButton(
                  onPressed: _cancelPendingPayment,
                  child: const Text('Отменить и создать заново'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPlanCard(BuildContext context, _PaymentPlan plan) {
    final colorScheme = context.colorScheme;
    final isSelected = plan.id == _selectedPlanId;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PressSurface(
        onPressed: () {
          _updateState(() {
            _selectedPlanId = plan.id;
          });
          if (_appliedPromo != null) {
            unawaited(_checkPromoCode());
          }
        },
        shape: AppShape.all(AppCorner.lg).copyWith(
          side: BorderSide(
            color: isSelected
                ? colorScheme.primary
                : colorScheme.outlineVariant.withValues(alpha: 0.3),
            width: isSelected ? 1.5 : 1,
          ),
        ),
        fill: isSelected
            ? colorScheme.primary.withValues(alpha: 0.12)
            : context.raisedSurfaceLevel.colorOf(colorScheme),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        plan.title,
                        style: AppTextStyle.subheadline.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                      if (plan.badge.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        DecoratedBox(
                          decoration: ShapeDecoration(
                            color: colorScheme.primary,
                            shape: AppShape.full,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            child: Text(
                              plan.badge,
                              style: AppTextStyle.caption2
                                  .of(context, emphasized: true)
                                  .copyWith(color: colorScheme.onPrimary),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    plan.desc,
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${plan.price.toStringAsFixed(0)} ₽',
              style: AppTextStyle.headline
                  .of(context, emphasized: true)
                  .toTabular
                  .copyWith(
                    color: isSelected
                        ? colorScheme.primary
                        : colorScheme.onSurface,
                  ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPromoSection(BuildContext context) {
    final appliedPromo = _appliedPromo;
    if (appliedPromo != null) {
      return _buildAppliedPromo(context, appliedPromo);
    }
    if (_showPromoField) {
      return _buildPromoField(context);
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () {
            _updateState(() {
              _showPromoField = true;
            });
          },
          icon: const GlyphIcon(AppGlyphs.star, size: 16),
          label: const Text('Есть промокод или скидка?'),
        ),
      ),
    );
  }

  Widget _buildAppliedPromo(
    BuildContext context,
    Map<String, dynamic> appliedPromo,
  ) {
    final colorScheme = context.colorScheme;
    final description = appliedPromo['description']?.toString() ?? '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: colorScheme.primary.withValues(alpha: 0.1),
          shape: AppShape.lg.copyWith(
            side: BorderSide(
              color: colorScheme.primary.withValues(alpha: 0.35),
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              GlyphIcon(AppGlyphs.star, color: colorScheme.primary, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "Скидка ${appliedPromo['discount_value']}% (${appliedPromo['code']})",
                      style: AppTextStyle.footnote
                          .of(context, emphasized: true)
                          .copyWith(color: colorScheme.primary),
                    ),
                    if (description.isNotEmpty)
                      Text(
                        description,
                        style: AppTextStyle.caption2
                            .of(context)
                            .copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                  ],
                ),
              ),
              IconButton(
                icon: const GlyphIcon(AppGlyphs.close, size: 18),
                tooltip: 'Удалить промокод',
                onPressed: () {
                  _updateState(() {
                    _appliedPromo = null;
                    _promoController.clear();
                    _promoError = null;
                  });
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPromoField(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: FilledInputTheme(
                  borderRadius: AppRadius.md,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: TextField(
                    controller: _promoController,
                    textCapitalization: TextCapitalization.characters,
                    decoration: InputDecoration(
                      hintText: 'ПРОМОКОД',
                      prefixIcon: GlyphIcon(
                        AppGlyphs.star,
                        size: 20,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 48,
                child: FilledButton(
                  onPressed: _isCheckingPromo ? null : _checkPromoCode,
                  child: _isCheckingPromo
                      ? SizedBox.square(
                          dimension: 18,
                          child: ActivityIndicator(
                            size: 18,
                            color: colorScheme.onPrimary,
                          ),
                        )
                      : const Text('Применить'),
                ),
              ),
            ],
          ),
          if (_promoError != null) ...[
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text(
                _promoError!,
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: colorScheme.error),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
