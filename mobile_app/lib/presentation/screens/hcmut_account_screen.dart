import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:student_schedule_app/data/remote/api_client.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/providers/schedule_provider.dart';
import 'package:student_schedule_app/services/auth_service.dart';

class HcmutAccountScreen extends StatefulWidget {
  final AuthService? authService;

  const HcmutAccountScreen({super.key, this.authService});

  @override
  State<HcmutAccountScreen> createState() => _HcmutAccountScreenState();
}

class _HcmutAccountScreenState extends State<HcmutAccountScreen> {
  final _hcmutUserController = TextEditingController();
  final _hcmutPassController = TextEditingController();
  final _hcmutSemesterController = TextEditingController();

  bool _obscureHcmutPass = true;
  bool _syncingHcmut = false;
  bool _unlinkingHcmut = false;
  String? _statusMessage;
  bool _isError = false;

  @override
  void initState() {
    super.initState();
    final provider = context.read<ScheduleProvider>();
    final session = provider.session;
    if (session != null) {
      if (session.hcmutUsername != null) {
        _hcmutUserController.text = session.hcmutUsername!;
      }
    }
    _prefillFromLocalCreds(provider);
  }

  Future<void> _prefillFromLocalCreds(ScheduleProvider provider) async {
    final creds = await provider.getLocalHcmutCredentials();
    if (!mounted || creds == null) return;
    if (_hcmutUserController.text.trim().isEmpty) {
      _hcmutUserController.text = creds.username;
    }
  }

  @override
  void dispose() {
    _hcmutUserController.dispose();
    _hcmutPassController.dispose();
    _hcmutSemesterController.dispose();
    super.dispose();
  }

  Future<void> _linkAndSyncHcmut() async {
    final provider = context.read<ScheduleProvider>();
    final auth = widget.authService;
    if (!provider.hasMyBkLocalSync && auth == null) return;

    final l10n = AppLocalizations.of(context)!;
    final user = _hcmutUserController.text.trim();
    final pass = _hcmutPassController.text;
    final semester = _hcmutSemesterController.text.trim();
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
      if (provider.hasMyBkLocalSync) {
        final outcome = await provider.linkHcmutLocally(
          username: user,
          password: pass,
          semester: semester,
        );
        if (!mounted) return;
        if (!outcome.synced) {
          setState(() {
            _isError = true;
            _statusMessage = l10n.syncFailed(outcome.error ?? '');
          });
          return;
        }

        setState(() {
          _isError = false;
          _statusMessage = l10n.syncSuccess;
          _hcmutPassController.clear();
        });

        if (auth != null) {
          unawaited(
            auth
                .linkHcmut(
                  hcmutUsername: user,
                  hcmutPassword: pass,
                  hcmutSemester: semester,
                  syncNow: false,
                )
                .then((_) {})
                .catchError((_) {}),
          );
        }
      } else if (auth != null) {
        final res = await auth.linkHcmut(
          hcmutUsername: user,
          hcmutPassword: pass,
          hcmutSemester: semester,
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
      }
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
    final provider = context.read<ScheduleProvider>();
    final auth = widget.authService;
    if (!provider.hasMyBkLocalSync && auth == null) return;

    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _unlinkingHcmut = true;
      _statusMessage = null;
    });

    try {
      if (provider.hasMyBkLocalSync) {
        await provider.unlinkHcmutLocally();
        if (auth != null) {
          unawaited(auth.unlinkHcmut().then((_) {}).catchError((_) {}));
        }
      } else if (auth != null) {
        final updated = await auth.unlinkHcmut();
        await provider.updateSession(updated);
      }
      if (!mounted) return;
      setState(() {
        _isError = false;
        _statusMessage = l10n.hcmutNotLinked;
        _hcmutPassController.clear();
        _hcmutSemesterController.clear();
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

  String? _resolveCurrentSemester(ScheduleProvider provider) {
    final sessionSem = provider.session?.hcmutSemester?.trim();
    if (sessionSem != null && sessionSem.isNotEmpty) return sessionSem;
    for (final item in provider.schedules) {
      if (item.source == 'mybk' && item.semester.trim().isNotEmpty) {
        return item.semester.trim();
      }
    }
    for (final item in provider.schedules) {
      if (item.semester.trim().isNotEmpty) {
        return item.semester.trim();
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final provider = context.watch<ScheduleProvider>();
    final session = provider.session;
    final hasLinked = session?.hasHcmutLinked == true;
    final canInteract = provider.hasMyBkLocalSync || widget.authService != null;
    final currentSemester = _resolveCurrentSemester(provider);
    final semesterLabel = currentSemester != null
        ? l10n.hcmutSemesterCurrent(currentSemester)
        : l10n.hcmutSemester;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.hcmutAccountMenu)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: hasLinked
                          ? Colors.green.shade100
                          : scheme.surfaceContainerHighest,
                      child: Icon(
                        Icons.school_outlined,
                        color: hasLinked
                            ? Colors.green.shade800
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.hcmutIntegration,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            hasLinked
                                ? l10n.hcmutLinkedAs(
                                    session?.hcmutUsername ?? '',
                                  )
                                : l10n.hcmutNotLinked,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: hasLinked
                                  ? Colors.green.shade700
                                  : scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_statusMessage != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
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
            TextField(
              key: const Key('hcmut_username_field'),
              controller: _hcmutUserController,
              decoration: InputDecoration(
                labelText: l10n.hcmutUsername,
                prefixIcon: const Icon(Icons.person_outline),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('hcmut_password_field'),
              controller: _hcmutPassController,
              obscureText: _obscureHcmutPass,
              decoration: InputDecoration(
                labelText: l10n.hcmutPassword,
                prefixIcon: const Icon(Icons.lock_outline),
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
            const SizedBox(height: 14),
            TextField(
              key: const Key('hcmut_semester_field'),
              controller: _hcmutSemesterController,
              decoration: InputDecoration(
                labelText: semesterLabel,
                prefixIcon: const Icon(Icons.date_range_outlined),
              ),
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              key: const Key('hcmut_save_sync_button'),
              onPressed: !canInteract || _syncingHcmut
                  ? null
                  : _linkAndSyncHcmut,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              icon: _syncingHcmut
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync_rounded),
              label: Text(l10n.saveAndSyncHcmut),
            ),
            if (hasLinked) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const Key('hcmut_unlink_button'),
                onPressed: !canInteract || _unlinkingHcmut
                    ? null
                    : _unlinkHcmut,
                style: OutlinedButton.styleFrom(
                  foregroundColor: scheme.error,
                  side: BorderSide(color: scheme.error),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                icon: const Icon(Icons.link_off_rounded),
                label: Text(l10n.unlinkHcmut),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
