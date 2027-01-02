// docs/plans/leaving-the-service.md: the farewell and what a deletion ends of PRO.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/purchase_copy.dart';
import 'package:icanbefitter/core/constants/subscription_plans.dart';
import 'package:icanbefitter/core/services/rank_ladder_data.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/services/leaving_words.dart';

void main() {
  final now = DateTime.utc(2027, 1, 1, 6);

  group('leavingFactsOf', () {
    test('reads what is stored', () {
      expect(
          leavingFactsOf({
            'current_rank_code': 'PO',
            'onboarding_completed_at': '2026-09-20T06:00:00Z',
          }, {
            'total_workouts_done': 64
          }, now),
          (rankName: 'Petty Officer', workouts: 64, weeks: 14));
    });

    test('nothing stored is not known: no first rank, no zero', () {
      expect(leavingFactsOf(null, null, now), kNoLeavingFacts);
      expect(leavingFactsOf({}, {}, now), kNoLeavingFacts);
      expect(
          leavingFactsOf({'current_rank_code': 'XX', 'onboarding_completed_at': 'x'},
              {'total_workouts_done': 'many'}, now),
          kNoLeavingFacts);
    });

    test('a stored zero is a zero', () {
      expect(leavingFactsOf({}, {'total_workouts_done': 0}, now).workouts, 0);
    });
  });

  group('leavingWords', () {
    LeavingFacts facts(String? rank, int? workouts) =>
        (rankName: rank, workouts: workouts, weeks: null);

    test('every rank is addressed by its own name', () {
      for (final e in kRankLadder) {
        expect(leavingWords(facts(e.displayName, 64), bodyTalk: true).title,
            '${e.displayName}, happy with the physique you built?');
      }
    });

    test('no body talk: the plain question', () {
      final words = leavingWords(facts('Petty Officer', 64), bodyTalk: false);
      expect(words.title, 'Petty Officer, leaving the service?');
      expect(words.body, startsWith('You leave with honour. '));
    });

    test('nobody is asked about a physique before their workouts are known', () {
      for (final bodyTalk in [true, false]) {
        expect(leavingWords(facts(null, null), bodyTalk: bodyTalk).title,
            'Leaving the service?');
      }
    });

    test('no workout yet', () {
      final words = leavingWords(facts('Seaman 2nd Class', 0), bodyTalk: true);
      expect(words.title, 'Seaman 2nd Class, leaving already?');
      expect(words.body, startsWith('No hard feelings. '));
    });

    test('the way back is always named', () {
      for (final w in [null, 0, 64]) {
        expect(
            leavingWords(facts(null, w), bodyTalk: true).body,
            endsWith('If you only need a break, sign out instead. '
                'Your record comes back when you sign in again.'));
      }
    });
  });

  group('proLossWords', () {
    // 20:00 UTC is the next day in India.
    final until = DateTime.utc(2027, 9, 13, 20);
    SubscriptionInfoData pro(String plan, {String? store, DateTime? date}) =>
        SubscriptionInfoData(
            isPro: true, plan: plan, store: store, expiresAt: date);
    const said = proLossWords;

    test('given, not bought: the end alone', () {
      expect(said(pro('dev_grant', date: until)),
          (title: 'Your PRO ends today', body: 'It would run until 14 Sep 2027.'));
    });

    test('bought', () {
      for (final plan in ['yearly', 'monthly']) {
        expect(said(pro(plan, date: until)), (
          title: 'Your PRO ends today',
          body: 'It would run until 14 Sep 2027. It does not renew, and deleting '
              'does not refund it. To ask for a refund, write to support first.'
        ));
      }
    });

    test('Google Play: we stop the renewal, and nothing is paid back', () {
      expect(
          said(pro('yearly', store: 'play', date: until))!.body,
          'It would run until 14 Sep 2027. We stop the Google Play renewal '
          "before we delete your account, so you won't be charged again. If we "
          "can't stop it, we ask you first. This does not refund past payments.");
    });

    test('free referral days: no word of a payment', () {
      expect(said(pro(kReferralTrialPlan, date: until)), (
        title: 'Your free PRO days end today',
        body: 'They would run until 14 Sep 2027.'
      ));
    });

    test('bought during the free days, not confirmed yet', () {
      expect(
          said(SubscriptionInfoData(
                  isPro: true,
                  plan: kReferralTrialPlan,
                  isVerifying: true,
                  expiresAt: until))!
              .body,
          'They would run until 14 Sep 2027. Your payment is still being '
          'confirmed. Write to support before you delete.');
    });

    test('without a date the sentence with it is left out', () {
      expect(said(pro('yearly'))!.body, startsWith('It does not renew'));
      expect(said(pro('yearly', store: 'play'))!.body,
          PurchaseCopy.deleteStopsPlay);
      expect(said(pro(kReferralTrialPlan))!.body, '');
    });

    test('the date shown is the store\'s own', () {
      final row = SubscriptionInfoData(
          isPro: true,
          plan: 'yearly',
          expiresAt: until,
          displayExpiresAt: DateTime.utc(2027, 9, 1, 6));
      expect(said(row)!.body, startsWith('It would run until 1 Sep 2027.'));
    });

    test('a payment not confirmed yet; PRO wins over it', () {
      expect(said(const SubscriptionInfoData(isVerifying: true))!.body,
          contains('Write to support before you delete.'));
      expect(
          said(const SubscriptionInfoData(
                  isPro: true, plan: 'yearly', isVerifying: true))!
              .title,
          'Your PRO ends today');
    });

    test('free: nothing; and no text says paid', () {
      expect(said(const SubscriptionInfoData()), isNull);
      for (final i in [pro('yearly'), pro(kReferralTrialPlan), pro('x', store: 'play')]) {
        final words = said(i)!;
        expect('${words.title} ${words.body}'.toLowerCase(),
            isNot(contains('paid')));
      }
    });
  });
}
