(function () {
  "use strict";

  const THEME_STORAGE_KEY = "bkcal_theme";
  const LANG_STORAGE_KEY = "bkcal_lang";

  const TRANSLATIONS = {
    vi: {
      "brand.admin": "Admin Console & Web Portal",
      "brand.contributor": "Contributor Portal",
      "brand.portal": "Web Portal",
      "nav.analytics": "Thống kê & Tài khoản",
      "nav.schedule": "Nhập lịch Excel",
      "pref.theme": "Giao diện",
      "pref.language": "Ngôn ngữ",
      "theme.light": "Sáng",
      "theme.dark": "Tối",
      "theme.system": "Hệ thống",
      "auth.logout": "Đăng xuất",

      "login.badge": "BK Cal Portal",
      "login.title": "Đăng nhập Web Portal",
      "login.subtitle": "Quản lý và đồng bộ thời khóa biểu Excel lên ứng dụng BK Cal trên điện thoại.",
      "login.googleBtn": "Đăng nhập bằng Google",
      "login.codeDivider": "hoặc dùng mã từ app điện thoại",
      "login.codeLabel": "Mã đăng nhập 6 chữ số (Web Login Code)",
      "login.codePlaceholder": "Nhập 6 chữ số từ app (VD: 123456)",
      "login.codeHint": "Mở BK Cal → Hồ sơ tài khoản → Tạo mã đăng nhập Web (hiệu lực 3 phút).",
      "login.codeBtn": "Đăng nhập bằng mã 6 số",
      "login.ssoDivider": "dành riêng cho Admin & Contributor",
      "login.ssoIdentifierLabel": "Email hoặc Username (Admin / Contributor)",
      "login.ssoPasswordLabel": "Mật khẩu SSO",
      "login.ssoBtn": "Đăng nhập SSO",

      "onboarding.badge": "Google Onboarding",
      "onboarding.title": "Xác nhận tên hiển thị",
      "onboarding.subtitle": "Hoàn tất thiết lập tài khoản Google để vào BK Cal Web Portal.",
      "onboarding.googleAccount": "Tài khoản Google",
      "onboarding.fullNameLabel": "Họ và tên (Full Name)",
      "onboarding.fullNamePlaceholder": "Nguyễn Văn A",
      "onboarding.submit": "Tiếp tục vào Portal",
      "onboarding.back": "Quay lại trang đăng nhập",

      "kpi.totalUsers": "Tổng số tài khoản",
      "kpi.totalUsersMeta": "Tài khoản đã đăng ký trên hệ thống",
      "kpi.uniqueEmails": "Email đăng nhập duy nhất",
      "kpi.uniqueEmailsMeta": "Email duy nhất từng đăng nhập",
      "kpi.syncStatus": "Trạng thái đồng bộ TKB",
      "kpi.active": "Đang bật",
      "kpi.off": "Đang tắt",
      "kpi.classesUnit": "lớp",
      "kpi.noSchedule": "Chưa có thời khóa biểu Excel",

      "contrib.title": "Quản lý Contributor (SSO)",
      "contrib.subtitle": "Tạo tài khoản Contributor hoặc thay đổi vai trò để cấp quyền đăng nhập SSO.",
      "contrib.email": "Email",
      "contrib.fullName": "Họ và tên",
      "contrib.password": "Mật khẩu SSO",
      "contrib.create": "Tạo Contributor",

      "users.title": "Quản lý người dùng & Lịch sử đăng nhập",
      "users.subtitle": "Tìm kiếm nhanh theo email, username, họ tên, thiết bị hoặc tài khoản HCMUT.",
      "users.searchPlaceholder": "Tìm email, username, device...",
      "users.uniqueEmailsTitle": "Email đăng nhập duy nhất",
      "users.colEmail": "Email",
      "users.colLoginCount": "Số lần đăng nhập",
      "users.colFirstLogin": "Lần đầu",
      "users.colLastLogin": "Gần nhất",
      "users.colDeviceId": "Device ID",
      "users.noLogins": "Chưa có lượt đăng nhập nào.",
      "users.accountsTitle": "Tài khoản đã đăng ký",
      "users.colUsername": "Username",
      "users.colFullName": "Họ và tên",
      "users.colProvider": "Nhà cung cấp",
      "users.colRole": "Vai trò",
      "users.colHcmutLinked": "Liên kết HCMUT",
      "users.colSchedulesCount": "Số lịch",
      "users.colActions": "Thao tác",
      "users.notLinked": "Chưa liên kết",
      "users.roleAdmin": "Admin",
      "users.makeContributor": "Cấp Contributor",
      "users.demoteStudent": "Hạ về Student",
      "users.deleteUser": "Xóa",
      "users.noAccounts": "Chưa có tài khoản nào.",

      "schedule.title": "Quản lý Thời khóa biểu Excel",
      "schedule.subtitle": "Tải lên file Excel (.xlsx) thời khóa biểu của bạn, xem trước theo từng tuần ISO và bật đồng bộ lên ứng dụng BK Cal trên điện thoại.",
      "schedule.downloadTemplate": "Tải file mẫu (.xlsx)",
      "schedule.showBadge": "Hiện nhãn [Demo]",
      "schedule.showBadgeTitle": "Khi tắt, các lớp nhập từ Excel sẽ hiển thị như môn học bình thường và có nhắc nhở.",
      "schedule.viewSaved": "Xem lịch đang lưu",
      "schedule.deleteSaved": "Xóa lịch",
      "schedule.dropzoneTitle": "Kéo thả file .xlsx vào đây hoặc nhấn để chọn",
      "schedule.dropzoneHint": "Hỗ trợ bảng Google Sheets / Excel thời khóa biểu (.xlsx)",
      "schedule.semesterLabel": "Học kỳ (Semester)",
      "schedule.previewBtn": "Xem trước thời khóa biểu",
      "schedule.weekPrev": "‹ Trước",
      "schedule.weekNext": "Sau ›",
      "schedule.parsedHeading": "Danh sách môn học đã phân tích",
      "schedule.colDay": "Thứ",
      "schedule.colPeriod": "Tiết",
      "schedule.colTime": "Khung giờ",
      "schedule.colCode": "Mã MH",
      "schedule.colSubject": "Môn học",
      "demo.colCredits": "TC",
      "schedule.colGroup": "Nhóm",
      "schedule.colRoom": "Phòng",
      "schedule.colWeeks": "Tuần học",
      "schedule.draftReadyTitle": "Sẵn sàng áp dụng?",
      "schedule.draftReadyDesc": "Xác nhận sẽ thay thế lịch đã lưu và tự động bật đồng bộ cho tài khoản của bạn.",
      "schedule.cancelPreview": "Hủy xem trước",
      "schedule.confirmSave": "Xác nhận & Bật đồng bộ",

      "legacy.title": "Legacy Bulk Schedule Import (.csv / .xlsx)",
      "legacy.subtitle": "Nhập lịch hàng loạt theo định dạng cũ cho từng tài khoản",
      "legacy.desc": "Tải file mẫu, điền lịch học của sinh viên và tải lên file .csv hoặc .xlsx.",
      "legacy.errorsHeading": "Cảnh báo / lỗi khi nhập:",
      "legacy.downloadCsv": "Tải file mẫu (.csv)",
      "legacy.downloadXlsx": "Tải file mẫu (.xlsx)",
      "legacy.uploadLabel": "Tải lên file lịch (.csv hoặc .xlsx)",
      "legacy.importBtn": "Nhập lịch",

      "status.syncOn": "Đồng bộ Đang Bật",
      "status.syncOff": "Đồng bộ Đang Tắt",
      "status.noSaved": "Chưa lưu lịch Excel",
      "status.savedPill": "HK {semester} · {filename} ({count} lớp)",
      "status.savedPillNoSem": "{filename} ({count} lớp)",
      "status.kpiMetaWithSem": "{filename} · HK {semester}",
      "status.kpiMetaNoSem": "{filename}",

      "calendar.hourPeriod": "Giờ / Tiết",
      "calendar.dayShort.1": "T2",
      "calendar.dayShort.2": "T3",
      "calendar.dayShort.3": "T4",
      "calendar.dayShort.4": "T5",
      "calendar.dayShort.5": "T6",
      "calendar.dayShort.6": "T7",
      "calendar.dayShort.7": "CN",
      "calendar.dayFull.1": "Thứ 2",
      "calendar.dayFull.2": "Thứ 3",
      "calendar.dayFull.3": "Thứ 4",
      "calendar.dayFull.4": "Thứ 5",
      "calendar.dayFull.5": "Thứ 6",
      "calendar.dayFull.6": "Thứ 7",
      "calendar.dayFull.7": "Chủ nhật",
      "calendar.dayFallback": "Thứ {day}",
      "calendar.courseFallback": "Môn học",
      "calendar.roomLabel": "Phòng",
      "calendar.weekLabel": "Tuần",
      "calendar.allWeeks": "Tất cả tuần",
      "calendar.weekChip": "Tuần {week}",
      "calendar.summaryAll": "Hiển thị tất cả {count} lớp",
      "calendar.summaryWeek": "Tuần {week}: {count} lớp",
      "calendar.noClassesInWeek": "Không có lịch học trong tuần đang chọn.",
      "calendar.rowsCount": "{count} dòng",
      "calendar.warningsTitle": "Cảnh báo phân tích ({count}):",

      "popover.defaultTitle": "Chi tiết môn học",
      "popover.code": "Mã MH:",
      "demo.popoverCredits": "Số tín chỉ:",
      "popover.groupPrefix": "Nhóm",
      "popover.time": "Thời gian:",
      "popover.periodPrefix": "Tiết",
      "popover.room": "Phòng:",
      "popover.semester": "Học kỳ:",
      "popover.weeks": "Tuần học:",

      "banner.draftMode": "Chế độ: <strong>Bản xem trước (chưa áp dụng)</strong> · {filename}",
      "banner.draftSem": "Học kỳ: <strong>{semester}</strong> · {count} lớp",
      "banner.savedMode": "Chế độ: <strong>Lịch Excel đang lưu</strong> ({stateText})",
      "banner.savedSyncOn": "Đang bật đồng bộ",
      "banner.savedSyncOff": "Đang tắt đồng bộ",

      "msg.requestFailed": "Yêu cầu thất bại (HTTP {status})",
      "msg.selectXlsxError": "Vui lòng chọn file định dạng .xlsx.",
      "msg.fileSelectedHint": "Đã chọn ({sizeKb} KB) — nhấn \"Xem trước thời khóa biểu\" để phân tích.",
      "msg.chooseFileBeforePreview": "Vui lòng chọn file .xlsx trước khi xem trước.",
      "msg.parsingBtn": "Đang phân tích...",
      "msg.previewLoaded": "Đã phân tích {count} lớp học từ \"{filename}\". Kiểm tra lịch bên dưới rồi bấm \"Xác nhận & Bật đồng bộ\".",
      "msg.savingBtn": "Đang lưu...",
      "msg.confirmSaved": "Đã lưu và bật thời khóa biểu ({count} lớp, HK {semester}).",
      "msg.previewCancelled": "Đã hủy bản xem trước.",
      "msg.noSavedSchedule": "Hiện chưa có lịch Excel nào được lưu.",
      "msg.syncEnabled": "Đã bật đồng bộ thời khóa biểu cho tài khoản của bạn.",
      "msg.syncDisabled": "Đã tắt đồng bộ thời khóa biểu (dữ liệu vẫn được giữ lại).",
      "msg.badgeOn": "Đã bật nhãn [Demo] cho các lớp nhập từ Excel.",
      "msg.badgeOff": "Đã chuyển các lớp nhập từ Excel thành môn học thường (có nhắc nhở).",
      "msg.deletedSchedule": "Đã xóa thời khóa biểu Excel khỏi tài khoản.",
      "msg.contribCreated": "Đã tạo tài khoản Contributor \"{email}\".",
      "msg.userDeleted": "Đã xóa tài khoản \"{email}\" và dữ liệu liên quan.",
      "confirm.deleteDemo": "Xác nhận xóa toàn bộ thời khóa biểu Excel đang lưu? Hành động này không thể hoàn tác.",
      "confirm.deleteUser": "Xác nhận xóa vĩnh viễn tài khoản \"{email}\" (bao gồm toàn bộ lịch và lịch sử đăng nhập)?",
    },
    en: {
      "brand.admin": "Admin Console & Web Portal",
      "brand.contributor": "Contributor Portal",
      "brand.portal": "Web Portal",
      "nav.analytics": "Analytics & Users",
      "nav.schedule": "Excel Schedule",
      "pref.theme": "Theme",
      "pref.language": "Language",
      "theme.light": "Light",
      "theme.dark": "Dark",
      "theme.system": "System",
      "auth.logout": "Logout",

      "login.badge": "BK Cal Portal",
      "login.title": "Sign in to Web Portal",
      "login.subtitle": "Manage and sync your Excel timetable directly to the BK Cal mobile app.",
      "login.googleBtn": "Sign in with Google",
      "login.codeDivider": "or use a 6-digit code from the mobile app",
      "login.codeLabel": "6-digit Web Login Code",
      "login.codePlaceholder": "Enter 6-digit code from app (e.g. 123456)",
      "login.codeHint": "Open BK Cal → Account Profile → Generate Web Login Code (valid for 3 minutes).",
      "login.codeBtn": "Sign in with 6-digit Code",
      "login.ssoDivider": "Admin & Contributor SSO",
      "login.ssoIdentifierLabel": "Email or Username (Admin / Contributor)",
      "login.ssoPasswordLabel": "SSO Password",
      "login.ssoBtn": "Sign in (SSO)",

      "onboarding.badge": "Google Onboarding",
      "onboarding.title": "Confirm Display Name",
      "onboarding.subtitle": "Finish setting up your Google account to enter BK Cal Web Portal.",
      "onboarding.googleAccount": "Google Account",
      "onboarding.fullNameLabel": "Full Name",
      "onboarding.fullNamePlaceholder": "Nguyen Van A",
      "onboarding.submit": "Continue to Portal",
      "onboarding.back": "Back to sign in",

      "kpi.totalUsers": "Total Registered Accounts",
      "kpi.totalUsersMeta": "Registered accounts in the system",
      "kpi.uniqueEmails": "Unique Logged-in Emails",
      "kpi.uniqueEmailsMeta": "Distinct emails that have signed in",
      "kpi.syncStatus": "Timetable Sync Status",
      "kpi.active": "Active",
      "kpi.off": "Off",
      "kpi.classesUnit": "classes",
      "kpi.noSchedule": "No Excel timetable uploaded",

      "contrib.title": "Contributor Management (SSO)",
      "contrib.subtitle": "Create Contributor accounts or update user roles to grant SSO sign-in access.",
      "contrib.email": "Email",
      "contrib.fullName": "Full Name",
      "contrib.password": "SSO Password",
      "contrib.create": "Create Contributor",

      "users.title": "Users & Login Analytics",
      "users.subtitle": "Quickly search by email, username, full name, device ID, or linked HCMUT account.",
      "users.searchPlaceholder": "Search email, username, device...",
      "users.uniqueEmailsTitle": "Unique Logged-in Emails",
      "users.colEmail": "Email",
      "users.colLoginCount": "Login Count",
      "users.colFirstLogin": "First Login",
      "users.colLastLogin": "Last Login",
      "users.colDeviceId": "Device ID",
      "users.noLogins": "No user logins recorded yet.",
      "users.accountsTitle": "Registered Accounts",
      "users.colUsername": "Username",
      "users.colFullName": "Full Name",
      "users.colProvider": "Provider",
      "users.colRole": "Role",
      "users.colHcmutLinked": "HCMUT Linked",
      "users.colSchedulesCount": "Schedules Count",
      "users.colActions": "Actions",
      "users.notLinked": "Not linked",
      "users.roleAdmin": "Admin",
      "users.makeContributor": "Make Contributor",
      "users.demoteStudent": "Demote to Student",
      "users.deleteUser": "Delete",
      "users.noAccounts": "No registered users yet.",

      "schedule.title": "Excel Timetable Manager",
      "schedule.subtitle": "Upload your Excel (.xlsx) timetable, preview it by ISO week, and sync directly to BK Cal on mobile.",
      "schedule.downloadTemplate": "Download Template (.xlsx)",
      "schedule.showBadge": "Show [Demo] badge",
      "schedule.showBadgeTitle": "When disabled, Excel classes behave like normal courses with reminders enabled.",
      "schedule.viewSaved": "View Saved Schedule",
      "schedule.deleteSaved": "Delete Schedule",
      "schedule.dropzoneTitle": "Drop an .xlsx file here or click to browse",
      "schedule.dropzoneHint": "Supports Google Sheets / Excel timetable workbooks (.xlsx)",
      "schedule.semesterLabel": "Semester",
      "schedule.previewBtn": "Preview Timetable",
      "schedule.weekPrev": "‹ Prev",
      "schedule.weekNext": "Next ›",
      "schedule.parsedHeading": "Parsed Course Rows",
      "schedule.colDay": "Day",
      "schedule.colPeriod": "Periods",
      "schedule.colTime": "Time",
      "schedule.colCode": "Course Code",
      "schedule.colSubject": "Subject",
      "demo.colCredits": "Credits",
      "schedule.colGroup": "Group",
      "schedule.colRoom": "Room",
      "schedule.colWeeks": "Weeks",
      "schedule.draftReadyTitle": "Ready to apply?",
      "schedule.draftReadyDesc": "Confirming replaces your saved Excel timetable and enables sync for your account.",
      "schedule.cancelPreview": "Cancel Preview",
      "schedule.confirmSave": "Confirm & Enable Sync",

      "legacy.title": "Legacy Bulk Schedule Import (.csv / .xlsx)",
      "legacy.subtitle": "Bulk import legacy-format schedules for target accounts",
      "legacy.desc": "Download a formatted template, fill in student schedule rows, and upload .csv or .xlsx.",
      "legacy.errorsHeading": "Import warnings / errors:",
      "legacy.downloadCsv": "Download Template (.csv)",
      "legacy.downloadXlsx": "Download Template (.xlsx)",
      "legacy.uploadLabel": "Upload Schedule File (.csv or .xlsx)",
      "legacy.importBtn": "Import Schedules",

      "status.syncOn": "Sync Enabled",
      "status.syncOff": "Sync Disabled",
      "status.noSaved": "No saved Excel timetable",
      "status.savedPill": "Sem {semester} · {filename} ({count} classes)",
      "status.savedPillNoSem": "{filename} ({count} classes)",
      "status.kpiMetaWithSem": "{filename} · Sem {semester}",
      "status.kpiMetaNoSem": "{filename}",

      "calendar.hourPeriod": "Time / Per.",
      "calendar.dayShort.1": "Mon",
      "calendar.dayShort.2": "Tue",
      "calendar.dayShort.3": "Wed",
      "calendar.dayShort.4": "Thu",
      "calendar.dayShort.5": "Fri",
      "calendar.dayShort.6": "Sat",
      "calendar.dayShort.7": "Sun",
      "calendar.dayFull.1": "Monday",
      "calendar.dayFull.2": "Tuesday",
      "calendar.dayFull.3": "Wednesday",
      "calendar.dayFull.4": "Thursday",
      "calendar.dayFull.5": "Friday",
      "calendar.dayFull.6": "Saturday",
      "calendar.dayFull.7": "Sunday",
      "calendar.dayFallback": "Day {day}",
      "calendar.courseFallback": "Course",
      "calendar.roomLabel": "Room",
      "calendar.weekLabel": "Weeks",
      "calendar.allWeeks": "All weeks",
      "calendar.weekChip": "Week {week}",
      "calendar.summaryAll": "Showing all {count} classes",
      "calendar.summaryWeek": "Week {week}: {count} classes",
      "calendar.noClassesInWeek": "No classes scheduled in the selected week.",
      "calendar.rowsCount": "{count} rows",
      "calendar.warningsTitle": "Parser warnings ({count}):",

      "popover.defaultTitle": "Course Details",
      "popover.code": "Code:",
      "demo.popoverCredits": "Credits:",
      "popover.groupPrefix": "Group",
      "popover.time": "Time:",
      "popover.periodPrefix": "Periods",
      "popover.room": "Room:",
      "popover.semester": "Semester:",
      "popover.weeks": "Weeks:",

      "banner.draftMode": "Mode: <strong>Draft Preview (unsaved)</strong> · {filename}",
      "banner.draftSem": "Semester: <strong>{semester}</strong> · {count} classes",
      "banner.savedMode": "Mode: <strong>Saved Excel Timetable</strong> ({stateText})",
      "banner.savedSyncOn": "Sync enabled",
      "banner.savedSyncOff": "Sync disabled",

      "msg.requestFailed": "Request failed (HTTP {status})",
      "msg.selectXlsxError": "Please select an .xlsx file.",
      "msg.fileSelectedHint": "Selected ({sizeKb} KB) — click \"Preview Timetable\" to parse.",
      "msg.chooseFileBeforePreview": "Please choose an .xlsx file before previewing.",
      "msg.parsingBtn": "Parsing...",
      "msg.previewLoaded": "Parsed {count} class entries from \"{filename}\". Review below and click \"Confirm & Enable Sync\".",
      "msg.savingBtn": "Saving...",
      "msg.confirmSaved": "Saved and enabled timetable ({count} classes, Sem {semester}).",
      "msg.previewCancelled": "Draft preview cancelled.",
      "msg.noSavedSchedule": "No saved Excel timetable found yet.",
      "msg.syncEnabled": "Timetable sync enabled for your account.",
      "msg.syncDisabled": "Timetable sync disabled (your saved entries are preserved).",
      "msg.badgeOn": "Enabled [Demo] badge for Excel-imported classes.",
      "msg.badgeOff": "Converted Excel-imported classes into normal courses with reminders.",
      "msg.deletedSchedule": "Deleted saved Excel timetable from your account.",
      "msg.contribCreated": "Created Contributor account \"{email}\".",
      "msg.userDeleted": "Deleted account \"{email}\" and related records.",
      "confirm.deleteDemo": "Delete all saved Excel timetable entries? This action cannot be undone.",
      "confirm.deleteUser": "Permanently delete account \"{email}\" (including all schedules and login history)?",
    },
  };

  function getSavedThemePref() {
    try {
      const val = localStorage.getItem(THEME_STORAGE_KEY);
      if (val === "light" || val === "dark" || val === "system") return val;
    } catch (_err) {}
    return "system";
  }

  function resolveTheme(pref) {
    if (pref === "light" || pref === "dark") return pref;
    const isDark = window.matchMedia && window.matchMedia("(prefers-color-scheme: dark)").matches;
    return isDark ? "dark" : "light";
  }

  function applyTheme(pref, persist) {
    const normalized = pref === "light" || pref === "dark" || pref === "system" ? pref : "system";
    if (persist) {
      try {
        localStorage.setItem(THEME_STORAGE_KEY, normalized);
      } catch (_err) {}
    }
    const resolved = resolveTheme(normalized);
    document.documentElement.dataset.themePref = normalized;
    document.documentElement.dataset.theme = resolved;

    document.querySelectorAll("[data-theme-value]").forEach((btn) => {
      const active = btn.dataset.themeValue === normalized;
      btn.classList.toggle("is-active", active);
      btn.setAttribute("aria-pressed", active ? "true" : "false");
    });
  }

  function getLang() {
    const docLang = document.documentElement.dataset.lang || document.documentElement.lang;
    if (docLang === "vi" || docLang === "en") return docLang;
    try {
      const saved = localStorage.getItem(LANG_STORAGE_KEY);
      if (saved === "vi" || saved === "en") return saved;
    } catch (_err) {}
    return (navigator.language || "vi").toLowerCase().startsWith("vi") ? "vi" : "en";
  }

  function formatTemplate(str, params) {
    if (!params) return str;
    return String(str).replace(/\{(\w+)\}/g, (_m, key) =>
      Object.prototype.hasOwnProperty.call(params, key) ? String(params[key]) : `{${key}}`
    );
  }

  function t(key, params, fallback) {
    const lang = getLang();
    const dict = TRANSLATIONS[lang] || TRANSLATIONS.vi;
    const raw =
      (dict && Object.prototype.hasOwnProperty.call(dict, key) && dict[key]) ||
      (TRANSLATIONS.vi && Object.prototype.hasOwnProperty.call(TRANSLATIONS.vi, key) && TRANSLATIONS.vi[key]) ||
      fallback ||
      key;
    return formatTemplate(raw, params);
  }

  function applyTranslations() {
    const lang = getLang();
    document.documentElement.lang = lang;
    document.documentElement.dataset.lang = lang;

    document.querySelectorAll("[data-i18n]").forEach((el) => {
      const key = el.getAttribute("data-i18n");
      if (key) {
        el.textContent = t(key, null, el.textContent);
      }
    });

    document.querySelectorAll("[data-i18n-placeholder]").forEach((el) => {
      const key = el.getAttribute("data-i18n-placeholder");
      if (key) {
        el.setAttribute("placeholder", t(key, null, el.getAttribute("placeholder") || ""));
      }
    });

    document.querySelectorAll("[data-i18n-title]").forEach((el) => {
      const key = el.getAttribute("data-i18n-title");
      if (key) {
        el.setAttribute("title", t(key, null, el.getAttribute("title") || ""));
      }
    });

    document.querySelectorAll("[data-lang-value]").forEach((btn) => {
      const active = btn.dataset.langValue === lang;
      btn.classList.toggle("is-active", active);
      btn.setAttribute("aria-pressed", active ? "true" : "false");
    });
  }

  function setLang(lang) {
    const normalized = lang === "en" ? "en" : "vi";
    try {
      localStorage.setItem(LANG_STORAGE_KEY, normalized);
    } catch (_err) {}
    document.documentElement.lang = normalized;
    document.documentElement.dataset.lang = normalized;
    applyTranslations();
    window.dispatchEvent(new CustomEvent("bkcal:langchange", { detail: { lang: normalized } }));
  }

  window.BKCalI18n = {
    getLang,
    setLang,
    t,
    applyTranslations,
  };

  function closeMobileSidebar() {
    document.body.classList.remove("sidebar-open");
    const toggleBtn = document.getElementById("sidebar-toggle-btn");
    if (toggleBtn) toggleBtn.setAttribute("aria-expanded", "false");
  }

  function activateTab(tabName, updateHash) {
    const panels = Array.from(document.querySelectorAll(".portal-panel[data-panel]"));
    const navItems = Array.from(document.querySelectorAll("[data-nav-tab]"));
    if (!panels.length) return;

    const targetPanel = panels.find((p) => p.dataset.panel === tabName);
    if (!targetPanel) return;

    panels.forEach((panel) => {
      panel.classList.toggle("hidden", panel.dataset.panel !== tabName);
    });
    navItems.forEach((item) => {
      const active = item.dataset.navTab === tabName;
      item.classList.toggle("is-active", active);
      item.setAttribute("aria-pressed", active ? "true" : "false");
    });

    if (updateHash && window.history && typeof window.history.replaceState === "function") {
      window.history.replaceState(null, "", `#${tabName}`);
    }
    closeMobileSidebar();
  }

  function initPortalUi() {
    applyTheme(getSavedThemePref(), false);
    applyTranslations();

    if (window.matchMedia) {
      const mq = window.matchMedia("(prefers-color-scheme: dark)");
      const onChange = () => {
        if (getSavedThemePref() === "system") {
          applyTheme("system", false);
        }
      };
      if (typeof mq.addEventListener === "function") {
        mq.addEventListener("change", onChange);
      } else if (typeof mq.addListener === "function") {
        mq.addListener(onChange);
      }
    }

    document.addEventListener("click", (event) => {
      const themeBtn = event.target.closest("[data-theme-value]");
      if (themeBtn) {
        applyTheme(themeBtn.dataset.themeValue, true);
        return;
      }

      const langBtn = event.target.closest("[data-lang-value]");
      if (langBtn) {
        setLang(langBtn.dataset.langValue);
        return;
      }

      const navBtn = event.target.closest("[data-nav-tab]");
      if (navBtn) {
        activateTab(navBtn.dataset.navTab, true);
      }
    });

    const toggleBtn = document.getElementById("sidebar-toggle-btn");
    const backdrop = document.getElementById("sidebar-backdrop");
    if (toggleBtn) {
      toggleBtn.addEventListener("click", () => {
        const isOpen = document.body.classList.toggle("sidebar-open");
        toggleBtn.setAttribute("aria-expanded", isOpen ? "true" : "false");
      });
    }
    if (backdrop) {
      backdrop.addEventListener("click", closeMobileSidebar);
    }
    document.addEventListener("keydown", (event) => {
      if (event.key === "Escape") {
        closeMobileSidebar();
      }
    });

    const hashTab = (window.location.hash || "").replace(/^#/, "");
    if (hashTab === "analytics" || hashTab === "schedule") {
      activateTab(hashTab, false);
    }
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", initPortalUi);
  } else {
    initPortalUi();
  }
})();
