import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/repositories/dashboard_repository.dart';
import '../providers/backup_provider.dart';
import 'dashboard/view_models/dashboard_view_model.dart';
import 'dashboard/widgets/dashboard_backup_card.dart';
import 'dashboard/widgets/dashboard_breakdown_card.dart';
import 'dashboard/widgets/dashboard_expiring_card.dart';
import 'dashboard/widgets/dashboard_formatters.dart';
import 'dashboard/widgets/dashboard_kpi_card.dart';
import 'shared/error_state.dart';
import 'shared/loading_state.dart';

class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final model = ref.watch(dashboardViewModelProvider);
    final backupCoordinator = ref.watch(backupCoordinatorProvider);

    return ListenableBuilder(
      listenable: model,
      builder: (context, _) => SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _DashboardHeader(model: model),
            const SizedBox(height: 24),
            if (model.loading && model.stats == null)
              const SizedBox(height: 220, child: LoadingState())
            else if (model.error != null && model.stats == null)
              ErrorState(message: model.error!, onRetry: model.refresh)
            else if (model.stats case final stats?) ...[
              if (model.error != null) ...[
                Text(
                  model.error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                const SizedBox(height: 16),
              ],
              _KpiSection(stats: stats),
              const SizedBox(height: 20),
              _DetailsGrid(
                stats: stats,
                onOpenSubscriber: (id) async {
                  await context.push('/subscribers/$id');
                  if (context.mounted) {
                    model.refresh();
                  }
                },
              ),
              const SizedBox(height: 20),
              ListenableBuilder(
                listenable: backupCoordinator,
                builder: (context, _) => DashboardBackupCard(
                  settings: backupCoordinator.settings,
                  onOpenSettings: () => context.go('/settings'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DashboardHeader extends StatelessWidget {
  const _DashboardHeader({required this.model});

  final DashboardViewModel model;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final stats = model.stats;

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      runSpacing: 12,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.dashboard, size: 30, color: scheme.primary),
            const SizedBox(width: 12),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Dashboard', style: theme.textTheme.headlineMedium),
                  if (stats != null)
                    Text(
                      'Overview for ${formatYearMonthLabel(stats.currentMonth)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: () => context.go('/subscribers'),
              icon: const Icon(Icons.people_outline, size: 18),
              label: const Text('View subscribers'),
            ),
            FilledButton.icon(
              onPressed: () => context.go('/mailing-list'),
              icon: const Icon(Icons.local_post_office_outlined, size: 18),
              label: const Text('Open mailing list'),
            ),
            IconButton(
              tooltip: 'Refresh dashboard',
              onPressed: model.loading ? null : model.refresh,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
      ],
    );
  }
}

class _KpiSection extends StatelessWidget {
  const _KpiSection({required this.stats});

  final DashboardStats stats;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasExpiringThisMonth = stats.expiringThisMonthCount > 0;
    final hasExpired = stats.expiredSubscribers > 0;

    final cards = [
      DashboardKpiCard(
        title: 'Active subscribers',
        value: stats.activeSubscribers,
        subtitle:
            '${stats.activeDomesticSubscribers} domestic • '
            '${stats.activeForeignSubscribers} foreign',
        icon: Icons.verified_outlined,
        accentColor: scheme.primary,
        containerColor: scheme.primaryContainer,
        onAccentColor: scheme.onPrimaryContainer,
      ),
      DashboardKpiCard(
        title: 'Expiring this month',
        value: stats.expiringThisMonthCount,
        subtitle: '${stats.expiringSoonCount} within 3 months',
        icon: Icons.event_outlined,
        accentColor: hasExpiringThisMonth ? scheme.tertiary : scheme.onSurface,
        containerColor: hasExpiringThisMonth
            ? scheme.tertiaryContainer
            : scheme.surfaceContainerHighest,
        onAccentColor: hasExpiringThisMonth
            ? scheme.onTertiaryContainer
            : scheme.onSurfaceVariant,
      ),
      DashboardKpiCard(
        title: 'Expired subscribers',
        value: stats.expiredSubscribers,
        subtitle: '${stats.archivedSubscriptions} archived subscriptions',
        icon: Icons.history_outlined,
        accentColor: hasExpired ? scheme.error : scheme.onSurface,
        containerColor: hasExpired
            ? scheme.errorContainer
            : scheme.surfaceContainerHighest,
        onAccentColor: hasExpired
            ? scheme.onErrorContainer
            : scheme.onSurfaceVariant,
      ),
    ];

    return _ResponsiveCardGrid(children: cards);
  }
}

class _DetailsGrid extends StatelessWidget {
  const _DetailsGrid({
    required this.stats,
    required this.onOpenSubscriber,
  });

  final DashboardStats stats;
  final ValueChanged<int> onOpenSubscriber;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 820) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: DashboardExpiringCard(
                  stats: stats,
                  onOpenSubscriber: onOpenSubscriber,
                ),
              ),
              const SizedBox(width: 20),
              Expanded(child: DashboardBreakdownCard(stats: stats)),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DashboardExpiringCard(
              stats: stats,
              onOpenSubscriber: onOpenSubscriber,
            ),
            const SizedBox(height: 20),
            DashboardBreakdownCard(stats: stats),
          ],
        );
      },
    );
  }
}

class _ResponsiveCardGrid extends StatelessWidget {
  const _ResponsiveCardGrid({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 16.0;
        final width = constraints.maxWidth;
        final columns = width >= 820
            ? 3
            : width >= 540
            ? 2
            : 1;
        final itemWidth = (width - spacing * (columns - 1)) / columns;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final child in children)
              SizedBox(width: itemWidth, child: child),
          ],
        );
      },
    );
  }
}
