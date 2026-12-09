import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vanithabodhini/data/app_database.dart';
import 'package:vanithabodhini/data/repositories/postal_office_repository.dart';
import 'package:vanithabodhini/data/repositories/subscriber_repository.dart';
import 'package:vanithabodhini/data/repositories/subscription_repository.dart';
import 'package:vanithabodhini/main.dart';
import 'package:vanithabodhini/providers/database_provider.dart';
import 'package:vanithabodhini/providers/router_provider.dart';
import 'package:vanithabodhini/ui/subscribers/view_models/subscribers_view_model.dart';
import 'package:vanithabodhini/ui/subscribers/view_models/subscriber_details_view_model.dart';
import 'package:vanithabodhini/ui/subscribers/widgets/subscribers_table_source.dart';

void main() {
  testWidgets('table and details work in a narrow dark layout', (tester) async {
    tester.view.physicalSize = const Size(480, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final database = AppDatabase(NativeDatabase.memory());
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(database)],
    );
    addTearDown(() async {
      container.dispose();
      await database.close();
    });
    await tester.runAsync(() async {
      await database
          .into(database.subscribers)
          .insert(SubscribersCompanion.insert(name: 'Narrow Reader'));
    });
    container.read(routerProvider).go('/subscribers');
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const MainApp()),
    );
    await tester.runAsync(container.read(subscribersViewModelProvider).refresh);
    await tester.pumpAndSettle();
    expect(find.text('Search subscribers'), findsOneWidget);
    expect(
      find.text('Enter name, subscriber number, email, phone, or exact pincode'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.search), findsOneWidget);
    expect(find.byType(PaginatedDataTable), findsOneWidget);
    expect(tester.takeException(), isNull);
    container.read(routerProvider).go('/subscribers/1');
    await tester.pump();
    await tester.runAsync(
      () => container.read(subscriberDetailsViewModelProvider(1).future),
    );
    await tester.pumpAndSettle();
    expect(find.text('Narrow Reader'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('No subscriptions.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('page controls, row navigation and back retain list state', (
    tester,
  ) async {
    final database = AppDatabase(NativeDatabase.memory());
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(database)],
    );
    addTearDown(() async {
      container.dispose();
      await database.close();
    });
    await tester.runAsync(() async {
      await database.batch(
        (batch) => batch.insertAll(database.subscribers, [
          for (var i = 0; i < 55; i++)
            SubscribersCompanion.insert(
              name: 'Reader ${i.toString().padLeft(3, '0')}',
            ),
        ]),
      );
      await SubscriptionRepository(database).createSubscription(
        subscriberId: 26,
        edition: 'online',
        planType: 'annual',
        durationYears: 1,
        startYear: 2026,
        startMonth: 1,
      );
    });
    container.read(routerProvider).go('/subscribers');
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const MainApp()),
    );
    final model = container.read(subscribersViewModelProvider);
    await tester.runAsync(model.refresh);
    await tester.pumpAndSettle();
    expect(find.text('Reader 000'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Next page'));
    await tester.tap(find.byTooltip('Next page'));
    await tester.runAsync(model.refresh);
    await tester.pumpAndSettle();
    expect(model.offset, 25);
    await tester.ensureVisible(find.text('Reader 025'));
    await tester.tap(find.text('Reader 025'));
    await tester.pump();
    await tester.runAsync(
      () => container.read(subscriberDetailsViewModelProvider(26).future),
    );
    await tester.pumpAndSettle();
    expect(container.read(routerProvider).state.uri.path, '/subscribers/26');
    expect(find.text('Reader 025'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('2026-12'), findsOneWidget);
    await tester.tap(find.byTooltip('Back to subscribers'));
    await tester.pumpAndSettle();
    expect(model.offset, 25);
    expect(find.text('Reader 025'), findsOneWidget);
    expect(find.text('Reader 000'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('direct details show missing state and back falls back to list', (
    tester,
  ) async {
    final database = AppDatabase(NativeDatabase.memory());
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(database)],
    );
    addTearDown(() async {
      container.dispose();
      await database.close();
    });
    container.read(routerProvider).go('/subscribers/999');
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const MainApp()),
    );
    await tester.runAsync(
      () => container.read(subscriberDetailsViewModelProvider(999).future),
    );
    await tester.pumpAndSettle();
    expect(find.text('Subscriber not found.'), findsOneWidget);
    await tester.tap(find.byTooltip('Back to subscribers'));
    final model = container.read(subscribersViewModelProvider);
    await tester.runAsync(model.refresh);
    await tester.pumpAndSettle();
    expect(
      container.read(routerProvider).routeInformationProvider.value.uri.path,
      '/subscribers',
    );
    expect(
      find.text('Add your first subscriber to get started.'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('status segments render only subscribers matching their status', (
    tester,
  ) async {
    final database = AppDatabase(NativeDatabase.memory());
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(database)],
    );
    addTearDown(() async {
      container.dispose();
      await database.close();
    });
    final subscribers = SubscriberRepository(database);
    final subscriptions = SubscriptionRepository(database);
    late int expiresTodayId;
    late int expiredId;
    late int activeId;
    late int mixedId;
    await tester.runAsync(() async {
      final today = DateTime.now();
      final active = await subscribers.createSubscriber(
        name: 'Active Filter Reader',
      );
      final expiresToday = await subscribers.createSubscriber(
        name: 'Expires Today Filter Reader',
      );
      final expired = await subscribers.createSubscriber(
        name: 'Expired Filter Reader',
      );
      await subscribers.createSubscriber(name: 'No Subscription Filter Reader');
      final mixed = await subscribers.createSubscriber(
        name: 'Mixed Filter Reader',
      );
      final archivedOnly = await subscribers.createSubscriber(
        name: 'Archived Only Filter Reader',
      );
      expiresTodayId = expiresToday.id;
      expiredId = expired.id;
      activeId = active.id;
      mixedId = mixed.id;
      final expiresThisMonthTotal =
          today.year * 12 + (today.month - 1) - 11;
      final expiresThisMonthYear = expiresThisMonthTotal ~/ 12;
      final expiresThisMonthMonth = (expiresThisMonthTotal % 12) + 1;
      await subscriptions.createSubscription(
        subscriberId: active.id,
        edition: 'online',
        planType: 'annual',
        durationYears: 1,
        startYear: today.year,
        startMonth: today.month,
      );
      await subscriptions.createSubscription(
        subscriberId: expiresToday.id,
        edition: 'online',
        planType: 'annual',
        durationYears: 1,
        startYear: expiresThisMonthYear,
        startMonth: expiresThisMonthMonth,
      );
      await subscriptions.createSubscription(
        subscriberId: expired.id,
        edition: 'online',
        planType: 'annual',
        durationYears: 1,
        startYear: today.year - 3,
        startMonth: today.month,
      );
      await subscriptions.createSubscription(
        subscriberId: mixed.id,
        edition: 'online',
        planType: 'annual',
        durationYears: 1,
        startYear: today.year - 3,
        startMonth: today.month,
      );
      await subscriptions.createSubscription(
        subscriberId: mixed.id,
        edition: 'online',
        planType: 'annual',
        durationYears: 1,
        startYear: today.year,
        startMonth: today.month,
      );
      final archived = await subscriptions.createSubscription(
        subscriberId: archivedOnly.id,
        edition: 'online',
        planType: 'annual',
        durationYears: 1,
        startYear: today.year - 3,
        startMonth: today.month,
      );
      await subscriptions.archiveSubscription(archived.id);
    });

    container.read(routerProvider).go('/subscribers');
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const MainApp()),
    );
    final model = container.read(subscribersViewModelProvider);
    await tester.runAsync(model.refresh);
    await tester.pumpAndSettle();
    expect(model.total, 6);
    expect(find.text('Active Filter Reader'), findsOneWidget);
    expect(find.text('Expired Filter Reader'), findsOneWidget);
    expect(find.text('Upcoming'), findsNothing);

    await tester.tap(find.text('Active').first);
    await tester.runAsync(model.refresh);
    await tester.pumpAndSettle();
    expect(model.selectedFilter, SubscriberFilter.active);
    expect(model.total, 3);
    expect(model.rows.map((subscriber) => subscriber.id).toSet(), {
      expiresTodayId,
      activeId,
      mixedId,
    });
    expect(find.text('Active Filter Reader'), findsOneWidget);
    expect(find.text('Expires Today Filter Reader'), findsOneWidget);
    expect(find.text('Mixed Filter Reader'), findsOneWidget);
    expect(find.text('Expired Filter Reader'), findsNothing);
    expect(find.text('No Subscription Filter Reader'), findsNothing);

    await tester.tap(find.text('Expired').first);
    await tester.runAsync(model.refresh);
    await tester.pumpAndSettle();

    expect(model.selectedFilter, SubscriberFilter.expired);
    expect(model.total, 1);
    expect(model.rows.map((subscriber) => subscriber.id).toSet(), {
      expiredId,
    });
    expect(find.text('Expired Filter Reader'), findsOneWidget);
    expect(find.text('Active Filter Reader'), findsNothing);
    expect(find.text('Expires Today Filter Reader'), findsNothing);
    expect(find.text('Mixed Filter Reader'), findsNothing);
    expect(find.text('No Subscription Filter Reader'), findsNothing);
    expect(find.text('Archived Only Filter Reader'), findsNothing);
    expect(
      model.rows.map((subscriber) => subscriber.id),
      isNot(contains(expiresTodayId)),
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'origin segments filter domestic and foreign subscribers and render foreign badge',
    (tester) async {
      final database = AppDatabase(NativeDatabase.memory());
      final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(database)],
      );
      addTearDown(() async {
        container.dispose();
        await database.close();
      });
      final repository = SubscriberRepository(database);
      late int domesticId;
      late int foreignId;
      await tester.runAsync(() async {
        final domestic = await repository.createSubscriber(
          name: 'Domestic Reader',
          isForeign: false,
        );
        final foreign = await repository.createSubscriber(
          name: 'Foreign Reader',
          isForeign: true,
        );
        domesticId = domestic.id;
        foreignId = foreign.id;
      });

      container.read(routerProvider).go('/subscribers');
      await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: const MainApp()),
      );
      final model = container.read(subscribersViewModelProvider);
      await tester.runAsync(model.refresh);
      await tester.pumpAndSettle();

      expect(model.total, 2);
      expect(find.text('Domestic Reader'), findsOneWidget);
      expect(find.text('Foreign Reader'), findsOneWidget);
      expect(find.text('Foreign'), findsWidgets);

      // Filter by Foreign
      await tester.tap(
        find.descendant(
          of: find.byType(SegmentedButton<SubscriberOriginFilter>),
          matching: find.text('Foreign'),
        ),
      );
      await tester.runAsync(model.refresh);
      await tester.pumpAndSettle();

      expect(model.selectedOriginFilter, SubscriberOriginFilter.foreign);
      expect(model.total, 1);
      expect(model.rows.map((s) => s.id).toSet(), {foreignId});
      expect(find.text('Foreign Reader'), findsOneWidget);
      expect(find.text('Domestic Reader'), findsNothing);

      // Filter by Domestic
      await tester.tap(
        find.descendant(
          of: find.byType(SegmentedButton<SubscriberOriginFilter>),
          matching: find.text('Domestic'),
        ),
      );
      await tester.runAsync(model.refresh);
      await tester.pumpAndSettle();

      expect(model.selectedOriginFilter, SubscriberOriginFilter.domestic);
      expect(model.total, 1);
      expect(model.rows.map((s) => s.id).toSet(), {domesticId});
      expect(find.text('Domestic Reader'), findsOneWidget);
      expect(find.text('Foreign Reader'), findsNothing);

      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'plan type segments filter subscribers by active plan type',
    (tester) async {
      final database = AppDatabase(NativeDatabase.memory());
      final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(database)],
      );
      addTearDown(() async {
        container.dispose();
        await database.close();
      });

      final subRepo = SubscriberRepository(database);
      final planRepo = SubscriptionRepository(database);
      late int annualId;
      late int multiYearId;
      late int lifetimeId;

      await tester.runAsync(() async {
        final today = DateTime.now();
        final annual = await subRepo.createSubscriber(name: 'Annual Reader');
        final multiYear = await subRepo.createSubscriber(
          name: 'Multi-Year Reader',
        );
        final lifetime = await subRepo.createSubscriber(
          name: 'Lifetime Reader',
        );
        final expiredAnnual = await subRepo.createSubscriber(
          name: 'Expired Annual Reader',
        );
        annualId = annual.id;
        multiYearId = multiYear.id;
        lifetimeId = lifetime.id;

        await planRepo.createSubscription(
          subscriberId: annual.id,
          edition: 'offline',
          planType: 'annual',
          durationYears: 1,
          startYear: today.year,
          startMonth: today.month,
        );
        await planRepo.createSubscription(
          subscriberId: multiYear.id,
          edition: 'offline',
          planType: 'multi_year',
          durationYears: 3,
          startYear: today.year,
          startMonth: today.month,
        );
        await planRepo.createSubscription(
          subscriberId: lifetime.id,
          edition: 'offline',
          planType: 'lifetime',
          durationYears: 15,
          startYear: today.year,
          startMonth: today.month,
        );
        await planRepo.createSubscription(
          subscriberId: expiredAnnual.id,
          edition: 'offline',
          planType: 'annual',
          durationYears: 1,
          startYear: today.year - 3,
          startMonth: today.month,
        );
      });

      container.read(routerProvider).go('/subscribers');
      await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: const MainApp()),
      );
      final model = container.read(subscribersViewModelProvider);
      await tester.runAsync(model.refresh);
      await tester.pumpAndSettle();

      expect(model.total, 4);

      Future<void> tapPlanSegment(String label) async {
        await tester.tap(
          find.descendant(
            of: find.byType(SegmentedButton<SubscriberPlanFilter>),
            matching: find.text(label),
          ),
        );
        await tester.runAsync(model.refresh);
        await tester.pumpAndSettle();
      }

      await tapPlanSegment('Annual');
      expect(model.selectedPlanFilter, SubscriberPlanFilter.annual);
      expect(model.total, 1);
      expect(model.rows.map((s) => s.id).toSet(), {annualId});
      expect(find.text('Annual Reader'), findsOneWidget);
      expect(find.text('Expired Annual Reader'), findsNothing);

      await tapPlanSegment('Multi-year');
      expect(model.selectedPlanFilter, SubscriberPlanFilter.multiYear);
      expect(model.total, 1);
      expect(model.rows.map((s) => s.id).toSet(), {multiYearId});
      expect(find.text('Multi-Year Reader'), findsOneWidget);

      await tapPlanSegment('Lifetime');
      expect(model.selectedPlanFilter, SubscriberPlanFilter.lifetime);
      expect(model.total, 1);
      expect(model.rows.map((s) => s.id).toSet(), {lifetimeId});
      expect(find.text('Lifetime Reader'), findsOneWidget);

      await tapPlanSegment('All');
      expect(model.selectedPlanFilter, SubscriberPlanFilter.all);
      expect(model.total, 4);

      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'postal office dropdown dynamically filters subscribers and can be cleared',
    (tester) async {
      final database = AppDatabase(NativeDatabase.memory());
      final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(database)],
      );
      addTearDown(() async {
        container.dispose();
        await database.close();
      });

      final subRepo = SubscriberRepository(database);
      final officeRepo = PostalOfficeRepository(database);

      late int kasaragodId;
      late int kannurId;
      late int officeId;

      await tester.runAsync(() async {
        final sub1 = await subRepo.createSubscriber(
          name: 'Kasaragod Subscriber',
          postalCode: '671001',
        );
        final sub2 = await subRepo.createSubscriber(
          name: 'Kannur Subscriber',
          postalCode: '670001',
        );
        kasaragodId = sub1.id;
        kannurId = sub2.id;

        final office = await officeRepo.createOffice(name: 'Kasaragod RMS');
        officeId = office.id;
        await officeRepo.addRule(
          postalOfficeId: office.id,
          operation: 'include',
          matchMethod: 'prefix',
          startValue: '671',
        );
      });

      container.read(routerProvider).go('/subscribers');
      await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: const MainApp()),
      );
      final model = container.read(subscribersViewModelProvider);
      await tester.runAsync(model.refresh);
      await tester.pumpAndSettle();

      expect(model.total, 2);
      expect(find.text('Kasaragod Subscriber'), findsOneWidget);
      expect(find.text('Kannur Subscriber'), findsOneWidget);

      // Verify dropdown is present
      final dropdownFinder = find.widgetWithText(DropdownButtonFormField<int?>, 'All postal offices');
      expect(dropdownFinder, findsOneWidget);

      // Select Kasaragod RMS
      await tester.tap(dropdownFinder);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kasaragod RMS').last);
      await tester.runAsync(model.refresh);
      await tester.pumpAndSettle();

      expect(model.selectedPostalOfficeId, officeId);
      expect(model.total, 1);
      expect(model.rows.map((s) => s.id).toSet(), {kasaragodId});
      expect(model.rows.map((s) => s.id).toSet(), isNot(contains(kannurId)));
      expect(find.text('Kasaragod Subscriber'), findsOneWidget);
      expect(find.text('Kannur Subscriber'), findsNothing);

      // Clear filter using the clear icon button
      final clearButton = find.byTooltip('Clear postal office filter');
      expect(clearButton, findsOneWidget);
      await tester.tap(clearButton);
      await tester.runAsync(model.refresh);
      await tester.pumpAndSettle();

      expect(model.selectedPostalOfficeId, isNull);
      expect(model.total, 2);
      expect(find.text('Kasaragod Subscriber'), findsOneWidget);
      expect(find.text('Kannur Subscriber'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    },
  );

  test('formats pincode and truncates hover address cleanly', () {
    expect(SubscribersTableSource.formatPincode(null), '—');
    expect(SubscribersTableSource.formatPincode('   '), '—');
    expect(SubscribersTableSource.formatPincode(' 682001 '), '682001');

    expect(SubscribersTableSource.formatHoverAddress(null), '—');
    expect(SubscribersTableSource.formatHoverAddress(' \n\t '), '—');
    expect(
      SubscribersTableSource.formatHoverAddress('10 Main Street\nKochi, Kerala'),
      '10 Main Street Kochi, Kerala',
    );

    final exact = 'A' * 60;
    expect(SubscribersTableSource.formatHoverAddress(exact), exact);

    final long =
        'House No. 42, Near Old Market Road, Ernakulam South, Kochi, Kerala, India';
    final truncated = SubscribersTableSource.formatHoverAddress(long);
    expect(truncated.length, lessThanOrEqualTo(60));
    expect(truncated, endsWith('…'));
  });

  testWidgets(
    'table displays pincode after expires on and shows truncated hover details',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final database = AppDatabase(NativeDatabase.memory());
      final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(database)],
      );
      addTearDown(() async {
        container.dispose();
        await database.close();
      });

      final repo = SubscriberRepository(database);
      late Subscriber withLongAddress;
      late Subscriber withoutDetails;
      await tester.runAsync(() async {
        withLongAddress = await repo.createSubscriber(
          name: 'Asha Menon',
          postalAddress:
              'Apartment 4B, Palm Grove Residency\nMG Road, Ernakulam, Kochi, Kerala',
          postalCode: '682016',
        );
        withoutDetails = await repo.createSubscriber(
          name: 'Bala Nair',
        );
      });

      container.read(routerProvider).go('/subscribers');
      await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: const MainApp()),
      );
      final model = container.read(subscribersViewModelProvider);
      await tester.runAsync(model.refresh);
      await tester.pumpAndSettle();

      // Verify column order puts Pincode right after Expires on.
      final table = tester.widget<PaginatedDataTable>(
        find.byType(PaginatedDataTable),
      );
      final columnLabels = [
        for (final column in table.columns) (column.label as Text).data,
      ];
      expect(columnLabels, [
        'Subscriber number',
        'Name',
        'Status',
        'Expires on',
        'Pincode',
      ]);

      // Verify pincode is shown for subscriber with postalCode and '—' fallback otherwise.
      expect(find.text('682016'), findsOneWidget);
      expect(find.text(withLongAddress.displayNumber), findsOneWidget);
      expect(find.text(withoutDetails.displayNumber), findsOneWidget);

      // Hover over Asha Menon row and verify floating tooltip content & small font.
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(gesture.removePointer);
      await gesture.addPointer(location: Offset.zero);
      await tester.pump();
      await gesture.moveTo(tester.getCenter(find.text('Asha Menon')));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      final expectedAddress = SubscribersTableSource.formatHoverAddress(
        withLongAddress.postalAddress,
      );
      expect(expectedAddress, endsWith('…'));
      final tooltipFinder = find.textContaining(
        '${withLongAddress.displayNumber} · Asha Menon\n$expectedAddress',
      );
      expect(tooltipFinder, findsOneWidget);

      final tooltipText = tester.widget<Text>(tooltipFinder);
      final expectedFontSize =
          Theme.of(
            tester.element(find.byType(PaginatedDataTable)),
          ).textTheme.bodySmall?.fontSize ??
          12;
      expect(tooltipText.textSpan?.style?.fontSize, expectedFontSize);

      // Move directly from Asha Menon row to Bala Nair row (even while the
      // first tooltip is open) and verify the second tooltip appears cleanly.
      await gesture.moveTo(tester.getCenter(find.text('Bala Nair')));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('${withoutDetails.displayNumber} · Bala Nair\n—'),
        findsOneWidget,
      );

      // Hover over the empty space to the right of '—' in Bala Nair's row
      // (Pincode cell) and verify the cell hover target still triggers.
      await gesture.moveTo(Offset.zero);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();

      final balaRect = tester.getRect(find.text('Bala Nair'));
      final pincodeHeaderRect = tester.getRect(find.text('Pincode'));
      await gesture.moveTo(
        Offset(pincodeHeaderRect.center.dx + 12, balaRect.center.dy),
      );
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('${withoutDetails.displayNumber} · Bala Nair\n—'),
        findsOneWidget,
      );

      // Clicking a row while a tooltip is visible still navigates to details.
      await tester.tap(find.text('Bala Nair'));
      await tester.pump();
      await tester.runAsync(
        () => container.read(
          subscriberDetailsViewModelProvider(withoutDetails.id).future,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        container.read(routerProvider).state.uri.path,
        '/subscribers/${withoutDetails.id}',
      );

      await tester.pumpWidget(const SizedBox());
    },
  );
}
