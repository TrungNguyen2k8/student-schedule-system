import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/providers/schedule_provider.dart';
import 'package:student_schedule_app/presentation/widgets/account_drawer.dart';
import 'package:student_schedule_app/presentation/widgets/add_course_modal.dart';
import 'package:student_schedule_app/presentation/widgets/course_detail_modal.dart';
import 'package:student_schedule_app/presentation/widgets/day_week_grid.dart';
import 'package:student_schedule_app/presentation/widgets/month_grid.dart';
import 'package:student_schedule_app/presentation/widgets/top_clock_header.dart';
import 'package:student_schedule_app/presentation/widgets/upcoming_banner.dart';
import 'package:student_schedule_app/presentation/widgets/update_dialog.dart';
import 'package:student_schedule_app/services/alarm_service.dart';
import 'package:student_schedule_app/services/auth_service.dart';
import 'package:student_schedule_app/services/update_service.dart';

class HomeScreen extends StatefulWidget {
  final AuthService? authService;
  final AlarmService? alarmService;
  final VoidCallback? onLoggedOut;

  const HomeScreen({
    super.key,
    this.authService,
    this.alarmService,
    this.onLoggedOut,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  AppUpdateService? _updateService;
  bool _updateDialogOpen = false;
  bool _initialUpdateChecked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _setupUpdateService();
    });
  }

  void _setupUpdateService() {
    if (!mounted || _initialUpdateChecked) return;
    _initialUpdateChecked = true;

    AppUpdateService? service;
    try {
      service = Provider.of<AppUpdateService>(context, listen: false);
    } on ProviderNotFoundException {
      service = null;
    }
    if (service == null) return;

    _updateService = service;
    service.addListener(_onUpdateStateChanged);
    service.init().then((_) {
      if (mounted) {
        service?.checkForUpdate(silent: true);
      }
    });
  }

  void _onUpdateStateChanged() {
    final service = _updateService;
    if (!mounted || service == null) return;
    if (service.state.dialogVisible && !_updateDialogOpen) {
      if (_scaffoldKey.currentState?.isDrawerOpen == true) {
        _scaffoldKey.currentState?.closeDrawer();
      }
      _updateDialogOpen = true;
      UpdateDialog.show(context, updateService: service).whenComplete(() {
        _updateDialogOpen = false;
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _updateService?.refreshInstallPermissionOnResume();
      context.read<ScheduleProvider>().refreshOnResume();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _updateService?.removeListener(_onUpdateStateChanged);
    super.dispose();
  }

  void _openCourseDetail(BuildContext context, SessionInstance session) {
    CourseDetailModal.show(context, session: session);
  }

  Future<void> _handlePullToRefresh() async {
    final provider = context.read<ScheduleProvider>();
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);

    if (provider.hasMyBkLocalSync) {
      final serverSynced = await provider.syncWithServer(runMybkScrape: false);
      if (!mounted) return;
      final creds = await provider.getLocalHcmutCredentials();
      if (!mounted) return;
      if (creds == null) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                (serverSynced && !provider.isOffline)
                    ? l10n.syncSuccess
                    : l10n.hcmutNotLinked,
              ),
            ),
          );
        return;
      }

      final outcome = await provider.syncDirectlyWithMyBk(force: true);
      if (!mounted || outcome == null) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              outcome.synced
                  ? l10n.syncSuccess
                  : l10n.syncFailed(outcome.error ?? ''),
            ),
          ),
        );
      return;
    }

    await provider.syncWithServer(runMybkScrape: true);
    if (!mounted) return;
    final err = provider.lastSyncError;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(err != null ? l10n.syncFailed(err) : l10n.syncSuccess),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ScheduleProvider>();

    return Scaffold(
      key: _scaffoldKey,
      drawer: AccountDrawer(
        authService: widget.authService,
        alarmService: widget.alarmService,
        onLoggedOut: widget.onLoggedOut ?? () {},
      ),
      body: SafeArea(
        child: RefreshIndicator(
          key: const Key('home_pull_to_refresh'),
          onRefresh: _handlePullToRefresh,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverFillRemaining(
                hasScrollBody: true,
                child: Column(
                  children: [
                    TopClockHeader(
                      onAccountPressed: () =>
                          _scaffoldKey.currentState?.openDrawer(),
                      onAddPressed: () => AddCourseModal.show(context),
                    ),
                    if (provider.isSyncing)
                      const LinearProgressIndicator(minHeight: 2),
                    UpcomingBanner(
                      onTapSession: (session) =>
                          _openCourseDetail(context, session),
                    ),
                    Expanded(
                      child: provider.viewMode == CalendarViewMode.month
                          ? MonthGrid(
                              onSessionTap: (session) =>
                                  _openCourseDetail(context, session),
                            )
                          : DayWeekGrid(
                              onSessionTap: (session) =>
                                  _openCourseDetail(context, session),
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
