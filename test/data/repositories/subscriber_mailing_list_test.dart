import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vanithabodhini/data/app_database.dart';
import 'package:vanithabodhini/data/repositories/subscriber_repository.dart';
import 'package:vanithabodhini/data/repositories/subscription_repository.dart';

void main() {
  late AppDatabase database;
  late SubscriberRepository repository;

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
    repository = SubscriberRepository(database);
  });

  tearDown(() => database.close());

  test('returns an empty mailing list for an empty database', () async {
    expect(await repository.getMailingList(), isEmpty);
  });

  test('returns all non-archived subscribers without a page limit', () async {
    final subscriptions = SubscriptionRepository(database);
    await database.batch(
      (batch) => batch.insertAll(database.subscribers, [
        for (var i = 0; i < 125; i++)
          SubscribersCompanion.insert(
            name: 'Reader ${i.toString().padLeft(3, '0')}',
            postalAddress: const Value('Main Street'),
            postalCode: const Value('682001'),
          ),
      ]),
    );
    await database.batch(
      (batch) => batch.insertAll(database.subscriptions, [
        for (var i = 1; i <= 125; i++)
          SubscriptionsCompanion.insert(
            subscriberId: i,
            edition: 'offline',
            planType: 'annual',
            durationYears: 1,
            startDate: '2026-01',
            expiryDate: '2099-12',
          ),
      ]),
    );
    final archived = await repository.createSubscriber(name: 'Archived');
    await subscriptions.createSubscription(
      subscriberId: archived.id,
      edition: 'offline',
      planType: 'annual',
      durationYears: 1,
      startYear: DateTime.now().year,
      startMonth: DateTime.now().month,
    );
    await repository.archiveSubscriber(archived.id);

    final rows = await repository.getMailingList();

    expect(rows, hasLength(125));
    expect(
      rows.map((row) => row.subscriberId),
      List.generate(125, (i) => i + 1),
    );
    expect(rows.first.name, 'Reader 000');
    expect(rows.first.postalAddress, 'Main Street');
    expect(rows.first.postalCode, '682001');
    expect(rows.every((row) => !row.hasIncompleteMailingDetails), isTrue);

    await repository.restoreSubscriber(archived.id);
    expect(await repository.getMailingList(), hasLength(126));
  });

  test(
    'orders names case-insensitively, breaks ties by ID, and puts missing PINs last',
    () async {
      final subscriptions = SubscriptionRepository(database);
      Future<Subscriber> add(String name, String? pin) async {
        final subscriber =
            await repository.createSubscriber(name: name, postalCode: pin);
        await subscriptions.createSubscription(
          subscriberId: subscriber.id,
          edition: 'offline',
          planType: 'annual',
          durationYears: 1,
          startYear: DateTime.now().year,
          startMonth: DateTime.now().month,
        );
        return subscriber;
      }

      final missingZ = await add('Zara', null);
      final zara = await add('Zara', '100001');
      final firstAnita = await add('anita', '900001');
      final secondAnita = await add('ANITA', '100001');
      final missingA = await add('Anita', '  ');
      final missingATie = await add('ANITA', null);
      final bela = await add('Bela', '500001');

      expect(
        (await repository.getMailingList()).map((row) => row.subscriberId),
        [
          firstAnita.id,
          secondAnita.id,
          bela.id,
          zara.id,
          missingA.id,
          missingATie.id,
          missingZ.id,
        ],
      );
    },
  );

  test(
    'keeps distinct subscribers with identical details and emits one row per subscriber regardless of subscriptions',
    () async {
      final first = await repository.createSubscriber(
        name: 'Same Reader',
        postalAddress: 'Same Address',
        postalCode: '682001',
      );
      final second = await repository.createSubscriber(
        name: first.name,
        postalAddress: first.postalAddress,
        postalCode: first.postalCode,
      );
      final subscriptions = SubscriptionRepository(database);
      for (final edition in ['online', 'offline']) {
        await subscriptions.createSubscription(
          subscriberId: first.id,
          edition: edition,
          planType: 'annual',
          durationYears: 1,
          startYear: DateTime.now().year,
          startMonth: DateTime.now().month,
        );
      }
      await subscriptions.createSubscription(
        subscriberId: second.id,
        edition: 'offline',
        planType: 'annual',
        durationYears: 1,
        startYear: DateTime.now().year,
        startMonth: DateTime.now().month,
      );

      final rows = await repository.getMailingList();
      expect(rows.map((row) => row.subscriberId), [first.id, second.id]);
      expect(rows.map((row) => row.name), ['Same Reader', 'Same Reader']);
      expect(rows.map((row) => row.postalAddress), [
        'Same Address',
        'Same Address',
      ]);
      expect(rows.map((row) => row.postalCode), ['682001', '682001']);
    },
  );

  test(
    'retains null, empty, and whitespace details and flags each missing field',
    () async {
      final expected = <int, (String?, String?, bool, bool)>{};
      for (final address in <String?>[null, '', ' \t\n ', 'Main Street']) {
        for (final pin in <String?>[null, '', ' \t\n ', '682001']) {
          // Insert directly to cover legacy blanks that creation normalizes to null.
          final id = await database
              .into(database.subscribers)
              .insert(
                SubscribersCompanion.insert(
                  name: 'Reader',
                  postalAddress: Value(address),
                  postalCode: Value(pin),
                ),
              );
          await database.into(database.subscriptions).insert(
            SubscriptionsCompanion.insert(
              subscriberId: id,
              edition: 'offline',
              planType: 'annual',
              durationYears: 1,
              startDate: '2026-01',
              expiryDate: '2099-12',
            ),
          );
          expected[id] = (
            address,
            pin,
            address == null || address.trim().isEmpty,
            pin == null || pin.trim().isEmpty,
          );
        }
      }

      final rows = await repository.getMailingList();
      expect(rows, hasLength(expected.length));
      expect(
        rows.map((row) => row.subscriberId).toSet(),
        expected.keys.toSet(),
      );
      for (final row in rows) {
        final (address, pin, addressMissing, pinMissing) =
            expected[row.subscriberId]!;
        expect(row.postalAddress, address);
        expect(row.postalCode, pin);
        expect(row.isAddressMissing, addressMissing);
        expect(row.isPostalCodeMissing, pinMissing);
        expect(row.hasIncompleteMailingDetails, addressMissing || pinMissing);
      }
      final pinMissing = rows.map((row) => row.isPostalCodeMissing).toList();
      expect(pinMissing, [
        false,
        false,
        false,
        false,
        ...List.filled(12, true),
      ]);
    },
  );

  test('filters mailing list by active, expired, and all for offline edition', () async {
    final subscriptions = SubscriptionRepository(database);
    final today = DateTime.now();

    // 1. Active offline subscriber
    final activeOffline = await repository.createSubscriber(
      name: 'Active Offline',
    );
    await subscriptions.createSubscription(
      subscriberId: activeOffline.id,
      edition: 'offline',
      planType: 'annual',
      durationYears: 1,
      startYear: today.year,
      startMonth: today.month,
    );

    // 2. Expired offline subscriber
    final expiredOffline = await repository.createSubscriber(
      name: 'Expired Offline',
    );
    await subscriptions.createSubscription(
      subscriberId: expiredOffline.id,
      edition: 'offline',
      planType: 'annual',
      durationYears: 1,
      startYear: today.year - 3,
      startMonth: today.month,
    );

    // 3. Online-only active subscriber
    final activeOnline = await repository.createSubscriber(
      name: 'Active Online',
    );
    await subscriptions.createSubscription(
      subscriberId: activeOnline.id,
      edition: 'online',
      planType: 'annual',
      durationYears: 1,
      startYear: today.year,
      startMonth: today.month,
    );

    // 4. Online-only expired subscriber
    final expiredOnline = await repository.createSubscriber(
      name: 'Expired Online',
    );
    await subscriptions.createSubscription(
      subscriberId: expiredOnline.id,
      edition: 'online',
      planType: 'annual',
      durationYears: 1,
      startYear: today.year - 3,
      startMonth: today.month,
    );

    // 5. Never subscribed subscriber
    final neverSubscribed = await repository.createSubscriber(
      name: 'Never Subscribed',
    );

    // 6. Mixed subscriber (active offline and expired offline)
    final mixedOffline = await repository.createSubscriber(
      name: 'Mixed Offline',
    );
    await subscriptions.createSubscription(
      subscriberId: mixedOffline.id,
      edition: 'offline',
      planType: 'annual',
      durationYears: 1,
      startYear: today.year - 3,
      startMonth: today.month,
    );
    await subscriptions.createSubscription(
      subscriberId: mixedOffline.id,
      edition: 'offline',
      planType: 'annual',
      durationYears: 1,
      startYear: today.year,
      startMonth: today.month,
    );

    // Test Active filter (default)
    final activeList = await repository.getMailingList();
    expect(
      activeList.map((e) => e.subscriberId).toSet(),
      {activeOffline.id, mixedOffline.id},
    );

    // Test Expired filter
    final expiredList = await repository.getMailingList(
      filter: MailingListFilter.expired,
    );
    expect(
      expiredList.map((e) => e.subscriberId).toSet(),
      {expiredOffline.id},
    );

    // Test All filter: includes active, expired, online, and never-subscribed users
    final allList = await repository.getMailingList(
      filter: MailingListFilter.all,
    );
    expect(
      allList.map((e) => e.subscriberId).toSet(),
      {
        activeOffline.id,
        expiredOffline.id,
        activeOnline.id,
        expiredOnline.id,
        neverSubscribed.id,
        mixedOffline.id,
      },
    );
  });

  test('ignores archived subscriptions when determining offline mailing status', () async {
    final subscriptions = SubscriptionRepository(database);
    final today = DateTime.now();

    final subscriber = await repository.createSubscriber(name: 'Archived Sub');
    final activeSub = await subscriptions.createSubscription(
      subscriberId: subscriber.id,
      edition: 'offline',
      planType: 'annual',
      durationYears: 1,
      startYear: today.year,
      startMonth: today.month,
    );
    final expiredSub = await subscriptions.createSubscription(
      subscriberId: subscriber.id,
      edition: 'offline',
      planType: 'annual',
      durationYears: 1,
      startYear: today.year - 3,
      startMonth: today.month,
    );

    // Initially active
    expect(
      (await repository.getMailingList()).map((e) => e.subscriberId),
      [subscriber.id],
    );

    // Archive the active subscription -> should now be expired
    await subscriptions.archiveSubscription(activeSub.id);
    expect(await repository.getMailingList(), isEmpty);
    expect(
      (await repository.getMailingList(filter: MailingListFilter.expired))
          .map((e) => e.subscriberId),
      [subscriber.id],
    );

    // Archive the expired subscription -> should now be notSubscribed (not in active or expired, but in all)
    await subscriptions.archiveSubscription(expiredSub.id);
    expect(await repository.getMailingList(), isEmpty);
    expect(
      await repository.getMailingList(filter: MailingListFilter.expired),
      isEmpty,
    );
    expect(
      (await repository.getMailingList(filter: MailingListFilter.all))
          .map((e) => e.subscriberId),
      [subscriber.id],
    );
  });

  test('filters mailing list entries by postal office rules', () async {
    final subscriptions = SubscriptionRepository(database);

    final sub1 = await repository.createSubscriber(
      name: 'Kannur Reader',
      postalAddress: 'Kannur Town',
      postalCode: '670001',
    );
    final sub2 = await repository.createSubscriber(
      name: 'Thalassery Excluded',
      postalAddress: 'Thalassery Town',
      postalCode: '670102',
    );
    final sub3 = await repository.createSubscriber(
      name: 'Kasaragod Reader',
      postalAddress: 'Kasaragod Town',
      postalCode: '671121',
    );
    final sub4 = await repository.createSubscriber(
      name: 'Missing Pincode Reader',
      postalAddress: 'Unknown Street',
      postalCode: null,
    );

    final today = DateTime.now();
    for (final sub in [sub1, sub2, sub3, sub4]) {
      await subscriptions.createSubscription(
        subscriberId: sub.id,
        edition: 'offline',
        planType: 'annual',
        durationYears: 1,
        startYear: today.year,
        startMonth: today.month,
      );
    }

    final kannurRules = [
      const PostalOfficeRule(
        id: 1,
        postalOfficeId: 10,
        operation: 'include',
        matchMethod: 'prefix',
        startValue: '670',
        endValue: null,
      ),
      const PostalOfficeRule(
        id: 2,
        postalOfficeId: 10,
        operation: 'exclude',
        matchMethod: 'exact',
        startValue: '670102',
        endValue: null,
      ),
    ];

    // With rules: includes 670 prefix except 670102
    final kannurList = await repository.getMailingList(
      postalOfficeRules: kannurRules,
    );
    expect(kannurList.map((e) => e.subscriberId), [sub1.id]);

    // Office with no include rules matches no subscribers
    final emptyRulesList = await repository.getMailingList(
      postalOfficeRules: const [],
    );
    expect(emptyRulesList, isEmpty);

    // null rules returns all active subscribers
    final allList = await repository.getMailingList(postalOfficeRules: null);
    expect(
      allList.map((e) => e.subscriberId).toSet(),
      {sub1.id, sub2.id, sub3.id, sub4.id},
    );
  });

  test(
    'filters mailing list by expiring in 3 months for offline edition',
    () async {
      final fixedNow = DateTime(2026, 12, 9);
      final clockedRepository = SubscriberRepository(
        database,
        clock: () => fixedNow,
      );
      final subscriptions = SubscriptionRepository(database);

      // 1. Expired offline (2026-11) -> excluded
      final expired = await clockedRepository.createSubscriber(
        name: 'Expired',
        postalCode: '682001',
      );
      await subscriptions.createSubscription(
        subscriberId: expired.id,
        edition: 'offline',
        planType: 'annual',
        durationYears: 1,
        startYear: 2025,
        startMonth: 12,
      );

      // 2. Expiring this month (2026-12) -> included
      final expiringThisMonth = await clockedRepository.createSubscriber(
        name: 'Expiring Dec',
        postalCode: '682001',
      );
      await subscriptions.createSubscription(
        subscriberId: expiringThisMonth.id,
        edition: 'offline',
        planType: 'annual',
        durationYears: 1,
        startYear: 2026,
        startMonth: 1,
      );

      // 3. Expiring in 2nd month across year rollover (2027-01) -> included
      final expiringNextMonth = await clockedRepository.createSubscriber(
        name: 'Expiring Jan',
        postalCode: '682001',
      );
      await subscriptions.createSubscription(
        subscriberId: expiringNextMonth.id,
        edition: 'offline',
        planType: 'annual',
        durationYears: 1,
        startYear: 2026,
        startMonth: 2,
      );

      // 4. Expiring at 3-month window end (2027-02) -> included
      final expiringWindowEnd = await clockedRepository.createSubscriber(
        name: 'Expiring Feb',
        postalCode: '682001',
      );
      await subscriptions.createSubscription(
        subscriberId: expiringWindowEnd.id,
        edition: 'offline',
        planType: 'annual',
        durationYears: 1,
        startYear: 2026,
        startMonth: 3,
      );

      // 5. Expiring outside window (2027-03) -> excluded
      final expiringOutside = await clockedRepository.createSubscriber(
        name: 'Expiring Mar',
        postalCode: '682001',
      );
      await subscriptions.createSubscription(
        subscriberId: expiringOutside.id,
        edition: 'offline',
        planType: 'annual',
        durationYears: 1,
        startYear: 2026,
        startMonth: 4,
      );

      // 6. Renewed offline subscriber (2026-12 + 2027-12) -> excluded
      final renewedOffline = await clockedRepository.createSubscriber(
        name: 'Renewed Offline',
        postalCode: '682001',
      );
      await subscriptions.createSubscription(
        subscriberId: renewedOffline.id,
        edition: 'offline',
        planType: 'annual',
        durationYears: 1,
        startYear: 2026,
        startMonth: 1,
      );
      await subscriptions.createSubscription(
        subscriberId: renewedOffline.id,
        edition: 'offline',
        planType: 'annual',
        durationYears: 1,
        startYear: 2027,
        startMonth: 1,
      );

      // 7. Expired offline + renewed into 3-month window -> included
      final revertedIntoWindow = await clockedRepository.createSubscriber(
        name: 'Renewed Into Window',
        postalCode: '682001',
      );
      await subscriptions.createSubscription(
        subscriberId: revertedIntoWindow.id,
        edition: 'offline',
        planType: 'annual',
        durationYears: 1,
        startYear: 2025,
        startMonth: 1,
      );
      await subscriptions.createSubscription(
        subscriberId: revertedIntoWindow.id,
        edition: 'offline',
        planType: 'annual',
        durationYears: 1,
        startYear: 2026,
        startMonth: 2,
      );

      // 8. Online-only expiring in window -> excluded
      final onlineOnly = await clockedRepository.createSubscriber(
        name: 'Online Only',
        postalCode: '682001',
      );
      await subscriptions.createSubscription(
        subscriberId: onlineOnly.id,
        edition: 'online',
        planType: 'annual',
        durationYears: 1,
        startYear: 2026,
        startMonth: 1,
      );

      // 9. Offline expiring in window + online expiring later -> included
      final mixedEditions = await clockedRepository.createSubscriber(
        name: 'Mixed Editions',
        postalCode: '682001',
      );
      await subscriptions.createSubscription(
        subscriberId: mixedEditions.id,
        edition: 'offline',
        planType: 'annual',
        durationYears: 1,
        startYear: 2026,
        startMonth: 1,
      );
      await subscriptions.createSubscription(
        subscriberId: mixedEditions.id,
        edition: 'online',
        planType: 'annual',
        durationYears: 1,
        startYear: 2027,
        startMonth: 6,
      );

      // 10. Archived future offline subscription should be ignored
      final archivedFuture = await clockedRepository.createSubscriber(
        name: 'Archived Future',
        postalCode: '682001',
      );
      await subscriptions.createSubscription(
        subscriberId: archivedFuture.id,
        edition: 'offline',
        planType: 'annual',
        durationYears: 1,
        startYear: 2026,
        startMonth: 2,
      );
      final archivedSub = await subscriptions.createSubscription(
        subscriberId: archivedFuture.id,
        edition: 'offline',
        planType: 'annual',
        durationYears: 1,
        startYear: 2027,
        startMonth: 2,
      );
      await subscriptions.archiveSubscription(archivedSub.id);

      // 11. Archived subscriber expiring in window -> excluded
      final archivedSubscriber = await clockedRepository.createSubscriber(
        name: 'Archived Subscriber',
        postalCode: '682001',
      );
      await subscriptions.createSubscription(
        subscriberId: archivedSubscriber.id,
        edition: 'offline',
        planType: 'annual',
        durationYears: 1,
        startYear: 2026,
        startMonth: 1,
      );
      await clockedRepository.archiveSubscriber(archivedSubscriber.id);

      final result = await clockedRepository.getMailingList(
        filter: MailingListFilter.expiringInThreeMonths,
      );

      expect(result.map((e) => e.subscriberId).toSet(), {
        expiringThisMonth.id,
        expiringNextMonth.id,
        expiringWindowEnd.id,
        revertedIntoWindow.id,
        mixedEditions.id,
        archivedFuture.id,
      });

      // Composes with postal office rules.
      final filteredByPin = await clockedRepository.getMailingList(
        filter: MailingListFilter.expiringInThreeMonths,
        postalOfficeRules: const [
          PostalOfficeRule(
            id: 1,
            postalOfficeId: 1,
            operation: 'include',
            matchMethod: 'exact',
            startValue: '682001',
            endValue: null,
          ),
        ],
      );
      expect(filteredByPin.map((e) => e.subscriberId).toSet(), {
        expiringThisMonth.id,
        expiringNextMonth.id,
        expiringWindowEnd.id,
        revertedIntoWindow.id,
        mixedEditions.id,
        archivedFuture.id,
      });

      final nonMatchingPin = await clockedRepository.getMailingList(
        filter: MailingListFilter.expiringInThreeMonths,
        postalOfficeRules: const [
          PostalOfficeRule(
            id: 1,
            postalOfficeId: 1,
            operation: 'include',
            matchMethod: 'exact',
            startValue: '670001',
            endValue: null,
          ),
        ],
      );
      expect(nonMatchingPin, isEmpty);
    },
  );

  test(
    'expiring in 3 months handles legacy YYYY-MM-DD dates and 31st-of-month clocks',
    () async {
      // Jan 31 + 2 calendar months must be Mar (2026-03), not Apr.
      final jan31Repository = SubscriberRepository(
        database,
        clock: () => DateTime(2026, 1, 31),
      );
      final febLegacy = await jan31Repository.createSubscriber(
        name: 'Feb Legacy',
        postalCode: '682001',
      );
      final marLegacy = await jan31Repository.createSubscriber(
        name: 'Mar Legacy',
        postalCode: '682001',
      );
      final aprLegacy = await jan31Repository.createSubscriber(
        name: 'Apr Legacy',
        postalCode: '682001',
      );
      await database.batch((batch) {
        batch.insertAll(database.subscriptions, [
          SubscriptionsCompanion.insert(
            subscriberId: febLegacy.id,
            edition: 'offline',
            planType: 'annual',
            durationYears: 1,
            startDate: '2025-03-01',
            expiryDate: '2026-02-28',
          ),
          SubscriptionsCompanion.insert(
            subscriberId: marLegacy.id,
            edition: 'offline',
            planType: 'annual',
            durationYears: 1,
            startDate: '2025-04-01',
            expiryDate: '2026-03-15',
          ),
          SubscriptionsCompanion.insert(
            subscriberId: aprLegacy.id,
            edition: 'offline',
            planType: 'annual',
            durationYears: 1,
            startDate: '2025-05-01',
            expiryDate: '2026-04-01',
          ),
        ]);
      });

      final result = await jan31Repository.getMailingList(
        filter: MailingListFilter.expiringInThreeMonths,
      );
      expect(result.map((e) => e.subscriberId).toSet(), {
        febLegacy.id,
        marLegacy.id,
      });
    },
  );
}
