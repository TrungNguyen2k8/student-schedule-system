// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'BK Cal';

  @override
  String get weekLabel => 'Week';

  @override
  String weekWeekday(int week, String weekday) {
    return 'Week $week, $weekday';
  }

  @override
  String get weekdayMon => 'Monday';

  @override
  String get weekdayTue => 'Tuesday';

  @override
  String get weekdayWed => 'Wednesday';

  @override
  String get weekdayThu => 'Thursday';

  @override
  String get weekdayFri => 'Friday';

  @override
  String get weekdaySat => 'Saturday';

  @override
  String get weekdaySun => 'Sunday';

  @override
  String inMinutes(int minutes) {
    return 'in $minutes minutes';
  }

  @override
  String get inOneMinute => 'in 1 minute';

  @override
  String get upcomingClassTitle => 'Upcoming Class';

  @override
  String get viewDay => 'Day';

  @override
  String get viewWeek => 'Week';

  @override
  String get viewMonth => 'Month';

  @override
  String get areYouSure => 'Are you sure?';

  @override
  String get deleteSessionConfirm =>
      'Do you want to remove this class session?';

  @override
  String get deleteCourseConfirm => 'Do you want to delete this course?';

  @override
  String get cancel => 'Cancel';

  @override
  String get no => 'No';

  @override
  String get yes => 'Yes';

  @override
  String get delete => 'Delete';

  @override
  String get undo => 'Undo';

  @override
  String get sessionDeleted => 'Class session deleted';

  @override
  String get courseDeleted => 'Course deleted';

  @override
  String get close => 'Close';

  @override
  String get save => 'Save';

  @override
  String get addCourse => 'Add Course';

  @override
  String get courseDetails => 'Course Details';

  @override
  String get subjectName => 'Subject Name';

  @override
  String get courseCode => 'Course Code';

  @override
  String get room => 'Room';

  @override
  String get campus => 'Campus';

  @override
  String get groupSection => 'Group';

  @override
  String get instructor => 'Instructor';

  @override
  String get credits => 'Credits';

  @override
  String get dayOfWeek => 'Day of Week';

  @override
  String get startTime => 'Start Time';

  @override
  String get endTime => 'End Time';

  @override
  String get specificWeeks => 'Specific Weeks (comma-separated)';

  @override
  String get color => 'Color';

  @override
  String get alarmReminder => 'Two-Tier Alarm Reminder';

  @override
  String get alarmLeadTime => 'Reminder Lead Time';

  @override
  String minutesBefore(int minutes) {
    return '$minutes min before';
  }

  @override
  String get loginTitle => 'Sign In';

  @override
  String get registerTitle => 'Create Account';

  @override
  String get emailOrUsername => 'Email or Username';

  @override
  String get email => 'Email';

  @override
  String get username => 'Username';

  @override
  String get password => 'Password';

  @override
  String get serverUrl => 'Server URL';

  @override
  String get signIn => 'Sign In';

  @override
  String get register => 'Register';

  @override
  String get createAccountPrompt => 'Don\'t have an account? Register';

  @override
  String get haveAccountPrompt => 'Already have an account? Sign In';

  @override
  String get storedCredentialsInvalid =>
      'Saved credentials failed or your password changed. Please sign in again.';

  @override
  String get loginFailed => 'Invalid email/username or password.';

  @override
  String get networkError =>
      'Unable to reach server. Check your Server URL or network connection.';

  @override
  String get accountTitle => 'Account & Settings';

  @override
  String get onlineStatus => 'Online';

  @override
  String get offlineStatus => 'Offline Mode';

  @override
  String get hcmutIntegration => 'Optional HCMUT Account Integration';

  @override
  String get hcmutUsername => 'Username';

  @override
  String get hcmutPassword => 'Password';

  @override
  String get hcmutSemester => 'Semester (optional)';

  @override
  String hcmutSemesterCurrent(String semester) {
    return 'Semester (optional, current: $semester)';
  }

  @override
  String get saveAndSyncHcmut => 'Save & Sync';

  @override
  String get unlinkHcmut => 'Unlink';

  @override
  String hcmutLinkedAs(String username) {
    return 'Linked as: $username';
  }

  @override
  String get hcmutNotLinked => 'Not linked';

  @override
  String get alarmPermissions => 'Alarm & Notification Permissions';

  @override
  String get permissionsGranted => 'All two-tier alarm permissions granted.';

  @override
  String get permissionsMissing =>
      'Exact alarm, notification, or full-screen intent permission is missing. Lock-screen alarms may not ring.';

  @override
  String get grantPermissions => 'Grant Alarm Permissions';

  @override
  String get logout => 'Log Out';

  @override
  String get noClassesDay => 'No classes scheduled for this day';

  @override
  String get today => 'Today';

  @override
  String get requiredField => 'This field is required';

  @override
  String get invalidTimeRange => 'End time must be after start time';

  @override
  String get invalidWeeks => 'Enter valid ISO week numbers (1-53)';

  @override
  String get saveServerUrl => 'Save Server URL';

  @override
  String get syncSuccess => 'Schedule synchronized';

  @override
  String syncFailed(String error) {
    return 'Sync failed: $error';
  }

  @override
  String get semester => 'Semester';

  @override
  String get weeksLabel => 'Weeks';

  @override
  String get timeLabel => 'Time';

  @override
  String get examTypeLabel => 'Exam Type';

  @override
  String get examDateLabel => 'Exam Date';

  @override
  String get examMidterm => 'Midterm (GK)';

  @override
  String get examFinal => 'Final (CK)';

  @override
  String get appUpdates => 'App Updates';

  @override
  String currentVersionLabel(String version) {
    return 'Current version: v$version';
  }

  @override
  String get checkForUpdates => 'Check for Updates';

  @override
  String get checkingUpdates => 'Checking for updates...';

  @override
  String get upToDateMessage => 'You are on the latest version.';

  @override
  String get noReleasePublished => 'No release APK is published yet.';

  @override
  String updateAvailableSummary(String version) {
    return 'Update available: v$version';
  }

  @override
  String get updateAvailableTitle => 'New Update Available';

  @override
  String get downloadingUpdateTitle => 'Downloading Update...';

  @override
  String get permissionRequiredTitle => 'Permission Required';

  @override
  String get updateReadyTitle => 'Update Ready to Install';

  @override
  String get updateErrorTitle => 'Update Error';

  @override
  String get defaultReleaseNotes =>
      'Includes the latest improvements and bug fixes.';

  @override
  String get allowUnknownSourcesHint =>
      'Enable \"Allow from this source\" in Android Settings, then return to BK Cal to complete the update.';

  @override
  String get cancelDownload => 'Cancel Download';

  @override
  String get later => 'Later';

  @override
  String get updateNow => 'Update Now';

  @override
  String get installNow => 'Install Now';

  @override
  String get allowAndInstall => 'Allow & Install';

  @override
  String get retry => 'Retry';

  @override
  String get developerServerSettings => 'Developer Server Settings';

  @override
  String get resetToAuto => 'Use Automatic Server';

  @override
  String get autoServerModeActive => 'Automatic server discovery active';

  @override
  String get customServerModeActive => 'Manual server override active';

  @override
  String get hcmutAccountMenu => 'HCMUT Account';

  @override
  String get permissionsMenu => 'Permission';

  @override
  String get updateMenu => 'Update';

  @override
  String get permNotificationsTitle => 'Notifications';

  @override
  String get permExactAlarmTitle => 'Exact Alarms';

  @override
  String get permFullScreenTitle => 'Full-Screen Lock-Screen Alerts';

  @override
  String get permStatusGranted => 'Granted';

  @override
  String get permStatusMissing => 'Not granted';

  @override
  String get firstLaunchPermTitle => 'Enable Alarm & Notification Permissions';

  @override
  String get firstLaunchPermMessage =>
      'Allow notifications and exact alarms so BK Cal can remind you before classes and exams, even when offline or locked.';

  @override
  String get refreshStatus => 'Refresh Status';

  @override
  String get logoutConfirmMessage => 'Are you sure you want to log out?';

  @override
  String get logoutOfflineTitle => 'Cannot Log Out';

  @override
  String get logoutOfflineMessage =>
      'You are currently offline or cannot reach the server. Please reconnect before logging out.';

  @override
  String get changePasswordMenu => 'Change Password';

  @override
  String get currentPasswordLabel => 'Current Password';

  @override
  String get newPasswordLabel => 'New Password';

  @override
  String get confirmNewPasswordLabel => 'Confirm New Password';

  @override
  String get passwordTooShort => 'Password must be at least 4 characters';

  @override
  String get passwordsDoNotMatch => 'Passwords do not match';

  @override
  String get newPasswordMustDiffer =>
      'New password must be different from current password';

  @override
  String get currentPasswordIncorrect => 'Current password is incorrect';

  @override
  String get passwordChangedSuccess => 'Password changed successfully.';

  @override
  String get edit => 'Edit';

  @override
  String get editSubjectTitle => 'Edit Subject';

  @override
  String get editAppliesAllSessions =>
      'Applies to all sessions of this subject';

  @override
  String get alarmEscalationDelay => 'Alarm if ignored after';

  @override
  String minutesShort(int minutes) {
    return '$minutes min';
  }

  @override
  String get customMinutesLabel => 'Custom (min)';

  @override
  String get invalidMinutesRange => 'Enter 1 to 120 minutes';

  @override
  String reminderSummaryOn(int leadMinutes, int escalationMinutes) {
    return 'On • $leadMinutes min before (alarm after $escalationMinutes min)';
  }

  @override
  String get reminderSummaryOff => 'Off';

  @override
  String get noUnusedColorsHint => 'All 20 colors are in use';

  @override
  String get loginMethodHcmut => 'HCMUT';

  @override
  String get loginMethodGoogle => 'Google';

  @override
  String get loginMethodSso => 'SSO';

  @override
  String get hcmutEmailLabel => 'HCMUT Email';

  @override
  String get hcmutEmailHint => 'name@hcmut.edu.vn';

  @override
  String get hcmutInvalidDomainError =>
      'Please enter a valid @hcmut.edu.vn email address.';

  @override
  String get hcmutAuthenticatingMyBk =>
      'Authenticating and fetching your name from MyBK...';

  @override
  String get signInWithHcmut => 'Sign In with HCMUT';

  @override
  String get signInWithGoogle => 'Continue with Google';

  @override
  String get orContinueWith => 'or';

  @override
  String get googleOnboardingTitle => 'Confirm Your Full Name';

  @override
  String get googleOnboardingSubtitle =>
      'First-time Google sign-in. Confirm or edit your full name to continue.';

  @override
  String get fullNameHint => 'Enter your full name';

  @override
  String get continueAction => 'Continue';

  @override
  String get backToSignIn => 'Back to Sign In';

  @override
  String get ssoLoginTitle => 'SSO Sign In';

  @override
  String get ssoRestrictedCaption => 'Dedicated to Admin & Contributors';

  @override
  String get ssoRestrictedError =>
      'SSO sign-in is restricted to Admin and Contributor accounts.';

  @override
  String get accountProfileTitle => 'Account Profile';

  @override
  String get profileTitle => 'Profile';

  @override
  String get editProfile => 'Edit Profile';

  @override
  String get fullName => 'Full Name';

  @override
  String get changeAvatar => 'Change Avatar';

  @override
  String get removeAvatar => 'Remove Avatar';

  @override
  String get profileUpdated => 'Profile updated successfully.';

  @override
  String get accountType => 'Account Type';

  @override
  String get roleLabel => 'Role';

  @override
  String get providerHcmut => 'HCMUT';

  @override
  String get providerGoogle => 'Google';

  @override
  String get providerSso => 'SSO';

  @override
  String get webLoginCodeTitle => 'Web Login Code';

  @override
  String get webLoginCodeHint =>
      'Use this one-time 6-digit code to sign in on the BK Cal web portal.';

  @override
  String get generateWebCode => 'Generate Web Code';

  @override
  String codeExpiresIn(String time) {
    return 'Expires in $time';
  }

  @override
  String get copiedToClipboard => 'Copied to clipboard';

  @override
  String get tapCodeToCopy => 'Tap code to copy';

  @override
  String get codeExpired => 'Code expired. Generate a new one.';

  @override
  String get signInWithPasskey => 'Sign in with Passkey';

  @override
  String get passkeyNoCredential =>
      'No passkey found on this device. Sign in first and add a passkey in Account Profile.';

  @override
  String passkeyFailed(String error) {
    return 'Passkey sign-in failed: $error';
  }

  @override
  String get passkeySectionTitle => 'Passkeys';

  @override
  String get passkeySectionHint =>
      'Use your device fingerprint, face unlock, or screen lock to sign in quickly without typing a password.';

  @override
  String get addPasskeyButton => 'Add Passkey on This Device';

  @override
  String get passkeyEmpty => 'No passkeys registered yet.';

  @override
  String get passkeyAddedSuccess => 'Passkey added to this device.';

  @override
  String get passkeyDeletedSuccess => 'Passkey deleted.';

  @override
  String get passkeyDeleteConfirm =>
      'Remove this passkey? You will no longer be able to sign in with it on that device.';

  @override
  String get passkeyDeviceLabel => 'Android Device';

  @override
  String get examPrepIncludedNote => '+15m prep included';

  @override
  String get examGuardTitle => 'Exam Room Protection';

  @override
  String get examGuardSubtitle =>
      'Warn 2 min before exam; auto Total Silence (DND) & Power-Off prompt 1 min before';

  @override
  String get examGuardSummaryOn =>
      'On (2m warning, 1m Total Silence & power-off prompt)';

  @override
  String get examGuardSummaryOff => 'Off';

  @override
  String get examPermissionsSectionTitle => 'Exam Room Protection Permissions';

  @override
  String get examPermissionsAndroidNote =>
      'Android does not allow non-root apps to power off hardware directly. Grant Do Not Disturb for automatic Total Silence 1 minute before exams, and optional Accessibility for 1-tap Power Menu.';

  @override
  String get permDndTitle => 'Do Not Disturb (Total Silence)';

  @override
  String get permAccessibilityTitle => '1-Tap Power Menu (Optional)';

  @override
  String get permStatusOptional => 'Optional';

  @override
  String get openSettingsAction => 'Configure';
}
