import 'package:material_ui/material_ui.dart';
import '../../../data/app_database.dart';
import '../../../data/repositories/subscriber_repository.dart';
import '../../../data/subscription_status.dart';

class SubscribersTableSource extends DataTableSource {
  SubscribersTableSource({
    required this.rows,
    required this.statuses,
    required this.offset,
    required this.total,
    required this.onOpen,
    required this.colorScheme,
    required this.textTheme,
  });
  final List<Subscriber> rows;
  final Map<int, SubscriberStatus> statuses;
  final int offset;
  final int total;
  final ValueChanged<int> onOpen;
  final ColorScheme colorScheme;
  final TextTheme textTheme;

  /// Formats a subscriber's pincode for table display, falling back to '—'.
  static String formatPincode(String? postalCode) {
    final trimmed = postalCode?.trim();
    return trimmed != null && trimmed.isNotEmpty ? trimmed : '—';
  }

  /// Normalizes and truncates a subscriber's postal address for compact hover display.
  static String formatHoverAddress(
    String? postalAddress, {
    int maxLength = 60,
  }) {
    final normalized =
        postalAddress?.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
    if (normalized.isEmpty) return '—';
    if (normalized.length <= maxLength) return normalized;
    if (maxLength <= 1) return '…';
    return '${normalized.substring(0, maxLength - 1).trimRight()}…';
  }

  DataCell _hoverCell({
    required InlineSpan tooltip,
    required Widget child,
  }) => DataCell(
    Tooltip(
      richMessage: tooltip,
      ignorePointer: true,
      constraints: const BoxConstraints(maxWidth: 320),
      decoration: BoxDecoration(
        color: colorScheme.inverseSurface,
        borderRadius: const BorderRadius.all(Radius.circular(4)),
      ),
      waitDuration: const Duration(milliseconds: 300),
      child: MetaData(
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          height: kMinInteractiveDimension,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: child,
          ),
        ),
      ),
    ),
  );
  @override
  DataRow? getRow(int index) {
    final local = index - offset;
    if (local < 0 || local >= rows.length) return null;
    final row = rows[local];
    final status =
        statuses[row.id] ??
        const SubscriberStatus(status: SubscriptionStatus.notSubscribed);
    final statusLabel = switch (status.status) {
      SubscriptionStatus.active => 'Active',
      SubscriptionStatus.expired => 'Expired',
      SubscriptionStatus.notSubscribed => 'Not Subscribed',
    };
    final statusBackground = switch (status.status) {
      SubscriptionStatus.active => colorScheme.primaryContainer,
      SubscriptionStatus.expired => colorScheme.errorContainer,
      SubscriptionStatus.notSubscribed => colorScheme.surfaceContainerHighest,
    };
    final statusForeground = switch (status.status) {
      SubscriptionStatus.active => colorScheme.onPrimaryContainer,
      SubscriptionStatus.expired => colorScheme.onErrorContainer,
      SubscriptionStatus.notSubscribed => colorScheme.onSurfaceVariant,
    };
    final tooltipBaseStyle =
        (textTheme.bodySmall ?? const TextStyle(fontSize: 12)).copyWith(
          color: colorScheme.onInverseSurface,
        );
    final hoverTooltip = TextSpan(
      style: tooltipBaseStyle,
      children: [
        TextSpan(
          text: '${row.displayNumber} · ${row.name}\n',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        TextSpan(text: formatHoverAddress(row.postalAddress)),
      ],
    );
    return DataRow.byIndex(
      index: index,
      onSelectChanged: (_) => onOpen(row.id),
      cells: [
        _hoverCell(
          tooltip: hoverTooltip,
          child: Text(row.displayNumber),
        ),
        _hoverCell(
          tooltip: hoverTooltip,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(row.name),
              if (row.isForeign) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    'Foreign',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSecondaryContainer,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        _hoverCell(
          tooltip: hoverTooltip,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: statusBackground,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              statusLabel,
              style: TextStyle(
                color: statusForeground,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        _hoverCell(
          tooltip: hoverTooltip,
          child: Text(status.expiryDate ?? '—'),
        ),
        _hoverCell(
          tooltip: hoverTooltip,
          child: Text(formatPincode(row.postalCode)),
        ),
      ],
    );
  }

  @override
  int get rowCount => total;
  @override
  bool get isRowCountApproximate => false;
  @override
  int get selectedRowCount => 0;
}
