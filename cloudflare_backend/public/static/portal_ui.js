(function () {
  "use strict";

  const THEME_STORAGE_KEY = "bkcal_theme";
  const LANG_STORAGE_KEY = "bkcal_lang";

  const DICT = {
    vi: {
      "brand.adminConsole": "Admin Console",
      "brand.contributorPortal": "Contributor Portal",
      "brand.studentPortal": "Student Portal",
      "brand.webPortal": "Web Portal",
      "nav.analytics": "Thống kê & Quản trị",
      "nav.schedule": "Thời khóa biểu Excel",
      "nav.security": "Bảo mật & Passkey",
      "nav.toggle": "Mở menu điều hướng",
      "pref.theme": "Giao diện",
      "pref.language": "Ngôn ngữ",
      "theme.light": "Sáng",
      "theme.dark": "Tối",
      "theme.system": "Hệ thống",
      "auth.logout": "Đăng xuất",
      "login.badge": "BK Cal Web Portal",
      "login.title": "Đăng nhập BK Cal",
      "login.subtitle":
        "Nhập thời khóa biểu Excel (.xlsx) và đồng bộ trực tiếp sang ứng dụng BK Cal trên điện thoại.",
      "login.googleBtn": "Đăng nhập bằng Google",
      "login.googleDisabled":
        "Google OAuth chưa được cấu hình trên máy chủ này.",
      "login.passkeyBtn": "Đăng nhập bằng Passkey",
      "login.dividerCode": "hoặc mã đăng nhập từ App (HCMUT / Google)",
      "login.codeLabel": "Mã 6 chữ số từ BK Cal App",
      "login.codeBtn": "Đăng nhập bằng mã App",
      "login.dividerSso": "Admin & Contributor SSO",
      "login.identifierLabel": "Email hoặc Username",
      "login.passwordLabel": "Mật khẩu",
      "login.ssoBtn": "Đăng nhập (SSO)",
      "onboard.badge": "Hoàn tất tài khoản Google",
      "onboard.title": "Chào mừng đến với BK Cal",
      "onboard.subtitle":
        "Vui lòng xác nhận họ và tên hiển thị của bạn để hoàn tất đăng nhập.",
      "onboard.fullNameLabel": "Họ và tên (Full Name)",
      "onboard.fullNamePlaceholder": "Nguyễn Văn A",
      "onboard.submitBtn": "Hoàn tất & Vào Portal",
      "onboard.backBtn": "Quay lại trang đăng nhập",
      "kpi.totalUsers": "Tổng số tài khoản",
      "kpi.totalUsersMeta": "Tài khoản đã đăng ký trên hệ thống",
      "kpi.uniqueEmails": "Email đăng nhập duy nhất",
      "kpi.uniqueEmailsMeta": "Email duy nhất từng đăng nhập",
      "kpi.syncStatus": "Trạng thái đồng bộ TKB",
      "kpi.statusActive": "Đang bật",
      "kpi.statusOff": "Đang tắt",
      "kpi.unitCourses": "lớp",
      "kpi.noTimetable": "Chưa có thời khóa biểu Excel",
      "kpi.semesterShort": "HK",
      "contrib.title": "Quản lý Contributor SSO",
      "contrib.subtitle":
        "Tạo tài khoản Contributor mới (đăng nhập SSO) hoặc phân quyền từ danh sách người dùng bên dưới.",
      "contrib.email": "Email",
      "contrib.fullName": "Họ và tên",
      "contrib.fullNamePlaceholder": "Nguyễn Văn B",
      "contrib.password": "Mật khẩu SSO",
      "contrib.passwordPlaceholder": "Ít nhất 4 ký tự",
      "contrib.submit": "Tạo Contributor",
      "contrib.creating": "Đang tạo...",
      "contrib.created": 'Đã tạo tài khoản Contributor "{email}" thành công.',
      "users.title": "Quản lý người dùng & Lịch sử đăng nhập",
      "users.subtitle":
        "Tìm kiếm nhanh theo email, họ tên, username, nhà cung cấp hoặc tài khoản HCMUT.",
      "users.searchPlaceholder": "Tìm email, họ tên, username, device...",
      "users.uniqueHeading": "Email đăng nhập duy nhất",
      "users.registeredHeading": "Tài khoản đã đăng ký",
      "users.colEmail": "Email",
      "users.colLoginCount": "Số lần đăng nhập",
      "users.colFirstLogin": "Đăng nhập đầu",
      "users.colLastLogin": "Đăng nhập cuối",
      "users.colDevice": "Device ID",
      "users.colUsername": "Username",
      "users.colFullName": "Họ và tên",
      "users.colProvider": "Nhà cung cấp",
      "users.colRole": "Vai trò",
      "users.colHcmut": "Liên kết HCMUT",
      "users.colSchedules": "Số lịch",
      "users.colActions": "Thao tác",
      "users.notLinked": "Chưa liên kết",
      "users.emptyUnique": "Chưa có lịch sử đăng nhập nào.",
      "users.emptyUsers": "Chưa có người dùng nào đăng ký.",
      "users.adminProtected": "Admin",
      "users.demoteStudent": "Hạ về Student",
      "users.promoteContributor": "Cấp Contributor",
      "users.delete": "Xóa",
      "users.deleting": "Đang xóa...",
      "users.confirmDelete":
        'Xác nhận xóa tài khoản "{email}"? Toàn bộ dữ liệu lịch và lịch sử đăng nhập của tài khoản này sẽ bị xóa vĩnh viễn.',
      "users.deleted": 'Đã xóa tài khoản "{email}" và dữ liệu liên quan.',
      "users.promptContribPassword":
        "Nhập mật khẩu SSO cho Contributor (bỏ trống nếu giữ mật khẩu hiện tại):",
      "users.confirmDemote": "Xác nhận hạ tài khoản này về Student?",
      "users.roleUpdated": 'Đã cập nhật quyền thành "{role}".',
      "demo.title": "Quản lý Thời khóa biểu Excel",
      "demo.subtitle":
        "Tải lên file Excel (.xlsx) thời khóa biểu, xem trước theo từng tuần ISO và bật đồng bộ trực tiếp sang ứng dụng BK Cal của bạn.",
      "demo.downloadTemplate": "Tải file mẫu (.xlsx)",
      "demo.toggleOn": "Đang Bật Đồng Bộ",
      "demo.toggleOff": "Đang Tắt Đồng Bộ",
      "demo.showBadge": "Hiện nhãn [Demo]",
      "demo.showBadgeTitle":
        "Bật để hiển thị nhãn [Demo] trên app mobile; tắt để lưu thành lịch học chính thức có nhắc nhở.",
      "demo.noSavedPill": "Chưa lưu lịch Excel",
      "demo.savedPill": "{semPrefix}{filename} ({count} lớp)",
      "demo.viewSaved": "Xem lịch đang lưu",
      "demo.delete": "Xóa lịch Excel",
      "demo.dropTitle": "Kéo thả file .xlsx vào đây hoặc nhấn để chọn",
      "demo.dropHint":
        "Hỗ trợ bảng Google Sheets / Excel thời khóa biểu (.xlsx)",
      "demo.dropSelected":
        'Đã chọn ({size} KB) — nhấn "Xem trước thời khóa biểu" để phân tích.',
      "demo.semesterLabel": "Học kỳ (Semester)",
      "demo.previewBtn": "Xem trước thời khóa biểu",
      "demo.parsingBtn": "Đang phân tích...",
      "demo.prevWeek": "‹ Trước",
      "demo.nextWeek": "Sau ›",
      "demo.allWeeks": "Tất cả tuần",
      "demo.weekLabel": "Tuần {week}",
      "demo.weekSummaryAll": "Hiển thị tất cả {count} lớp",
      "demo.weekSummarySingle": "Tuần {week}: {count} lớp",
      "demo.parsedHeading": "Danh sách môn học đã phân tích",
      "demo.rowsCount": "{count} dòng",
      "demo.colDay": "Thứ",
      "demo.colPeriod": "Tiết",
      "demo.colTime": "Khung giờ",
      "demo.colCode": "Mã MH",
      "demo.colSubject": "Môn học",
      "demo.colCredits": "TC",
      "demo.colGroup": "Nhóm",
      "demo.colRoom": "Phòng",
      "demo.colWeeks": "Tuần học",
      "demo.draftReady": "Sẵn sàng áp dụng?",
      "demo.draftNote":
        "Xác nhận sẽ thay thế lịch Excel đang lưu và tự động bật đồng bộ cho tài khoản của bạn.",
      "demo.cancelPreview": "Hủy xem trước",
      "demo.confirmSave": "Xác nhận & Lưu TKB",
      "demo.savingBtn": "Đang lưu...",
      "demo.gutterHead": "Giờ / Tiết",
      "demo.emptyWeek": "Không có lịch học trong tuần đang chọn.",
      "demo.modeDraft":
        "Chế độ: <strong>Bản xem trước (chưa áp dụng)</strong> · {filename}",
      "demo.modeDraftRight":
        "Học kỳ: <strong>{semester}</strong> · {count} lớp",
      "demo.modeSaved":
        "Chế độ: <strong>Thời khóa biểu đang lưu</strong> ({status})",
      "demo.modeSavedRight": "{filename} · HK {semester} · {count} lớp",
      "demo.statusOn": "Đang bật đồng bộ",
      "demo.statusOff": "Đang tắt đồng bộ",
      "demo.warningsTitle": "Cảnh báo phân tích ({count}):",
      "demo.popoverFallbackTitle": "Chi tiết môn học",
      "demo.popoverCode": "Mã MH:",
      "demo.popoverCredits": "Số tín chỉ:",
      "demo.popoverGroupPrefix": "Nhóm",
      "demo.popoverTime": "Thời gian:",
      "demo.popoverPeriodPrefix": "Tiết",
      "demo.popoverRoom": "Phòng:",
      "demo.popoverSemester": "Học kỳ:",
      "demo.popoverWeeks": "Tuần học:",
      "demo.tooltipRoomPrefix": "Phòng",
      "demo.tooltipWeekPrefix": "Tuần",
      "demo.msgSelectXlsx": "Vui lòng chọn file định dạng .xlsx.",
      "demo.msgSelectBeforePreview":
        "Vui lòng chọn file .xlsx trước khi xem trước.",
      "demo.msgParsedPreview":
        'Đã phân tích {count} lớp học từ "{filename}". Kiểm tra lịch bên dưới rồi bấm "Xác nhận & Lưu TKB".',
      "demo.msgSaved":
        "Đã lưu và bật đồng bộ thời khóa biểu ({count} lớp, HK {semester}).",
      "demo.msgCancelled": "Đã hủy bản xem trước.",
      "demo.msgNoSaved": "Hiện chưa có lịch Demo nào được lưu.",
      "demo.msgToggleOn":
        "Đã bật đồng bộ thời khóa biểu Excel cho tài khoản của bạn.",
      "demo.msgToggleOff":
        "Đã tắt đồng bộ thời khóa biểu Excel (dữ liệu vẫn được giữ lại).",
      "demo.msgBadgeOn": "Đã bật nhãn [Demo] cho thời khóa biểu Excel.",
      "demo.msgBadgeOff":
        "Đã tắt nhãn [Demo] — lịch được lưu như lịch chính thức có nhắc nhở.",
      "demo.confirmDelete":
        "Xác nhận xóa toàn bộ thời khóa biểu Demo đang lưu? Hành động này không thể hoàn tác.",
      "demo.msgDeleted": "Đã xóa thời khóa biểu Demo khỏi hệ thống.",
      "demo.errSheetJs":
        "Thư viện đọc Excel (SheetJS) chưa tải xong. Vui lòng thử lại.",
      "demo.errNoSheet": "File Excel không có sheet nào.",
      "demo.errRequest": "Yêu cầu thất bại (HTTP {status})",
      "legacy.title": "Nhập lịch hàng loạt kiểu cũ (.csv / .xlsx)",
      "legacy.subtitle":
        "Nhập lịch hàng loạt theo định dạng cũ cho từng tài khoản",
      "legacy.hint":
        "Tải file mẫu, điền lịch học của sinh viên và tải lên file .csv hoặc .xlsx.",
      "legacy.dlCsv": "Tải mẫu (.csv)",
      "legacy.dlXlsx": "Tải mẫu Demo (.xlsx)",
      "legacy.uploadLabel": "Tải lên file lịch (.csv hoặc .xlsx)",
      "legacy.submit": "Nhập lịch học",
      "legacy.importing": "Đang nhập...",
      "legacy.errXlsx": "Nhập file .xlsx thất bại.",
      "day.short.1": "T2",
      "day.short.2": "T3",
      "day.short.3": "T4",
      "day.short.4": "T5",
      "day.short.5": "T6",
      "day.short.6": "T7",
      "day.short.7": "CN",
      "day.full.1": "Thứ 2",
      "day.full.2": "Thứ 3",
      "day.full.3": "Thứ 4",
      "day.full.4": "Thứ 5",
      "day.full.5": "Thứ 6",
      "day.full.6": "Thứ 7",
      "day.full.7": "Chủ nhật",
      "passkey.title": "Bảo mật & Passkey",
      "passkey.subtitle":
        "Đăng ký Passkey (vân tay, Face ID, khóa bảo mật hoặc trình quản lý mật khẩu) để đăng nhập nhanh không cần mật khẩu.",
      "passkey.deviceNameLabel": "Tên thiết bị (tùy chọn)",
      "passkey.deviceNamePlaceholder": "Ví dụ: Laptop Chrome, Pixel 9",
      "passkey.registerBtn": "Đăng ký Passkey mới",
      "passkey.registeringBtn": "Đang đăng ký...",
      "passkey.loggingInBtn": "Đang xác thực Passkey...",
      "passkey.listHeading": "Passkey đã đăng ký",
      "passkey.loading": "Đang tải danh sách Passkey...",
      "passkey.empty": "Bạn chưa đăng ký Passkey nào.",
      "passkey.defaultName": "Passkey không tên",
      "passkey.deviceTypeMulti": "Đồng bộ đa thiết bị",
      "passkey.deviceTypeSingle": "Trên thiết bị",
      "passkey.backedUp": "Đã sao lưu",
      "passkey.createdAt": "Tạo lúc: {date}",
      "passkey.lastUsedAt": "Dùng gần nhất: {date}",
      "passkey.neverUsed": "Chưa sử dụng",
      "passkey.deleteBtn": "Xóa",
      "passkey.deletingBtn": "Đang xóa...",
      "passkey.confirmDelete": 'Xác nhận xóa Passkey "{name}"?',
      "passkey.msgUnsupported":
        "Trình duyệt hoặc thiết bị này không hỗ trợ Passkey (WebAuthn).",
      "passkey.msgRegistered": 'Đã đăng ký Passkey "{name}" thành công.',
      "passkey.msgDeleted": "Đã xóa Passkey khỏi tài khoản.",
      "passkey.msgCancelled": "Bạn đã hủy thao tác Passkey.",
      "passkey.msgLoginFailed": "Đăng nhập bằng Passkey thất bại.",
      "passkey.msgRegisterFailed": "Không thể đăng ký Passkey.",
      "passkey.msgLoadFailed": "Không thể tải danh sách Passkey.",
      "passkey.msgDeleteFailed": "Không thể xóa Passkey.",
    },
    en: {
      "brand.adminConsole": "Admin Console",
      "brand.contributorPortal": "Contributor Portal",
      "brand.studentPortal": "Student Portal",
      "brand.webPortal": "Web Portal",
      "nav.analytics": "Analytics & Admin",
      "nav.schedule": "Excel Timetable",
      "nav.security": "Security & Passkeys",
      "nav.toggle": "Toggle navigation",
      "pref.theme": "Theme",
      "pref.language": "Language",
      "theme.light": "Light",
      "theme.dark": "Dark",
      "theme.system": "System",
      "auth.logout": "Logout",
      "login.badge": "BK Cal Web Portal",
      "login.title": "Sign in to BK Cal",
      "login.subtitle":
        "Import your Excel timetable (.xlsx) and sync it directly to the BK Cal mobile app.",
      "login.googleBtn": "Sign in with Google",
      "login.googleDisabled":
        "Google OAuth is not configured on this server.",
      "login.passkeyBtn": "Sign in with Passkey",
      "login.dividerCode": "or 6-digit login code from App (HCMUT / Google)",
      "login.codeLabel": "6-digit code from BK Cal App",
      "login.codeBtn": "Sign in with App Code",
      "login.dividerSso": "Admin & Contributor SSO",
      "login.identifierLabel": "Email or Username",
      "login.passwordLabel": "Password",
      "login.ssoBtn": "Sign In (SSO)",
      "onboard.badge": "Complete Google Profile",
      "onboard.title": "Welcome to BK Cal",
      "onboard.subtitle":
        "Please confirm your display name to complete signing in.",
      "onboard.fullNameLabel": "Full Name",
      "onboard.fullNamePlaceholder": "Jane Doe",
      "onboard.submitBtn": "Complete & Enter Portal",
      "onboard.backBtn": "Back to Login",
      "kpi.totalUsers": "Total Registered Accounts",
      "kpi.totalUsersMeta": "Accounts registered on the system",
      "kpi.uniqueEmails": "Unique Logged-in Emails",
      "kpi.uniqueEmailsMeta": "Distinct emails that have signed in",
      "kpi.syncStatus": "Timetable Sync Status",
      "kpi.statusActive": "Active",
      "kpi.statusOff": "Off",
      "kpi.unitCourses": "classes",
      "kpi.noTimetable": "No Excel timetable yet",
      "kpi.semesterShort": "Sem",
      "contrib.title": "Contributor SSO Management",
      "contrib.subtitle":
        "Create a new Contributor SSO account or manage roles from the user list below.",
      "contrib.email": "Email",
      "contrib.fullName": "Full Name",
      "contrib.fullNamePlaceholder": "Alex Nguyen",
      "contrib.password": "SSO Password",
      "contrib.passwordPlaceholder": "At least 4 characters",
      "contrib.submit": "Create Contributor",
      "contrib.creating": "Creating...",
      "contrib.created": 'Contributor account "{email}" created successfully.',
      "users.title": "Users & Login History",
      "users.subtitle":
        "Search quickly by email, full name, username, provider, or HCMUT account.",
      "users.searchPlaceholder": "Search email, name, username, device...",
      "users.uniqueHeading": "Unique Logged-in Emails",
      "users.registeredHeading": "Registered Accounts",
      "users.colEmail": "Email",
      "users.colLoginCount": "Login Count",
      "users.colFirstLogin": "First Login",
      "users.colLastLogin": "Last Login",
      "users.colDevice": "Device ID",
      "users.colUsername": "Username",
      "users.colFullName": "Full Name",
      "users.colProvider": "Provider",
      "users.colRole": "Role",
      "users.colHcmut": "HCMUT Linked",
      "users.colSchedules": "Schedules Count",
      "users.colActions": "Actions",
      "users.notLinked": "Not linked",
      "users.emptyUnique": "No user logins recorded yet.",
      "users.emptyUsers": "No registered users yet.",
      "users.adminProtected": "Admin",
      "users.demoteStudent": "Set Student",
      "users.promoteContributor": "Make Contributor",
      "users.delete": "Delete",
      "users.deleting": "Deleting...",
      "users.confirmDelete":
        'Delete account "{email}"? All schedules and login history for this user will be permanently removed.',
      "users.deleted": 'Deleted account "{email}" and its associated data.',
      "users.promptContribPassword":
        "Enter an SSO password for the Contributor (leave blank to keep current password):",
      "users.confirmDemote": "Confirm demoting this account to Student?",
      "users.roleUpdated": 'Updated role to "{role}".',
      "demo.title": "Excel Timetable Manager",
      "demo.subtitle":
        "Upload an Excel (.xlsx) timetable, preview by ISO week, and enable direct sync to your BK Cal mobile app.",
      "demo.downloadTemplate": "Download Template (.xlsx)",
      "demo.toggleOn": "Sync Enabled",
      "demo.toggleOff": "Sync Disabled",
      "demo.showBadge": "Show [Demo] badge",
      "demo.showBadgeTitle":
        "Enable to show the [Demo] tag on mobile; disable to save as official classes with reminders.",
      "demo.noSavedPill": "No Excel timetable saved",
      "demo.savedPill": "{semPrefix}{filename} ({count} classes)",
      "demo.viewSaved": "View Saved",
      "demo.delete": "Delete Timetable",
      "demo.dropTitle": "Drop an .xlsx file here or click to browse",
      "demo.dropHint":
        "Supports Google Sheets / Excel timetable exports (.xlsx)",
      "demo.dropSelected":
        'Selected ({size} KB) — click "Preview Timetable" to parse.',
      "demo.semesterLabel": "Semester",
      "demo.previewBtn": "Preview Timetable",
      "demo.parsingBtn": "Parsing...",
      "demo.prevWeek": "‹ Prev",
      "demo.nextWeek": "Next ›",
      "demo.allWeeks": "All weeks",
      "demo.weekLabel": "Week {week}",
      "demo.weekSummaryAll": "Showing all {count} classes",
      "demo.weekSummarySingle": "Week {week}: {count} classes",
      "demo.parsedHeading": "Parsed Timetable Entries",
      "demo.rowsCount": "{count} rows",
      "demo.colDay": "Day",
      "demo.colPeriod": "Periods",
      "demo.colTime": "Time",
      "demo.colCode": "Code",
      "demo.colSubject": "Subject",
      "demo.colCredits": "Credits",
      "demo.colGroup": "Group",
      "demo.colRoom": "Room",
      "demo.colWeeks": "Weeks",
      "demo.draftReady": "Ready to apply?",
      "demo.draftNote":
        "Confirming replaces your saved Excel timetable and automatically enables sync for your account.",
      "demo.cancelPreview": "Cancel Preview",
      "demo.confirmSave": "Confirm & Save",
      "demo.savingBtn": "Saving...",
      "demo.gutterHead": "Time / Pd",
      "demo.emptyWeek": "No classes in the selected week.",
      "demo.modeDraft":
        "Mode: <strong>Draft Preview (unsaved)</strong> · {filename}",
      "demo.modeDraftRight":
        "Semester: <strong>{semester}</strong> · {count} classes",
      "demo.modeSaved": "Mode: <strong>Saved Timetable</strong> ({status})",
      "demo.modeSavedRight": "{filename} · Sem {semester} · {count} classes",
      "demo.statusOn": "Sync ON",
      "demo.statusOff": "Sync OFF",
      "demo.warningsTitle": "Parser warnings ({count}):",
      "demo.popoverFallbackTitle": "Course Details",
      "demo.popoverCode": "Code:",
      "demo.popoverCredits": "Credits:",
      "demo.popoverGroupPrefix": "Group",
      "demo.popoverTime": "Time:",
      "demo.popoverPeriodPrefix": "Periods",
      "demo.popoverRoom": "Room:",
      "demo.popoverSemester": "Semester:",
      "demo.popoverWeeks": "Weeks:",
      "demo.tooltipRoomPrefix": "Room",
      "demo.tooltipWeekPrefix": "Weeks",
      "demo.msgSelectXlsx": "Please select an .xlsx Excel file.",
      "demo.msgSelectBeforePreview":
        "Please select an .xlsx file before previewing.",
      "demo.msgParsedPreview":
        'Parsed {count} classes from "{filename}". Review the schedule below and click "Confirm & Save".',
      "demo.msgSaved":
        "Saved and enabled timetable sync ({count} classes, Sem {semester}).",
      "demo.msgCancelled": "Draft preview cancelled.",
      "demo.msgNoSaved": "No saved Excel timetable found yet.",
      "demo.msgToggleOn":
        "Excel timetable sync enabled for your account.",
      "demo.msgToggleOff":
        "Excel timetable sync disabled (your data is preserved).",
      "demo.msgBadgeOn": "Enabled [Demo] badge for Excel timetable.",
      "demo.msgBadgeOff":
        "Disabled [Demo] badge — saved as official classes with reminders.",
      "demo.confirmDelete":
        "Delete your saved Excel timetable? This action cannot be undone.",
      "demo.msgDeleted": "Deleted saved Excel timetable.",
      "demo.errSheetJs":
        "Excel reader library (SheetJS) is still loading. Please try again.",
      "demo.errNoSheet": "Excel file contains no sheets.",
      "demo.errRequest": "Request failed (HTTP {status})",
      "legacy.title": "Legacy Bulk Schedule Import (.csv / .xlsx)",
      "legacy.subtitle":
        "Bulk-import schedules for multiple accounts in the legacy format",
      "legacy.hint":
        "Download a formatted template, fill in student schedule rows, and upload .csv or .xlsx.",
      "legacy.dlCsv": "Download Template (.csv)",
      "legacy.dlXlsx": "Download Demo Template (.xlsx)",
      "legacy.uploadLabel": "Upload Schedule File (.csv or .xlsx)",
      "legacy.submit": "Import Schedules",
      "legacy.importing": "Importing...",
      "legacy.errXlsx": "Failed to import .xlsx file.",
      "day.short.1": "Mon",
      "day.short.2": "Tue",
      "day.short.3": "Wed",
      "day.short.4": "Thu",
      "day.short.5": "Fri",
      "day.short.6": "Sat",
      "day.short.7": "Sun",
      "day.full.1": "Monday",
      "day.full.2": "Tuesday",
      "day.full.3": "Wednesday",
      "day.full.4": "Thursday",
      "day.full.5": "Friday",
      "day.full.6": "Saturday",
      "day.full.7": "Sunday",
      "passkey.title": "Security & Passkeys",
      "passkey.subtitle":
        "Register a Passkey (fingerprint, Face ID, security key, or password manager) for fast passwordless sign-in.",
      "passkey.deviceNameLabel": "Device name (optional)",
      "passkey.deviceNamePlaceholder": "e.g. Laptop Chrome, Pixel 9",
      "passkey.registerBtn": "Register New Passkey",
      "passkey.registeringBtn": "Registering...",
      "passkey.loggingInBtn": "Verifying Passkey...",
      "passkey.listHeading": "Registered Passkeys",
      "passkey.loading": "Loading passkeys...",
      "passkey.empty": "You have not registered any passkeys yet.",
      "passkey.defaultName": "Unnamed Passkey",
      "passkey.deviceTypeMulti": "Multi-device",
      "passkey.deviceTypeSingle": "Single-device",
      "passkey.backedUp": "Backed up",
      "passkey.createdAt": "Created: {date}",
      "passkey.lastUsedAt": "Last used: {date}",
      "passkey.neverUsed": "Never used",
      "passkey.deleteBtn": "Delete",
      "passkey.deletingBtn": "Deleting...",
      "passkey.confirmDelete": 'Delete passkey "{name}"?',
      "passkey.msgUnsupported":
        "Passkeys (WebAuthn) are not supported on this browser or device.",
      "passkey.msgRegistered": 'Registered passkey "{name}" successfully.',
      "passkey.msgDeleted": "Removed passkey from your account.",
      "passkey.msgCancelled": "Passkey operation was cancelled.",
      "passkey.msgLoginFailed": "Passkey sign-in failed.",
      "passkey.msgRegisterFailed": "Failed to register passkey.",
      "passkey.msgLoadFailed": "Failed to load passkeys.",
      "passkey.msgDeleteFailed": "Failed to delete passkey.",
    },
  };

  function resolveInitialLang() {
    try {
      const stored = localStorage.getItem(LANG_STORAGE_KEY);
      if (stored === "vi" || stored === "en") return stored;
    } catch (_) {}
    const docLang = document.documentElement.dataset.lang;
    if (docLang === "vi" || docLang === "en") return docLang;
    const navLang = (navigator.language || "").toLowerCase();
    return navLang.startsWith("vi") ? "vi" : "en";
  }

  let currentLang = resolveInitialLang();

  function formatTemplate(template, vars) {
    if (!vars) return template;
    return String(template).replace(/\{(\w+)\}/g, function (_, k) {
      return vars[k] !== undefined && vars[k] !== null ? String(vars[k]) : "";
    });
  }

  function t(key, vars) {
    const langDict = DICT[currentLang] || DICT.vi;
    const template =
      langDict[key] !== undefined
        ? langDict[key]
        : DICT.vi[key] !== undefined
        ? DICT.vi[key]
        : key;
    return formatTemplate(template, vars);
  }

  function applyTranslations(root) {
    const scope = root || document;
    const textEls = scope.querySelectorAll("[data-i18n]");
    for (const el of textEls) {
      const key = el.getAttribute("data-i18n");
      if (key) {
        el.textContent = t(key);
      }
    }
    const placeholderEls = scope.querySelectorAll("[data-i18n-placeholder]");
    for (const el of placeholderEls) {
      const key = el.getAttribute("data-i18n-placeholder");
      if (key) {
        el.setAttribute("placeholder", t(key));
      }
    }
    const titleEls = scope.querySelectorAll("[data-i18n-title]");
    for (const el of titleEls) {
      const key = el.getAttribute("data-i18n-title");
      if (key) {
        el.setAttribute("title", t(key));
      }
    }
    const ariaEls = scope.querySelectorAll("[data-i18n-aria-label]");
    for (const el of ariaEls) {
      const key = el.getAttribute("data-i18n-aria-label");
      if (key) {
        el.setAttribute("aria-label", t(key));
      }
    }
  }

  function syncLangButtons() {
    const buttons = document.querySelectorAll("[data-lang-value]");
    for (const btn of buttons) {
      const active = btn.getAttribute("data-lang-value") === currentLang;
      btn.classList.toggle("is-active", active);
      btn.setAttribute("aria-pressed", active ? "true" : "false");
    }
  }

  function setLang(lang) {
    const next = lang === "en" ? "en" : "vi";
    currentLang = next;
    try {
      localStorage.setItem(LANG_STORAGE_KEY, next);
    } catch (_) {}
    document.documentElement.lang = next;
    document.documentElement.dataset.lang = next;
    syncLangButtons();
    applyTranslations(document);
    window.dispatchEvent(
      new CustomEvent("bkcal:langchange", { detail: { lang: next } })
    );
  }

  window.BKCalI18n = {
    getLang: function () {
      return currentLang;
    },
    setLang: setLang,
    t: t,
    applyTranslations: applyTranslations,
  };

  // Theme Controller
  const colorSchemeMedia = window.matchMedia
    ? window.matchMedia("(prefers-color-scheme: dark)")
    : null;

  function getThemePref() {
    try {
      const stored = localStorage.getItem(THEME_STORAGE_KEY);
      if (stored === "light" || stored === "dark" || stored === "system") {
        return stored;
      }
    } catch (_) {}
    const fromAttr = document.documentElement.dataset.themePref;
    if (fromAttr === "light" || fromAttr === "dark" || fromAttr === "system") {
      return fromAttr;
    }
    return "system";
  }

  function resolveTheme(pref) {
    if (pref === "dark") return "dark";
    if (pref === "light") return "light";
    return colorSchemeMedia && colorSchemeMedia.matches ? "dark" : "light";
  }

  function applyTheme(pref) {
    const normalized =
      pref === "light" || pref === "dark" || pref === "system" ? pref : "system";
    const resolved = resolveTheme(normalized);
    document.documentElement.dataset.themePref = normalized;
    document.documentElement.dataset.theme = resolved;

    const buttons = document.querySelectorAll("[data-theme-value]");
    for (const btn of buttons) {
      const active = btn.getAttribute("data-theme-value") === normalized;
      btn.classList.toggle("is-active", active);
      btn.setAttribute("aria-pressed", active ? "true" : "false");
    }
  }

  function setTheme(pref) {
    const normalized =
      pref === "light" || pref === "dark" || pref === "system" ? pref : "system";
    try {
      localStorage.setItem(THEME_STORAGE_KEY, normalized);
    } catch (_) {}
    applyTheme(normalized);
  }

  if (colorSchemeMedia) {
    const onMediaChange = function () {
      if (getThemePref() === "system") {
        applyTheme("system");
      }
    };
    if (typeof colorSchemeMedia.addEventListener === "function") {
      colorSchemeMedia.addEventListener("change", onMediaChange);
    } else if (typeof colorSchemeMedia.addListener === "function") {
      colorSchemeMedia.addListener(onMediaChange);
    }
  }

  // Sidebar Tab Switching & Mobile Drawer
  function initSidebarAndShell() {
    const shell = document.querySelector(".portal-shell");
    const sidebar = document.getElementById("portal-sidebar");
    const backdrop = document.getElementById("sidebar-backdrop");
    const toggleBtn = document.getElementById("sidebar-toggle-btn");

    function setDrawerOpen(open) {
      if (!sidebar || !backdrop) return;
      sidebar.classList.toggle("is-open", open);
      backdrop.classList.toggle("is-open", open);
      if (toggleBtn) {
        toggleBtn.setAttribute("aria-expanded", open ? "true" : "false");
      }
    }

    if (toggleBtn) {
      toggleBtn.addEventListener("click", function () {
        const isOpen = sidebar && sidebar.classList.contains("is-open");
        setDrawerOpen(!isOpen);
      });
    }

    if (backdrop) {
      backdrop.addEventListener("click", function () {
        setDrawerOpen(false);
      });
    }

    document.addEventListener("keydown", function (event) {
      if (event.key === "Escape") {
        setDrawerOpen(false);
      }
    });

    if (!shell) return;

    const navItems = Array.from(document.querySelectorAll("[data-nav-tab]"));
    const panels = Array.from(document.querySelectorAll(".portal-panel[data-panel]"));
    if (panels.length === 0) return;

    function panelExists(tabName) {
      return panels.some((p) => p.getAttribute("data-panel") === tabName);
    }

    function activateTab(tabName, updateHash) {
      const fallbackTab =
        shell.getAttribute("data-default-tab") ||
        panels[0].getAttribute("data-panel");
      const targetTab = panelExists(tabName) ? tabName : fallbackTab;

      for (const panel of panels) {
        const isMatch = panel.getAttribute("data-panel") === targetTab;
        panel.classList.toggle("is-active", isMatch);
        panel.classList.toggle("hidden", !isMatch);
      }

      for (const item of navItems) {
        const isMatch = item.getAttribute("data-nav-tab") === targetTab;
        item.classList.toggle("is-active", isMatch);
        if (isMatch) {
          item.setAttribute("aria-current", "page");
        } else {
          item.removeAttribute("aria-current");
        }
      }

      if (updateHash && targetTab) {
        try {
          if (window.location.hash !== `#${targetTab}`) {
            history.replaceState(null, "", `#${targetTab}`);
          }
        } catch (_) {}
      }
    }

    for (const item of navItems) {
      item.addEventListener("click", function () {
        const tab = item.getAttribute("data-nav-tab");
        if (tab) {
          activateTab(tab, true);
        }
        setDrawerOpen(false);
      });
    }

    const hashTab = (window.location.hash || "").replace(/^#/, "");
    const initialTab = panelExists(hashTab)
      ? hashTab
      : shell.getAttribute("data-default-tab") || panels[0].getAttribute("data-panel");
    activateTab(initialTab, false);

    window.addEventListener("hashchange", function () {
      const nextHash = (window.location.hash || "").replace(/^#/, "");
      if (panelExists(nextHash)) {
        activateTab(nextHash, false);
      }
    });
  }

  // Click delegation for Theme & Language switchers
  document.addEventListener("click", function (event) {
    const themeBtn = event.target.closest("[data-theme-value]");
    if (themeBtn) {
      const pref = themeBtn.getAttribute("data-theme-value");
      setTheme(pref);
      return;
    }
    const langBtn = event.target.closest("[data-lang-value]");
    if (langBtn) {
      const lang = langBtn.getAttribute("data-lang-value");
      setLang(lang);
    }
  });

  // Initial sync
  applyTheme(getThemePref());
  document.documentElement.lang = currentLang;
  document.documentElement.dataset.lang = currentLang;
  syncLangButtons();
  applyTranslations(document);
  initSidebarAndShell();

  // --- WebAuthn / Passkey Helpers & Controllers ---
  function bufferToBase64Url(buf) {
    const bytes = buf instanceof Uint8Array ? buf : new Uint8Array(buf);
    let binary = "";
    for (let i = 0; i < bytes.length; i++) {
      binary += String.fromCharCode(bytes[i]);
    }
    return btoa(binary)
      .replace(/\+/g, "-")
      .replace(/\//g, "_")
      .replace(/=+$/g, "");
  }

  function base64UrlToBuffer(b64url) {
    let b64 = String(b64url || "").replace(/-/g, "+").replace(/_/g, "/");
    const mod = b64.length % 4;
    if (mod === 2) b64 += "==";
    else if (mod === 3) b64 += "=";
    const binary = atob(b64);
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i++) {
      bytes[i] = binary.charCodeAt(i);
    }
    return bytes.buffer;
  }

  function prepareCreationOptions(opts) {
    const out = Object.assign({}, opts);
    out.challenge = base64UrlToBuffer(opts.challenge);
    if (opts.user && opts.user.id) {
      out.user = Object.assign({}, opts.user, {
        id: base64UrlToBuffer(opts.user.id),
      });
    }
    if (Array.isArray(opts.excludeCredentials)) {
      out.excludeCredentials = opts.excludeCredentials.map(function (c) {
        return Object.assign({}, c, { id: base64UrlToBuffer(c.id) });
      });
    }
    return out;
  }

  function prepareRequestOptions(opts) {
    const out = Object.assign({}, opts);
    out.challenge = base64UrlToBuffer(opts.challenge);
    if (Array.isArray(opts.allowCredentials)) {
      out.allowCredentials = opts.allowCredentials.map(function (c) {
        return Object.assign({}, c, { id: base64UrlToBuffer(c.id) });
      });
    }
    return out;
  }

  function serializeRegistrationCredential(cred) {
    const resp = cred.response;
    const transports =
      typeof resp.getTransports === "function" ? resp.getTransports() : undefined;
    return {
      id: cred.id,
      rawId: bufferToBase64Url(cred.rawId),
      type: cred.type,
      authenticatorAttachment: cred.authenticatorAttachment || undefined,
      clientExtensionResults:
        typeof cred.getClientExtensionResults === "function"
          ? cred.getClientExtensionResults()
          : {},
      response: {
        clientDataJSON: bufferToBase64Url(resp.clientDataJSON),
        attestationObject: bufferToBase64Url(resp.attestationObject),
        transports: transports,
      },
    };
  }

  function serializeAuthenticationCredential(cred) {
    const resp = cred.response;
    return {
      id: cred.id,
      rawId: bufferToBase64Url(cred.rawId),
      type: cred.type,
      authenticatorAttachment: cred.authenticatorAttachment || undefined,
      clientExtensionResults:
        typeof cred.getClientExtensionResults === "function"
          ? cred.getClientExtensionResults()
          : {},
      response: {
        clientDataJSON: bufferToBase64Url(resp.clientDataJSON),
        authenticatorData: bufferToBase64Url(resp.authenticatorData),
        signature: bufferToBase64Url(resp.signature),
        userHandle: resp.userHandle ? bufferToBase64Url(resp.userHandle) : undefined,
      },
    };
  }

  function escapePasskeyHtml(val) {
    return String(val === undefined || val === null ? "" : val)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#39;");
  }

  function formatPasskeyTimestamp(isoStr) {
    if (!isoStr) return "";
    try {
      const normalized =
        isoStr.indexOf("T") === -1 && isoStr.indexOf("Z") === -1
          ? isoStr.replace(" ", "T") + "Z"
          : isoStr;
      const d = new Date(normalized);
      if (Number.isNaN(d.getTime())) return isoStr;
      return d.toLocaleString(currentLang === "vi" ? "vi-VN" : "en-US", {
        year: "numeric",
        month: "2-digit",
        day: "2-digit",
        hour: "2-digit",
        minute: "2-digit",
      });
    } catch (_) {
      return isoStr;
    }
  }

  function isWebAuthnSupported() {
    return (
      typeof window.PublicKeyCredential !== "undefined" &&
      typeof navigator !== "undefined" &&
      navigator.credentials &&
      typeof navigator.credentials.create === "function" &&
      typeof navigator.credentials.get === "function"
    );
  }

  function showPasskeyBanner(el, type, message) {
    if (!el) return;
    el.className = "alert alert-" + (type || "error");
    el.textContent = message;
  }

  function hidePasskeyBanner(el) {
    if (!el) return;
    el.className = "alert hidden";
    el.textContent = "";
  }

  // Login page Passkey button
  const passkeyLoginBtn = document.getElementById("btn-passkey-login");
  const passkeyLoginErr = document.getElementById("passkey-login-error");
  if (passkeyLoginBtn) {
    passkeyLoginBtn.addEventListener("click", async function () {
      if (passkeyLoginErr) {
        passkeyLoginErr.className = "alert alert-error hidden passkey-login-error";
        passkeyLoginErr.textContent = "";
      }
      if (!isWebAuthnSupported()) {
        if (passkeyLoginErr) {
          passkeyLoginErr.className = "alert alert-error passkey-login-error";
          passkeyLoginErr.textContent = t("passkey.msgUnsupported");
        }
        return;
      }

      const labelSpan = passkeyLoginBtn.querySelector("span");
      const originalLabel = labelSpan ? labelSpan.textContent : "";
      passkeyLoginBtn.disabled = true;
      if (labelSpan) labelSpan.textContent = t("passkey.loggingInBtn");

      try {
        const optResp = await fetch("/api/auth/passkey/login/options", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({}),
        });
        const optData = await optResp.json().catch(function () {
          return {};
        });
        if (!optResp.ok || !optData.challenge_id || !optData.options) {
          throw new Error(optData.detail || t("passkey.msgLoginFailed"));
        }

        const assertion = await navigator.credentials.get({
          publicKey: prepareRequestOptions(optData.options),
        });
        if (!assertion) {
          throw new Error(t("passkey.msgCancelled"));
        }

        const verifyResp = await fetch("/api/auth/passkey/login/verify", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          credentials: "same-origin",
          body: JSON.stringify({
            challenge_id: optData.challenge_id,
            credential: serializeAuthenticationCredential(assertion),
            set_cookie: true,
          }),
        });
        const verifyData = await verifyResp.json().catch(function () {
          return {};
        });
        if (!verifyResp.ok) {
          throw new Error(verifyData.detail || t("passkey.msgLoginFailed"));
        }

        window.location.assign(verifyData.redirect || "/portal");
      } catch (err) {
        const isAbort =
          err &&
          (err.name === "NotAllowedError" || err.name === "AbortError");
        const msg = isAbort
          ? t("passkey.msgCancelled")
          : (err && err.message) || t("passkey.msgLoginFailed");
        if (passkeyLoginErr) {
          passkeyLoginErr.className = "alert alert-error passkey-login-error";
          passkeyLoginErr.textContent = msg;
        }
      } finally {
        passkeyLoginBtn.disabled = false;
        if (labelSpan) labelSpan.textContent = t("login.passkeyBtn") || originalLabel;
      }
    });
  }

  // Dashboard Passkey Manager
  const passkeyListEl = document.getElementById("passkey-list");
  const passkeyFeedbackEl = document.getElementById("passkey-feedback");
  const passkeyDeviceNameEl = document.getElementById("passkey-device-name");
  const registerPasskeyBtn = document.getElementById("btn-register-passkey");
  let cachedPasskeys = null;

  function renderPasskeyList(passkeys) {
    if (!passkeyListEl) return;
    if (!Array.isArray(passkeys) || passkeys.length === 0) {
      passkeyListEl.innerHTML =
        '<p class="muted">' + escapePasskeyHtml(t("passkey.empty")) + "</p>";
      return;
    }

    passkeyListEl.innerHTML = passkeys
      .map(function (pk) {
        const name = (pk.device_name || "").trim() || t("passkey.defaultName");
        const deviceTypeLabel =
          pk.device_type === "singleDevice"
            ? t("passkey.deviceTypeSingle")
            : t("passkey.deviceTypeMulti");
        const backedUpBadge = pk.backed_up
          ? '<span class="badge badge-emerald">' +
            escapePasskeyHtml(t("passkey.backedUp")) +
            "</span>"
          : "";
        const createdText = t("passkey.createdAt", {
          date: formatPasskeyTimestamp(pk.created_at),
        });
        const lastUsedText = pk.last_used_at
          ? t("passkey.lastUsedAt", {
              date: formatPasskeyTimestamp(pk.last_used_at),
            })
          : t("passkey.neverUsed");

        return (
          '<div class="passkey-item" data-passkey-id="' +
          escapePasskeyHtml(pk.id) +
          '">' +
          '<div class="passkey-item-main">' +
          '<div class="passkey-item-title-row">' +
          '<span class="passkey-item-title">' +
          escapePasskeyHtml(name) +
          "</span>" +
          '<span class="passkey-item-badges">' +
          '<span class="badge">' +
          escapePasskeyHtml(deviceTypeLabel) +
          "</span>" +
          backedUpBadge +
          "</span>" +
          "</div>" +
          '<div class="passkey-item-meta">' +
          "<span>" +
          escapePasskeyHtml(createdText) +
          "</span>" +
          "<span>" +
          escapePasskeyHtml(lastUsedText) +
          "</span>" +
          "</div>" +
          "</div>" +
          '<button type="button" class="btn btn-danger-outline btn-sm btn-delete-passkey" data-passkey-id="' +
          escapePasskeyHtml(pk.id) +
          '" data-passkey-name="' +
          escapePasskeyHtml(name) +
          '">' +
          escapePasskeyHtml(t("passkey.deleteBtn")) +
          "</button>" +
          "</div>"
        );
      })
      .join("");
  }

  async function loadPasskeys() {
    if (!passkeyListEl) return;
    try {
      const resp = await fetch("/api/auth/passkeys", {
        credentials: "same-origin",
      });
      const data = await resp.json().catch(function () {
        return {};
      });
      if (!resp.ok) {
        throw new Error(data.detail || t("passkey.msgLoadFailed"));
      }
      cachedPasskeys = Array.isArray(data.passkeys) ? data.passkeys : [];
      renderPasskeyList(cachedPasskeys);
    } catch (err) {
      passkeyListEl.innerHTML =
        '<p class="muted">' +
        escapePasskeyHtml((err && err.message) || t("passkey.msgLoadFailed")) +
        "</p>";
    }
  }

  if (passkeyListEl) {
    loadPasskeys();

    passkeyListEl.addEventListener("click", async function (event) {
      const delBtn = event.target.closest(".btn-delete-passkey");
      if (!delBtn) return;

      const passkeyId = delBtn.getAttribute("data-passkey-id");
      const passkeyName =
        delBtn.getAttribute("data-passkey-name") || t("passkey.defaultName");
      if (!passkeyId) return;

      if (!window.confirm(t("passkey.confirmDelete", { name: passkeyName }))) {
        return;
      }

      hidePasskeyBanner(passkeyFeedbackEl);
      delBtn.disabled = true;
      delBtn.textContent = t("passkey.deletingBtn");

      try {
        const resp = await fetch(
          "/api/auth/passkeys/" + encodeURIComponent(passkeyId),
          {
            method: "DELETE",
            credentials: "same-origin",
          }
        );
        const data = await resp.json().catch(function () {
          return {};
        });
        if (!resp.ok) {
          throw new Error(data.detail || t("passkey.msgDeleteFailed"));
        }
        cachedPasskeys = (cachedPasskeys || []).filter(function (pk) {
          return pk.id !== passkeyId;
        });
        renderPasskeyList(cachedPasskeys);
        showPasskeyBanner(passkeyFeedbackEl, "success", t("passkey.msgDeleted"));
      } catch (err) {
        delBtn.disabled = false;
        delBtn.textContent = t("passkey.deleteBtn");
        showPasskeyBanner(
          passkeyFeedbackEl,
          "error",
          (err && err.message) || t("passkey.msgDeleteFailed")
        );
      }
    });

    window.addEventListener("bkcal:langchange", function () {
      if (cachedPasskeys !== null) {
        renderPasskeyList(cachedPasskeys);
      }
    });
  }

  if (registerPasskeyBtn) {
    registerPasskeyBtn.addEventListener("click", async function () {
      hidePasskeyBanner(passkeyFeedbackEl);
      if (!isWebAuthnSupported()) {
        showPasskeyBanner(passkeyFeedbackEl, "error", t("passkey.msgUnsupported"));
        return;
      }

      registerPasskeyBtn.disabled = true;
      registerPasskeyBtn.textContent = t("passkey.registeringBtn");

      try {
        const optResp = await fetch("/api/auth/passkey/register/options", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          credentials: "same-origin",
          body: JSON.stringify({}),
        });
        const optData = await optResp.json().catch(function () {
          return {};
        });
        if (!optResp.ok || !optData.challenge_id || !optData.options) {
          throw new Error(optData.detail || t("passkey.msgRegisterFailed"));
        }

        const credential = await navigator.credentials.create({
          publicKey: prepareCreationOptions(optData.options),
        });
        if (!credential) {
          throw new Error(t("passkey.msgCancelled"));
        }

        const deviceName = passkeyDeviceNameEl
          ? passkeyDeviceNameEl.value.trim()
          : "";
        const verifyResp = await fetch("/api/auth/passkey/register/verify", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          credentials: "same-origin",
          body: JSON.stringify({
            challenge_id: optData.challenge_id,
            credential: serializeRegistrationCredential(credential),
            device_name: deviceName,
          }),
        });
        const verifyData = await verifyResp.json().catch(function () {
          return {};
        });
        if (!verifyResp.ok) {
          throw new Error(verifyData.detail || t("passkey.msgRegisterFailed"));
        }

        if (passkeyDeviceNameEl) passkeyDeviceNameEl.value = "";
        const registeredName =
          (verifyData.passkey && verifyData.passkey.device_name) ||
          deviceName ||
          t("passkey.defaultName");
        showPasskeyBanner(
          passkeyFeedbackEl,
          "success",
          t("passkey.msgRegistered", { name: registeredName })
        );
        await loadPasskeys();
      } catch (err) {
        const isAbort =
          err &&
          (err.name === "NotAllowedError" || err.name === "AbortError");
        const msg = isAbort
          ? t("passkey.msgCancelled")
          : (err && err.message) || t("passkey.msgRegisterFailed");
        showPasskeyBanner(passkeyFeedbackEl, "error", msg);
      } finally {
        registerPasskeyBtn.disabled = false;
        registerPasskeyBtn.textContent = t("passkey.registerBtn");
      }
    });
  }
})();
