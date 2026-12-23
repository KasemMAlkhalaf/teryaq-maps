import 'package:flutter_test/flutter_test.dart';
import 'package:teryaq_app/features/taxi/models/ride.dart';

Map<String, dynamic> _ride(Map<String, dynamic>? payment) => {
  'id': 1,
  'status': 'completed',
  'pickup': {'lat': 33.5, 'lng': 36.3, 'label': 'أ'},
  'dropoff': {'lat': 33.51, 'lng': 36.31, 'label': 'ب'},
  'distance_m': 3000,
  'duration_s': 600,
  'fare': 140,
  'payment': ?payment,
};

void main() {
  test('a wallet ride waiting for payment carries the Teryaq Bank link', () {
    final ride = Ride.fromJson(
      _ride({
        'method': 'teryaq_pay',
        'status': 'pending',
        'label': 'بانتظار الدفع من ترياق بنك',
        'link': 'teryaqpay://pay/pi_1',
      }),
    );
    expect(ride.payment.byWallet, isTrue);
    expect(ride.payment.link, 'teryaqpay://pay/pi_1');
  });

  test('older servers without payment info mean cash', () {
    final ride = Ride.fromJson(_ride(null));
    expect(ride.payment.byWallet, isFalse);
    expect(ride.payment.status, 'cash');
  });

  test('the quote offers wallet payment only when the server says so', () {
    final q = TripQuote.fromJson({
      'distance_m': 3000,
      'duration_s': 600,
      'fare': 140,
      'payment_methods': ['cash', 'teryaq_pay'],
    });
    expect(q.paymentMethods, contains('teryaq_pay'));
    expect(
      TripQuote.fromJson({'distance_m': 1, 'duration_s': 1, 'fare': 1})
          .paymentMethods,
      ['cash'],
    );
  });
}
