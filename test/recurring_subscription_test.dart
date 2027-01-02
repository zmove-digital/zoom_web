import 'package:flutter_test/flutter_test.dart';
import 'package:zoom/web/web_entitlement_controller.dart';

/// Espelho em Dart da lógica pura de renovação e deduplicação usada em
/// `supabase/functions/mercadopago-webhook/index.ts` e
/// `supabase/functions/check-entitlement/index.ts`.
String computeSubscriptionExpiresAt({
  required String? nextPaymentDateIso,
  required String? currentExpiresAtIso,
  required DateTime now,
}) {
  const graceDays = 3;
  const dayMs = 86400000;
  final int nowMs = now.toUtc().millisecondsSinceEpoch;
  final DateTime? cur = currentExpiresAtIso != null
      ? DateTime.tryParse(currentExpiresAtIso)?.toUtc()
      : null;
  final int validCur = cur?.millisecondsSinceEpoch ?? 0;
  final DateTime? next = nextPaymentDateIso != null
      ? DateTime.tryParse(nextPaymentDateIso)?.toUtc()
      : null;
  final int nextMs = next?.millisecondsSinceEpoch ?? 0;

  int candidate;
  if (nextMs > nowMs) {
    final a = nextMs + graceDays * dayMs;
    final b = nowMs + 28 * dayMs;
    candidate = [a, b, validCur].reduce((x, y) => x > y ? x : y);
  } else {
    final base = (nowMs > validCur ? nowMs : validCur);
    candidate = base + 30 * dayMs;
  }
  return DateTime.fromMillisecondsSinceEpoch(
    candidate,
    isUtc: true,
  ).toIso8601String();
}

bool shouldSyncMpSubscription({
  required String? lastSyncIso,
  required String? subscriptionExpiresAtIso,
  required bool activeStatus,
  required bool productMatches,
  required DateTime now,
}) {
  final int nowMs = now.toUtc().millisecondsSinceEpoch;
  final int? lastSync = lastSyncIso != null
      ? DateTime.tryParse(lastSyncIso)?.toUtc().millisecondsSinceEpoch
      : null;
  final int msSinceSync =
      lastSync != null ? nowMs - lastSync : 1 << 62;

  final int? expMs = subscriptionExpiresAtIso != null
      ? DateTime.tryParse(subscriptionExpiresAtIso)
          ?.toUtc()
          .millisecondsSinceEpoch
      : null;
  final bool isActive = activeStatus &&
      productMatches &&
      expMs != null &&
      expMs > nowMs;

  if (!isActive) {
    return msSinceSync >= 20000;
  }
  final bool withinRenewalWindow = expMs - nowMs <= 7 * 86400000;
  return withinRenewalWindow && msSinceSync >= 6 * 3600000;
}

void main() {
  group('WebEntitlement: hasMpSubscription e confirmação de pagamento', () {
    test('hasMpSubscription é parseado e tem default false', () {
      final withFlag = WebEntitlement.fromJson(<String, dynamic>{
        'unlocked': true,
        'isPurchased': false,
        'hasMpSubscription': true,
      });
      final withoutFlag = WebEntitlement.fromJson(<String, dynamic>{
        'unlocked': true,
        'isPurchased': false,
      });

      expect(withFlag.hasMpSubscription, isTrue);
      expect(withoutFlag.hasMpSubscription, isFalse);
    });

    test('assinatura criada (vinculada) mas ainda no trial NÃO confirma pagamento',
        () {
      final pendingSub = WebEntitlement.fromJson(<String, dynamic>{
        'unlocked': true,
        'isPurchased': false,
        'daysRemaining': 4,
        'subscriptionStatus': 'trial',
        'hasMpSubscription': true,
      });

      expect(pendingSub.hasMpSubscription, isTrue);
      expect(pendingSub.unlocked, isTrue);
      expect(isPaymentConfirmed(pendingSub), isFalse);
    });

    test('assinatura autorizada e paga (isPurchased=true) confirma pagamento', () {
      final paidSub = WebEntitlement.fromJson(<String, dynamic>{
        'unlocked': true,
        'isPurchased': true,
        'daysRemaining': 0,
        'subscriptionStatus': 'active',
        'hasMpSubscription': true,
        'purchaseToken': 'sub_987654321',
      });

      expect(isPaymentConfirmed(paidSub), isTrue);
      expect(paidSub.purchaseToken, startsWith('sub_'));
    });
  });

  group('computeSubscriptionExpiresAt (renovação sem encurtar período pago)', () {
    final DateTime now = DateTime.utc(2027, 1, 10, 12);

    test('usa next_payment_date + 3 dias de carência quando no futuro', () {
      final String exp = computeSubscriptionExpiresAt(
        nextPaymentDateIso: '2027-02-10T12:00:00Z',
        currentExpiresAtIso: null,
        now: now,
      );
      expect(exp, DateTime.utc(2027, 2, 13, 12).toIso8601String());
    });

    test('nunca encurta um vencimento atual maior', () {
      final String current = DateTime.utc(2027, 3, 5).toIso8601String();
      final String exp = computeSubscriptionExpiresAt(
        nextPaymentDateIso: '2027-02-10T12:00:00Z',
        currentExpiresAtIso: current,
        now: now,
      );
      expect(DateTime.parse(exp).isBefore(DateTime.parse(current)), isFalse);
      expect(exp, current);
    });

    test('sem next_payment_date válido estende 30 dias a partir da base', () {
      final String exp = computeSubscriptionExpiresAt(
        nextPaymentDateIso: null,
        currentExpiresAtIso: DateTime.utc(2027, 1, 20).toIso8601String(),
        now: now,
      );
      expect(exp, DateTime.utc(2027, 2, 19).toIso8601String());
    });

    test('ciclo seguinte avança a validade em ~1 mês', () {
      final String cycle1 = computeSubscriptionExpiresAt(
        nextPaymentDateIso: '2027-02-10T12:00:00Z',
        currentExpiresAtIso: null,
        now: now,
      );
      final DateTime feb10 = DateTime.utc(2027, 2, 10, 9);
      final String cycle2 = computeSubscriptionExpiresAt(
        nextPaymentDateIso: '2027-03-10T12:00:00Z',
        currentExpiresAtIso: cycle1,
        now: feb10,
      );
      expect(
        DateTime.parse(cycle2),
        DateTime.utc(2027, 3, 13, 12),
      );
    });
  });

  group('Deduplicação por payment.id da cobrança (sub_<id>)', () {
    test('mesmo payment.id gera mesma chave independente do tópico de origem',
        () {
      // Webhook subscription_authorized_payment, webhook payment e sync do
      // check-entitlement usam todos sub_${invoice.payment.id}.
      String dedupeId(Object paymentId) => 'sub_$paymentId';
      expect(dedupeId(123456), dedupeId('123456'));
      expect(dedupeId(123456), 'sub_123456');
    });

    test('cobranças de meses diferentes têm chaves distintas', () {
      String dedupeId(Object paymentId) => 'sub_$paymentId';
      expect(dedupeId(111), isNot(dedupeId(222)));
    });
  });

  group('shouldSyncMpSubscription (controle de frequência da consulta ao MP)',
      () {
    final DateTime now = DateTime.utc(2027, 1, 10, 12);

    test('aguardando primeira ativação: nunca consultou => consulta', () {
      expect(
        shouldSyncMpSubscription(
          lastSyncIso: null,
          subscriptionExpiresAtIso: null,
          activeStatus: false,
          productMatches: false,
          now: now,
        ),
        isTrue,
      );
    });

    test('aguardando primeira ativação: respeita intervalo mínimo de 20s', () {
      expect(
        shouldSyncMpSubscription(
          lastSyncIso: now
              .subtract(const Duration(seconds: 19))
              .toIso8601String(),
          subscriptionExpiresAtIso: null,
          activeStatus: false,
          productMatches: false,
          now: now,
        ),
        isFalse,
      );
      expect(
        shouldSyncMpSubscription(
          lastSyncIso: now
              .subtract(const Duration(seconds: 21))
              .toIso8601String(),
          subscriptionExpiresAtIso: null,
          activeStatus: false,
          productMatches: false,
          now: now,
        ),
        isTrue,
      );
    });

    test('assinatura ativa longe do vencimento não consulta o MP à toa', () {
      expect(
        shouldSyncMpSubscription(
          lastSyncIso: now
              .subtract(const Duration(days: 1))
              .toIso8601String(),
          subscriptionExpiresAtIso:
              now.add(const Duration(days: 20)).toIso8601String(),
          activeStatus: true,
          productMatches: true,
          now: now,
        ),
        isFalse,
      );
    });

    test('assinatura ativa perto do vencimento consulta no máximo a cada 6h', () {
      final String nearExpiry =
          now.add(const Duration(days: 3)).toIso8601String();
      expect(
        shouldSyncMpSubscription(
          lastSyncIso: now
              .subtract(const Duration(hours: 2))
              .toIso8601String(),
          subscriptionExpiresAtIso: nearExpiry,
          activeStatus: true,
          productMatches: true,
          now: now,
        ),
        isFalse,
      );
      expect(
        shouldSyncMpSubscription(
          lastSyncIso: now
              .subtract(const Duration(hours: 7))
              .toIso8601String(),
          subscriptionExpiresAtIso: nearExpiry,
          activeStatus: true,
          productMatches: true,
          now: now,
        ),
        isTrue,
      );
    });
  });
}
