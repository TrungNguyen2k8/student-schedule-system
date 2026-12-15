// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Vietnamese (`vi`).
class AppLocalizationsVi extends AppLocalizations {
  AppLocalizationsVi([String locale = 'vi']) : super(locale);

  @override
  String get appTitle => 'BK Cal';

  @override
  String get weekLabel => 'Tuần';

  @override
  String weekWeekday(int week, String weekday) {
    return 'Tuần $week, $weekday';
  }

  @override
  String get weekdayMon => 'Thứ Hai';

  @override
  String get weekdayTue => 'Thứ Ba';

  @override
  String get weekdayWed => 'Thứ Tư';

  @override
  String get weekdayThu => 'Thứ Năm';

  @override
  String get weekdayFri => 'Thứ Sáu';

  @override
  String get weekdaySat => 'Thứ Bảy';

  @override
  String get weekdaySun => 'Chủ Nhật';

  @override
  String inMinutes(int minutes) {
    return 'trong $minutes phút';
  }

  @override
  String get inOneMinute => 'trong 1 phút';

  @override
  String get upcomingClassTitle => 'Lớp Sắp Bắt Đầu';

  @override
  String get viewDay => 'Ngày';

  @override
  String get viewWeek => 'Tuần';

  @override
  String get viewMonth => 'Tháng';

  @override
  String get areYouSure => 'Bạn có chắc chắn không?';

  @override
  String get deleteSessionConfirm => 'Bạn có muốn xóa buổi học này không?';

  @override
  String get deleteCourseConfirm => 'Bạn có muốn xóa môn học này không?';

  @override
  String get cancel => 'Hủy';

  @override
  String get no => 'Không';

  @override
  String get yes => 'Có';

  @override
  String get delete => 'Xóa';

  @override
  String get undo => 'Hoàn tác';

  @override
  String get sessionDeleted => 'Đã xóa buổi học';

  @override
  String get courseDeleted => 'Đã xóa môn học';

  @override
  String get close => 'Đóng';

  @override
  String get save => 'Lưu';

  @override
  String get addCourse => 'Thêm Môn Học';

  @override
  String get courseDetails => 'Chi Tiết Môn Học';

  @override
  String get subjectName => 'Tên Môn Học';

  @override
  String get courseCode => 'Mã Môn Học';

  @override
  String get room => 'Phòng Học';

  @override
  String get campus => 'Cơ Sở';

  @override
  String get groupSection => 'Nhóm';

  @override
  String get instructor => 'Giảng Viên';

  @override
  String get credits => 'Số Tín Chỉ';

  @override
  String get dayOfWeek => 'Thứ';

  @override
  String get startTime => 'Giờ Bắt Đầu';

  @override
  String get endTime => 'Giờ Kết Thúc';

  @override
  String get specificWeeks => 'Các Tuần Học (cách nhau bởi dấu phẩy)';

  @override
  String get color => 'Màu Sắc';

  @override
  String get alarmReminder => 'Báo Thức Nhắc Nhở 2 Cấp';

  @override
  String get alarmLeadTime => 'Thời Gian Báo Trước';

  @override
  String minutesBefore(int minutes) {
    return 'Trước $minutes phút';
  }

  @override
  String get loginTitle => 'Đăng Nhập';

  @override
  String get registerTitle => 'Tạo Tài Khoản';

  @override
  String get emailOrUsername => 'Email hoặc Tên Đăng Nhập';

  @override
  String get email => 'Email';

  @override
  String get username => 'Tên Đăng Nhập';

  @override
  String get password => 'Mật Khẩu';

  @override
  String get serverUrl => 'Địa Chỉ Máy Chủ';

  @override
  String get signIn => 'Đăng Nhập';

  @override
  String get register => 'Đăng Ký';

  @override
  String get createAccountPrompt => 'Chưa có tài khoản? Đăng ký';

  @override
  String get haveAccountPrompt => 'Đã có tài khoản? Đăng nhập';

  @override
  String get storedCredentialsInvalid =>
      'Thông tin đăng nhập đã lưu không hợp lệ hoặc mật khẩu đã thay đổi. Vui lòng đăng nhập lại.';

  @override
  String get loginFailed => 'Email/tên đăng nhập hoặc mật khẩu không đúng.';

  @override
  String get networkError =>
      'Không thể kết nối máy chủ. Kiểm tra Địa Chỉ Máy Chủ hoặc mạng.';

  @override
  String get accountTitle => 'Tài Khoản & Cài Đặt';

  @override
  String get onlineStatus => 'Trực Tuyến';

  @override
  String get offlineStatus => 'Chế Độ Ngoại Tuyến';

  @override
  String get hcmutIntegration => 'Liên Kết Tài Khoản HCMUT (Tùy Chọn)';

  @override
  String get hcmutUsername => 'Tên Đăng Nhập';

  @override
  String get hcmutPassword => 'Mật Khẩu';

  @override
  String get hcmutSemester => 'Học Kỳ (tùy chọn)';

  @override
  String hcmutSemesterCurrent(String semester) {
    return 'Học Kỳ (tùy chọn, hiện tại: $semester)';
  }

  @override
  String get saveAndSyncHcmut => 'Lưu & Đồng Bộ';

  @override
  String get unlinkHcmut => 'Hủy Liên Kết';

  @override
  String hcmutLinkedAs(String username) {
    return 'Đã liên kết: $username';
  }

  @override
  String get hcmutNotLinked => 'Chưa liên kết';

  @override
  String get alarmPermissions => 'Quyền Báo Thức & Thông Báo';

  @override
  String get permissionsGranted => 'Đã cấp đầy đủ quyền báo thức 2 cấp.';

  @override
  String get permissionsMissing =>
      'Thiếu quyền báo thức chính xác, thông báo hoặc toàn màn hình. Báo thức có thể không kêu khi khóa màn hình.';

  @override
  String get grantPermissions => 'Cấp Quyền Báo Thức';

  @override
  String get logout => 'Đăng Xuất';

  @override
  String get noClassesDay => 'Không có lớp học nào trong ngày này';

  @override
  String get today => 'Hôm Nay';

  @override
  String get requiredField => 'Trường này là bắt buộc';

  @override
  String get invalidTimeRange => 'Giờ kết thúc phải sau giờ bắt đầu';

  @override
  String get invalidWeeks => 'Nhập số tuần ISO hợp lệ (1-53)';

  @override
  String get saveServerUrl => 'Lưu Địa Chỉ Máy Chủ';

  @override
  String get syncSuccess => 'Đã đồng bộ thời khóa biểu';

  @override
  String syncFailed(String error) {
    return 'Đồng bộ thất bại: $error';
  }

  @override
  String get semester => 'Học Kỳ';

  @override
  String get weeksLabel => 'Tuần học';

  @override
  String get timeLabel => 'Thời gian';

  @override
  String get examTypeLabel => 'Loại Thi';

  @override
  String get examDateLabel => 'Ngày Thi';

  @override
  String get examMidterm => 'Giữa kỳ (GK)';

  @override
  String get examFinal => 'Cuối kỳ (CK)';

  @override
  String get appUpdates => 'Cập Nhật Ứng Dụng';

  @override
  String currentVersionLabel(String version) {
    return 'Phiên bản hiện tại: v$version';
  }

  @override
  String get checkForUpdates => 'Kiểm Tra Cập Nhật';

  @override
  String get checkingUpdates => 'Đang kiểm tra cập nhật...';

  @override
  String get upToDateMessage => 'Bạn đang dùng phiên bản mới nhất.';

  @override
  String get noReleasePublished => 'Chưa có bản phát hành nào trên GitHub.';

  @override
  String updateAvailableSummary(String version) {
    return 'Có bản cập nhật mới: v$version';
  }

  @override
  String get updateAvailableTitle => 'Có Bản Cập Nhật Mới';

  @override
  String get downloadingUpdateTitle => 'Đang Tải Bản Cập Nhật...';

  @override
  String get permissionRequiredTitle => 'Cần Cấp Quyền Cài Đặt';

  @override
  String get updateReadyTitle => 'Sẵn Sàng Cài Đặt';

  @override
  String get updateErrorTitle => 'Lỗi Cập Nhật';

  @override
  String get defaultReleaseNotes =>
      'Bao gồm các cải tiến và bản sửa lỗi mới nhất.';

  @override
  String get allowUnknownSourcesHint =>
      'Hãy bật \"Cho phép từ nguồn này\" trong Cài đặt Android, sau đó quay lại ứng dụng để hoàn tất cập nhật.';

  @override
  String get cancelDownload => 'Hủy Tải Xuống';

  @override
  String get later => 'Để Sau';

  @override
  String get updateNow => 'Cập Nhật Ngay';

  @override
  String get installNow => 'Cài Đặt Ngay';

  @override
  String get allowAndInstall => 'Cấp Quyền & Cài Đặt';

  @override
  String get retry => 'Thử Lại';

  @override
  String get developerServerSettings => 'Cài đặt Server (Nhà phát triển)';

  @override
  String get resetToAuto => 'Dùng Server tự động';

  @override
  String get autoServerModeActive => 'Đang dùng cấu hình server tự động';

  @override
  String get customServerModeActive => 'Đang dùng địa chỉ server thủ công';

  @override
  String get hcmutAccountMenu => 'Tài khoản HCMUT';

  @override
  String get permissionsMenu => 'Quyền ứng dụng';

  @override
  String get updateMenu => 'Cập nhật';

  @override
  String get permNotificationsTitle => 'Thông báo';

  @override
  String get permExactAlarmTitle => 'Báo thức chính xác';

  @override
  String get permFullScreenTitle => 'Báo thức toàn màn hình khi khóa máy';

  @override
  String get permStatusGranted => 'Đã cấp';

  @override
  String get permStatusMissing => 'Chưa cấp';

  @override
  String get firstLaunchPermTitle => 'Cấp quyền Báo thức & Thông báo';

  @override
  String get firstLaunchPermMessage =>
      'Vui lòng cấp quyền thông báo và báo thức chính xác để ứng dụng nhắc lịch học và lịch thi đúng giờ, ngay cả khi ngoại tuyến hoặc khóa màn hình.';

  @override
  String get refreshStatus => 'Kiểm tra lại trạng thái';

  @override
  String get logoutConfirmMessage => 'Bạn có chắc chắn muốn đăng xuất không?';

  @override
  String get logoutOfflineTitle => 'Không thể đăng xuất';

  @override
  String get logoutOfflineMessage =>
      'Bạn hiện đang ngoại tuyến hoặc không thể kết nối tới máy chủ. Vui lòng kết nối lại trước khi đăng xuất.';

  @override
  String get changePasswordMenu => 'Đổi mật khẩu';

  @override
  String get currentPasswordLabel => 'Mật khẩu hiện tại';

  @override
  String get newPasswordLabel => 'Mật khẩu mới';

  @override
  String get confirmNewPasswordLabel => 'Xác nhận mật khẩu mới';

  @override
  String get passwordTooShort => 'Mật khẩu phải có ít nhất 4 ký tự';

  @override
  String get passwordsDoNotMatch => 'Mật khẩu xác nhận không khớp';

  @override
  String get newPasswordMustDiffer =>
      'Mật khẩu mới phải khác mật khẩu hiện tại';

  @override
  String get currentPasswordIncorrect => 'Mật khẩu hiện tại không đúng';

  @override
  String get passwordChangedSuccess => 'Đổi mật khẩu thành công.';

  @override
  String get edit => 'Chỉnh sửa';

  @override
  String get editSubjectTitle => 'Chỉnh sửa môn học';

  @override
  String get editAppliesAllSessions => 'Áp dụng cho toàn bộ lịch của môn này';

  @override
  String get alarmEscalationDelay => 'Tự đổ chuông nếu không để ý sau';

  @override
  String minutesShort(int minutes) {
    return '$minutes phút';
  }

  @override
  String get customMinutesLabel => 'Tùy chỉnh (phút)';

  @override
  String get invalidMinutesRange => 'Nhập từ 1 đến 120 phút';

  @override
  String reminderSummaryOn(int leadMinutes, int escalationMinutes) {
    return 'Bật • Trước $leadMinutes phút (chuông sau $escalationMinutes phút)';
  }

  @override
  String get reminderSummaryOff => 'Tắt';

  @override
  String get noUnusedColorsHint => 'Cả 20 màu đều đang được dùng';

  @override
  String get loginMethodHcmut => 'HCMUT';

  @override
  String get loginMethodGoogle => 'Google';

  @override
  String get loginMethodSso => 'SSO';

  @override
  String get hcmutEmailLabel => 'Email HCMUT';

  @override
  String get hcmutEmailHint => 'ten@hcmut.edu.vn';

  @override
  String get hcmutInvalidDomainError =>
      'Vui lòng nhập địa chỉ email @hcmut.edu.vn hợp lệ.';

  @override
  String get hcmutAuthenticatingMyBk =>
      'Đang xác thực và lấy họ tên từ MyBK...';

  @override
  String get signInWithHcmut => 'Đăng nhập bằng HCMUT';

  @override
  String get signInWithGoogle => 'Tiếp tục với Google';

  @override
  String get orContinueWith => 'hoặc';

  @override
  String get googleOnboardingTitle => 'Xác nhận họ và tên';

  @override
  String get googleOnboardingSubtitle =>
      'Lần đầu đăng nhập Google. Vui lòng xác nhận hoặc chỉnh sửa họ và tên để tiếp tục.';

  @override
  String get fullNameHint => 'Nhập họ và tên của bạn';

  @override
  String get continueAction => 'Tiếp tục';

  @override
  String get backToSignIn => 'Quay lại đăng nhập';

  @override
  String get ssoLoginTitle => 'Đăng nhập SSO';

  @override
  String get ssoRestrictedCaption =>
      'Dành riêng cho Quản trị viên & Cộng tác viên';

  @override
  String get ssoRestrictedError =>
      'Đăng nhập SSO chỉ dành cho tài khoản Quản trị viên và Cộng tác viên.';

  @override
  String get accountProfileTitle => 'Hồ sơ tài khoản';

  @override
  String get profileTitle => 'Hồ sơ';

  @override
  String get editProfile => 'Chỉnh sửa hồ sơ';

  @override
  String get fullName => 'Họ và tên';

  @override
  String get changeAvatar => 'Đổi ảnh đại diện';

  @override
  String get removeAvatar => 'Xóa ảnh đại diện';

  @override
  String get profileUpdated => 'Đã cập nhật hồ sơ thành công.';

  @override
  String get accountType => 'Loại tài khoản';

  @override
  String get roleLabel => 'Vai trò';

  @override
  String get providerHcmut => 'HCMUT';

  @override
  String get providerGoogle => 'Google';

  @override
  String get providerSso => 'SSO';

  @override
  String get webLoginCodeTitle => 'Mã đăng nhập Web';

  @override
  String get webLoginCodeHint =>
      'Dùng mã 6 chữ số một lần này để đăng nhập trên cổng web BK Cal.';

  @override
  String get generateWebCode => 'Tạo mã đăng nhập Web';

  @override
  String codeExpiresIn(String time) {
    return 'Hết hạn sau $time';
  }

  @override
  String get copiedToClipboard => 'Đã sao chép vào bộ nhớ tạm';

  @override
  String get tapCodeToCopy => 'Chạm vào mã để sao chép';

  @override
  String get codeExpired => 'Mã đã hết hạn. Vui lòng tạo mã mới.';

  @override
  String get signInWithPasskey => 'Đăng nhập bằng Passkey';

  @override
  String get passkeyNoCredential =>
      'Không tìm thấy Passkey trên thiết bị này. Vui lòng đăng nhập và thêm Passkey trong Hồ sơ tài khoản.';

  @override
  String passkeyFailed(String error) {
    return 'Đăng nhập Passkey thất bại: $error';
  }

  @override
  String get passkeySectionTitle => 'Vân tay & Khóa màn hình';

  @override
  String get passkeySectionHint =>
      'Sử dụng vân tay, khuôn mặt hoặc khóa màn hình trên thiết bị để đăng nhập nhanh mà không cần nhập mật khẩu.';

  @override
  String get addPasskeyButton => 'Thêm Passkey trên thiết bị này';

  @override
  String get passkeyEmpty => 'Chưa có Passkey nào được đăng ký.';

  @override
  String get passkeyAddedSuccess => 'Đã thêm Passkey cho thiết bị này.';

  @override
  String get passkeyDeletedSuccess => 'Đã xóa Passkey.';

  @override
  String get passkeyDeleteConfirm =>
      'Xóa Passkey này? Bạn sẽ không thể dùng nó để đăng nhập trên thiết bị đó nữa.';

  @override
  String get passkeyDeviceLabel => 'Thiết bị Android';

  @override
  String get examPrepIncludedNote => 'đã gồm +15p phát đề';

  @override
  String get examGuardTitle => 'Chế độ Phòng Thi';

  @override
  String get examGuardSubtitle =>
      'Nhắc trước 2 phút; tự Im lặng tuyệt đối (DND) & nhắc tắt nguồn trước 1 phút';

  @override
  String get examGuardSummaryOn => 'Bật (nhắc 2p, im lặng & nhắc tắt nguồn 1p)';

  @override
  String get examGuardSummaryOff => 'Tắt';

  @override
  String get examPermissionsSectionTitle => 'Quyền Chế độ Phòng Thi';

  @override
  String get examPermissionsAndroidNote =>
      'Android không cho ứng dụng thường tự tắt nguồn khi máy chưa Root. Cấp quyền Không làm phiền (DND) để tự bật Im lặng tuyệt đối 1 phút trước giờ thi, và Trợ năng (tùy chọn) để mở sẵn Menu Nguồn 1 chạm.';

  @override
  String get permDndTitle => 'Không làm phiền (Im lặng tuyệt đối)';

  @override
  String get permAccessibilityTitle => 'Mở Menu Nguồn 1 chạm (Tùy chọn)';

  @override
  String get permStatusOptional => 'Tùy chọn';

  @override
  String get openSettingsAction => 'Cài đặt';
}
