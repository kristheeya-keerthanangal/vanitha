import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vanithabodhini/data/app_database.dart';
import 'package:vanithabodhini/data/repositories/dashboard_repository.dart';
import 'package:vanithabodhini/data/repositories/subscriber_repository.dart';
import 'package:vanithabodhini/data/repositories/subscription_repository.dart';

void main() {
  late AppDatabase database;
  late SubscriberRepository subscriberRepository;
  late SubscriptionRepository subscriptionRepository;
  late DashboardRepository dashboardRepository;

  final fixedNow = DateTime(2026, 12, 9, 10, 0);

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
    subscriberRepository = SubscriberRepository(database);
    subscriptionRepository = SubscriptionRepository(database);
    dashboardRepository = DashboardRepository(
      database,
      clock: () => fixedNow,
    );
  });

  tearDown(() async {
    await database.close();
  });

  test('returns zero counts on an empty database', () async {
    final stats = await dashboardRepository.getDashboardStats();

    expect(stats.currentMonth, '2026-12');
    expect(stats.expiringWindowEndMonth, '2027-02');
    expect(stats.activeSubscribers, 0);
    expect(stats.expiredSubscribers, 0);
    expect(stats.archivedSubscriptions, 0);
    expect(stats.expiringThisMonthCount, 0);
    expect(stats.expiringSoonCount, 0);
    expect(stats.activeDomesticSubscribers, 0);
    expect(stats.activeForeignSubscribers, 0);
    expect(stats.annualPlanSubscribers, 0);
    expect(stats.multiYearPlanSubscribers, 0);
    expect(stats.lifetimePlanSubscribers, 0);
    expect(stats.newSubscribersThisMonth, 0);
    expect(stats.subscriptionsStartedThisMonth, 0);
    expect(stats.expiringSoonSubscribers, isEmpty);
  });

  test(
    'computes status, expiry windows, origin, plan mix, and monthly activity',
    () async {
      // 1. Active offline expiring THIS month (2026-12).
      final sub1 = await subscriberRepository.createSubscriber(
        name: 'Asha Menon',
        postalAddress: '12 MG Road',
        postalCode: '682001',
      );
      await subscriptionRepository.createSubscription(
        subscriberId: sub1.id,
        edition: 'offline',
        planType: 'annual',
        durationYears: 1,
        startYear: 2026,
        startMonth: 1, // expiry 2026-12
      );

      // 2. Active offline expiring in Feb 2027 (window edge).
      final sub2 = await subscriberRepository.createSubscriber(
        name: 'Bala Nair',
        postalCode: '682999',
      );
      await subscriptionRepository.createSubscription(
        subscriberId: sub2.id,
        edition: 'offline',
        planType: 'multi_year',
        durationYears: 2,
        startYear: 2025,
        startMonth: 3, // expiry 2027-02
      );

      // 3. Active foreign with offline + online, expiring outside 3-month window (Mar 2027+).
      final sub3 = await subscriberRepository.createSubscriber(
        name: 'Chitra Rao',
        postalAddress: '99 Bay St',
        postalCode: '560001',
        isForeign: true,
      );
      await subscriptionRepository.createSubscription(
        subscriberId: sub3.id,
        edition: 'offline',
        planType: 'annual',
        durationYears: 1,
        startYear: 2026,
        startMonth: 12, // expiry 2027-11
      );
      await subscriptionRepository.createSubscription(
        subscriberId: sub3.id,
        edition: 'online',
        planType: 'lifetime',
        durationYears: 15,
        startYear: 2026,
        startMonth: 12, // expiry 2041-11
      );

      // 4. Active online-only expiring in Jan 2027.
      final sub4 = await subscriberRepository.createSubscriber(
        name: 'Deepa Krishnan',
      );
      await subscriptionRepository.createSubscription(
        subscriberId: sub4.id,
        edition: 'online',
        planType: 'annual',
        durationYears: 1,
        startYear: 2026,
        startMonth: 2, // expiry 2027-01
      );

      // 5. Expired subscriber (expiry 2026-11).
      final sub5 = await subscriberRepository.createSubscriber(
        name: 'Esha Varma',
        postalAddress: '10 Lake View',
        postalCode: '682002',
      );
      await subscriptionRepository.createSubscription(
        subscriberId: sub5.id,
        edition: 'offline',
        planType: 'annual',
        durationYears: 1,
        startYear: 2025,
        startMonth: 12, // expiry 2026-11
      );

      // 6. Not subscribed (only an archived subscription).
      final sub6 = await subscriberRepository.createSubscriber(
        name: 'Farida Khan',
      );
      final archivedSub = await subscriptionRepository.createSubscription(
        subscriberId: sub6.id,
        edition: 'offline',
        planType: 'annual',
        durationYears: 1,
        startYear: 2026,
        startMonth: 1,
      );
      await subscriptionRepository.archiveSubscription(archivedSub.id);

      // 7. Archived subscriber with an active subscription starting this month
      //    (must be excluded from active counts and subscriptionsStartedThisMonth).
      final sub7 = await subscriberRepository.createSubscriber(
        name: 'Gita Das',
      );
      await subscriptionRepository.createSubscription(
        subscriberId: sub7.id,
        edition: 'online',
        planType: 'annual',
        durationYears: 1,
        startYear: 2026,
        startMonth: 12,
      );
      await subscriberRepository.archiveSubscriber(sub7.id);

      // Adjust sub1 createdAt to previous month and sub2 to SQLite CURRENT_TIMESTAMP format.
      await (database.update(database.subscribers)
            ..where((row) => row.id.equals(sub1.id)))
          .write(
            const SubscribersCompanion(
              createdAt: Value('2026-11-15T10:00:00.000Z'),
            ),
          );
      await (database.update(database.subscribers)
            ..where((row) => row.id.equals(sub2.id)))
          .write(
            const SubscribersCompanion(
              createdAt: Value('2026-12-09 05:00:00'),
            ),
          );

      final stats = await dashboardRepository.getDashboardStats();

      expect(stats.activeSubscribers, 4);
      expect(stats.expiredSubscribers, 1);
      expect(stats.archivedSubscriptions, 1);

      expect(stats.expiringThisMonthCount, 1);
      expect(stats.expiringSoonCount, 3); // sub1 (12), sub4 (01), sub2 (02)

      expect(stats.activeDomesticSubscribers, 3); // sub1, sub2, sub4
      expect(stats.activeForeignSubscribers, 1); // sub3

      expect(stats.annualPlanSubscribers, 2); // sub1, sub4
      expect(stats.multiYearPlanSubscribers, 1); // sub2
      expect(stats.lifetimePlanSubscribers, 1); // sub3 (latest is lifetime)
      expect(
        stats.annualPlanSubscribers +
            stats.multiYearPlanSubscribers +
            stats.lifetimePlanSubscribers,
        stats.activeSubscribers,
      );

      // sub2..sub6 created in Dec 2026 (sub1 shifted to Nov, sub7 archived).
      expect(stats.newSubscribersThisMonth, 5);
      // sub3 has 2 subscriptions starting in 2026-12 (sub7 is archived).
      expect(stats.subscriptionsStartedThisMonth, 2);

      expect(
        stats.expiringSoonSubscribers.map((item) => item.name).toList(),
        ['Asha Menon', 'Deepa Krishnan', 'Bala Nair'],
      );
    },
  );

  test(
    'handles multi-subscription renewals and archived active rows consistently',
    () async {
      // Active subscriber with an expired older row and an active renewal row.
      final renewed = await subscriberRepository.createSubscriber(
        name: 'Renewed Reader',
      );
      await subscriptionRepository.createSubscription(
        subscriberId: renewed.id,
        edition: 'offline',
        planType: 'annual',
        durationYears: 1,
        startYear: 2025,
        startMonth: 1, // expiry 2025-12 (expired)
      );
      await subscriptionRepository.createSubscription(
        subscriberId: renewed.id,
        edition: 'online',
        planType: 'multi_year',
        durationYears: 2,
        startYear: 2026,
        startMonth: 1, // expiry 2027-12 (active, outside 3-month window)
      );

      // Subscriber whose active renewal was archived, leaving only an expired row.
      final reverted = await subscriberRepository.createSubscriber(
        name: 'Reverted Reader',
      );
      await subscriptionRepository.createSubscription(
        subscriberId: reverted.id,
        edition: 'offline',
        planType: 'annual',
        durationYears: 1,
        startYear: 2025,
        startMonth: 1, // expiry 2025-12
      );
      final archivedActive = await subscriptionRepository.createSubscription(
        subscriberId: reverted.id,
        edition: 'offline',
        planType: 'annual',
        durationYears: 1,
        startYear: 2026,
        startMonth: 1, // expiry 2026-12
      );
      await subscriptionRepository.archiveSubscription(archivedActive.id);

      final stats = await dashboardRepository.getDashboardStats();

      expect(stats.activeSubscribers, 1);
      expect(stats.expiredSubscribers, 1);
      expect(stats.archivedSubscriptions, 1);
      expect(stats.multiYearPlanSubscribers, 1);
      expect(stats.expiringSoonSubscribers, isEmpty);
    },
  );

  test(
    'returns all upcoming renewals by default and respects optional expiringLimit',
    () async {
      for (var i = 1; i <= 12; i++) {
        final sub = await subscriberRepository.createSubscriber(
          name: 'Subscriber ${i.toString().padLeft(2, '0')}',
        );
        await subscriptionRepository.createSubscription(
          subscriberId: sub.id,
          edition: 'online',
          planType: 'annual',
          durationYears: 1,
          startYear: 2026,
          startMonth: 1, // expiry 2026-12
        );
      }

      final allStats = await dashboardRepository.getDashboardStats();
      expect(allStats.expiringThisMonthCount, 12);
      expect(allStats.expiringSoonCount, 12);
      expect(allStats.expiringSoonSubscribers.length, 12);

      final limitedStats = await dashboardRepository.getDashboardStats(
        expiringLimit: 3,
      );
      expect(limitedStats.expiringSoonCount, 12);
      expect(limitedStats.expiringSoonSubscribers.length, 3);
    },
  );
}
