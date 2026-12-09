import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/repositories/subscriber_repository.dart';
import '../shared/empty_state.dart';
import '../shared/error_state.dart';
import '../shared/loading_state.dart';
import 'view_models/mailing_list_view_model.dart';
import 'widgets/mailing_preview_window.dart';

class MailingListPage extends ConsumerStatefulWidget {
  const MailingListPage({super.key});

  @override
  ConsumerState<MailingListPage> createState() => _MailingListPageState();
}

class _MailingListPageState extends ConsumerState<MailingListPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController = TabController(
    length: MailingListTab.values.length,
    vsync: this,
  );
  late final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final model = ref.watch(mailingListViewModelProvider);
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        if (!_tabController.indexIsChanging &&
            _tabController.index != model.activeTab.index) {
          _tabController.index = model.activeTab.index;
        }
        if (_searchController.text != model.selectionSearch) {
          _searchController.value = TextEditingValue(
            text: model.selectionSearch,
            selection: TextSelection.collapsed(
              offset: model.selectionSearch.length,
            ),
          );
        }
        final isSelectable = model.activeTab == MailingListTab.selectable;
        final visibleRows = isSelectable ? model.selectableRows : model.rows;

        return MailingPreviewWindow(
          model: model,
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.all(24),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Mailing list',
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Refresh mailing list',
                            onPressed: model.loading || model.outputBusy
                                ? null
                                : model.refresh,
                            icon: const Icon(Icons.refresh),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TabBar(
                        controller: _tabController,
                        onTap: (index) {
                          if (model.outputBusy) {
                            _tabController.index = model.activeTab.index;
                            return;
                          }
                          model.changeTab(MailingListTab.values[index]);
                        },
                        tabs: const [
                          Tab(text: 'Full List'),
                          Tab(text: 'Selectable List'),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _MailingSettings(model: model),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          FilledButton.icon(
                            onPressed: model.canPreview
                                ? model.previewPdf
                                : null,
                            icon: model.previewing
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.description_outlined),
                            label: Text(
                              model.previewing
                                  ? 'Generating list…'
                                  : isSelectable && model.selectedCount > 0
                                  ? 'Generate list (${model.selectedCount})'
                                  : 'Generate list',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (model.previewing)
                        Semantics(
                          liveRegion: true,
                          child: const Text(
                            'Generating PDF preview from the selected settings and subscribers…',
                          ),
                        ),
                      if (model.previewError != null) Text(model.previewError!),
                      if (model.previewInvalidated &&
                          !model.previewing &&
                          model.previewError == null &&
                          model.targetRows.isNotEmpty)
                        const Text(
                          'Preview cleared because settings or subscriber data changed. Select Generate list to regenerate.',
                        ),
                      if (model.fittingFailures.isNotEmpty)
                        Card(
                          color: Theme.of(context).colorScheme.errorContainer,
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  model.fittingFailures.length == 1
                                      ? '1 subscriber does not fit in the selected label.'
                                      : '${model.fittingFailures.length} subscribers do not fit in the selected label.',
                                ),
                                const Text(
                                  'PDF generation is blocked. Correct their details or choose a larger label. Text must fit at 8 pt or larger.',
                                ),
                                TextButton(
                                  onPressed: () => _showAffected(
                                    context,
                                    model,
                                    model.fittingFailures,
                                    'Text does not fit',
                                  ),
                                  child: const Text(
                                    'View subscribers that do not fit',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (!model.loading && model.error == null) ...[
                        const SizedBox(height: 24),
                        if (isSelectable && model.total > 0)
                          _SelectableControls(
                            model: model,
                            searchController: _searchController,
                          )
                        else
                          Text('Subscribers: ${model.total}'),
                        if (model.incompleteCount > 0) ...[
                          const SizedBox(height: 12),
                          Card(
                            color: Theme.of(context).colorScheme.errorContainer,
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isSelectable
                                        ? (model.incompleteCount == 1
                                              ? '1 selected subscriber has incomplete mailing details.'
                                              : '${model.incompleteCount} selected subscribers have incomplete mailing details.')
                                        : '${model.incompleteCount} subscribers have incomplete mailing details.',
                                  ),
                                  const Text(
                                    'An address or PIN code is missing or blank.',
                                  ),
                                  TextButton(
                                    onPressed: () => _showAffected(
                                      context,
                                      model,
                                      model.incompleteRows,
                                      'Incomplete mailing details',
                                    ),
                                    child: const Text(
                                      'View affected subscribers',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
              if (model.loading)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: LoadingState(),
                )
              else if (model.error != null)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: ErrorState(
                    message: model.error!,
                    onRetry: model.refresh,
                  ),
                )
              else if (model.total == 0)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    message: 'No subscribers in the mailing list.',
                  ),
                )
              else if (isSelectable && visibleRows.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    message: model.showSelectedOnly && model.selectedCount == 0
                        ? 'No subscribers selected.'
                        : 'No matching subscribers.',
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  sliver: SliverList.builder(
                    itemCount: visibleRows.length,
                    itemBuilder: (context, index) {
                      final entry = visibleRows[index];
                      if (isSelectable) {
                        return _SelectableMailingSubscriberTile(
                          entry: entry,
                          selected: model.isSelected(entry.subscriberId),
                          enabled: !model.outputBusy,
                          onToggle: () =>
                              model.toggleSubscriber(entry.subscriberId),
                          onOpenDetails: () => _openSubscriber(
                            context,
                            model,
                            entry.subscriberId,
                          ),
                        );
                      }
                      return _MailingSubscriberTile(
                        entry: entry,
                        onTap: () => _openSubscriber(
                          context,
                          model,
                          entry.subscriberId,
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _openSubscriber(
    BuildContext context,
    MailingListViewModel model,
    int id,
  ) async {
    await context.push('/subscribers/$id');
    if (context.mounted) await model.refresh();
  }

  Future<void> _showAffected(
    BuildContext context,
    MailingListViewModel model,
    List<MailingListEntry> affected,
    String title,
  ) async {
    final id = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$title (${affected.length})'),
        content: SizedBox(
          width: 520,
          height: 360,
          child: ListView.builder(
            itemCount: affected.length,
            itemBuilder: (context, index) => _MailingSubscriberTile(
              entry: affected[index],
              onTap: () =>
                  Navigator.of(context).pop(affected[index].subscriberId),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (id != null && context.mounted) {
      await _openSubscriber(context, model, id);
    }
  }
}

class _SelectableControls extends StatelessWidget {
  const _SelectableControls({
    required this.model,
    required this.searchController,
  });

  final MailingListViewModel model;
  final TextEditingController searchController;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        controller: searchController,
        enabled: !model.outputBusy,
        onChanged: model.changeSelectionSearch,
        decoration: InputDecoration(
          labelText: 'Search subscribers',
          hintText: 'Name, subscriber number, address, or PIN code',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: model.selectionSearch.isNotEmpty && !model.outputBusy
              ? IconButton(
                  tooltip: 'Clear search',
                  onPressed: () => model.changeSelectionSearch(''),
                  icon: const Icon(Icons.clear),
                )
              : null,
        ),
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('Selected: ${model.selectedCount} of ${model.total}'),
          FilterChip(
            label: const Text('Selected only'),
            selected: model.showSelectedOnly,
            onSelected: model.outputBusy ? null : model.toggleShowSelectedOnly,
          ),
          TextButton(
            onPressed: model.outputBusy || model.allVisibleSelected || model.selectableRows.isEmpty
                ? null
                : model.selectAllVisible,
            child: Text(
              model.selectionSearch.trim().isEmpty
                  ? 'Select all'
                  : 'Select all matching',
            ),
          ),
          TextButton(
            onPressed: model.outputBusy || model.selectedCount == 0
                ? null
                : model.clearSelection,
            child: const Text('Clear'),
          ),
        ],
      ),
    ],
  );
}

String _mailingSubtitle(MailingListEntry entry) =>
    '${entry.isAddressMissing ? 'Missing address' : entry.postalAddress}\n'
    '${entry.isPostalCodeMissing ? 'Missing PIN code' : entry.postalCode}';

class _SelectableMailingSubscriberTile extends StatelessWidget {
  const _SelectableMailingSubscriberTile({
    required this.entry,
    required this.selected,
    required this.enabled,
    required this.onToggle,
    required this.onOpenDetails,
  });

  final MailingListEntry entry;
  final bool selected;
  final bool enabled;
  final VoidCallback onToggle;
  final VoidCallback onOpenDetails;

  @override
  Widget build(BuildContext context) => ListTile(
    key: ValueKey('selectable_${entry.subscriberId}'),
    contentPadding: EdgeInsets.zero,
    leading: Checkbox(
      value: selected,
      onChanged: enabled ? (_) => onToggle() : null,
    ),
    title: Text('${entry.name} · ${entry.displayNumber}'),
    subtitle: Text(_mailingSubtitle(entry)),
    isThreeLine: true,
    trailing: IconButton(
      tooltip: 'View subscriber details',
      onPressed: onOpenDetails,
      icon: const Icon(Icons.chevron_right),
    ),
    onTap: enabled ? onToggle : null,
  );
}

class _MailingSubscriberTile extends StatelessWidget {
  const _MailingSubscriberTile({required this.entry, required this.onTap});

  final MailingListEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    key: ValueKey(entry.subscriberId),
    contentPadding: EdgeInsets.zero,
    title: Text(entry.name),
    subtitle: Text(_mailingSubtitle(entry)),
    isThreeLine: true,
    trailing: const Icon(Icons.chevron_right),
    onTap: onTap,
  );
}

class _MailingSettings extends StatelessWidget {
  const _MailingSettings({required this.model});

  final MailingListViewModel model;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 16,
    runSpacing: 16,
    children: [
      _setting<String>(
        label: 'Paper',
        value: 'A4',
        options: const {'A4': 'A4'},
      ),
      _setting<MailingOrientation>(
        label: 'Orientation',
        value: model.orientation,
        options: const {
          MailingOrientation.portrait: 'Portrait',
          MailingOrientation.landscape: 'Landscape',
        },
        onChanged: model.outputBusy ? null : model.changeOrientation,
      ),
      _setting<MailingLabelSize>(
        label: 'Label size',
        value: model.labelSize,
        options: {for (final size in MailingLabelSize.values) size: size.label},
        onChanged: model.outputBusy ? null : model.changeLabelSize,
      ),
      _setting<MailingOrdering>(
        label: 'Ordering',
        value: model.ordering,
        options: const {
          MailingOrdering.name: 'Name',
          MailingOrdering.postalCode: 'PIN code',
        },
        onChanged: model.outputBusy ? null : model.changeOrdering,
      ),
      _setting<MailingListFilter>(
        label: 'Subscription status',
        value: model.filter,
        options: const {
          MailingListFilter.active: 'Active',
          MailingListFilter.expiringInThreeMonths: 'Expiring in 3 months',
          MailingListFilter.expired: 'Expired',
          MailingListFilter.all: 'All',
        },
        onChanged: model.outputBusy ? null : model.changeFilter,
      ),
      _setting<int?>(
        label: 'Postal office',
        value: model.selectedPostalOfficeId,
        options: {
          null: 'All',
          for (final office in model.activePostalOffices) office.id: office.name,
        },
        onChanged: model.outputBusy ? null : model.changePostalOffice,
      ),
      _setting<String>(
        label: 'Font size',
        value: 'Automatic',
        options: const {'Automatic': 'Automatic'},
      ),
      _setting<bool>(
        label: 'Cutting guides',
        value: model.cuttingGuides,
        options: const {true: 'On', false: 'Off'},
        onChanged: model.outputBusy ? null : model.changeCuttingGuides,
      ),
    ],
  );

  Widget _setting<T>({
    required String label,
    required T value,
    required Map<T, String> options,
    ValueChanged<T>? onChanged,
  }) => SizedBox(
    width: 220,
    child: DropdownButtonFormField<T>(
      key: ValueKey('${label}_${value}_${options.keys.join(',')}'),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final option in options.entries)
          DropdownMenuItem(value: option.key, child: Text(option.value)),
      ],
      onChanged: onChanged == null
          ? null
          : (value) {
              if (value is T) onChanged(value);
            },
    ),
  );
}
