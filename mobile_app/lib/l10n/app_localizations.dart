import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_vi.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
      : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('vi')
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'BK Cal'**
  String get appTitle;

  /// No description provided for @weekLabel.
  ///
  /// In en, this message translates to:
  /// **'Week'**
  String get weekLabel;

  /// No description provided for @weekWeekday.
  ///
  /// In en, this message translates to:
  /// **'Week {week}, {weekday}'**
  String weekWeekday(int week, String weekday);

  /// No description provided for @weekdayMon.
  ///
  /// In en, this message translates to:
  /// **'Monday'**
  String get weekdayMon;

  /// No description provided for @weekdayTue.
  ///
  /// In en, this message translates to:
  /// **'Tuesday'**
  String get weekdayTue;

  /// No description provided for @weekdayWed.
  ///
  /// In en, this message translates to:
  /// **'Wednesday'**
  String get weekdayWed;

  /// No description provided for @weekdayThu.
  ///
  /// In en, this message translates to:
  /// **'Thursday'**
  String get weekdayThu;

  /// No description provided for @weekdayFri.
  ///
  /// In en, this message translates to:
  /// **'Friday'**
  String get weekdayFri;

  /// No description provided for @weekdaySat.
  ///
  /// In en, this message translates to:
  /// **'Saturday'**
  String get weekdaySat;

  /// No description provided for @weekdaySun.
  ///
  /// In en, this message translates to:
  /// **'Sunday'**
  String get weekdaySun;

  /// No description provided for @inMinutes.
  ///
  /// In en, this message translates to:
  /// **'in {minutes} minutes'**
  String inMinutes(int minutes);

  /// No description provided for @inOneMinute.
  ///
  /// In en, this message translates to:
  /// **'in 1 minute'**
  String get inOneMinute;

  /// No description provided for @upcomingClassTitle.
  ///
  /// In en, this message translates to:
  /// **'Upcoming Class'**
  String get upcomingClassTitle;

  /// No description provided for @viewDay.
  ///
  /// In en, this message translates to:
  /// **'Day'**
  String get viewDay;

  /// No description provided for @viewWeek.
  ///
  /// In en, this message translates to:
  /// **'Week'**
  String get viewWeek;

  /// No description provided for @viewMonth.
  ///
  /// In en, this message translates to:
  /// **'Month'**
  String get viewMonth;

  /// No description provided for @areYouSure.
  ///
  /// In en, this message translates to:
  /// **'Are you sure?'**
  String get areYouSure;

  /// No description provided for @deleteSessionConfirm.
  ///
  /// In en, this message translates to:
  /// **'Do you want to remove this class session?'**
  String get deleteSessionConfirm;

  /// No description provided for @deleteCourseConfirm.
  ///
  /// In en, this message translates to:
  /// **'Do you want to delete this course?'**
  String get deleteCourseConfirm;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @no.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get no;

  /// No description provided for @yes.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get yes;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @undo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get undo;

  /// No description provided for @sessionDeleted.
  ///
  /// In en, this message translates to:
  /// **'Class session deleted'**
  String get sessionDeleted;

  /// No description provided for @courseDeleted.
  ///
  /// In en, this message translates to:
  /// **'Course deleted'**
  String get courseDeleted;

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @addCourse.
  ///
  /// In en, this message translates to:
  /// **'Add Course'**
  String get addCourse;

  /// No description provided for @courseDetails.
  ///
  /// In en, this message translates to:
  /// **'Course Details'**
  String get courseDetails;

  /// No description provided for @subjectName.
  ///
  /// In en, this message translates to:
  /// **'Subject Name'**
  String get subjectName;

  /// No description provided for @courseCode.
  ///
  /// In en, this message translates to:
  /// **'Course Code'**
  String get courseCode;

  /// No description provided for @room.
  ///
  /// In en, this message translates to:
  /// **'Room'**
  String get room;

  /// No description provided for @campus.
  ///
  /// In en, this message translates to:
  /// **'Campus'**
  String get campus;

  /// No description provided for @groupSection.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get groupSection;

  /// No description provided for @instructor.
  ///
  /// In en, this message translates to:
  /// **'Instructor'**
  String get instructor;

  /// No description provided for @credits.
  ///
  /// In en, this message translates to:
  /// **'Credits'**
  String get credits;

  /// No description provided for @dayOfWeek.
  ///
  /// In en, this message translates to:
  /// **'Day of Week'**
  String get dayOfWeek;

  /// No description provided for @startTime.
  ///
  /// In en, this message translates to:
  /// **'Start Time'**
  String get startTime;

  /// No description provided for @endTime.
  ///
  /// In en, this message translates to:
  /// **'End Time'**
  String get endTime;

  /// No description provided for @specificWeeks.
  ///
  /// In en, this message translates to:
  /// **'Specific Weeks (comma-separated)'**
  String get specificWeeks;

  /// No description provided for @color.
  ///
  /// In en, this message translates to:
  /// **'Color'**
  String get color;

  /// No description provided for @alarmReminder.
  ///
  /// In en, this message translates to:
  /// **'Two-Tier Alarm Reminder'**
  String get alarmReminder;

  /// No description provided for @alarmLeadTime.
  ///
  /// In en, this message translates to:
  /// **'Reminder Lead Time'**
  String get alarmLeadTime;

  /// No description provided for @minutesBefore.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min before'**
  String minutesBefore(int minutes);

  /// No description provided for @loginTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign In'**
  String get loginTitle;

  /// No description provided for @registerTitle.
  ///
  /// In en, this message translates to:
  /// **'Create Account'**
  String get registerTitle;

  /// No description provided for @emailOrUsername.
  ///
  /// In en, this message translates to:
  /// **'Email or Username'**
  String get emailOrUsername;

  /// No description provided for @email.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get email;

  /// No description provided for @username.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get username;

  /// No description provided for @password.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get password;

  /// No description provided for @serverUrl.
  ///
  /// In en, this message translates to:
  /// **'Server URL'**
  String get serverUrl;

  /// No description provided for @signIn.
  ///
  /// In en, this message translates to:
  /// **'Sign In'**
  String get signIn;

  /// No description provided for @register.
  ///
  /// In en, this message translates to:
  /// **'Register'**
  String get register;

  /// No description provided for @createAccountPrompt.
  ///
  /// In en, this message translates to:
  /// **'Don\'t have an account? Register'**
  String get createAccountPrompt;

  /// No description provided for @haveAccountPrompt.
  ///
  /// In en, this message translates to:
  /// **'Already have an account? Sign In'**
  String get haveAccountPrompt;

  /// No description provided for @storedCredentialsInvalid.
  ///
  /// In en, this message translates to:
  /// **'Saved credentials failed or your password changed. Please sign in again.'**
  String get storedCredentialsInvalid;

  /// No description provided for @loginFailed.
  ///
  /// In en, this message translates to:
  /// **'Invalid email/username or password.'**
  String get loginFailed;

  /// No description provided for @networkError.
  ///
  /// In en, this message translates to:
  /// **'Unable to reach server. Check your Server URL or network connection.'**
  String get networkError;

  /// No description provided for @accountTitle.
  ///
  /// In en, this message translates to:
  /// **'Account & Settings'**
  String get accountTitle;

  /// No description provided for @onlineStatus.
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get onlineStatus;

  /// No description provided for @offlineStatus.
  ///
  /// In en, this message translates to:
  /// **'Offline Mode'**
  String get offlineStatus;

  /// No description provided for @hcmutIntegration.
  ///
  /// In en, this message translates to:
  /// **'Optional HCMUT Account Integration'**
  String get hcmutIntegration;

  /// No description provided for @hcmutUsername.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get hcmutUsername;

  /// No description provided for @hcmutPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get hcmutPassword;

  /// No description provided for @hcmutSemester.
  ///
  /// In en, this message translates to:
  /// **'Semester (optional)'**
  String get hcmutSemester;

  /// No description provided for @hcmutSemesterCurrent.
  ///
  /// In en, this message translates to:
  /// **'Semester (optional, current: {semester})'**
  String hcmutSemesterCurrent(String semester);

  /// No description provided for @saveAndSyncHcmut.
  ///
  /// In en, this message translates to:
  /// **'Save & Sync'**
  String get saveAndSyncHcmut;

  /// No description provided for @unlinkHcmut.
  ///
  /// In en, this message translates to:
  /// **'Unlink'**
  String get unlinkHcmut;

  /// No description provided for @hcmutLinkedAs.
  ///
  /// In en, this message translates to:
  /// **'Linked as: {username}'**
  String hcmutLinkedAs(String username);

  /// No description provided for @hcmutNotLinked.
  ///
  /// In en, this message translates to:
  /// **'Not linked'**
  String get hcmutNotLinked;

  /// No description provided for @alarmPermissions.
  ///
  /// In en, this message translates to:
  /// **'Alarm & Notification Permissions'**
  String get alarmPermissions;

  /// No description provided for @permissionsGranted.
  ///
  /// In en, this message translates to:
  /// **'All two-tier alarm permissions granted.'**
  String get permissionsGranted;

  /// No description provided for @permissionsMissing.
  ///
  /// In en, this message translates to:
  /// **'Exact alarm, notification, or full-screen intent permission is missing. Lock-screen alarms may not ring.'**
  String get permissionsMissing;

  /// No description provided for @grantPermissions.
  ///
  /// In en, this message translates to:
  /// **'Grant Alarm Permissions'**
  String get grantPermissions;

  /// No description provided for @logout.
  ///
  /// In en, this message translates to:
  /// **'Log Out'**
  String get logout;

  /// No description provided for @noClassesDay.
  ///
  /// In en, this message translates to:
  /// **'No classes scheduled for this day'**
  String get noClassesDay;

  /// No description provided for @today.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get today;

  /// No description provided for @requiredField.
  ///
  /// In en, this message translates to:
  /// **'This field is required'**
  String get requiredField;

  /// No description provided for @invalidTimeRange.
  ///
  /// In en, this message translates to:
  /// **'End time must be after start time'**
  String get invalidTimeRange;

  /// No description provided for @invalidWeeks.
  ///
  /// In en, this message translates to:
  /// **'Enter valid ISO week numbers (1-53)'**
  String get invalidWeeks;

  /// No description provided for @saveServerUrl.
  ///
  /// In en, this message translates to:
  /// **'Save Server URL'**
  String get saveServerUrl;

  /// No description provided for @syncSuccess.
  ///
  /// In en, this message translates to:
  /// **'Schedule synchronized'**
  String get syncSuccess;

  /// No description provided for @syncFailed.
  ///
  /// In en, this message translates to:
  /// **'Sync failed: {error}'**
  String syncFailed(String error);

  /// No description provided for @semester.
  ///
  /// In en, this message translates to:
  /// **'Semester'**
  String get semester;

  /// No description provided for @weeksLabel.
  ///
  /// In en, this message translates to:
  /// **'Weeks'**
  String get weeksLabel;

  /// No description provided for @timeLabel.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get timeLabel;

  /// No description provided for @examTypeLabel.
  ///
  /// In en, this message translates to:
  /// **'Exam Type'**
  String get examTypeLabel;

  /// No description provided for @examDateLabel.
  ///
  /// In en, this message translates to:
  /// **'Exam Date'**
  String get examDateLabel;

  /// No description provided for @examMidterm.
  ///
  /// In en, this message translates to:
  /// **'Midterm (GK)'**
  String get examMidterm;

  /// No description provided for @examFinal.
  ///
  /// In en, this message translates to:
  /// **'Final (CK)'**
  String get examFinal;

  /// No description provided for @appUpdates.
  ///
  /// In en, this message translates to:
  /// **'App Updates'**
  String get appUpdates;

  /// No description provided for @currentVersionLabel.
  ///
  /// In en, this message translates to:
  /// **'Current version: v{version}'**
  String currentVersionLabel(String version);

  /// No description provided for @checkForUpdates.
  ///
  /// In en, this message translates to:
  /// **'Check for Updates'**
  String get checkForUpdates;

  /// No description provided for @checkingUpdates.
  ///
  /// In en, this message translates to:
  /// **'Checking for updates...'**
  String get checkingUpdates;

  /// No description provided for @upToDateMessage.
  ///
  /// In en, this message translates to:
  /// **'You are on the latest version.'**
  String get upToDateMessage;

  /// No description provided for @noReleasePublished.
  ///
  /// In en, this message translates to:
  /// **'No release APK is published yet.'**
  String get noReleasePublished;

  /// No description provided for @updateAvailableSummary.
  ///
  /// In en, this message translates to:
  /// **'Update available: v{version}'**
  String updateAvailableSummary(String version);

  /// No description provided for @updateAvailableTitle.
  ///
  /// In en, this message translates to:
  /// **'New Update Available'**
  String get updateAvailableTitle;

  /// No description provided for @downloadingUpdateTitle.
  ///
  /// In en, this message translates to:
  /// **'Downloading Update...'**
  String get downloadingUpdateTitle;

  /// No description provided for @permissionRequiredTitle.
  ///
  /// In en, this message translates to:
  /// **'Permission Required'**
  String get permissionRequiredTitle;

  /// No description provided for @updateReadyTitle.
  ///
  /// In en, this message translates to:
  /// **'Update Ready to Install'**
  String get updateReadyTitle;

  /// No description provided for @updateErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Update Error'**
  String get updateErrorTitle;

  /// No description provided for @defaultReleaseNotes.
  ///
  /// In en, this message translates to:
  /// **'Includes the latest improvements and bug fixes.'**
  String get defaultReleaseNotes;

  /// No description provided for @allowUnknownSourcesHint.
  ///
  /// In en, this message translates to:
  /// **'Enable \"Allow from this source\" in Android Settings, then return to BK Cal to complete the update.'**
  String get allowUnknownSourcesHint;

  /// No description provided for @cancelDownload.
  ///
  /// In en, this message translates to:
  /// **'Cancel Download'**
  String get cancelDownload;

  /// No description provided for @later.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get later;

  /// No description provided for @updateNow.
  ///
  /// In en, this message translates to:
  /// **'Update Now'**
  String get updateNow;

  /// No description provided for @installNow.
  ///
  /// In en, this message translates to:
  /// **'Install Now'**
  String get installNow;

  /// No description provided for @allowAndInstall.
  ///
  /// In en, this message translates to:
  /// **'Allow & Install'**
  String get allowAndInstall;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @developerServerSettings.
  ///
  /// In en, this message translates to:
  /// **'Developer Server Settings'**
  String get developerServerSettings;

  /// No description provided for @resetToAuto.
  ///
  /// In en, this message translates to:
  /// **'Use Automatic Server'**
  String get resetToAuto;

  /// No description provided for @autoServerModeActive.
  ///
  /// In en, this message translates to:
  /// **'Automatic server discovery active'**
  String get autoServerModeActive;

  /// No description provided for @customServerModeActive.
  ///
  /// In en, this message translates to:
  /// **'Manual server override active'**
  String get customServerModeActive;

  /// No description provided for @hcmutAccountMenu.
  ///
  /// In en, this message translates to:
  /// **'HCMUT Account'**
  String get hcmutAccountMenu;

  /// No description provided for @permissionsMenu.
  ///
  /// In en, this message translates to:
  /// **'Permission'**
  String get permissionsMenu;

  /// No description provided for @updateMenu.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get updateMenu;

  /// No description provided for @permNotificationsTitle.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get permNotificationsTitle;

  /// No description provided for @permExactAlarmTitle.
  ///
  /// In en, this message translates to:
  /// **'Exact Alarms'**
  String get permExactAlarmTitle;

  /// No description provided for @permFullScreenTitle.
  ///
  /// In en, this message translates to:
  /// **'Full-Screen Lock-Screen Alerts'**
  String get permFullScreenTitle;

  /// No description provided for @permStatusGranted.
  ///
  /// In en, this message translates to:
  /// **'Granted'**
  String get permStatusGranted;

  /// No description provided for @permStatusMissing.
  ///
  /// In en, this message translates to:
  /// **'Not granted'**
  String get permStatusMissing;

  /// No description provided for @firstLaunchPermTitle.
  ///
  /// In en, this message translates to:
  /// **'Enable Alarm & Notification Permissions'**
  String get firstLaunchPermTitle;

  /// No description provided for @firstLaunchPermMessage.
  ///
  /// In en, this message translates to:
  /// **'Allow notifications and exact alarms so BK Cal can remind you before classes and exams, even when offline or locked.'**
  String get firstLaunchPermMessage;

  /// No description provided for @refreshStatus.
  ///
  /// In en, this message translates to:
  /// **'Refresh Status'**
  String get refreshStatus;

  /// No description provided for @logoutConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to log out?'**
  String get logoutConfirmMessage;

  /// No description provided for @logoutOfflineTitle.
  ///
  /// In en, this message translates to:
  /// **'Cannot Log Out'**
  String get logoutOfflineTitle;

  /// No description provided for @logoutOfflineMessage.
  ///
  /// In en, this message translates to:
  /// **'You are currently offline or cannot reach the server. Please reconnect before logging out.'**
  String get logoutOfflineMessage;

  /// No description provided for @changePasswordMenu.
  ///
  /// In en, this message translates to:
  /// **'Change Password'**
  String get changePasswordMenu;

  /// No description provided for @currentPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Current Password'**
  String get currentPasswordLabel;

  /// No description provided for @newPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'New Password'**
  String get newPasswordLabel;

  /// No description provided for @confirmNewPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Confirm New Password'**
  String get confirmNewPasswordLabel;

  /// No description provided for @passwordTooShort.
  ///
  /// In en, this message translates to:
  /// **'Password must be at least 4 characters'**
  String get passwordTooShort;

  /// No description provided for @passwordsDoNotMatch.
  ///
  /// In en, this message translates to:
  /// **'Passwords do not match'**
  String get passwordsDoNotMatch;

  /// No description provided for @newPasswordMustDiffer.
  ///
  /// In en, this message translates to:
  /// **'New password must be different from current password'**
  String get newPasswordMustDiffer;

  /// No description provided for @currentPasswordIncorrect.
  ///
  /// In en, this message translates to:
  /// **'Current password is incorrect'**
  String get currentPasswordIncorrect;

  /// No description provided for @passwordChangedSuccess.
  ///
  /// In en, this message translates to:
  /// **'Password changed successfully.'**
  String get passwordChangedSuccess;

  /// No description provided for @edit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get edit;

  /// No description provided for @editSubjectTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit Subject'**
  String get editSubjectTitle;

  /// No description provided for @editAppliesAllSessions.
  ///
  /// In en, this message translates to:
  /// **'Applies to all sessions of this subject'**
  String get editAppliesAllSessions;

  /// No description provided for @alarmEscalationDelay.
  ///
  /// In en, this message translates to:
  /// **'Alarm if ignored after'**
  String get alarmEscalationDelay;

  /// No description provided for @minutesShort.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String minutesShort(int minutes);

  /// No description provided for @customMinutesLabel.
  ///
  /// In en, this message translates to:
  /// **'Custom (min)'**
  String get customMinutesLabel;

  /// No description provided for @invalidMinutesRange.
  ///
  /// In en, this message translates to:
  /// **'Enter 1 to 120 minutes'**
  String get invalidMinutesRange;

  /// No description provided for @reminderSummaryOn.
  ///
  /// In en, this message translates to:
  /// **'On • {leadMinutes} min before (alarm after {escalationMinutes} min)'**
  String reminderSummaryOn(int leadMinutes, int escalationMinutes);

  /// No description provided for @reminderSummaryOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get reminderSummaryOff;

  /// No description provided for @noUnusedColorsHint.
  ///
  /// In en, this message translates to:
  /// **'All 20 colors are in use'**
  String get noUnusedColorsHint;

  /// No description provided for @loginMethodHcmut.
  ///
  /// In en, this message translates to:
  /// **'HCMUT'**
  String get loginMethodHcmut;

  /// No description provided for @loginMethodGoogle.
  ///
  /// In en, this message translates to:
  /// **'Google'**
  String get loginMethodGoogle;

  /// No description provided for @loginMethodSso.
  ///
  /// In en, this message translates to:
  /// **'SSO'**
  String get loginMethodSso;

  /// No description provided for @hcmutEmailLabel.
  ///
  /// In en, this message translates to:
  /// **'HCMUT Email'**
  String get hcmutEmailLabel;

  /// No description provided for @hcmutEmailHint.
  ///
  /// In en, this message translates to:
  /// **'name@hcmut.edu.vn'**
  String get hcmutEmailHint;

  /// No description provided for @hcmutInvalidDomainError.
  ///
  /// In en, this message translates to:
  /// **'Please enter a valid @hcmut.edu.vn email address.'**
  String get hcmutInvalidDomainError;

  /// No description provided for @hcmutAuthenticatingMyBk.
  ///
  /// In en, this message translates to:
  /// **'Authenticating and fetching your name from MyBK...'**
  String get hcmutAuthenticatingMyBk;

  /// No description provided for @signInWithHcmut.
  ///
  /// In en, this message translates to:
  /// **'Sign In with HCMUT'**
  String get signInWithHcmut;

  /// No description provided for @signInWithGoogle.
  ///
  /// In en, this message translates to:
  /// **'Continue with Google'**
  String get signInWithGoogle;

  /// No description provided for @orContinueWith.
  ///
  /// In en, this message translates to:
  /// **'or'**
  String get orContinueWith;

  /// No description provided for @googleOnboardingTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm Your Full Name'**
  String get googleOnboardingTitle;

  /// No description provided for @googleOnboardingSubtitle.
  ///
  /// In en, this message translates to:
  /// **'First-time Google sign-in. Confirm or edit your full name to continue.'**
  String get googleOnboardingSubtitle;

  /// No description provided for @fullNameHint.
  ///
  /// In en, this message translates to:
  /// **'Enter your full name'**
  String get fullNameHint;

  /// No description provided for @continueAction.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get continueAction;

  /// No description provided for @backToSignIn.
  ///
  /// In en, this message translates to:
  /// **'Back to Sign In'**
  String get backToSignIn;

  /// No description provided for @ssoLoginTitle.
  ///
  /// In en, this message translates to:
  /// **'SSO Sign In'**
  String get ssoLoginTitle;

  /// No description provided for @ssoRestrictedCaption.
  ///
  /// In en, this message translates to:
  /// **'Dedicated to Admin & Contributors'**
  String get ssoRestrictedCaption;

  /// No description provided for @ssoRestrictedError.
  ///
  /// In en, this message translates to:
  /// **'SSO sign-in is restricted to Admin and Contributor accounts.'**
  String get ssoRestrictedError;

  /// No description provided for @accountProfileTitle.
  ///
  /// In en, this message translates to:
  /// **'Account Profile'**
  String get accountProfileTitle;

  /// No description provided for @profileTitle.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get profileTitle;

  /// No description provided for @editProfile.
  ///
  /// In en, this message translates to:
  /// **'Edit Profile'**
  String get editProfile;

  /// No description provided for @fullName.
  ///
  /// In en, this message translates to:
  /// **'Full Name'**
  String get fullName;

  /// No description provided for @changeAvatar.
  ///
  /// In en, this message translates to:
  /// **'Change Avatar'**
  String get changeAvatar;

  /// No description provided for @removeAvatar.
  ///
  /// In en, this message translates to:
  /// **'Remove Avatar'**
  String get removeAvatar;

  /// No description provided for @profileUpdated.
  ///
  /// In en, this message translates to:
  /// **'Profile updated successfully.'**
  String get profileUpdated;

  /// No description provided for @accountType.
  ///
  /// In en, this message translates to:
  /// **'Account Type'**
  String get accountType;

  /// No description provided for @roleLabel.
  ///
  /// In en, this message translates to:
  /// **'Role'**
  String get roleLabel;

  /// No description provided for @providerHcmut.
  ///
  /// In en, this message translates to:
  /// **'HCMUT'**
  String get providerHcmut;

  /// No description provided for @providerGoogle.
  ///
  /// In en, this message translates to:
  /// **'Google'**
  String get providerGoogle;

  /// No description provided for @providerSso.
  ///
  /// In en, this message translates to:
  /// **'SSO'**
  String get providerSso;

  /// No description provided for @webLoginCodeTitle.
  ///
  /// In en, this message translates to:
  /// **'Web Login Code'**
  String get webLoginCodeTitle;

  /// No description provided for @webLoginCodeHint.
  ///
  /// In en, this message translates to:
  /// **'Use this one-time 6-digit code to sign in on the BK Cal web portal.'**
  String get webLoginCodeHint;

  /// No description provided for @generateWebCode.
  ///
  /// In en, this message translates to:
  /// **'Generate Web Code'**
  String get generateWebCode;

  /// No description provided for @codeExpiresIn.
  ///
  /// In en, this message translates to:
  /// **'Expires in {time}'**
  String codeExpiresIn(String time);

  /// No description provided for @copiedToClipboard.
  ///
  /// In en, this message translates to:
  /// **'Copied to clipboard'**
  String get copiedToClipboard;

  /// No description provided for @tapCodeToCopy.
  ///
  /// In en, this message translates to:
  /// **'Tap code to copy'**
  String get tapCodeToCopy;

  /// No description provided for @codeExpired.
  ///
  /// In en, this message translates to:
  /// **'Code expired. Generate a new one.'**
  String get codeExpired;

  /// No description provided for @signInWithPasskey.
  ///
  /// In en, this message translates to:
  /// **'Sign in with Passkey'**
  String get signInWithPasskey;

  /// No description provided for @passkeyNoCredential.
  ///
  /// In en, this message translates to:
  /// **'No passkey found on this device. Sign in first and add a passkey in Account Profile.'**
  String get passkeyNoCredential;

  /// No description provided for @passkeyFailed.
  ///
  /// In en, this message translates to:
  /// **'Passkey sign-in failed: {error}'**
  String passkeyFailed(String error);

  /// No description provided for @passkeySectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Passkeys'**
  String get passkeySectionTitle;

  /// No description provided for @passkeySectionHint.
  ///
  /// In en, this message translates to:
  /// **'Use your device fingerprint, face unlock, or screen lock to sign in quickly without typing a password.'**
  String get passkeySectionHint;

  /// No description provided for @addPasskeyButton.
  ///
  /// In en, this message translates to:
  /// **'Add Passkey on This Device'**
  String get addPasskeyButton;

  /// No description provided for @passkeyEmpty.
  ///
  /// In en, this message translates to:
  /// **'No passkeys registered yet.'**
  String get passkeyEmpty;

  /// No description provided for @passkeyAddedSuccess.
  ///
  /// In en, this message translates to:
  /// **'Passkey added to this device.'**
  String get passkeyAddedSuccess;

  /// No description provided for @passkeyDeletedSuccess.
  ///
  /// In en, this message translates to:
  /// **'Passkey deleted.'**
  String get passkeyDeletedSuccess;

  /// No description provided for @passkeyDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove this passkey? You will no longer be able to sign in with it on that device.'**
  String get passkeyDeleteConfirm;

  /// No description provided for @passkeyDeviceLabel.
  ///
  /// In en, this message translates to:
  /// **'Android Device'**
  String get passkeyDeviceLabel;

  /// No description provided for @examPrepIncludedNote.
  ///
  /// In en, this message translates to:
  /// **'+15m prep included'**
  String get examPrepIncludedNote;

  /// No description provided for @examGuardTitle.
  ///
  /// In en, this message translates to:
  /// **'Exam Room Protection'**
  String get examGuardTitle;

  /// No description provided for @examGuardSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Warn 2 min before exam; auto Total Silence (DND) & Power-Off prompt 1 min before'**
  String get examGuardSubtitle;

  /// No description provided for @examGuardSummaryOn.
  ///
  /// In en, this message translates to:
  /// **'On (2m warning, 1m Total Silence & power-off prompt)'**
  String get examGuardSummaryOn;

  /// No description provided for @examGuardSummaryOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get examGuardSummaryOff;

  /// No description provided for @examPermissionsSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Exam Room Protection Permissions'**
  String get examPermissionsSectionTitle;

  /// No description provided for @examPermissionsAndroidNote.
  ///
  /// In en, this message translates to:
  /// **'Android does not allow non-root apps to power off hardware directly. Grant Do Not Disturb for automatic Total Silence 1 minute before exams, and optional Accessibility for 1-tap Power Menu.'**
  String get examPermissionsAndroidNote;

  /// No description provided for @permDndTitle.
  ///
  /// In en, this message translates to:
  /// **'Do Not Disturb (Total Silence)'**
  String get permDndTitle;

  /// No description provided for @permAccessibilityTitle.
  ///
  /// In en, this message translates to:
  /// **'1-Tap Power Menu (Optional)'**
  String get permAccessibilityTitle;

  /// No description provided for @permStatusOptional.
  ///
  /// In en, this message translates to:
  /// **'Optional'**
  String get permStatusOptional;

  /// No description provided for @openSettingsAction.
  ///
  /// In en, this message translates to:
  /// **'Configure'**
  String get openSettingsAction;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'vi'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'vi':
      return AppLocalizationsVi();
  }

  throw FlutterError(
      'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
      'an issue with the localizations generation tool. Please file an issue '
      'on GitHub with a reproducible sample app and the gen-l10n configuration '
      'that was used.');
}
