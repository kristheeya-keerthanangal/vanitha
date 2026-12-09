import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vanithabodhini/data/app_database.dart';
import 'package:vanithabodhini/data/repositories/subscriber_repository.dart';
import 'package:vanithabodhini/data/repositories/subscription_repository.dart';
import 'package:vanithabodhini/data/subscription_status.dart';

void main() {
  late AppDatabase database;
  late SubscriberRepository repository;
  setUp(() async {
    database = AppDatabase(NativeDatabase.memory());
    repository = SubscriberRepository(database);
    await database.batch(
      (batch) => batch.insertAll(database.subscribers, [
        for (var i = 0; i < 550; i++)
          SubscribersCompanion.insert(
            name: 'Reader ${i.toString().padLeft(3, '0')}',
          ),
      ]),
    );
  });
  tearDown(() => database.close());

  test('pages through 550 rows without omissions or duplicates', () async {
    final ids = <int>{};
    for (var offset = 0; offset < 550; offset += 25) {
      final page = await repository.getSubscribersPage(offset: offset);
      expect(page.total, 550);
      expect(page.rows.length, 25);
      ids.addAll(page.rows.map((row) => row.id));
    }
    expect(ids.length, 550);
    final last = await repository.getSubscribersPage(offset: 540, limit: 10);
    expect(last.rows.length, 10);
    final partial = await repository.getSubscribersPage(offset: 525, limit: 50);
    expect(partial.rows.length, 25);
    expect((await repository.getSubscribersPage(offset: 550)).rows, isEmpty);
  });

  test(
    'search is literal, excludes archived rows and matches contacts',
    () async {
      final literal = await repository.createSubscriber(
        name: '100%_Special',
        email: 'unique@example.com',
        phone: '555-0199',
      );
      expect(
        (await repository.getSubscribersPage(search: '%_')).rows.single.id,
        literal.id,
      );
      expect(
        (await repository.getSubscribersPage(search: ' UNIQUE@ ')).total,
        1,
      );
      expect(
        (await repository.getSubscribersPage(search: '555-0199')).total,
        1,
      );
      await repository.archiveSubscriber(literal.id);
      expect((await repository.getSubscribersPage(search: '%_')).total, 0);
    },
  );

  test('search matches an exact pincode only', () async {
    final exact = await repository.createSubscriber(
      name: 'Pincode Reader',
      postalCode: '560001',
    );
    final neighbour = await repository.createSubscriber(
      name: 'Neighbour Reader',
      postalCode: '560002',
    );
    final leadingZero = await repository.createSubscriber(
      name: 'Leading Zero Reader',
      postalCode: '060001',
    );

    expect(
      (await repository.getSubscribersPage(search: '560001')).rows.single.id,
      exact.id,
    );
    expect(
      (await repository.getSubscribersPage(search: ' 560001 ')).rows.single.id,
      exact.id,
    );
    expect((await repository.getSubscribersPage(search: '5600')).total, 0);
    expect(
      (await repository.getSubscribersPage(search: '560002')).rows.single.id,
      neighbour.id,
    );
    expect(
      (await repository.getSubscribersPage(search: '060001')).rows.single.id,
      leadingZero.id,
    );

    await repository.archiveSubscriber(exact.id);
    expect((await repository.getSubscribersPage(search: '560001')).total, 0);
  });

  test('search matches subscriber number with or without prefix', () async {
    final target = await repository.createSubscriber(
      name: 'Number Target',
      phone: '999-0001',
    );
    await repository.createSubscriber(name: 'Other Reader');

    expect(
      (await repository.getSubscribersPage(search: target.displayNumber))
          .rows
          .single
          .id,
      target.id,
    );
    expect(
      (await repository.getSubscribersPage(
        search: ' ${target.displayNumber.toLowerCase()} ',
      )).rows.single.id,
      target.id,
    );
    expect(
      (await repository.getSubscribersPage(search: 'SUB-${target.id}'))
          .rows
          .single
          .id,
      target.id,
    );
    expect(
      (await repository.getSubscribersPage(
        search: target.id.toString().padLeft(6, '0'),
      )).rows.single.id,
      target.id,
    );
    expect(
      (await repository.getSubscribersPage(search: '${target.id}'))
          .rows
          .single
          .id,
      target.id,
    );

    expect((await repository.getSubscribersPage(search: 'SUB-')).total, 0);
    expect((await repository.getSubscribersPage(search: 'SUB-0')).total, 0);
    expect((await repository.getSubscribersPage(search: '000000')).total, 0);
    expect((await repository.getSubscribersPage(search: '-${target.id}')).total, 0);
    expect(
      (await repository.getSubscribersPage(search: 'SUB-00005')).rows.single.id,
      5,
    );

    await repository.archiveSubscriber(target.id);
    expect(
      (await repository.getSubscribersPage(search: target.displayNumber)).total,
      0,
    );
  });

  test(
    'classifies subscriber status by maximum expiry and filters it consistently',
    () async {
      final subscriptions = SubscriptionRepository(database);
      final today = DateTime.now();
      ({int year, int month}) addMonths(int year, int month, int delta) {
        final total = year * 12 + (month - 1) + delta;
        return (year: total ~/ 12, month: (total % 12) + 1);
      }

      String formatYearMonth(int year, int month) =>
          '$year-${month.toString().padLeft(2, '0')}';

      final futureStart = addMonths(today.year, today.month, 2);
      final futureExpiry = addMonths(futureStart.year, futureStart.month, 11);
      final expiresThisMonthStart = addMonths(today.year, today.month, -11);
      final expiredStart = addMonths(today.year, today.month, -36);
      final activeAndFutureStart = addMonths(today.year, today.month, -1);

      final futureSubscriber = await repository.createSubscriber(
        name: 'Status Reader Future',
      );
      final expiresTodaySubscriber = await repository.createSubscriber(
        name: 'Status Reader Expires Today',
      );
      final expiredSubscriber = await repository.createSubscriber(
        name: 'Status Reader Expired',
      );
      final noSubscription = await repository.createSubscriber(
        name: 'Status Reader None',
      );
      final mixedSubscriber = await repository.createSubscriber(
        name: 'Status Reader Mixed',
      );
      final activeAndFutureSubscriber = await repository.createSubscriber(
        name: 'Status Reader Active and Future',
      );
      final archivedSubscriptionSubscriber = await repository.createSubscriber(
        name: 'Status Reader Archived',
      );

      Future<int> addAnnualSubscription(
        int subscriberId,
        int startYear,
        int startMonth,
      ) {
        return subscriptions
            .createSubscription(
              subscriberId: subscriberId,
              edition: 'online',
              planType: 'annual',
              durationYears: 1,
              startYear: startYear,
              startMonth: startMonth,
            )
            .then((subscription) => subscription.id);
      }

      await addAnnualSubscription(
        futureSubscriber.id,
        futureStart.year,
        futureStart.month,
      );
      // Expiry is inclusive: a subscription ending this month remains active.
      await addAnnualSubscription(
        expiresTodaySubscriber.id,
        expiresThisMonthStart.year,
        expiresThisMonthStart.month,
      );
      await addAnnualSubscription(
        expiredSubscriber.id,
        expiredStart.year,
        expiredStart.month,
      );
      await addAnnualSubscription(
        mixedSubscriber.id,
        expiredStart.year,
        expiredStart.month,
      );
      await addAnnualSubscription(
        mixedSubscriber.id,
        futureStart.year,
        futureStart.month,
      );
      await addAnnualSubscription(
        activeAndFutureSubscriber.id,
        activeAndFutureStart.year,
        activeAndFutureStart.month,
      );
      await addAnnualSubscription(
        activeAndFutureSubscriber.id,
        futureStart.year,
        futureStart.month,
      );
      final archivedSubscriptionId = await addAnnualSubscription(
        archivedSubscriptionSubscriber.id,
        expiredStart.year,
        expiredStart.month,
      );
      await subscriptions.archiveSubscription(archivedSubscriptionId);

      final all = await repository.getSubscribersPage(search: 'Status Reader');
      final active = await repository.getSubscribersPage(
        search: 'Status Reader',
        filterBy: SubscriberFilter.active,
      );
      final expired = await repository.getSubscribersPage(
        search: 'Status Reader',
        filterBy: SubscriberFilter.expired,
      );

      expect(all.total, 7);
      expect(active.rows.map((subscriber) => subscriber.id).toSet(), {
        expiresTodaySubscriber.id,
        activeAndFutureSubscriber.id,
        futureSubscriber.id,
        mixedSubscriber.id,
      });
      expect(active.total, 4);
      expect(expired.rows.map((subscriber) => subscriber.id).toSet(), {
        expiredSubscriber.id,
      });
      expect(expired.total, 1);
      expect(expired.rows, isNot(contains(noSubscription)));
      expect(expired.rows, isNot(contains(archivedSubscriptionSubscriber)));
      expect(active.rows, isNot(contains(noSubscription)));
      expect(active.rows, isNot(contains(archivedSubscriptionSubscriber)));
      expect(
        all.rows.map((subscriber) => subscriber.id),
        containsAll([noSubscription.id, archivedSubscriptionSubscriber.id]),
      );
      expect(
        all.statuses[futureSubscriber.id]?.status,
        SubscriptionStatus.active,
      );
      expect(all.statuses[futureSubscriber.id]?.expiryDate, isNotNull);
      expect(
        all.statuses[expiresTodaySubscriber.id]?.status,
        SubscriptionStatus.active,
      );
      expect(
        all.statuses[mixedSubscriber.id]?.status,
        SubscriptionStatus.active,
      );
      expect(
        all.statuses[activeAndFutureSubscriber.id]?.status,
        SubscriptionStatus.active,
      );
      expect(
        all.statuses[mixedSubscriber.id]?.expiryDate,
        formatYearMonth(futureExpiry.year, futureExpiry.month),
      );
      expect(
        all.statuses[expiredSubscriber.id]?.status,
        SubscriptionStatus.expired,
      );
      expect(
        all.statuses[noSubscription.id]?.status,
        SubscriptionStatus.notSubscribed,
      );
      expect(
        all.statuses[archivedSubscriptionSubscriber.id]?.status,
        SubscriptionStatus.notSubscribed,
      );
    },
  );

  test(
    'filters by latest active subscription plan type and excludes expired or archived plans',
    () async {
      final subscriptions = SubscriptionRepository(database);
      final today = DateTime.now();

      final annual = await repository.createSubscriber(
        name: 'Plan Reader Annual',
        isForeign: false,
      );
      final multiYear = await repository.createSubscriber(
        name: 'Plan Reader Multi',
        isForeign: true,
      );
      final lifetime = await repository.createSubscriber(
        name: 'Plan Reader Lifetime',
        isForeign: false,
      );
      final upgradedToLifetime = await repository.createSubscriber(
        name: 'Plan Reader Upgraded',
      );
      final expiredAnnual = await repository.createSubscriber(
        name: 'Plan Reader Expired',
      );
      final archivedLifetime = await repository.createSubscriber(
        name: 'Plan Reader Archived',
      );
      final noPlan = await repository.createSubscriber(
        name: 'Plan Reader None',
      );

      // Active annual (starts this month, expires in 1 year)
      await subscriptions.createSubscription(
        subscriberId: annual.id,
        edition: 'online',
        planType: 'annual',
        durationYears: 1,
        startYear: today.year,
        startMonth: today.month,
      );

      // Active multi-year (foreign)
      await subscriptions.createSubscription(
        subscriberId: multiYear.id,
        edition: 'offline',
        planType: 'multi_year',
        durationYears: 3,
        startYear: today.year,
        startMonth: today.month,
      );

      // Active lifetime
      await subscriptions.createSubscription(
        subscriberId: lifetime.id,
        edition: 'online',
        planType: 'lifetime',
        durationYears: 15,
        startYear: today.year,
        startMonth: today.month,
      );

      // Older active annual + newer active lifetime -> should classify as lifetime
      await subscriptions.createSubscription(
        subscriberId: upgradedToLifetime.id,
        edition: 'offline',
        planType: 'annual',
        durationYears: 1,
        startYear: today.year,
        startMonth: today.month,
      );
      await subscriptions.createSubscription(
        subscriberId: upgradedToLifetime.id,
        edition: 'offline',
        planType: 'lifetime',
        durationYears: 15,
        startYear: today.year + 1,
        startMonth: today.month,
      );

      // Expired annual -> must not appear in annual plan filter
      await subscriptions.createSubscription(
        subscriberId: expiredAnnual.id,
        edition: 'online',
        planType: 'annual',
        durationYears: 1,
        startYear: today.year - 3,
        startMonth: today.month,
      );

      // Active annual + archived lifetime -> archived lifetime ignored, classifies as annual
      await subscriptions.createSubscription(
        subscriberId: archivedLifetime.id,
        edition: 'online',
        planType: 'annual',
        durationYears: 1,
        startYear: today.year,
        startMonth: today.month,
      );
      final archivedSub = await subscriptions.createSubscription(
        subscriberId: archivedLifetime.id,
        edition: 'online',
        planType: 'lifetime',
        durationYears: 15,
        startYear: today.year + 1,
        startMonth: today.month,
      );
      await subscriptions.archiveSubscription(archivedSub.id);

      final allPlans = await repository.getSubscribersPage(
        search: 'Plan Reader',
        planFilter: SubscriberPlanFilter.all,
      );
      expect(allPlans.total, 7);

      final annualPage = await repository.getSubscribersPage(
        search: 'Plan Reader',
        planFilter: SubscriberPlanFilter.annual,
      );
      expect(annualPage.rows.map((s) => s.id).toSet(), {
        annual.id,
        archivedLifetime.id,
      });
      expect(annualPage.rows, isNot(contains(expiredAnnual)));
      expect(annualPage.rows, isNot(contains(noPlan)));

      final multiYearPage = await repository.getSubscribersPage(
        search: 'Plan Reader',
        planFilter: SubscriberPlanFilter.multiYear,
      );
      expect(multiYearPage.rows.map((s) => s.id).toSet(), {multiYear.id});

      final lifetimePage = await repository.getSubscribersPage(
        search: 'Plan Reader',
        planFilter: SubscriberPlanFilter.lifetime,
      );
      expect(lifetimePage.rows.map((s) => s.id).toSet(), {
        lifetime.id,
        upgradedToLifetime.id,
      });

      // Combining with origin filter
      final foreignMulti = await repository.getSubscribersPage(
        search: 'Plan Reader',
        planFilter: SubscriberPlanFilter.multiYear,
        originFilter: SubscriberOriginFilter.foreign,
      );
      expect(foreignMulti.total, 1);

      final domesticMulti = await repository.getSubscribersPage(
        search: 'Plan Reader',
        planFilter: SubscriberPlanFilter.multiYear,
        originFilter: SubscriberOriginFilter.domestic,
      );
      expect(domesticMulti.total, 0);

      // Combining expired status with active plan filter yields empty
      final expiredWithPlan = await repository.getSubscribersPage(
        search: 'Plan Reader',
        filterBy: SubscriberFilter.expired,
        planFilter: SubscriberPlanFilter.annual,
      );
      expect(expiredWithPlan.total, 0);
    },
  );

  test(
    'sorting is stable for equal names and supports descending ID',
    () async {
      final first = await repository.createSubscriber(name: 'same');
      final second = await repository.createSubscriber(name: 'SAME');
      final page = await repository.getSubscribersPage(search: 'same');
      expect(page.rows.map((row) => row.id), [first.id, second.id]);
      final descending = await repository.getSubscribersPage(
        sortBy: SubscriberSort.number,
        ascending: false,
      );
      expect(descending.rows.first.id, second.id);
    },
  );

  test('rejects invalid pagination', () {
    expect(
      () => repository.getSubscribersPage(offset: -1),
      throwsArgumentError,
    );
    expect(
      () => repository.getSubscribersPage(limit: 1000),
      throwsArgumentError,
    );
  });
}
