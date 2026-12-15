import 'package:flutter/material.dart';

import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/services/alarm_service.dart';

class PermissionsScreen extends StatefulWidget {
  final AlarmService? alarmService;

  const PermissionsScreen({super.key, this.alarmService});

  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends State<PermissionsScreen>
    with WidgetsBindingObserver {
  bool _checking = true;
  bool _requesting = false;
  Map<String, bool> _perms = const {
    'notifications': true,
    'exactAlarm': true,
    'fullScreenIntent': true,
    'dndAccess': false,
    'powerMenuAccessibility': false,
    'allGranted': true,
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshPermissions();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshPermissions();
    }
  }

  Future<void> _refreshPermissions() async {
    final alarm = widget.alarmService;
    if (alarm == null) {
      if (mounted) {
        setState(() {
          _checking = false;
        });
      }
      return;
    }
    final perms = await alarm.checkPermissions();
    if (!mounted) return;
    setState(() {
      _perms = perms;
      _checking = false;
    });
  }

  Future<void> _requestPermissions() async {
    final alarm = widget.alarmService;
    if (alarm == null) return;
    setState(() => _requesting = true);
    try {
      final perms = await alarm.requestPermissions();
      if (!mounted) return;
      setState(() {
        _perms = perms;
      });
    } finally {
      if (mounted) {
        setState(() => _requesting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final allGranted = _perms['allGranted'] == true;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.permissionsMenu)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Card(
              color: _checking
                  ? null
                  : (allGranted
                      ? Colors.green.withValues(alpha: 0.12)
                      : scheme.errorContainer),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          allGranted
                              ? Icons.verified_user_outlined
                              : Icons.gpp_maybe_outlined,
                          color:
                              allGranted ? Colors.green.shade700 : scheme.error,
                          size: 28,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            l10n.alarmPermissions,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (_checking)
                      const LinearProgressIndicator()
                    else
                      Text(
                        allGranted
                            ? l10n.permissionsGranted
                            : l10n.permissionsMissing,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: allGranted
                              ? Colors.green.shade800
                              : scheme.onErrorContainer,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Column(
                children: [
                  _PermissionTile(
                    icon: Icons.notifications_active_outlined,
                    title: l10n.permNotificationsTitle,
                    granted: _perms['notifications'] == true,
                    l10n: l10n,
                  ),
                  const Divider(height: 1),
                  _PermissionTile(
                    icon: Icons.alarm_outlined,
                    title: l10n.permExactAlarmTitle,
                    granted: _perms['exactAlarm'] == true,
                    l10n: l10n,
                  ),
                  const Divider(height: 1),
                  _PermissionTile(
                    icon: Icons.fullscreen_outlined,
                    title: l10n.permFullScreenTitle,
                    granted: _perms['fullScreenIntent'] == true,
                    l10n: l10n,
                  ),
                ],
              ),
            ),
            if (!allGranted && widget.alarmService != null) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const Key('permissions_grant_button'),
                onPressed: _requesting ? null : _requestPermissions,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                icon: _requesting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.security_outlined),
                label: Text(l10n.grantPermissions),
              ),
            ],
            const SizedBox(height: 16),
            Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.phonelink_lock_outlined,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                l10n.examPermissionsSectionTitle,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          l10n.examPermissionsAndroidNote,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  _ExamPermissionTile(
                    tileKey: const Key('perm_dnd_tile'),
                    buttonKey: const Key('perm_dnd_button'),
                    icon: Icons.do_not_disturb_on_outlined,
                    title: l10n.permDndTitle,
                    granted: _perms['dndAccess'] == true,
                    optional: false,
                    l10n: l10n,
                    onConfigure: widget.alarmService == null
                        ? null
                        : () => widget.alarmService!.openDndSettings(),
                  ),
                  const Divider(height: 1),
                  _ExamPermissionTile(
                    tileKey: const Key('perm_accessibility_tile'),
                    buttonKey: const Key('perm_accessibility_button'),
                    icon: Icons.power_settings_new_outlined,
                    title: l10n.permAccessibilityTitle,
                    granted: _perms['powerMenuAccessibility'] == true,
                    optional: true,
                    l10n: l10n,
                    onConfigure: widget.alarmService == null
                        ? null
                        : () =>
                            widget.alarmService!.openAccessibilitySettings(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            OutlinedButton.icon(
              key: const Key('permissions_refresh_button'),
              onPressed: _checking ? null : _refreshPermissions,
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              icon: const Icon(Icons.refresh_rounded),
              label: Text(l10n.refreshStatus),
            ),
          ],
        ),
      ),
    );
  }
}

class _PermissionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final bool granted;
  final AppLocalizations l10n;

  const _PermissionTile({
    required this.icon,
    required this.title,
    required this.granted,
    required this.l10n,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final statusColor = granted ? Colors.green.shade700 : scheme.error;

    return ListTile(
      leading: Icon(icon, color: statusColor),
      title: Text(title),
      trailing: Chip(
        avatar: Icon(
          granted ? Icons.check_circle_outline : Icons.warning_amber_rounded,
          size: 16,
          color: statusColor,
        ),
        label: Text(
          granted ? l10n.permStatusGranted : l10n.permStatusMissing,
          style: TextStyle(color: statusColor, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

class _ExamPermissionTile extends StatelessWidget {
  final Key tileKey;
  final Key buttonKey;
  final IconData icon;
  final String title;
  final bool granted;
  final bool optional;
  final AppLocalizations l10n;
  final VoidCallback? onConfigure;

  const _ExamPermissionTile({
    required this.tileKey,
    required this.buttonKey,
    required this.icon,
    required this.title,
    required this.granted,
    required this.optional,
    required this.l10n,
    required this.onConfigure,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final statusColor = granted
        ? Colors.green.shade700
        : (optional ? scheme.onSurfaceVariant : scheme.error);
    final statusLabel = granted
        ? l10n.permStatusGranted
        : (optional ? l10n.permStatusOptional : l10n.permStatusMissing);
    final statusIcon = granted
        ? Icons.check_circle_outline
        : (optional ? Icons.info_outline : Icons.warning_amber_rounded);

    return ListTile(
      key: tileKey,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: Icon(icon, color: statusColor),
      title: Text(title),
      subtitle: Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Chip(
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
            avatar: Icon(statusIcon, size: 16, color: statusColor),
            label: Text(
              statusLabel,
              style: TextStyle(color: statusColor, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      ),
      trailing: OutlinedButton(
        key: buttonKey,
        onPressed: onConfigure,
        child: Text(l10n.openSettingsAction),
      ),
    );
  }
}
