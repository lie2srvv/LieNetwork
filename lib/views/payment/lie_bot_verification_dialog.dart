part of 'lie_payment_sheet.dart';

class _LieBotVerificationDialog extends StatefulWidget {
  final String username;
  final String? referrerCode;

  const _LieBotVerificationDialog({required this.username, this.referrerCode});

  @override
  State<_LieBotVerificationDialog> createState() =>
      _LieBotVerificationDialogState();
}

class _LieBotVerificationDialogState extends State<_LieBotVerificationDialog> {
  int _secondsLeft = 60;
  Timer? _countdownTimer;
  Timer? _pollTimer;
  bool _isChecking = false;
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 4),
      receiveTimeout: const Duration(seconds: 4),
    ),
  );

  @override
  void initState() {
    super.initState();
    _startTimers();
  }

  void _startTimers() {
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      if (_secondsLeft <= 1) {
        timer.cancel();
        setState(() {
          _secondsLeft = 0;
        });
      } else {
        setState(() {
          _secondsLeft--;
        });
      }
    });

    _pollTimer = Timer.periodic(const Duration(milliseconds: 1600), (_) {
      _checkStatus();
    });
  }

  Future<void> _checkStatus() async {
    if (_isChecking || !mounted) return;
    _isChecking = true;
    try {
      final clean = widget.username.trim().replaceAll('@', '');
      final isNumeric = RegExp(r'^\d+$').hasMatch(clean);
      final resp = await _dio.post(
        'https://pay.lie2srvv.com/api/check-user',
        data: {
          'user_id': isNumeric ? clean : '',
          'username': isNumeric ? '' : clean,
        },
      );
      if (resp.statusCode == 200 && resp.data is Map && mounted) {
        final data = Map<String, dynamic>.from(resp.data as Map);
        if (data['known'] == true) {
          _pollTimer?.cancel();
          _countdownTimer?.cancel();
          Navigator.of(context).pop(true);
          return;
        }
      }
    } catch (_) {
      // Игнорируем фоновые ошибки опроса
    } finally {
      if (mounted) {
        _isChecking = false;
      }
    }
  }

  Future<void> _openBot() async {
    final ref = widget.referrerCode != null && widget.referrerCode!.isNotEmpty
        ? 'ref_${widget.referrerCode}'
        : 'ref_lie2srvv';
    final url = 'https://t.me/liesubbot?start=$ref';
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _pollTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return AlertDialog(
      title: 'Подтвердите аккаунт',
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Отмена'),
        ),
        TextButton(
          onPressed: () => _checkStatus(),
          child: const Text('Проверить'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Активация в Telegram-боте',
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          _buildBotInstructions(context),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _openBot,
            icon: const GlyphIcon(AppGlyphs.send, size: 18, fill: 1),
            label: const Text('Запустить @liesubbot'),
          ),
          const SizedBox(height: 12),
          _buildWaitingBox(context),
          const SizedBox(height: 12),
          _buildInfoBox(context),
        ],
      ),
    );
  }

  Widget _buildBotInstructions(BuildContext context) {
    final colorScheme = context.colorScheme;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: context.raisedSurfaceLevel.colorOf(colorScheme),
        shape: AppShape.md,
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text.rich(
          TextSpan(
            text: 'Вы ещё ни разу не запускали нашего бота ',
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: colorScheme.onSurfaceVariant, height: 1.45),
            children: [
              TextSpan(
                text: '@liesubbot',
                style: AppTextStyle.emphasis.copyWith(
                  color: colorScheme.primary,
                ),
              ),
              const TextSpan(
                text: '.\n\nПожалуйста, перейдите в бота и нажмите ',
              ),
              const TextSpan(
                text: 'Запустить (Start)',
                style: AppTextStyle.emphasis,
              ),
              const TextSpan(
                text:
                    ', чтобы после оплаты бот мгновенно отправил вам подписку и подключил сервис.',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWaitingBox(BuildContext context) {
    final colorScheme = context.colorScheme;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: colorScheme.primary.withValues(alpha: 0.08),
        shape: AppShape.md.copyWith(
          side: BorderSide(color: colorScheme.primary.withValues(alpha: 0.25)),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 14,
              child: ActivityIndicator(size: 14, color: colorScheme.primary),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Ожидаем старт в боте...',
                style: AppTextStyle.caption1
                    .of(context, emphasized: true)
                    .copyWith(color: colorScheme.primary),
              ),
            ),
            Text(
              '$_secondsLeft сек',
              style: AppTextStyle.caption1
                  .of(context)
                  .toTabular
                  .copyWith(color: colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoBox(BuildContext context) {
    final colorScheme = context.colorScheme;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: context.raisedSurfaceLevel
            .colorOf(colorScheme)
            .withValues(alpha: 0.5),
        shape: AppShape.md,
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GlyphIcon(
              AppGlyphs.info,
              size: 16,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Если вы не можете подтвердить через Telegram, напишите на почту work@lie2srvv.com — мы подключим подписку вручную.',
                style: AppTextStyle.caption2
                    .of(context)
                    .copyWith(
                      color: colorScheme.onSurfaceVariant,
                      height: 1.35,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
