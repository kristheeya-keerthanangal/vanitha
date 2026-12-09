import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vanithabodhini/data/app_database.dart';
import 'package:vanithabodhini/data/backup/backup_settings.dart';
import 'package:vanithabodhini/data/backup/backup_settings_repository.dart';
import 'package:vanithabodhini/data/repositories/dashboard_repository.dart';
import 'package:vanithabodhini/data/repositories/subscriber_repository.dart';
import 'package:vanithabodhini/data/repositories/subscription_repository.dart';
import 'package:vanithabodhini/providers/backup_provider.dart';
import 'package:vanithabodhini/providers/dashboard_provider.dart';
import 'package:vanithabodhini/providers/database_provider.dart';
import 'package:vanithabodhini/ui/dashboard_page.dart';

class _FakeBackupSettingsRepository implements BackupSettingsRepository {
  _FakeBackupSettingsRepository([this.settings = const BackupSettings()]);

  BackupSettings settings;

  @override
  Future<BackupSettings> loadSettings() async => settings;

  @override
  Future<void> saveSettings(BackupSettings newSettings) async {
    settings = newSettings;
  }

  @override
  bool shouldRunDailyBackup(BackupSettings s, [DateTime? now]) {
    if (!s.isEnabled || !s.isConfigured) return false;
    final current = now ?? DateTime.now();
    return s.lastBackupDate != BackupSettingsRepository.formatDate(current);
  }
}

class _FailingDashboardRepository extends DashboardRepository {
  _FailingDashboardRepository(super.database, {super.clock});

  bool shouldFail = true;

  @override
  Future<DashboardStats> getDashboardStats({int? expiringLimit}) async {
    if (shouldFail) {
      throw StateError('Simulated failure');
    }
    return super.getDashboardStats(expiringLimit: expiringLimit);
  }
}

void main() {
  late AppDatabase database;

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await database.close();
  });

  Future<void> pumpDashboard(
    WidgetTester tester, {
    required DashboardRepository repository,
    BackupSettings backupSettings = const BackupSettings(),
    Size viewport = const Size(1280, 960),
  }) async {
    tester.view.physicalSize = viewport;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final router = GoRouter(
      initialLocation: '/dashboard',
      routes: [
        GoRoute(
          path: '/dashboard',
          builder: (_, _) => const Scaffold(body: DashboardPage()),
        ),
        GoRoute(
          path: '/subscribers',
          builder: (_, _) => const Scaffold(body: Text('Subscribers Route')),
        ),
        GoRoute(
          path: '/subscribers/:id',
          builder: (_, state) => Scaffold(
            body: Text('Subscriber Details ${state.pathParameters['id']}'),
          ),
        ),
        GoRoute(
          path: '/mailing-list',
          builder: (_, _) => const Scaffold(body: Text('Mailing List Route')),
        ),
        GoRoute(
          path: '/settings',
          builder: (_, _) => const Scaffold(body: Text('Settings Route')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(database),
          dashboardRepositoryProvider.overrideWithValue(repository),
          backupSettingsRepositoryProvider.overrideWithValue(
            _FakeBackupSettingsRepository(backupSettings),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
  }

  testWidgets('renders dashboard stats and navigates to subscriber details', (
    tester,
  ) async {
    late int subscriberId;
    await tester.runAsync(() async {
      final subscriberRepository = SubscriberRepository(database);
      final subscriptionRepository = SubscriptionRepository(database);

      final subscriber = await subscriberRepository.createSubscriber(
        name: 'Meera Nair',
        postalAddress: '45 Temple Rd',
        postalCode: '682001',
      );
      subscriberId = subscriber.id;
      await subscriptionRepository.createSubscription(
        subscriberId: subscriber.id,
        edition: 'offline',
        planType: 'annual',
        durationYears: 1,
        startYear: 2026,
        startMonth: 1,
      );
    });

    final repository = DashboardRepository(
      database,
      clock: () => DateTime(2026, 12, 9),
    );

    await pumpDashboard(
      tester,
      repository: repository,
      backupSettings: const BackupSettings(
        backupDirectory: '/tmp/backups',
        lastBackupDate: '2026-12-09',
        lastBackupStatus: 'success',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Dashboard'), findsOneWidget);
    expect(find.text('Overview for December 2026'), findsOneWidget);
    expect(find.text('Total subscribers'), findsNothing);
    expect(find.text('Active subscribers'), findsOneWidget);
    expect(find.text('Expiring this month'), findsOneWidget);
    expect(find.text('Expired subscribers'), findsOneWidget);
    expect(find.text('Print & mailing readiness'), findsNothing);
    expect(find.text('Plan mix & activity'), findsOneWidget);
    expect(find.text('Upcoming renewals'), findsOneWidget);
    expect(find.text('Meera Nair'), findsOneWidget);
    expect(find.text('Backups active'), findsOneWidget);

    await tester.tap(find.text('Meera Nair'));
    await tester.pumpAndSettle();

    expect(
      find.text('Subscriber Details $subscriberId'),
      findsOneWidget,
    );
  });

  testWidgets('navigates via header actions and backup banner', (tester) async {
    final repository = DashboardRepository(
      database,
      clock: () => DateTime(2026, 12, 9),
    );

    await pumpDashboard(tester, repository: repository);
    await tester.pumpAndSettle();

    await tester.tap(find.text('View subscribers'));
    await tester.pumpAndSettle();
    expect(find.text('Subscribers Route'), findsOneWidget);

    await pumpDashboard(tester, repository: repository);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open mailing list'));
    await tester.pumpAndSettle();
    expect(find.text('Mailing List Route'), findsOneWidget);

    await pumpDashboard(tester, repository: repository);
    await tester.pumpAndSettle();

    expect(find.text('Backup folder not configured'), findsOneWidget);
    await tester.tap(find.text('Configure'));
    await tester.pumpAndSettle();
    expect(find.text('Settings Route'), findsOneWidget);
  });

  testWidgets('renders disabled and failed backup banner states', (
    tester,
  ) async {
    final repository = DashboardRepository(
      database,
      clock: () => DateTime(2026, 12, 9),
    );

    await pumpDashboard(
      tester,
      repository: repository,
      backupSettings: const BackupSettings(isEnabled: false),
    );
    await tester.pumpAndSettle();
    expect(find.text('Daily backups are disabled'), findsOneWidget);

    await pumpDashboard(
      tester,
      repository: repository,
      backupSettings: const BackupSettings(
        backupDirectory: '/tmp/backups',
        lastBackupStatus: 'failed',
        lastBackupError: 'Permission denied on destination folder',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Last backup failed'), findsOneWidget);
    expect(
      find.text('Permission denied on destination folder'),
      findsOneWidget,
    );
  });

  testWidgets('refreshes stats when refresh icon button is tapped', (
    tester,
  ) async {
    final repository = DashboardRepository(
      database,
      clock: () => DateTime(2026, 12, 9),
    );

    await pumpDashboard(tester, repository: repository);
    await tester.pumpAndSettle();

    expect(find.text('0 expiring between Dec 2026 and Feb 2027'), findsOneWidget);

    await tester.runAsync(() async {
      final sub = await SubscriberRepository(database).createSubscriber(
        name: 'New Reader',
      );
      await SubscriptionRepository(database).createSubscription(
        subscriberId: sub.id,
        edition: 'online',
        planType: 'annual',
        durationYears: 1,
        startYear: 2026,
        startMonth: 1,
      );
    });

    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();

    expect(find.text('1 expiring between Dec 2026 and Feb 2027'), findsOneWidget);
    expect(find.text('New Reader'), findsOneWidget);
  });

  testWidgets('shows error state and recovers on retry', (tester) async {
    final repository = _FailingDashboardRepository(
      database,
      clock: () => DateTime(2026, 12, 9),
    );

    await pumpDashboard(tester, repository: repository);
    await tester.pumpAndSettle();

    expect(find.text('Unable to load dashboard statistics.'), findsOneWidget);

    repository.shouldFail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Active subscribers'), findsOneWidget);
    expect(find.text('Unable to load dashboard statistics.'), findsNothing);

    // Subsequent refresh failure keeps previous stats visible with inline error.
    repository.shouldFail = true;
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();

    expect(find.text('Active subscribers'), findsOneWidget);
    expect(find.text('Unable to load dashboard statistics.'), findsOneWidget);
  });

  testWidgets('renders cleanly across narrow, medium, and wide viewports', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final sub = await SubscriberRepository(database).createSubscriber(
        name: 'A Very Long Subscriber Name That Wraps Gracefully',
        isForeign: true,
      );
      await SubscriptionRepository(database).createSubscription(
        subscriberId: sub.id,
        edition: 'offline',
        planType: 'multi_year',
        durationYears: 3,
        startYear: 2024,
        startMonth: 1,
      );
    });

    final repository = DashboardRepository(
      database,
      clock: () => DateTime(2026, 12, 9),
    );

    for (final size in const [
      Size(400, 800),
      Size(700, 800),
      Size(1280, 960),
    ]) {
      await pumpDashboard(
        tester,
        repository: repository,
        viewport: size,
        backupSettings: const BackupSettings(
          backupDirectory: '/tmp/backups',
          lastBackupStatus: 'failed',
          lastBackupError:
              'A long error message describing why the backup could not be written',
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Dashboard'), findsOneWidget);
      expect(find.text('Upcoming renewals'), findsOneWidget);
      expect(find.text('Plan mix & activity'), findsOneWidget);
    }
  });

  testWidgets('scrolls through all upcoming renewals in 3 months', (
    tester,
  ) async {
    late int lastSubscriberId;
    await tester.runAsync(() async {
      final subscriberRepository = SubscriberRepository(database);
      final subscriptionRepository = SubscriptionRepository(database);

      for (var i = 1; i <= 12; i++) {
        final label = i.toString().padLeft(2, '0');
        final subscriber = await subscriberRepository.createSubscriber(
          name: 'Reader $label',
        );
        lastSubscriberId = subscriber.id;
        await subscriptionRepository.createSubscription(
          subscriberId: subscriber.id,
          edition: 'online',
          planType: 'annual',
          durationYears: 1,
          startYear: 2026,
          startMonth: i <= 6 ? 1 : 2, // 2026-12 and 2027-01
        );
      }
    });

    final repository = DashboardRepository(
      database,
      clock: () => DateTime(2026, 12, 9),
    );

    await pumpDashboard(tester, repository: repository);
    await tester.pumpAndSettle();

    expect(find.text('12 expiring between Dec 2026 and Feb 2027'), findsOneWidget);
    expect(find.text('Reader 01'), findsOneWidget);
    expect(find.text('Reader 12'), findsNothing);

    final listScrollable = find.descendant(
      of: find.byType(ListView),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('Reader 12'),
      200,
      scrollable: listScrollable,
    );
    await tester.pumpAndSettle();

    expect(find.text('Reader 12'), findsOneWidget);
    await tester.tap(find.text('Reader 12'));
    await tester.pumpAndSettle();

    expect(
      find.text('Subscriber Details $lastSubscriberId'),
      findsOneWidget,
    );
  });
}
