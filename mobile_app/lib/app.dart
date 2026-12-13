import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:student_schedule_app/core/theme/app_theme.dart';
import 'package:student_schedule_app/data/local/local_db.dart';
import 'package:student_schedule_app/data/local/secure_auth_store.dart';
import 'package:student_schedule_app/data/models/user_session.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/providers/schedule_provider.dart';
import 'package:student_schedule_app/presentation/screens/home_screen.dart';
import 'package:student_schedule_app/presentation/screens/login_screen.dart';
import 'package:student_schedule_app/services/alarm_service.dart';
import 'package:student_schedule_app/services/auth_service.dart';
import 'package:student_schedule_app/services/mybk_local_sync_service.dart';
import 'package:student_schedule_app/services/sync_service.dart';
import 'package:student_schedule_app/services/update_service.dart';

class StudentScheduleApp extends StatelessWidget {
  final AuthService authService;
  final SyncService syncService;
  final AlarmService alarmService;
  final LocalDb localDb;
  final SecureAuthStore? authStore;
  final MyBkLocalSyncService? mybkLocalSyncService;
  final ScheduleProvider? scheduleProviderOverride;
  final AppUpdateService? updateServiceOverride;
  final Locale? localeOverride;

  const StudentScheduleApp({
    super.key,
    required this.authService,
    required this.syncService,
    required this.alarmService,
    required this.localDb,
    this.authStore,
    this.mybkLocalSyncService,
    this.scheduleProviderOverride,
    this.updateServiceOverride,
    this.localeOverride,
  });

  @override
  Widget build(BuildContext context) {
    final app = MaterialApp(
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (ctx) => AppLocalizations.of(ctx)!.appTitle,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.system,
      locale: localeOverride,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      localeResolutionCallback: (locale, supportedLocales) {
        if (locale != null && locale.languageCode.toLowerCase() == 'vi') {
          return const Locale('vi');
        }
        return const Locale('en');
      },
      home: AuthGate(authService: authService, alarmService: alarmService),
    );

    return MultiProvider(
      providers: [
        if (scheduleProviderOverride != null)
          ChangeNotifierProvider<ScheduleProvider>.value(
            value: scheduleProviderOverride!,
          )
        else
          ChangeNotifierProvider<ScheduleProvider>(
            create: (_) {
              final effectiveStore = authStore ?? SecureAuthStore();
              return ScheduleProvider(
                localDb: localDb,
                syncService: syncService,
                alarmService: alarmService,
                authService: authService,
                authStore: effectiveStore,
                mybkLocalSyncService:
                    mybkLocalSyncService ??
                    MyBkLocalSyncService(
                      localDb: localDb,
                      authStore: effectiveStore,
                    ),
              );
            },
          ),
        if (updateServiceOverride != null)
          ChangeNotifierProvider<AppUpdateService>.value(
            value: updateServiceOverride!,
          )
        else
          ChangeNotifierProvider<AppUpdateService>(
            create: (_) => AppUpdateService(),
          ),
      ],
      child: app,
    );
  }
}

enum _AuthGateStage { loading, login, home }

class AuthGate extends StatefulWidget {
  final AuthService authService;
  final AlarmService alarmService;

  const AuthGate({
    super.key,
    required this.authService,
    required this.alarmService,
  });

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  _AuthGateStage _stage = _AuthGateStage.loading;
  bool _credentialsInvalidBanner = false;
  bool _permissionPromptChecked = false;

  @override
  void initState() {
    super.initState();
    _runAutoLogin();
  }

  Future<void> _maybePromptFirstLaunchPermissions() async {
    if (!mounted || _permissionPromptChecked) return;
    _permissionPromptChecked = true;

    try {
      final alreadyPrompted = await widget.authService.hasPromptedPermissions();
      if (alreadyPrompted || !mounted) return;

      final perms = await widget.alarmService.checkPermissions();
      if (!mounted) return;
      if (perms['allGranted'] == true) {
        await widget.authService.markPermissionsPrompted();
        return;
      }

      await widget.authService.markPermissionsPrompted();
      if (!mounted) return;

      final l10n = AppLocalizations.of(context)!;
      final shouldRequest = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          key: const Key('first_launch_permissions_dialog'),
          icon: const Icon(Icons.notifications_active_outlined, size: 32),
          title: Text(l10n.firstLaunchPermTitle),
          content: Text(l10n.firstLaunchPermMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.later),
            ),
            FilledButton(
              key: const Key('first_launch_grant_permissions_button'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.grantPermissions),
            ),
          ],
        ),
      );

      if (shouldRequest == true && mounted) {
        await widget.alarmService.requestPermissions();
      }
    } catch (_) {
      // Ignore permission prompt failures so startup never blocks.
    }
  }

  void _scheduleFirstLaunchPermissionPrompt() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _maybePromptFirstLaunchPermissions();
    });
  }

  Future<void> _runAutoLogin() async {
    final provider = context.read<ScheduleProvider>();
    final instantSession = await widget.authService.getInstantCachedSession();
    if (!mounted) return;

    if (instantSession != null) {
      await provider.initializeForSession(instantSession, syncOnline: false);
      if (!mounted) return;
      setState(() {
        _credentialsInvalidBanner = false;
        _stage = _AuthGateStage.home;
      });
      _scheduleFirstLaunchPermissionPrompt();
      unawaited(_verifySessionInBackground(instantSession.email));
      return;
    }

    final result = await widget.authService.tryAutoLogin();
    if (!mounted) return;

    switch (result.status) {
      case AutoLoginStatus.authenticatedOnline:
      case AutoLoginStatus.authenticatedOffline:
        await provider.initializeForSession(
          result.session!,
          syncOnline: result.status == AutoLoginStatus.authenticatedOnline,
        );
        if (!mounted) return;
        setState(() {
          _credentialsInvalidBanner = false;
          _stage = _AuthGateStage.home;
        });
        _scheduleFirstLaunchPermissionPrompt();
        break;
      case AutoLoginStatus.credentialsInvalid:
        setState(() {
          _credentialsInvalidBanner = true;
          _stage = _AuthGateStage.login;
        });
        _scheduleFirstLaunchPermissionPrompt();
        break;
      case AutoLoginStatus.noCredentials:
        setState(() {
          _credentialsInvalidBanner = false;
          _stage = _AuthGateStage.login;
        });
        _scheduleFirstLaunchPermissionPrompt();
        break;
    }
  }

  Future<void> _verifySessionInBackground(String expectedEmail) async {
    final provider = context.read<ScheduleProvider>();
    final result = await widget.authService.tryAutoLogin();
    if (!mounted || _stage != _AuthGateStage.home) return;

    final activeEmail = provider.session?.email.trim().toLowerCase();
    if (activeEmail != expectedEmail.trim().toLowerCase()) return;

    switch (result.status) {
      case AutoLoginStatus.authenticatedOnline:
        if (result.session != null) {
          await provider.applyVerifiedOnlineSession(result.session!);
        }
        break;
      case AutoLoginStatus.credentialsInvalid:
        await provider.logout();
        if (!mounted) return;
        setState(() {
          _credentialsInvalidBanner = true;
          _stage = _AuthGateStage.login;
        });
        break;
      case AutoLoginStatus.authenticatedOffline:
      case AutoLoginStatus.noCredentials:
        break;
    }
  }

  Future<void> _onAuthenticated(UserSession session) async {
    final provider = context.read<ScheduleProvider>();
    await provider.initializeForSession(session, syncOnline: true);
    if (!mounted) return;
    setState(() {
      _credentialsInvalidBanner = false;
      _stage = _AuthGateStage.home;
    });
  }

  void _onLoggedOut() {
    if (!mounted) return;
    setState(() {
      _credentialsInvalidBanner = false;
      _stage = _AuthGateStage.login;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    switch (_stage) {
      case _AuthGateStage.loading:
        return Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.calendar_month_rounded,
                  size: 64,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(height: 16),
                const CircularProgressIndicator(),
              ],
            ),
          ),
        );
      case _AuthGateStage.login:
        return LoginScreen(
          authService: widget.authService,
          onAuthenticated: _onAuthenticated,
          initialBannerMessage: _credentialsInvalidBanner
              ? l10n.storedCredentialsInvalid
              : null,
        );
      case _AuthGateStage.home:
        return HomeScreen(
          authService: widget.authService,
          alarmService: widget.alarmService,
          onLoggedOut: _onLoggedOut,
        );
    }
  }
}
