import 'package:material_ui/material_ui.dart';

import '../../../data/repositories/dashboard_repository.dart';
import 'dashboard_formatters.dart';

/// Displays active subscribers expiring within the upcoming renewal window.
class DashboardExpiringCard extends StatefulWidget {
  const DashboardExpiringCard({
    super.key,
    required this.stats,
    required this.onOpenSubscriber,
  });

  final DashboardStats stats;
  final ValueChanged<int> onOpenSubscriber;

  @override
  State<DashboardExpiringCard> createState() => _DashboardExpiringCardState();
}

class _DashboardExpiringCardState extends State<DashboardExpiringCard> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stats = widget.stats;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final startLabel = formatYearMonthLabel(stats.currentMonth, short: true);
    final endLabel = formatYearMonthLabel(
      stats.expiringWindowEndMonth,
      short: true,
    );

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Upcoming renewals', style: theme.textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(
                  '${stats.expiringSoonCount} expiring between $startLabel and $endLabel',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (stats.expiringSoonSubscribers.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('No subscriptions expiring in the next 3 months.'),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: Scrollbar(
                controller: _scrollController,
                thumbVisibility: true,
                child: ListView.separated(
                  controller: _scrollController,
                  shrinkWrap: true,
                  itemCount: stats.expiringSoonSubscribers.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final item = stats.expiringSoonSubscribers[index];
                    final isDueThisMonth =
                        item.expiryMonth == stats.currentMonth;
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 4,
                      ),
                      title: Text(
                        item.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        '${item.displayNumber} • ${formatEditionLabel(item.edition)} • '
                        '${formatPlanTypeLabel(item.planType)}'
                        '${item.isForeign ? ' • Foreign' : ''}',
                      ),
                      trailing: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: isDueThisMonth
                              ? scheme.errorContainer
                              : scheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          formatYearMonthLabel(item.expiryMonth, short: true),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: isDueThisMonth
                                ? scheme.onErrorContainer
                                : scheme.onSecondaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      onTap: () => widget.onOpenSubscriber(item.subscriberId),
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}
