import 'package:flutter_test/flutter_test.dart';
import 'package:streaming_app/screens/payments/subscription_screen.dart';

void main() {
  test('an account without a subscription has the Free plan', () {
    expect(subscriptionPlanFrom(null), 'Free');
    expect(subscriptionPlanFrom(const {}), 'Free');
    expect(subscriptionPlanFrom(const {'plan': ''}), 'Free');
  });

  test('an existing subscription keeps its selected plan', () {
    expect(subscriptionPlanFrom(const {'plan': 'Premium'}), 'Premium');
  });
}
