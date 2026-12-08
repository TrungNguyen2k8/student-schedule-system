import 'package:flutter/material.dart';

import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/services/update_service.dart';

class UpdateDialog extends StatelessWidget {
  final AppUpdateState state;
  final VoidCallback onDownloadAndInstall;
  final VoidCallback onInstallReadyApk;
  final VoidCallback onCancelDownload;
  final VoidCallback onDismiss;

  const UpdateDialog({
    super.key,
    required this.state,
    required this.onDownloadAndInstall,
    required this.onInstallReadyApk,
    required this.onCancelDownload,
    required this.onDismiss,
  });

  static Future<void> show(
    BuildContext context, {
    required AppUpdateService updateService,
  }) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return ListenableBuilder(
          listenable: updateService,
          builder: (_, __) {
            final st = updateService.state;
            final isDownloading = st.status == UpdateStatus.downloading;
            return PopScope(
              canPop: !isDownloading,
              onPopInvokedWithResult: (didPop, _) {
                if (didPop) {
                  updateService.dismissDialog();
                }
              },
              child: UpdateDialog(
                state: st,
                onDownloadAndInstall: updateService.downloadAndInstall,
                onInstallReadyApk: updateService.installReadyApk,
                onCancelDownload: updateService.cancelDownload,
                onDismiss: () {
                  updateService.dismissDialog();
                  Navigator.of(dialogContext).maybePop();
                },
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final release = state.availableRelease;
    final isDownloading = state.status == UpdateStatus.downloading;
    final isReady = state.status == UpdateStatus.readyToInstall;
    final isError = state.status == UpdateStatus.error;

    final Color accent;
    if (isError) {
      accent = scheme.error;
    } else if (isDownloading) {
      accent = scheme.primary;
    } else if (isReady && state.needsInstallPermission) {
      accent = Colors.amber.shade700;
    } else {
      accent = Colors.green.shade600;
    }

    final String title;
    if (isError) {
      title = l10n.updateErrorTitle;
    } else if (isDownloading) {
      title = l10n.downloadingUpdateTitle;
    } else if (isReady && state.needsInstallPermission) {
      title = l10n.permissionRequiredTitle;
    } else if (isReady) {
      title = l10n.updateReadyTitle;
    } else {
      title = l10n.updateAvailableTitle;
    }

    final IconData headerIcon;
    if (isError) {
      headerIcon = Icons.error_outline_rounded;
    } else if (isReady) {
      headerIcon = Icons.check_circle_outline_rounded;
    } else if (isDownloading) {
      headerIcon = Icons.downloading_rounded;
    } else {
      headerIcon = Icons.system_update_rounded;
    }

    return Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: accent.withValues(alpha: 0.45), width: 1.2),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(headerIcon, color: accent, size: 22),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (release != null)
                        Text(
                          'v${state.currentVersion} → v${release.versionName}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: accent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                ),
                if (release != null && release.apkSizeBytes > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(50),
                    ),
                    child: Text(
                      AppUpdateProtocol.formatBytes(release.apkSizeBytes),
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
              ],
            ),
            if (release != null) ...[
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 150),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest.withValues(
                      alpha: 0.55,
                    ),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          release.releaseName,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          release.releaseNotes.isEmpty
                              ? l10n.defaultReleaseNotes
                              : release.releaseNotes,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            if (isDownloading) ...[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(50),
                child: LinearProgressIndicator(
                  minHeight: 8,
                  value: state.totalBytes > 0
                      ? (state.downloadProgressPercent / 100.0).clamp(0.0, 1.0)
                      : null,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${AppUpdateProtocol.formatBytes(state.downloadedBytes)} / ${AppUpdateProtocol.formatBytes(state.totalBytes)}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    '${state.downloadProgressPercent}%',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ],
            if (state.needsInstallPermission) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: Colors.amber.withValues(alpha: 0.5),
                  ),
                ),
                child: Text(
                  l10n.allowUnknownSourcesHint,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: Colors.amber.shade800,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            if (isError &&
                state.errorMessage != null &&
                state.errorMessage!.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.errorContainer.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: scheme.error.withValues(alpha: 0.4),
                  ),
                ),
                child: Text(
                  state.errorMessage!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onErrorContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            _buildActions(
              context,
              l10n,
              isDownloading,
              isReady,
              isError,
              release,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActions(
    BuildContext context,
    AppLocalizations l10n,
    bool isDownloading,
    bool isReady,
    bool isError,
    AppReleaseInfo? release,
  ) {
    if (isDownloading) {
      return OutlinedButton(
        key: const Key('update_cancel_download_btn'),
        onPressed: onCancelDownload,
        child: Text(l10n.cancelDownload),
      );
    }

    if (isReady) {
      return Row(
        children: [
          Expanded(
            child: OutlinedButton(
              key: const Key('update_later_btn'),
              onPressed: onDismiss,
              child: Text(l10n.later),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: FilledButton(
              key: const Key('update_install_btn'),
              onPressed: onInstallReadyApk,
              child: Text(
                state.needsInstallPermission
                    ? l10n.allowAndInstall
                    : l10n.installNow,
              ),
            ),
          ),
        ],
      );
    }

    if (isError) {
      return Row(
        children: [
          Expanded(
            child: OutlinedButton(
              key: const Key('update_close_btn'),
              onPressed: onDismiss,
              child: Text(l10n.close),
            ),
          ),
          if (release != null) ...[
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: FilledButton(
                key: const Key('update_retry_btn'),
                onPressed: onDownloadAndInstall,
                child: Text(l10n.retry),
              ),
            ),
          ],
        ],
      );
    }

    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            key: const Key('update_later_btn'),
            onPressed: onDismiss,
            child: Text(l10n.later),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: FilledButton.icon(
            key: const Key('update_now_btn'),
            onPressed: onDownloadAndInstall,
            icon: const Icon(Icons.download_rounded, size: 18),
            label: Text(l10n.updateNow),
          ),
        ),
      ],
    );
  }
}
