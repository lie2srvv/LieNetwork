import 'dart:async';

import 'package:dio/dio.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/widgets/personal_account_modal.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

part 'lie_bot_verification_dialog.dart';
part 'lie_payment_sheet_builders.dart';

class _PaymentPlan {
  final String id;
  final String title;
  final int days;
  final double price;
  final String desc;
  final String badge;

  const _PaymentPlan({
    required this.id,
    required this.title,
    required this.days,
    required this.price,
    required this.desc,
    this.badge = '',
  });
}

const List<_PaymentPlan> _kPaymentPlans = [
  _PaymentPlan(
    id: '1m',
    title: '1 месяц',
    days: 30,
    price: 100,
    desc: 'Базовый тариф на 30 дней',
  ),
  _PaymentPlan(
    id: '3m',
    title: '3 месяца',
    days: 90,
    price: 270,
    desc: 'Экономия 10% • 90 дней',
    badge: '-10%',
  ),
  _PaymentPlan(
    id: '6m',
    title: '6 месяцев',
    days: 180,
    price: 500,
    desc: 'Популярный выбор • 180 дней',
    badge: 'Хит',
  ),
  _PaymentPlan(
    id: '12m',
    title: '1 год',
    days: 365,
    price: 950,
    desc: 'Максимальная выгода • 365 дней',
    badge: 'Выгода',
  ),
];

Future<void> showLiePaymentDialog(
  BuildContext context, {
  String? initialUsername,
  Profile? currentProfile,
  bool isRenewal = false,
}) async {
  await showNestedSheet<void>(
    context,
    builder: (_) => _LiePaymentSheet(
      initialUsername: initialUsername,
      currentProfile: currentProfile,
      isRenewal: isRenewal,
    ),
  );
}

class _LiePaymentSheet extends ConsumerStatefulWidget {
  final String? initialUsername;
  final Profile? currentProfile;
  final bool isRenewal;

  const _LiePaymentSheet({
    this.initialUsername,
    this.currentProfile,
    this.isRenewal = false,
  });

  @override
  ConsumerState<_LiePaymentSheet> createState() => _LiePaymentSheetState();
}

class _LiePaymentSheetState extends ConsumerState<_LiePaymentSheet> {
  void _updateState(VoidCallback fn) {
    setState(fn);
  }

  late TextEditingController _usernameController;
  late TextEditingController _promoController;
  bool _showPromoField = false;
  bool _isCheckingPromo = false;
  Map<String, dynamic>? _appliedPromo;
  String? _promoError;
  String _selectedPlanId = '1m';
  bool _isLoading = false;
  String? _activeOrderId;
  String? _activeClientSecret;
  String? _paymentUrl;
  Timer? _pollTimer;
  int _pollCount = 0;

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 8),
    ),
  );

  @override
  void initState() {
    super.initState();
    String defaultUser = widget.initialUsername ?? '';
    if (defaultUser.isEmpty && widget.currentProfile != null) {
      defaultUser = widget.currentProfile!.label;
    }
    _usernameController = TextEditingController(text: defaultUser);
    _promoController = TextEditingController();
    unawaited(_checkExistingPendingPayment());
    if (widget.isRenewal && defaultUser.isNotEmpty) {
      unawaited(_resolveTelegramAccount(defaultUser));
    }
  }

  Future<void> _resolveTelegramAccount(String rawIdentifier) async {
    final cleanId = rawIdentifier.trim().replaceAll('@', '');
    if (cleanId.isEmpty) return;
    try {
      final isNumeric = RegExp(r'^\d+$').hasMatch(cleanId);
      final resp = await _dio.post(
        'https://pay.lie2srvv.com/api/check-user',
        data: {'user_id': isNumeric ? cleanId : '', 'username': cleanId},
      );
      if (resp.statusCode == 200 && resp.data is Map && mounted) {
        final data = Map<String, dynamic>.from(resp.data as Map);
        final linked = data['linked_tg_username']?.toString().trim();
        final display = data['display_username']?.toString().trim();
        if (linked != null && linked.isNotEmpty) {
          setState(() {
            _usernameController.text = linked;
          });
        } else if (display != null &&
            display.isNotEmpty &&
            !display.startsWith('id_')) {
          setState(() {
            _usernameController.text = display;
          });
        }
      }
    } catch (_) {
      // Игнорируем ошибки фонового автоопределения, сохраняя исходный ник подписки
    }
  }

  Future<void> _checkExistingPendingPayment() async {
    final pending = await preferences.getPendingPayment();
    if (pending == null || !mounted) return;
    final orderId = pending['order_id']?.toString() ?? '';
    final clientSecret = pending['client_secret']?.toString() ?? '';
    final savedUser = pending['username']?.toString() ?? '';
    final createdAt = pending['created_at'] as int? ?? 0;
    final diffMs = DateTime.now().millisecondsSinceEpoch - createdAt;

    if (orderId.isNotEmpty && diffMs < 48 * 3600 * 1000) {
      setState(() {
        _activeOrderId = orderId;
        _activeClientSecret = clientSecret;
        if (savedUser.isNotEmpty && _usernameController.text.isEmpty) {
          _usernameController.text = savedUser;
        }
      });
      _startPolling(orderId, clientSecret);
    } else {
      await preferences.clearPendingPayment();
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _usernameController.dispose();
    _promoController.dispose();
    super.dispose();
  }

  Future<void> _checkPromoCode() async {
    final code = _promoController.text.trim();
    if (code.isEmpty) return;

    setState(() {
      _isCheckingPromo = true;
      _promoError = null;
    });

    final rawUser = _usernameController.text.trim().replaceAll('@', '');

    try {
      final response = await _dio.post(
        'https://pay.lie2srvv.com/api/check-promo',
        data: {'code': code, 'plan_id': _selectedPlanId, 'username': rawUser},
      );
      if (!mounted) return;

      if (response.statusCode == 200 && response.data is Map) {
        final data = Map<String, dynamic>.from(response.data as Map);
        if (data['ok'] == true) {
          setState(() {
            _appliedPromo = data;
            _promoError = null;
            _isCheckingPromo = false;
          });
          return;
        } else {
          setState(() {
            _appliedPromo = null;
            _promoError = data['error']?.toString() ?? 'Неверный промокод';
            _isCheckingPromo = false;
          });
          return;
        }
      }
      throw Exception('Неверный ответ сервера');
    } on DioException catch (e) {
      if (!mounted) return;
      String msg = 'Промокод не найден или недействителен';
      if (e.response?.data is Map) {
        final err = (e.response!.data as Map)['error'];
        if (err != null && err.toString().trim().isNotEmpty) {
          msg = err.toString();
        }
      }
      setState(() {
        _appliedPromo = null;
        _promoError = msg;
        _isCheckingPromo = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _appliedPromo = null;
        _promoError = 'Промокод не найден или недействителен';
        _isCheckingPromo = false;
      });
    }
  }

  Future<void> _launchPayment(String payUrl) async {
    try {
      final uri = Uri.parse(payUrl);
      if (system.isAndroid) {
        await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
      } else {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      commonPrint.log('Error launching payment url: $e');
    }
  }

  Future<void> _createOrderAndPay() async {
    final rawUser = _usernameController.text.trim().replaceAll('@', '');
    if (rawUser.isEmpty) {
      dialogs.showBanner(
        'Укажите ваш никнейм в Telegram',
        level: BannerLevel.warning,
      );
      return;
    }

    setState(() {
      _isLoading = true;
    });

    // Проверяем регистрацию пользователя в Telegram-боте
    bool isKnown = false;
    try {
      final isNumeric = RegExp(r'^\d+$').hasMatch(rawUser);
      final checkResp = await _dio.post(
        'https://pay.lie2srvv.com/api/check-user',
        data: {
          'user_id': isNumeric ? rawUser : '',
          'username': isNumeric ? '' : rawUser,
        },
      );
      if (checkResp.statusCode == 200 && checkResp.data is Map) {
        final data = Map<String, dynamic>.from(checkResp.data as Map);
        isKnown = data['known'] == true;
      }
    } catch (_) {
      // При сбое сети или таймауте не блокируем пользователя жестко
      isKnown = true;
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }

    if (!isKnown && mounted) {
      final refCode =
          _appliedPromo != null && _appliedPromo!['referrer_id'] != null
          ? _appliedPromo!['code']?.toString()
          : null;
      final verified = await showFloatingDialog<bool>(
        context: context,
        dismissible: false,
        child: _LieBotVerificationDialog(
          username: rawUser,
          referrerCode: refCode,
        ),
      );
      if (verified != true) {
        return;
      }
    }

    if (!mounted) return;
    setState(() {
      _isLoading = true;
    });

    try {
      final response = await _dio.post(
        'https://pay.lie2srvv.com/api/create-order',
        data: {
          'plan_id': _selectedPlanId,
          'username': rawUser,
          'method': 'AC',
          if (_appliedPromo != null) 'promo_code': _appliedPromo!['code'],
          if (_appliedPromo != null && _appliedPromo!['referrer_id'] != null)
            'referrer': _appliedPromo!['referrer_id'].toString(),
        },
      );

      if (response.statusCode == 200 && response.data is Map) {
        final data = response.data as Map;
        final orderId = data['order_id']?.toString() ?? '';
        final clientSecret = data['client_secret']?.toString() ?? '';
        final payUrl = data['payment_url']?.toString() ?? '';

        if (orderId.isNotEmpty && payUrl.isNotEmpty) {
          await preferences.savePendingPayment(
            orderId: orderId,
            clientSecret: clientSecret,
            username: rawUser,
            isRenewal: widget.isRenewal,
          );
          if (!mounted) return;

          setState(() {
            _activeOrderId = orderId;
            _activeClientSecret = clientSecret;
            _paymentUrl = payUrl;
            _isLoading = false;
          });

          // Open directly via In-App Browser (Android) or external browser (Desktop)
          await _launchPayment(payUrl);

          // Start polling order status
          _startPolling(orderId, clientSecret);
          return;
        }
      }
      throw Exception('Не удалось создать заказ на сервере');
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
        dialogs.showBanner(
          'Ошибка создания платежа: $e',
          level: BannerLevel.error,
        );
      }
    }
  }

  void _startPolling([String? orderId, String? clientSecret]) {
    final targetOrderId = orderId ?? _activeOrderId;
    final targetSecret = clientSecret ?? _activeClientSecret ?? '';
    if (targetOrderId == null) return;
    _pollTimer?.cancel();
    _pollCount = 0;

    _pollTimer = Timer.periodic(const Duration(seconds: 2), (timer) async {
      _pollCount++;
      if (_pollCount > 180) {
        // 6 minutes max
        timer.cancel();
        return;
      }

      try {
        final resp = await _dio.get(
          'https://pay.lie2srvv.com/api/check-order',
          queryParameters: {
            'order_id': targetOrderId,
            if (targetSecret.isNotEmpty) 'client_secret': targetSecret,
          },
        );

        if (resp.statusCode == 200 && resp.data is Map) {
          final data = resp.data as Map;
          final status = data['status']?.toString();
          final subUrl = data['subscription_url']?.toString() ?? '';

          if (status == 'paid') {
            timer.cancel();
            if (mounted) {
              await _handlePaymentSuccess(subUrl);
            }
          }
        }
      } catch (_) {
        // Polling errors are ignored
      }
    });
  }

  Future<void> _handlePaymentSuccess(String subUrl) async {
    if (!mounted) return;

    await preferences.clearPendingPayment();
    if (!mounted) return;

    dialogs.showBanner(
      'Оплата успешно подтверждена! Активируем подписку...',
      level: BannerLevel.info,
    );

    if (widget.isRenewal && widget.currentProfile != null) {
      await updateLieNetProfile(ref, widget.currentProfile!);
    } else if (subUrl.isNotEmpty) {
      await activateLieNetSubscriptionUrl(ref, subUrl, replaceOld: true);
    } else if (widget.currentProfile != null) {
      await updateLieNetProfile(ref, widget.currentProfile!);
    }

    if (mounted) {
      context.safeNestedPop();
    }
    dialogs.showBanner(
      'Подписка LieSub успешно активирована!',
      level: BannerLevel.success,
    );
  }

  Future<void> _cancelPendingPayment() async {
    _pollTimer?.cancel();
    await preferences.clearPendingPayment();
    if (!mounted) return;
    setState(() {
      _activeOrderId = null;
      _activeClientSecret = null;
      _paymentUrl = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final selectedPlan = _kPaymentPlans.firstWhere(
      (p) => p.id == _selectedPlanId,
    );
    return Scaffold(
      title: widget.isRenewal ? 'Продление подписки' : 'Оплата подписки LieSub',
      body: ListView(
        shrinkWrap: true,
        padding: context.listInsets.page(
          top: context.contentTopPadding,
          bottom: 24 + context.bottomInset,
        ),
        children: [
          _buildHeader(context),
          const SizedBox(height: 20),
          if (_activeOrderId != null)
            _buildPending(context)
          else ...[
            Text(
              'Юзернейм в Telegram',
              style: AppTextStyle.footnote
                  .of(context, emphasized: true)
                  .copyWith(color: colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            FilledInputTheme(
              borderRadius: AppRadius.lg,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 14,
              ),
              child: TextField(
                controller: _usernameController,
                autocorrect: false,
                decoration: InputDecoration(
                  hintText: 'например, lie2srvv',
                  prefixIcon: GlyphIcon(
                    AppGlyphs.account,
                    size: 20,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Выберите тариф',
              style: AppTextStyle.footnote
                  .of(context, emphasized: true)
                  .copyWith(color: colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            ..._kPaymentPlans.map((plan) => _buildPlanCard(context, plan)),
            const SizedBox(height: 6),
            _buildPromoSection(context),
            FilledButton.icon(
              onPressed: _isLoading ? null : _createOrderAndPay,
              icon: _isLoading
                  ? SizedBox.square(
                      dimension: 18,
                      child: ActivityIndicator(
                        size: 18,
                        color: colorScheme.onPrimary,
                      ),
                    )
                  : const GlyphIcon(AppGlyphs.bolt, fill: 1),
              label: Text(
                _isLoading
                    ? 'Формируем заказ...'
                    : _appliedPromo != null
                    ? 'Оплатить ${_appliedPromo!['final_price']} ₽ (-${_appliedPromo!['discount_amount']} ₽)'
                    : 'Перейти к оплате ${selectedPlan.price.toStringAsFixed(0)} ₽',
              ),
            ),
          ],
        ],
      ),
    );
  }
}
