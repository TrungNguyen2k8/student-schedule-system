import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:student_schedule_app/data/remote/api_client.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/providers/schedule_provider.dart';
import 'package:student_schedule_app/presentation/widgets/update_dialog.dart';
import 'package:student_schedule_app/services/alarm_service.dart';
import 'package:student_schedule_app/services/auth_service.dart';
import 'package:student_schedule_app/services/update_service.dart';

class AccountSheet extends StatefulWidget {
  final AuthService? authService;
  final AlarmService? alarmService;
  final VoidCallback onLoggedOut;

  const AccountSheet({
    super.key,
    this.authService,
    this.alarmService,
    required this.onLoggedOut,
  });

  static Future<void> show(
    BuildContext context, {
    AuthService? authService,
    AlarmService? alarmService,
    required VoidCallback onLoggedOut,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => AccountSheet(
        authService: authService,
        alarmService: alarmService,
        onLoggedOut: onLoggedOut,
      ),
    );
  }

  @override
  State<AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends State<AccountSheet> {
  final _serverUrlController = TextEditingController();
  final _hcmutUserController = TextEditingController();
  final _hcmutPassController = TextEditingController();
  final _hcmutSemesterController = TextEditingController();

  bool _obscureHcmutPass = true;
  bool _savingUrl = false;
  bool _syncingHcmut = false;
  bool _unlinkingHcmut = false;
  bool _checkingPerms = true;
  bool _allPermsGranted = true;
  String? _statusMessage;
  bool _isError = false;

  @override
  void initState() {
    super.initState();
    _initFields();
  }

  Future<void> _initFields() async {
    final provider = context.read<ScheduleProvider>();
    final session = provider.session;
    if (session != null) {
      if (session.hcmutUsername != null) {
        _hcmutUserController.text = session.hcmutUsername!;
      }
      if (session.hcmutSemester != null) {
        _hcmutSemesterController.text = session.hcmutSemester!;
      }
    }
    if (widget.authService != null) {
      final url = await widget.authService!.getServerUrl();
      if (mounted) _serverUrlController.text = url;
    }
    await _refreshPermissions();
  }

  Future<void> _refreshPermissions() async {
    final alarm = widget.alarmService;
    if (alarm == null) {
      if (mounted) {
        setState(() {
          _checkingPerms = false;
          _allPermsGranted = true;
        });
      }
      return;
    }
    final perms = await alarm.checkPermissions();
    if (!mounted) return;
    setState(() {
      _checkingPerms = false;
      _allPermsGranted = perms['allGranted'] == true;
    });
  }

  Future<void> _requestPermissions() async {
    final alarm = widget.alarmService;
    if (alarm == null) return;
    final perms = await alarm.requestPermissions();
    if (!mounted) return;
    setState(() {
      _allPermsGranted = perms['allGranted'] == true;
    });
  }

  Future<void> _saveServerUrl() async {
    final auth = widget.authService;
    if (auth == null) return;
    final url = _serverUrlController.text.trim();
    if (url.isEmpty) return;
    setState(() {
      _savingUrl = true;
      _statusMessage = null;
    });
    try {
      await auth.setServerUrl(url);
      final normalized = await auth.getServerUrl();
      if (!mounted) return;
      _serverUrlController.text = normalized;
      setState(() {
        _isError = false;
        _statusMessage =
            '${AppLocalizations.of(context)!.serverUrl}: $normalized';
      });
    } finally {
      if (mounted) {
        setState(() => _savingUrl = false);
      }
    }
  }

  Future<void> _linkAndSyncHcmut() async {
    final auth = widget.authService;
    if (auth == null) return;
    final l10n = AppLocalizations.of(context)!;
    final user = _hcmutUserController.text.trim();
    final pass = _hcmutPassController.text;
    if (user.isEmpty || pass.isEmpty) {
      setState(() {
        _isError = true;
        _statusMessage = l10n.requiredField;
      });
      return;
    }

    setState(() {
      _syncingHcmut = true;
      _statusMessage = null;
      _isError = false;
    });

    try {
      final provider = context.read<ScheduleProvider>();
      final res = await auth.linkHcmut(
        hcmutUsername: user,
        hcmutPassword: pass,
        hcmutSemester: _hcmutSemesterController.text.trim(),
        syncNow: true,
      );
      await provider.updateSession(res.user);
      await provider.syncWithServer(runMybkScrape: false);
      if (!mounted) return;
      final syncErr = res.syncResult?['error']?.toString();
      setState(() {
        if (syncErr != null && syncErr.isNotEmpty) {
          _isError = true;
          _statusMessage = l10n.syncFailed(syncErr);
        } else {
          _isError = false;
          _statusMessage = l10n.syncSuccess;
          _hcmutPassController.clear();
        }
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isError = true;
        _statusMessage = e.isNetworkError ? l10n.networkError : e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isError = true;
        _statusMessage = l10n.syncFailed(e.toString());
      });
    } finally {
      if (mounted) {
        setState(() => _syncingHcmut = false);
      }
    }
  }

  Future<void> _unlinkHcmut() async {
    final auth = widget.authService;
    if (auth == null) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _unlinkingHcmut = true;
      _statusMessage = null;
    });

    try {
      final provider = context.read<ScheduleProvider>();
      final updated = await auth.unlinkHcmut();
      await provider.updateSession(updated);
      if (!mounted) return;
      setState(() {
        _isError = false;
        _statusMessage = l10n.hcmutNotLinked;
        _hcmutPassController.clear();
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isError = true;
        _statusMessage = e.isNetworkError ? l10n.networkError : e.message;
      });
    } finally {
      if (mounted) {
        setState(() => _unlinkingHcmut = false);
      }
    }
  }

  Future<void> _handleLogout() async {
    final provider = context.read<ScheduleProvider>();
    await provider.logout();
    if (!mounted) return;
    Navigator.of(context).maybePop();
    widget.onLoggedOut();
  }

  @override
  void dispose() {
    _serverUrlController.dispose();
    _hcmutUserController.dispose();
    _hcmutPassController.dispose();
    _hcmutSemesterController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final provider = context.watch<ScheduleProvider>();
    final session = provider.session;
    final isOffline = provider.isOffline;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (context, scrollController) {
        return ListView(
          controller: scrollController,
          padding: EdgeInsets.fromLTRB(
            20,
            4,
            20,
            24 + MediaQuery.of(context).viewInsets.bottom,
          ),
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: scheme.primaryContainer,
                  child: Icon(Icons.person, color: scheme.onPrimaryContainer),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        session?.username ?? l10n.accountTitle,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (session?.email.isNotEmpty == true)
                        Text(
                          session!.email,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                Chip(
                  avatar: Icon(
                    isOffline ? Icons.cloud_off : Icons.cloud_done_outlined,
                    size: 16,
                    color: isOffline
                        ? Colors.amber.shade800
                        : Colors.green.shade700,
                  ),
                  label: Text(
                    isOffline ? l10n.offlineStatus : l10n.onlineStatus,
                  ),
                ),
              ],
            ),
            if (_statusMessage != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _isError
                      ? scheme.errorContainer
                      : scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _statusMessage!,
                  style: TextStyle(
                    color: _isError
                        ? scheme.onErrorContainer
                        : scheme.onPrimaryContainer,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 20),
            if (widget.authService != null) ...[
              Text(
                l10n.serverUrl,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _serverUrlController,
                      keyboardType: TextInputType.url,
                      decoration: InputDecoration(
                        hintText: 'http://192.168.1.x:8000',
                        isDense: true,
                        labelText: l10n.serverUrl,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    onPressed: _savingUrl ? null : _saveServerUrl,
                    child: Text(l10n.save),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.school_outlined, color: scheme.primary),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              l10n.hcmutIntegration,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        session?.hasHcmutLinked == true
                            ? l10n.hcmutLinkedAs(session?.hcmutUsername ?? '')
                            : l10n.hcmutNotLinked,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: session?.hasHcmutLinked == true
                              ? Colors.green.shade700
                              : scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _hcmutUserController,
                        decoration: InputDecoration(
                          labelText: l10n.hcmutUsername,
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _hcmutPassController,
                        obscureText: _obscureHcmutPass,
                        decoration: InputDecoration(
                          labelText: l10n.hcmutPassword,
                          isDense: true,
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscureHcmutPass
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            onPressed: () {
                              setState(() {
                                _obscureHcmutPass = !_obscureHcmutPass;
                              });
                            },
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _hcmutSemesterController,
                        decoration: InputDecoration(
                          labelText: l10n.hcmutSemester,
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton(
                              onPressed: _syncingHcmut
                                  ? null
                                  : _linkAndSyncHcmut,
                              child: _syncingHcmut
                                  ? const SizedBox(
                                      height: 18,
                                      width: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Text(l10n.saveAndSyncHcmut),
                            ),
                          ),
                          if (session?.hasHcmutLinked == true) ...[
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: _unlinkingHcmut ? null : _unlinkHcmut,
                              child: Text(l10n.unlinkHcmut),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.alarm_on_outlined, color: scheme.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            l10n.alarmPermissions,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_checkingPerms)
                      const LinearProgressIndicator()
                    else
                      Text(
                        _allPermsGranted
                            ? l10n.permissionsGranted
                            : l10n.permissionsMissing,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: _allPermsGranted
                              ? Colors.green.shade700
                              : scheme.error,
                        ),
                      ),
                    if (!_allPermsGranted && widget.alarmService != null) ...[
                      const SizedBox(height: 10),
                      FilledButton.tonalIcon(
                        onPressed: _requestPermissions,
                        icon: const Icon(Icons.security_outlined),
                        label: Text(l10n.grantPermissions),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            _buildUpdateSection(context, l10n, theme, scheme),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              key: const Key('logout_button'),
              onPressed: _handleLogout,
              style: OutlinedButton.styleFrom(
                foregroundColor: scheme.error,
                side: BorderSide(color: scheme.error),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              icon: const Icon(Icons.logout),
              label: Text(l10n.logout),
            ),
          ],
        );
      },
    );
  }

  Widget _buildUpdateSection(
    BuildContext context,
    AppLocalizations l10n,
    ThemeData theme,
    ColorScheme scheme,
  ) {
    AppUpdateService? updateService;
    try {
      updateService = Provider.of<AppUpdateService>(context);
    } on ProviderNotFoundException {
      updateService = null;
    }
    if (updateService == null) {
      return const SizedBox.shrink();
    }

    final st = updateService.state;
    final isChecking = st.status == UpdateStatus.checking;
    String statusText;
    Color statusColor = scheme.onSurfaceVariant;

    if (isChecking) {
      statusText = l10n.checkingUpdates;
    } else if (st.status == UpdateStatus.error && st.errorMessage != null) {
      statusText = st.errorMessage!;
      statusColor = scheme.error;
    } else if (st.availableRelease != null) {
      statusText = l10n.updateAvailableSummary(
        st.availableRelease!.versionName,
      );
      statusColor = Colors.green.shade700;
    } else if (st.noReleasePublished) {
      statusText = l10n.noReleasePublished;
    } else if (st.status == UpdateStatus.upToDate) {
      statusText = l10n.upToDateMessage;
      statusColor = Colors.green.shade700;
    } else {
      statusText = l10n.currentVersionLabel(st.currentVersion);
    }

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.system_update_outlined, color: scheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.appUpdates,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  Text(
                    'v${st.currentVersion}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                statusText,
                style: theme.textTheme.bodySmall?.copyWith(color: statusColor),
              ),
              const SizedBox(height: 10),
              FilledButton.tonalIcon(
                key: const Key('check_updates_button'),
                onPressed: isChecking
                    ? null
                    : () async {
                        await updateService!.checkForUpdate(silent: false);
                        if (!context.mounted) return;
                        if (updateService.state.availableRelease != null &&
                            !updateService.state.dialogVisible) {
                          updateService.showAvailableDialog();
                        }
                      },
                icon: isChecking
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded),
                label: Text(
                  isChecking ? l10n.checkingUpdates : l10n.checkForUpdates,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
