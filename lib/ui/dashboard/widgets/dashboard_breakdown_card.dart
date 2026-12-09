import 'package:material_ui/material_ui.dart';

import '../../../data/repositories/dashboard_repository.dart';
import 'dashboard_formatters.dart';

/// Displays active plan type distribution and current-month registration activity.
class DashboardBreakdownCard extends StatelessWidget {
  const DashboardBreakdownCard({super.key, required this.stats});

  final DashboardStats stats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final activeTotal = stats.activeSubscribers;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Plan mix & activity', style: theme.textTheme.titleLarge),
            const SizedBox(height: 16),
            _PlanBarRow(
              label: 'Annual (1 yr)',
              count: stats.annualPlanSubscribers,
              total: activeTotal,
              color: scheme.primary,
            ),
            const SizedBox(height: 12),
            _PlanBarRow(
              label: 'Multi-year',
              count: stats.multiYearPlanSubscribers,
              total: activeTotal,
              color: scheme.secondary,
            ),
            const SizedBox(height: 12),
            _PlanBarRow(
              label: 'Lifetime (15 yrs)',
              count: stats.lifetimePlanSubscribers,
              total: activeTotal,
              color: scheme.tertiary,
            ),
            const Divider(height: 28),
            Text(
              'Activity in ${formatYearMonthLabel(stats.currentMonth)}',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            _ActivityRow(
              label: 'New subscribers added',
              value: '${stats.newSubscribersThisMonth}',
            ),
            _ActivityRow(
              label: 'Subscriptions started / renewed',
              value: '${stats.subscriptionsStartedThisMonth}',
            ),
          ],
        ),
      ),
    );
  }
}

class _PlanBarRow extends StatelessWidget {
  const _PlanBarRow({
    required this.label,
    required this.count,
    required this.total,
    required this.color,
  });

  final String label;
  final int count;
  final int total;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fraction = total > 0 ? count / total : 0.0;
    final percent = total > 0 ? ((count * 100) / total).round() : 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
            Text(
              '$count ($percent%)',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: fraction,
            minHeight: 8,
            color: color,
            backgroundColor: theme.colorScheme.surfaceContainerHighest,
          ),
        ),
      ],
    );
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
          Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
