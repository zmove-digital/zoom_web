import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

/// Réplica fiel em Dart da função `verifyMercadoPagoSignature` de
/// `supabase/functions/mercadopago-webhook/index.ts`.
///
/// Regras espelhadas do webhook (Orders API e legado):
/// - `id` vem SOMENTE de `data.id` da query string (nunca de `body.data.id`);
/// - quando presente, `id` entra no manifesto em minúsculas (`ORDTST...` -> `ordtst...`);
/// - `request-id` entra apenas se o header `x-request-id` não for nulo/vazio;
/// - `ts` entra sempre; manifesto termina com `;`;
/// - chave HMAC usa `secret.trim()`; comparação timing-safe do hex `v1`.
Future<bool> verifyMercadoPagoSignature({
  required String signatureHeader,
  required String? requestIdHeader,
  required String? dataIdQuery,
  required String secret,
}) async {
  try {
    var ts = '';
    var v1 = '';
    for (final part in signatureHeader.split(',')) {
      final eq = part.indexOf('=');
      if (eq < 0) continue;
      final key = part.substring(0, eq).trim();
      final value = part.substring(eq + 1).trim();
      if (key == 'ts') ts = value;
      if (key == 'v1') v1 = value;
    }

    if (ts.isEmpty || v1.isEmpty) return false;

    final cleanRequestId = (requestIdHeader ?? '').trim();
    final cleanDataId = (dataIdQuery ?? '').trim();

    final manifestParts = <String>[];
    if (cleanDataId.isNotEmpty) {
      manifestParts.add('id:${cleanDataId.toLowerCase()}');
    }
    if (cleanRequestId.isNotEmpty) {
      manifestParts.add('request-id:$cleanRequestId');
    }
    manifestParts.add('ts:$ts');
    final manifest = '${manifestParts.join(';')};';

    final digest = Hmac(sha256, utf8.encode(secret.trim()))
        .convert(utf8.encode(manifest))
        .toString();
    return _timingSafeEqual(v1, digest);
  } catch (_) {
    return false;
  }
}

bool _timingSafeEqual(String a, String b) {
  if (a.length != b.length) return false;
  var result = 0;
  for (var i = 0; i < a.length; i++) {
    result |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return result == 0;
}

String signManifest({
  required String? dataId,
  required String? requestId,
  required String ts,
  required String secret,
}) {
  final parts = <String>[];
  final cleanDataId = (dataId ?? '').trim();
  final cleanRequestId = (requestId ?? '').trim();
  if (cleanDataId.isNotEmpty) parts.add('id:${cleanDataId.toLowerCase()}');
  if (cleanRequestId.isNotEmpty) parts.add('request-id:$cleanRequestId');
  parts.add('ts:$ts');
  final manifest = '${parts.join(';')};';
  final v1 = Hmac(sha256, utf8.encode(secret.trim()))
      .convert(utf8.encode(manifest))
      .toString();
  return 'ts=$ts,v1=$v1';
}

void main() {
  const secret = 'test_webhook_secret_12345';
  const orderId = 'ORDTST01MB5E2K70S47KPR8CCDR6Y13W';
  const requestId = 'req_abcdef123456';
  const ts = '1700000000';

  group('Mercado Pago webhook HMAC (espelha mercadopago-webhook)', () {
    test('ordem ORD maiúscula valida com data.id em minúsculas', () async {
      final header = signManifest(
        dataId: orderId,
        requestId: requestId,
        ts: ts,
        secret: secret,
      );
      expect(
        await verifyMercadoPagoSignature(
          signatureHeader: header,
          requestIdHeader: requestId,
          dataIdQuery: orderId,
          secret: secret,
        ),
        isTrue,
      );
    });

    test('assinatura do manifesto antigo (sem lowercase) é rejeitada', () async {
      // Manifesto errado com id sem lowercase: não passa
      const badManifest = 'id:$orderId;request-id:$requestId;ts:$ts;';
      final badV1 = Hmac(sha256, utf8.encode(secret))
          .convert(utf8.encode(badManifest))
          .toString();
      expect(
        await verifyMercadoPagoSignature(
          signatureHeader: 'ts=$ts,v1=$badV1',
          requestIdHeader: requestId,
          dataIdQuery: orderId,
          secret: secret,
        ),
        isFalse,
      );
    });

    test('data.id só no body (sem query data.id) omite id e não aceita id assinado',
        () async {
      final signedWithId = signManifest(
        dataId: orderId,
        requestId: requestId,
        ts: ts,
        secret: secret,
      );
      expect(
        await verifyMercadoPagoSignature(
          signatureHeader: signedWithId,
          requestIdHeader: requestId,
          dataIdQuery: null, // data.id ausente na query
          secret: secret,
        ),
        isFalse,
      );

      final signedWithoutId = signManifest(
        dataId: null,
        requestId: requestId,
        ts: ts,
        secret: secret,
      );
      expect(
        await verifyMercadoPagoSignature(
          signatureHeader: signedWithoutId,
          requestIdHeader: requestId,
          dataIdQuery: null,
          secret: secret,
        ),
        isTrue,
      );
    });

    test('sem x-request-id omite request-id do manifesto', () async {
      final header = signManifest(
        dataId: orderId,
        requestId: null,
        ts: ts,
        secret: secret,
      );
      expect(
        await verifyMercadoPagoSignature(
          signatureHeader: header,
          requestIdHeader: null,
          dataIdQuery: orderId,
          secret: secret,
        ),
        isTrue,
      );
      expect(
        await verifyMercadoPagoSignature(
          signatureHeader: header,
          requestIdHeader: '   ',
          dataIdQuery: orderId,
          secret: secret,
        ),
        isTrue,
      );
    });

    test('x-request-id diferente ou secret errado são rejeitados', () async {
      final header = signManifest(
        dataId: orderId,
        requestId: requestId,
        ts: ts,
        secret: secret,
      );
      expect(
        await verifyMercadoPagoSignature(
          signatureHeader: header,
          requestIdHeader: 'outro_request_id',
          dataIdQuery: orderId,
          secret: secret,
        ),
        isFalse,
      );
      expect(
        await verifyMercadoPagoSignature(
          signatureHeader: header,
          requestIdHeader: requestId,
          dataIdQuery: orderId,
          secret: 'secret_errado',
        ),
        isFalse,
      );
    });

    test('headers incompletos ou adulterados são rejeitados', () async {
      for (final bad in <String>[
        '',
        'ts=1700000000',
        'v1=abcdef',
        'ts=1700000000,v1=curto',
      ]) {
        expect(
          await verifyMercadoPagoSignature(
            signatureHeader: bad,
            requestIdHeader: requestId,
            dataIdQuery: orderId,
            secret: secret,
          ),
          isFalse,
          reason: 'header inválido deveria falhar: $bad',
        );
      }

      final valid = signManifest(
        dataId: orderId,
        requestId: requestId,
        ts: ts,
        secret: secret,
      );
      expect(
        await verifyMercadoPagoSignature(
          signatureHeader: valid.replaceFirst(ts, '1700000001'),
          requestIdHeader: requestId,
          dataIdQuery: orderId,
          secret: secret,
        ),
        isFalse,
      );
    });
  });
}
