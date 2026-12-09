import 'package:material_ui/material_ui.dart';

import '../../../data/backup/backup_settings.dart';
import '../../shared/date_time_format.dart';

/// Compact status banner summarizing daily backup configuration and health.
class DashboardBackupCard extends StatelessWidget {
  const DashboardBackupCard({
    super.key,
    required this.settings,
    required this.onOpenSettings,
  });

  final BackupSettings settings;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final status = _resolveStatus(scheme);

    return Card(
      margin: EdgeInsets.zero,
      color: status.backgroundColor,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 16,
          runSpacing: 8,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(status.icon, color: status.foregroundColor, size: 20),
                const SizedBox(width: 12),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        status.title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: status.foregroundColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        status.subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: status.foregroundColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            TextButton(
              onPressed: onOpenSettings,
              style: TextButton.styleFrom(
                foregroundColor: status.foregroundColor,
              ),
              child: Text(status.actionLabel),
            ),
          ],
        ),
      ),
    );
  }

  _BackupVisualStatus _resolveStatus(ColorScheme scheme) {
    if (!settings.isEnabled) {
      return _BackupVisualStatus(
        icon: Icons.warning_amber_rounded,
        title: 'Daily backups are disabled',
        subtitle: 'Enable automatic backups in Settings to protect local data.',
        actionLabel: 'Open settings',
        backgroundColor: scheme.tertiaryContainer,
        foregroundColor: scheme.onTertiaryContainer,
      );
    }
    if (!settings.isConfigured) {
      return _BackupVisualStatus(
        icon: Icons.folder_off_outlined,
        title: 'Backup folder not configured',
        subtitle: 'Choose a backup directory in Settings for daily backups.',
        actionLabel: 'Configure',
        backgroundColor: scheme.tertiaryContainer,
        foregroundColor: scheme.onTertiaryContainer,
      );
    }
    if (settings.lastBackupStatus == 'failed') {
      final error = settings.lastBackupError?.trim();
      return _BackupVisualStatus(
        icon: Icons.error_outline,
        title: 'Last backup failed',
        subtitle: (error != null && error.isNotEmpty)
            ? error
            : 'Check backup folder permissions in Settings.',
        actionLabel: 'Open settings',
        backgroundColor: scheme.errorContainer,
        foregroundColor: scheme.onErrorContainer,
      );
    }
    if (settings.lastBackupDate != null) {
      final timestamp = settings.lastBackupTimestamp;
      final formatted = (timestamp != null && timestamp.isNotEmpty)
          ? formatIstDateTime(timestamp)
          : settings.lastBackupDate!;
      return _BackupVisualStatus(
        icon: Icons.verified_user_outlined,
        title: 'Backups active',
        subtitle: 'Last backup: $formatted',
        actionLabel: 'Open settings',
        backgroundColor: scheme.surfaceContainerHighest,
        foregroundColor: scheme.onSurface,
      );
    }
    return _BackupVisualStatus(
      icon: Icons.backup_outlined,
      title: 'Daily backups configured',
      subtitle: 'No backup recorded yet. Backups run automatically on exit.',
      actionLabel: 'Open settings',
      backgroundColor: scheme.surfaceContainerHighest,
      foregroundColor: scheme.onSurface,
    );
  }
}

class _BackupVisualStatus {
  const _BackupVisualStatus({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String actionLabel;
  final Color backgroundColor;
  final Color foregroundColor;
}
