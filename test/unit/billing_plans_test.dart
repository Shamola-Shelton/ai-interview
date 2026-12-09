import 'package:ai_interview/billing/billing_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  PricePhase phase(int micros, String period) =>
      (priceMicros: micros, billingPeriod: period);

  test('a free first phase is a trial, in days', () {
    expect(trialDays([phase(0, 'P7D'), phase(6990000, 'P1M')]), 7);
    expect(trialDays([phase(0, 'P1W'), phase(6990000, 'P1M')]), 7);
    expect(trialDays([phase(0, 'P2W'), phase(6990000, 'P1M')]), 14);
    expect(trialDays([phase(0, 'P1M'), phase(59990000, 'P1Y')]), 30);
  });

  test('no trial when the first phase is paid or unreadable', () {
    expect(trialDays([phase(6990000, 'P1M')]), isNull);
    expect(trialDays([phase(990000, 'P1M'), phase(6990000, 'P1M')]), isNull);
    expect(trialDays([phase(0, 'soon')]), isNull);
    expect(trialDays(const []), isNull);
  });

  test('products map to periods, shown best value first', () {
    expect(PlanPeriod.ofProduct(yearlyProductId), PlanPeriod.yearly);
    expect(PlanPeriod.ofProduct(sprintProductId), PlanPeriod.sprint);
    expect(PlanPeriod.ofProduct(monthlyProductId), PlanPeriod.monthly);
    final order = [...PlanPeriod.values]
      ..sort((a, b) => a.rank.compareTo(b.rank));
    expect(order, [PlanPeriod.yearly, PlanPeriod.monthly, PlanPeriod.sprint]);
  });
}
