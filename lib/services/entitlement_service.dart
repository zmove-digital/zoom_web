import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/constants.dart';
import '../data/sync/data_store_port.dart';
import '../state/settings_controller.dart';
import 'purchase_gateway.dart';

/// Controle de licença/trial.
/// - Web/Supabase: sem enforcement local (acesso controlado por WebEntitlement).
/// - Mobile (legado): mantém trial local + Google Play Billing.
class EntitlementService extends ChangeNotifier {
  EntitlementService(
    this._store,
    this._settings, {
    PurchaseGateway? gateway,
    DateTime Function()? now,
    bool? enforce,
  })  : _gateway = gateway ?? PlayBillingGateway(),
        _now = now ?? DateTime.now {
    enforceBilling = enforce ?? _gateway.supported;
    _load();
  }

  factory EntitlementService.cloud(
    DataStorePort store,
    SettingsController settings,
  ) {
    return EntitlementService(
      store,
      settings,
      gateway: _NoopPurchaseGateway(),
      enforce: false,
    );
  }

  static const String productId = 'zoom_lifetime';
  static const int trialDays = 7;

  final DataStorePort _store;
  final SettingsController _settings;
  final PurchaseGateway _gateway;
  final DateTime Function() _now;

  late final bool enforceBilling;

  DateTime? _trialStartedAt;
  bool _purchased = false;
  String? _purchaseToken;
  List<ProductInfo> _products = <ProductInfo>[];
  StreamSubscription<PurchaseUpdate>? _subscription;

  bool _busy = false;
  String? _message;

  bool get busy => _busy;
  String? get message => _message;
  bool get isPurchased => _purchased;
  String? get purchaseToken => _purchaseToken;
  DateTime? get trialStartedAt => _trialStartedAt;
  DateTime? get trialEndsAt =>
      _trialStartedAt?.add(const Duration(days: trialDays));
  String get productPrice => _products.isEmpty ? '' : _products.first.price;
  String get productTitle =>
      _products.isEmpty ? 'Versão vitalícia' : _products.first.title;

  bool get _trialActive {
    final DateTime? end = trialEndsAt;
    if (end == null) return false;
    return _now().isBefore(end);
  }

  int get daysRemaining {
    final DateTime? end = trialEndsAt;
    if (end == null) return trialDays;
    final int ms = end.difference(_now()).inMilliseconds;
    if (ms <= 0) return 0;
    final int days = (ms / Duration.millisecondsPerDay).ceil();
    return days > trialDays ? trialDays : days;
  }

  bool get isUnlocked => !enforceBilling || _purchased || _trialActive;
  bool get showPaywall => enforceBilling && !_purchased && !_trialActive;

  Future<void> initialize() async {
    await _gateway.initialize();
    await _subscription?.cancel();
    _subscription = _gateway.updates.listen(_onPurchase);
    if (_settings.settings.onboardingDone && _trialStartedAt == null) {
      startTrial();
    }
  }

  void startTrial() {
    if (!enforceBilling || _trialStartedAt != null) return;
    _trialStartedAt = _now();
    unawaited(_save());
    notifyListeners();
  }

  Future<void> buy() async {
    if (_busy) return;
    _busy = true;
    _message = null;
    notifyListeners();
    try {
      if (!await _gateway.isAvailable()) {
        _message = 'Google Play não está disponível no momento.';
        return;
      }
      final List<ProductInfo> products = await _gateway.loadProducts(<String>{
        productId,
      });
      if (products.isEmpty) {
        _message = 'Produto vitalício não encontrado na Play Store.';
        return;
      }
      _products = products;
      final bool started = await _gateway.buy(products.first);
      if (!started) {
        _message = 'Não foi possível iniciar a compra.';
      }
    } catch (error) {
      _message = 'Erro ao comprar: $error';
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> restore() async {
    if (_busy) return;
    _busy = true;
    _message = null;
    notifyListeners();
    try {
      await _gateway.restore();
    } catch (error) {
      _message = 'Não foi possível restaurar a compra: $error';
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> _onPurchase(PurchaseUpdate update) async {
    if (update.pendingComplete) {
      try {
        await _gateway.complete(update);
      } catch (_) {}
    }
    if (update.productId != productId) {
      if (update.status == PurchaseState.error && update.error != null) {
        _message = update.error;
        notifyListeners();
      }
      return;
    }
    switch (update.status) {
      case PurchaseState.purchased:
      case PurchaseState.restored:
        _purchased = true;
        if (update.token.isNotEmpty) _purchaseToken = update.token;
        await _save();
        _message = 'Compra ativada! Todos os recursos foram liberados.';
        break;
      case PurchaseState.pending:
        _message = 'Pagamento pendente. Aguarde a confirmação do Google Play.';
        break;
      case PurchaseState.canceled:
        _message = 'Compra cancelada.';
        break;
      case PurchaseState.error:
        _message = update.error ?? 'Falha na compra. Tente novamente.';
        break;
    }
    notifyListeners();
  }

  void _load() {
    final Map<String, dynamic> map = _store.mapOf(DbKeys.license);
    final String? raw = map['trialStartedAt'] as String?;
    _trialStartedAt = raw == null ? null : DateTime.tryParse(raw);
    _purchased = map['purchased'] as bool? ?? false;
    _purchaseToken = map['purchaseToken'] as String?;
  }

  Future<void> _save() {
    return _store.setMap(DbKeys.license, <String, dynamic>{
      'trialStartedAt': _trialStartedAt?.toIso8601String(),
      'purchased': _purchased,
      'purchaseToken': _purchaseToken,
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _gateway.dispose();
    super.dispose();
  }
}

class _NoopPurchaseGateway implements PurchaseGateway {
  final StreamController<PurchaseUpdate> _controller =
      StreamController<PurchaseUpdate>.broadcast();

  @override
  bool get supported => false;

  @override
  Stream<PurchaseUpdate> get updates => _controller.stream;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> isAvailable() async => false;

  @override
  Future<List<ProductInfo>> loadProducts(Set<String> ids) async =>
      const <ProductInfo>[];

  @override
  Future<bool> buy(ProductInfo product) async => false;

  @override
  Future<void> restore() async {}

  @override
  Future<void> complete(PurchaseUpdate update) async {}

  @override
  void dispose() {
    _controller.close();
  }
}
