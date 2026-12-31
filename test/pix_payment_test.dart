import 'package:flutter_test/flutter_test.dart';
import 'package:zoom/web/web_entitlement_controller.dart';

void main() {
  group('PixPayment.fromJson', () {
    test('aceita payment_id em formato Orders API (ORD... texto)', () {
      final pix = PixPayment.fromJson(<String, dynamic>{
        'pix_copia_e_cola': '00020126pix',
        'qr_code_base64': 'aGVsbG8=',
        'payment_id': 'ORDTST01MB5DBME9Y9G24TFJ458YZWJK',
        'expires_at': '2027-01-01T00:00:00Z',
      });

      expect(pix.paymentId, 'ORDTST01MB5DBME9Y9G24TFJ458YZWJK');
      expect(pix.copiaECola, '00020126pix');
      expect(pix.qrCodeBase64, 'aGVsbG8=');
      expect(pix.expiresAt, '2027-01-01T00:00:00Z');
    });

    test('mantém compatibilidade com payment_id numérico legado', () {
      final pix = PixPayment.fromJson(<String, dynamic>{
        'payment_id': 197203861471,
      });

      expect(pix.paymentId, '197203861471');
    });

    test('tolera campos ausentes sem lançar exceção', () {
      final pix = PixPayment.fromJson(<String, dynamic>{});

      expect(pix.paymentId, '');
      expect(pix.copiaECola, '');
      expect(pix.qrCodeBase64, '');
      expect(pix.expiresAt, isNull);
    });
  });
}
