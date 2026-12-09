import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../data/repositories/subscriber_repository.dart';
import '../shared/loading_state.dart';
import '../shared/error_state.dart';
import '../shared/empty_state.dart';
import 'view_models/subscribers_view_model.dart';
import 'widgets/subscribers_toolbar.dart';
import 'widgets/pincode_lookup_card.dart';
import 'widgets/subscribers_table.dart';

class SubscribersPage extends ConsumerWidget {
  const SubscribersPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final model = ref.watch(subscribersViewModelProvider);
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) => SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SubscribersToolbar(
              search: model.search,
              onSearch: model.searchChanged,
            ),
            PincodeLookupCard(pincode: model.search),
            const SizedBox(height: 36),
            Wrap(
              spacing: 16,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SegmentedButton<SubscriberFilter>(
                  segments: const [
                    ButtonSegment(
                      value: SubscriberFilter.all,
                      label: Text('All'),
                    ),
                    ButtonSegment(
                      value: SubscriberFilter.active,
                      label: Text('Active'),
                    ),
                    ButtonSegment(
                      value: SubscriberFilter.expired,
                      label: Text('Expired'),
                    ),
                  ],
                  selected: {model.selectedFilter},
                  onSelectionChanged: (selection) =>
                      model.filterChanged(selection.single),
                ),
                SegmentedButton<SubscriberPlanFilter>(
                  segments: const [
                    ButtonSegment(
                      value: SubscriberPlanFilter.all,
                      label: Text('All'),
                    ),
                    ButtonSegment(
                      value: SubscriberPlanFilter.annual,
                      label: Text('Annual'),
                    ),
                    ButtonSegment(
                      value: SubscriberPlanFilter.multiYear,
                      label: Text('Multi-year'),
                    ),
                    ButtonSegment(
                      value: SubscriberPlanFilter.lifetime,
                      label: Text('Lifetime'),
                    ),
                  ],
                  selected: {model.selectedPlanFilter},
                  onSelectionChanged: (selection) =>
                      model.planFilterChanged(selection.single),
                ),
                SegmentedButton<SubscriberOriginFilter>(
                  segments: const [
                    ButtonSegment(
                      value: SubscriberOriginFilter.all,
                      label: Text('All'),
                    ),
                    ButtonSegment(
                      value: SubscriberOriginFilter.domestic,
                      label: Text('Domestic'),
                    ),
                    ButtonSegment(
                      value: SubscriberOriginFilter.foreign,
                      label: Text('Foreign'),
                    ),
                  ],
                  selected: {model.selectedOriginFilter},
                  onSelectionChanged: (selection) =>
                      model.originFilterChanged(selection.single),
                ),
                if (model.activePostalOffices.isNotEmpty)
                  SizedBox(
                    width: 240,
                    child: DropdownButtonFormField<int?>(
                      key: ValueKey(model.selectedPostalOfficeId),
                      initialValue: model.selectedPostalOfficeId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'Postal office',
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        suffixIcon: model.selectedPostalOfficeId != null
                            ? IconButton(
                                tooltip: 'Clear postal office filter',
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: () =>
                                    model.postalOfficeFilterChanged(null),
                              )
                            : null,
                      ),
                      items: [
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text('All postal offices'),
                        ),
                        for (final office in model.activePostalOffices)
                          DropdownMenuItem<int?>(
                            value: office.id,
                            child: Text(
                              office.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: model.postalOfficeFilterChanged,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 24),
            if (model.loading)
              const SizedBox(height: 160, child: LoadingState())
            else if (model.error != null)
              ErrorState(message: model.error!, onRetry: model.refresh)
            else if (model.total == 0)
              EmptyState(message: _emptyMessage(model))
            else
              SubscribersTable(
                model: model,
                onOpen: (id) => context.push('/subscribers/$id'),
              ),
          ],
        ),
      ),
    );
  }

  String _emptyMessage(SubscribersViewModel model) {
    if (model.search.trim().isNotEmpty) return 'No matching subscribers.';
    if (model.selectedPostalOfficeId != null) {
      final officeName =
          model.selectedPostalOffice?.name ?? 'selected postal office';
      return 'No subscribers found for $officeName.';
    }
    final origin = model.selectedOriginFilter;
    final status = model.selectedFilter;
    final plan = model.selectedPlanFilter;
    if (plan != SubscriberPlanFilter.all) {
      final planLabel = switch (plan) {
        SubscriberPlanFilter.annual => 'annual',
        SubscriberPlanFilter.multiYear => 'multi-year',
        SubscriberPlanFilter.lifetime => 'lifetime',
        SubscriberPlanFilter.all => '',
      };
      if (status == SubscriberFilter.expired) {
        return 'No expired subscribers with an active $planLabel plan.';
      }
      return switch (origin) {
        SubscriberOriginFilter.foreign =>
          'No active foreign $planLabel subscribers.',
        SubscriberOriginFilter.domestic =>
          'No active domestic $planLabel subscribers.',
        SubscriberOriginFilter.all => 'No active $planLabel subscribers.',
      };
    }
    if (origin == SubscriberOriginFilter.foreign) {
      return switch (status) {
        SubscriberFilter.all => 'No foreign subscribers.',
        SubscriberFilter.active => 'No active foreign subscribers.',
        SubscriberFilter.expired => 'No expired foreign subscribers.',
      };
    }
    if (origin == SubscriberOriginFilter.domestic) {
      return switch (status) {
        SubscriberFilter.all => 'No domestic subscribers.',
        SubscriberFilter.active => 'No active domestic subscribers.',
        SubscriberFilter.expired => 'No expired domestic subscribers.',
      };
    }
    return switch (status) {
      SubscriberFilter.all => 'Add your first subscriber to get started.',
      SubscriberFilter.active => 'No active subscribers.',
      SubscriberFilter.expired => 'No expired subscribers.',
    };
  }
}
