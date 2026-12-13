import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/providers/schedule_provider.dart';
import 'package:student_schedule_app/presentation/screens/change_password_screen.dart';
import 'package:student_schedule_app/presentation/screens/hcmut_account_screen.dart';
import 'package:student_schedule_app/presentation/screens/permissions_screen.dart';
import 'package:student_schedule_app/services/alarm_service.dart';
import 'package:student_schedule_app/services/auth_service.dart';
import 'package:student_schedule_app/services/update_service.dart';

class AccountDrawer extends StatefulWidget {
  final AuthService? authService;
  final AlarmService? alarmService;
  final VoidCallback onLoggedOut;

  const AccountDrawer({
    super.key,
    this.authService,
    this.alarmService,
    required this.onLoggedOut,
  });

  @override
  State<AccountDrawer> createState() => _AccountDrawerState();
}

class _AccountDrawerState extends State<AccountDrawer> {
  int _devTapCount = 0;
  bool _checkingLogout = false;

  Future<void> _openDeveloperServerDialog() async {
    final auth = widget.authService;
    if (auth == null) return;
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final currentUrl = await auth.resolveServerUrl();
    final isManual = await auth.hasCustomServerOverride();
    if (!mounted) return;

    final tempController = TextEditingController(text: currentUrl);
    final result = await showDialog<({bool reset, String? url})>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.developerServerSettings),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isManual
                  ? l10n.customServerModeActive
                  : l10n.autoServerModeActive,
              style: Theme.of(dialogContext).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            TextField(
              controller: tempController,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: l10n.serverUrl,
                hintText: 'https://...',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop((reset: true, url: null)),
            child: Text(l10n.resetToAuto),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext)
                    .pop((reset: false, url: tempController.text.trim())),
            child: Text(l10n.save),
          ),
        ],
      ),
    );
    tempController.dispose();
    if (!mounted || result == null) return;

    if (result.reset) {
      final autoUrl = await auth.resetToAutoServerUrl();
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('${l10n.autoServerModeActive}: $autoUrl')),
      );
    } else if (result.url != null && result.url!.isNotEmpty) {
      await auth.setServerUrl(result.url!);
      final normalized = await auth.getServerUrl();
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('${l10n.serverUrl}: $normalized')),
      );
    }
  }

  Future<void> _handleUpdateTap(AppUpdateService? service) async {
    if (service == null) return;
    if (service.state.status == UpdateStatus.checking) return;

    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    // Close the drawer via Navigator BEFORE checking/opening UpdateDialog so
    // popping the drawer route never dismisses UpdateDialog itself.
    if (navigator.canPop()) {
      navigator.pop();
    }

    if (service.state.availableRelease != null) {
      service.showAvailableDialog();
      return;
    }

    await service.checkForUpdate(silent: false);
    if (service.state.availableRelease != null) {
      if (!service.state.dialogVisible) {
        service.showAvailableDialog();
      }
      return;
    }

    if (service.state.status == UpdateStatus.upToDate) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            service.state.noReleasePublished
                ? l10n.noReleasePublished
                : l10n.upToDateMessage,
          ),
        ),
      );
    } else if (service.state.status == UpdateStatus.error &&
        service.state.errorMessage != null) {
      messenger.showSnackBar(
        SnackBar(content: Text(service.state.errorMessage!)),
      );
    }
  }

  Future<void> _handleLogout() async {
    if (_checkingLogout) return;
    final l10n = AppLocalizations.of(context)!;
    final provider = context.read<ScheduleProvider>();

    setState(() => _checkingLogout = true);
    bool isOnline;
    try {
      isOnline = widget.authService != null
          ? await widget.authService!.checkServerOnline()
          : !provider.isOffline;
    } finally {
      if (mounted) {
        setState(() => _checkingLogout = false);
      }
    }
    if (!mounted) return;

    if (!isOnline) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          key: const Key('logout_offline_dialog'),
          title: Text(l10n.logoutOfflineTitle),
          content: Text(l10n.logoutOfflineMessage),
          actions: [
            FilledButton(
              key: const Key('logout_offline_close'),
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(l10n.close),
            ),
          ],
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final dialogScheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          key: const Key('logout_confirm_dialog'),
          title: Text(l10n.areYouSure),
          content: Text(l10n.logoutConfirmMessage),
          actions: [
            TextButton(
              key: const Key('logout_confirm_no'),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.no),
            ),
            FilledButton(
              key: const Key('logout_confirm_yes'),
              style: FilledButton.styleFrom(
                backgroundColor: dialogScheme.error,
                foregroundColor: dialogScheme.onError,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.yes),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    final navigator = Navigator.of(context);
    await provider.logout();
    if (!mounted) return;
    if (navigator.canPop()) {
      navigator.pop();
    }
    widget.onLoggedOut();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final provider = context.watch<ScheduleProvider>();
    final session = provider.session;

    AppUpdateService? updateService;
    try {
      updateService = Provider.of<AppUpdateService>(context);
    } on ProviderNotFoundException {
      updateService = null;
    }

    final updateState = updateService?.state;
    final currentVersion = updateState?.currentVersion ?? '1.10.1';
    final isCheckingUpdate = updateState?.status == UpdateStatus.checking;

    String updateSubtitle = 'v$currentVersion';
    Color? updateSubtitleColor;
    if (updateState != null) {
      if (isCheckingUpdate) {
        updateSubtitle = 'v$currentVersion • ${l10n.checkingUpdates}';
      } else if (updateState.status == UpdateStatus.error &&
          updateState.errorMessage != null) {
        updateSubtitle = 'v$currentVersion • ${updateState.errorMessage!}';
        updateSubtitleColor = scheme.error;
      } else if (updateState.availableRelease != null) {
        updateSubtitle =
            'v$currentVersion • ${l10n.updateAvailableSummary(updateState.availableRelease!.versionName)}';
        updateSubtitleColor = Colors.green.shade700;
      } else if (updateState.noReleasePublished) {
        updateSubtitle = 'v$currentVersion • ${l10n.noReleasePublished}';
      } else if (updateState.status == UpdateStatus.upToDate) {
        updateSubtitle = 'v$currentVersion • ${l10n.upToDateMessage}';
        updateSubtitleColor = Colors.green.shade700;
      }
    }

    return Drawer(
      key: const Key('account_drawer'),
      child: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  GestureDetector(
                    key: const Key('drawer_account_header'),
                    onTap: widget.authService == null
                        ? null
                        : () {
                            _devTapCount += 1;
                            if (_devTapCount >= 5) {
                              _devTapCount = 0;
                              _openDeveloperServerDialog();
                            }
                          },
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 24,
                            backgroundColor: scheme.primaryContainer,
                            child: Icon(
                              Icons.person,
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  session?.username ?? l10n.accountTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                if (session?.email.isNotEmpty == true) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    session!.email,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  _ViewModeTile(
                    tileKey: const Key('drawer_view_day'),
                    icon: Icons.view_day_outlined,
                    title: l10n.viewDay,
                    selected: provider.viewMode == CalendarViewMode.day,
                    onTap: () {
                      provider.setViewMode(CalendarViewMode.day);
                      Navigator.of(context).pop();
                    },
                  ),
                  _ViewModeTile(
                    tileKey: const Key('drawer_view_week'),
                    icon: Icons.view_week_outlined,
                    title: l10n.viewWeek,
                    selected: provider.viewMode == CalendarViewMode.week,
                    onTap: () {
                      provider.setViewMode(CalendarViewMode.week);
                      Navigator.of(context).pop();
                    },
                  ),
                  _ViewModeTile(
                    tileKey: const Key('drawer_view_month'),
                    icon: Icons.calendar_view_month_outlined,
                    title: l10n.viewMonth,
                    selected: provider.viewMode == CalendarViewMode.month,
                    onTap: () {
                      provider.setViewMode(CalendarViewMode.month);
                      Navigator.of(context).pop();
                    },
                  ),
                  const Divider(height: 1),
                  ListTile(
                    key: const Key('drawer_hcmut_account'),
                    leading: const Icon(Icons.school_outlined),
                    title: Text(l10n.hcmutAccountMenu),
                    subtitle: Text(
                      session?.hasHcmutLinked == true
                          ? l10n.hcmutLinkedAs(session?.hcmutUsername ?? '')
                          : l10n.hcmutNotLinked,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      final navigator = Navigator.of(context);
                      navigator.pop();
                      navigator.push(
                        MaterialPageRoute<void>(
                          builder: (_) => HcmutAccountScreen(
                            authService: widget.authService,
                          ),
                        ),
                      );
                    },
                  ),
                  ListTile(
                    key: const Key('drawer_permissions'),
                    leading: const Icon(Icons.security_outlined),
                    title: Text(l10n.permissionsMenu),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      final navigator = Navigator.of(context);
                      navigator.pop();
                      navigator.push(
                        MaterialPageRoute<void>(
                          builder: (_) => PermissionsScreen(
                            alarmService: widget.alarmService,
                          ),
                        ),
                      );
                    },
                  ),
                  ListTile(
                    key: const Key('drawer_update'),
                    leading: const Icon(Icons.system_update_outlined),
                    title: Text(l10n.updateMenu),
                    subtitle: Text(
                      updateSubtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: updateSubtitleColor != null
                          ? TextStyle(color: updateSubtitleColor)
                          : null,
                    ),
                    trailing: isCheckingUpdate
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : null,
                    onTap: isCheckingUpdate
                        ? null
                        : () => _handleUpdateTap(updateService),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    key: const Key('drawer_change_password'),
                    leading: const Icon(Icons.lock_reset_outlined),
                    title: Text(l10n.changePasswordMenu),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      final navigator = Navigator.of(context);
                      navigator.pop();
                      navigator.push(
                        MaterialPageRoute<void>(
                          builder: (_) => ChangePasswordScreen(
                            authService: widget.authService,
                          ),
                        ),
                      );
                    },
                  ),
                  ListTile(
                    key: const Key('drawer_logout'),
                    leading: Icon(Icons.logout, color: scheme.error),
                    title: Text(
                      l10n.logout,
                      style: TextStyle(
                        color: scheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    trailing: _checkingLogout
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : null,
                    onTap: _checkingLogout ? null : _handleLogout,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ViewModeTile extends StatelessWidget {
  final Key tileKey;
  final IconData icon;
  final String title;
  final bool selected;
  final VoidCallback onTap;

  const _ViewModeTile({
    required this.tileKey,
    required this.icon,
    required this.title,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      key: tileKey,
      leading: Icon(icon, color: selected ? scheme.primary : null),
      title: Text(
        title,
        style: selected
            ? TextStyle(color: scheme.primary, fontWeight: FontWeight.bold)
            : null,
      ),
      selected: selected,
      trailing: selected
          ? Icon(Icons.check_rounded, color: scheme.primary, size: 20)
          : null,
      onTap: onTap,
    );
  }
}
