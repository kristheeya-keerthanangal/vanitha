import 'package:drift/drift.dart';

import '../app_database.dart';
import '../subscription_expiry.dart';
import '../subscription_status.dart';

/// Summary of an active subscriber whose subscription is expiring soon.
class ExpiringSubscriberItem {
  const ExpiringSubscriberItem({
    required this.subscriberId,
    required this.name,
    required this.expiryMonth,
    required this.edition,
    required this.planType,
    required this.isForeign,
  });

  final int subscriberId;
  final String name;
  final String expiryMonth;
  final String edition;
  final String planType;
  final bool isForeign;

  String get displayNumber => formatSubscriberNumber(subscriberId);
}

/// Aggregated statistics displayed on the dashboard screen.
class DashboardStats {
  const DashboardStats({
    required this.currentMonth,
    required this.expiringWindowEndMonth,
    required this.activeSubscribers,
    required this.expiredSubscribers,
    required this.archivedSubscriptions,
    required this.expiringThisMonthCount,
    required this.expiringSoonCount,
    required this.activeDomesticSubscribers,
    required this.activeForeignSubscribers,
    required this.annualPlanSubscribers,
    required this.multiYearPlanSubscribers,
    required this.lifetimePlanSubscribers,
    required this.newSubscribersThisMonth,
    required this.subscriptionsStartedThisMonth,
    required this.expiringSoonSubscribers,
  });

  final String currentMonth;
  final String expiringWindowEndMonth;

  final int activeSubscribers;
  final int expiredSubscribers;
  final int archivedSubscriptions;

  final int expiringThisMonthCount;
  final int expiringSoonCount;

  final int activeDomesticSubscribers;
  final int activeForeignSubscribers;

  final int annualPlanSubscribers;
  final int multiYearPlanSubscribers;
  final int lifetimePlanSubscribers;

  final int newSubscribersThisMonth;
  final int subscriptionsStartedThisMonth;

  final List<ExpiringSubscriberItem> expiringSoonSubscribers;
}

/// Computes read-only operational statistics for the dashboard.
class DashboardRepository {
  DashboardRepository(
    this._database, {
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final AppDatabase _database;
  final DateTime Function() _clock;

  /// Loads a consistent snapshot of dashboard statistics from the database.
  Future<DashboardStats> getDashboardStats({int? expiringLimit}) async {
    final now = _clock();
    final currentMonth = SubscriptionExpiry.formatMonth(now);
    final windowEndMonth = _addCalendarMonths(now, 2);

    return _database.transaction(() async {
      final subscribers = await (_database.select(
        _database.subscribers,
      )..where((row) => row.archivedAt.isNull())).get();

      final archivedSubscriptionsExpr = _database.subscriptions.id.count();
      final archivedSubscriptionsQuery =
          _database.selectOnly(_database.subscriptions).join([
              innerJoin(
                _database.subscribers,
                _database.subscribers.id.equalsExp(
                  _database.subscriptions.subscriberId,
                ),
              ),
            ])
            ..addColumns([archivedSubscriptionsExpr])
            ..where(_database.subscriptions.archivedAt.isNotNull());
      final archivedSubscriptions =
          (await archivedSubscriptionsQuery.getSingle()).read(
            archivedSubscriptionsExpr,
          ) ??
          0;

      final activeSubscriptions = await (_database.select(
        _database.subscriptions,
      )..where((row) => row.archivedAt.isNull())).get();

      final activeSubscriberIds = {for (final sub in subscribers) sub.id};
      final subscriptionsBySubscriber = <int, List<Subscription>>{};
      var subscriptionsStartedThisMonth = 0;

      for (final subscription in activeSubscriptions) {
        if (!activeSubscriberIds.contains(subscription.subscriberId)) continue;
        subscriptionsBySubscriber
            .putIfAbsent(subscription.subscriberId, () => [])
            .add(subscription);
        if (_monthPrefix(subscription.startDate) == currentMonth) {
          subscriptionsStartedThisMonth++;
        }
      }

      var activeCount = 0;
      var expiredCount = 0;
      var expiringThisMonthCount = 0;
      var expiringSoonCount = 0;
      var activeDomesticCount = 0;
      var activeForeignCount = 0;
      var annualCount = 0;
      var multiYearCount = 0;
      var lifetimeCount = 0;
      var newSubscribersThisMonth = 0;

      final expiringItems = <ExpiringSubscriberItem>[];

      for (final subscriber in subscribers) {
        if (_isCreatedInMonth(subscriber.createdAt, now, currentMonth)) {
          newSubscribersThisMonth++;
        }

        final subs = subscriptionsBySubscriber[subscriber.id] ?? const [];
        final status = SubscriptionStatusResolver.resolve(subs, today: now);

        switch (status) {
          case SubscriptionStatus.notSubscribed:
            continue;
          case SubscriptionStatus.expired:
            expiredCount++;
            continue;
          case SubscriptionStatus.active:
            activeCount++;
        }

        if (subscriber.isForeign) {
          activeForeignCount++;
        } else {
          activeDomesticCount++;
        }

        final latestSub = _latestSubscription(subs)!;
        switch (latestSub.planType) {
          case 'annual':
            annualCount++;
          case 'multi_year':
            multiYearCount++;
          case 'lifetime':
            lifetimeCount++;
        }

        final latestExpiryMonth = _monthPrefix(latestSub.expiryDate);
        if (latestExpiryMonth == currentMonth) {
          expiringThisMonthCount++;
        }
        if (latestExpiryMonth.compareTo(windowEndMonth) <= 0) {
          expiringSoonCount++;
          expiringItems.add(
            ExpiringSubscriberItem(
              subscriberId: subscriber.id,
              name: subscriber.name,
              expiryMonth: latestExpiryMonth,
              edition: latestSub.edition,
              planType: latestSub.planType,
              isForeign: subscriber.isForeign,
            ),
          );
        }
      }

      expiringItems.sort((a, b) {
        final byExpiry = a.expiryMonth.compareTo(b.expiryMonth);
        if (byExpiry != 0) return byExpiry;
        final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        if (byName != 0) return byName;
        return a.subscriberId.compareTo(b.subscriberId);
      });

      return DashboardStats(
        currentMonth: currentMonth,
        expiringWindowEndMonth: windowEndMonth,
        activeSubscribers: activeCount,
        expiredSubscribers: expiredCount,
        archivedSubscriptions: archivedSubscriptions,
        expiringThisMonthCount: expiringThisMonthCount,
        expiringSoonCount: expiringSoonCount,
        activeDomesticSubscribers: activeDomesticCount,
        activeForeignSubscribers: activeForeignCount,
        annualPlanSubscribers: annualCount,
        multiYearPlanSubscribers: multiYearCount,
        lifetimePlanSubscribers: lifetimeCount,
        newSubscribersThisMonth: newSubscribersThisMonth,
        subscriptionsStartedThisMonth: subscriptionsStartedThisMonth,
        expiringSoonSubscribers: expiringLimit == null
            ? expiringItems
            : expiringItems.take(expiringLimit).toList(),
      );
    });
  }

  static Subscription? _latestSubscription(List<Subscription> subs) {
    if (subs.isEmpty) return null;
    var best = subs.first;
    for (final sub in subs.skip(1)) {
      final byExpiry = _monthPrefix(
        sub.expiryDate,
      ).compareTo(_monthPrefix(best.expiryDate));
      if (byExpiry > 0) {
        best = sub;
        continue;
      }
      if (byExpiry == 0) {
        final byStart = _monthPrefix(
          sub.startDate,
        ).compareTo(_monthPrefix(best.startDate));
        if (byStart > 0 || (byStart == 0 && sub.id > best.id)) {
          best = sub;
        }
      }
    }
    return best;
  }

  static String _monthPrefix(String value) =>
      value.length >= 7 ? value.substring(0, 7) : value;

  static String _addCalendarMonths(DateTime date, int offsetMonths) {
    final totalMonths = date.year * 12 + (date.month - 1) + offsetMonths;
    final year = totalMonths ~/ 12;
    final month = totalMonths % 12 + 1;
    return '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';
  }

  static bool _isCreatedInMonth(
    String createdAt,
    DateTime now,
    String currentMonth,
  ) {
    final parsed = DateTime.tryParse(createdAt);
    if (parsed == null) {
      return _monthPrefix(createdAt) == currentMonth;
    }
    final utc = parsed.isUtc
        ? parsed
        : DateTime.utc(
            parsed.year,
            parsed.month,
            parsed.day,
            parsed.hour,
            parsed.minute,
            parsed.second,
            parsed.millisecond,
            parsed.microsecond,
          );
    final local = utc.toLocal();
    return local.year == now.year && local.month == now.month;
  }
}
