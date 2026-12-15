import { escapeHtml, renderLayout } from "./layout";

export interface UniqueLoginEmailRow {
  email: string;
  login_count: number;
  first_login_at: string;
  last_login_at: string;
  last_device_id: string | null;
}

export interface DashboardUserRow {
  id: number;
  username: string;
  full_name: string;
  email: string;
  role: string;
  auth_provider: string;
  hcmut_username: string | null;
  schedule_count: number;
}

export interface DashboardViewData {
  adminEmail: string;
  isAdmin: boolean;
  canViewStats: boolean;
  currentUser: {
    id: number;
    email: string;
    username: string;
    full_name: string;
    role: string;
    auth_provider: string;
    avatar_url: string;
  };
  uniqueEmails: UniqueLoginEmailRow[];
  users: DashboardUserRow[];
  totalUsers: number;
  uniqueEmailsCount: number;
  demoEnabled: boolean;
  demoShowBadge: boolean;
  demoSemester: string;
  demoFilename: string | null;
  demoEntriesCount: number;
  defaultDemoSemester: string;
  importedCount?: number | null;
  importErrors?: string[];
}

export function renderDashboardPage(data: DashboardViewData): string {
  const isAdmin = Boolean(data.isAdmin);
  const canViewStats = Boolean(
    data.canViewStats || isAdmin || data.currentUser.role === "contributor"
  );
  const isDemoEnabled = Boolean(data.demoEnabled);
  const isDemoShowBadge = Boolean(data.demoShowBadge);
  const currentDemoSemester = data.demoSemester || "";
  const currentDemoFilename = data.demoFilename || "";
  const currentDemoCount = Number(data.demoEntriesCount || 0);
  const suggestedSemester = currentDemoSemester || data.defaultDemoSemester || "";
  const importErrors = data.importErrors || [];
  const hasImportedCount =
    data.importedCount !== undefined && data.importedCount !== null;
  const legacyOpenAttr = hasImportedCount || importErrors.length > 0 ? " open" : "";

  const defaultTab: "analytics" | "schedule" =
    !canViewStats || hasImportedCount || importErrors.length > 0
      ? "schedule"
      : "analytics";

  const kpiDemoMeta = currentDemoFilename
    ? `${escapeHtml(currentDemoFilename)}${
        currentDemoSemester ? ` · HK ${escapeHtml(currentDemoSemester)}` : ""
      }`
    : "Chưa có thời khóa biểu Excel";

  const activePillText = currentDemoFilename
    ? `${currentDemoSemester ? `HK ${escapeHtml(currentDemoSemester)} · ` : ""}${escapeHtml(
        currentDemoFilename
      )} (${escapeHtml(currentDemoCount)} lớp)`
    : "Chưa lưu lịch Excel";

  const uniqueEmailRowsHtml = data.uniqueEmails.length
    ? data.uniqueEmails
        .map(
          (entry) => `
            <tr data-email="${escapeHtml(entry.email.toLowerCase())}" data-search="${escapeHtml(
            entry.email
          )} ${escapeHtml(entry.last_device_id || "")}">
              <td class="cell-strong">${escapeHtml(entry.email)}</td>
              <td><span class="badge">${escapeHtml(entry.login_count)}</span></td>
              <td class="cell-mono">${escapeHtml(entry.first_login_at)}</td>
              <td class="cell-mono">${escapeHtml(entry.last_login_at)}</td>
              <td class="cell-mono">${escapeHtml(entry.last_device_id || "—")}</td>
            </tr>`
        )
        .join("")
    : `
            <tr class="empty-state-row">
              <td colspan="5" class="muted" data-i18n="users.emptyUnique">No user logins recorded yet.</td>
            </tr>`;

  const userColspan = isAdmin ? 8 : 7;

  const userRowsHtml = data.users.length
    ? data.users
        .map((row) => {
          const roleClass =
            row.role === "admin"
              ? "badge-admin"
              : row.role === "contributor"
              ? "badge-emerald"
              : "";
          const hcmutCell = row.hcmut_username
            ? `<span class="badge badge-emerald">${escapeHtml(row.hcmut_username)}</span>`
            : `<span class="muted" data-i18n="users.notLinked">Not linked</span>`;

          let actionColumnHtml = "";
          if (isAdmin) {
            const actionCell =
              row.role === "admin"
                ? `<span class="muted" data-i18n="users.adminProtected">Admin</span>`
                : `<div class="action-buttons">
                    ${
                      row.role === "contributor"
                        ? `<button type="button" class="btn btn-secondary btn-sm btn-toggle-role" data-user-id="${escapeHtml(
                            row.id
                          )}" data-next-role="student" data-i18n="users.demoteStudent">Hạ về Student</button>`
                        : `<button type="button" class="btn btn-secondary btn-sm btn-toggle-role" data-user-id="${escapeHtml(
                            row.id
                          )}" data-next-role="contributor" data-i18n="users.promoteContributor">Cấp Contributor</button>`
                    }
                    <button type="button" class="btn btn-danger-outline btn-sm btn-delete-user" data-user-id="${escapeHtml(
                      row.id
                    )}" data-user-email="${escapeHtml(
                    row.email
                  )}" data-i18n="users.delete">Xóa</button>
                  </div>`;
            actionColumnHtml = `<td>${actionCell}</td>`;
          }

          return `
            <tr data-user-id="${escapeHtml(row.id)}" data-email="${escapeHtml(
            row.email.toLowerCase()
          )}" data-search="${escapeHtml(row.username)} ${escapeHtml(
            row.full_name
          )} ${escapeHtml(row.email)} ${escapeHtml(row.role)} ${escapeHtml(
            row.auth_provider
          )} ${escapeHtml(row.hcmut_username || "")}">
              <td class="cell-strong">${escapeHtml(row.username)}</td>
              <td>${escapeHtml(row.full_name || "—")}</td>
              <td>${escapeHtml(row.email)}</td>
              <td><span class="badge">${escapeHtml(row.auth_provider || "sso")}</span></td>
              <td>
                <span class="badge ${roleClass}">${escapeHtml(row.role)}</span>
              </td>
              <td>${hcmutCell}</td>
              <td><span class="badge">${escapeHtml(row.schedule_count)}</span></td>
              ${actionColumnHtml}
            </tr>`;
        })
        .join("")
    : `
            <tr class="empty-state-row">
              <td colspan="${userColspan}" class="muted" data-i18n="users.emptyUsers">No registered users yet.</td>
            </tr>`;

  const contributorManagerHtml = isAdmin
    ? `
<!-- Contributor Management (Admin-only) -->
<section class="card" id="contributor-manager">
  <div class="section-header">
    <div>
      <h2 data-i18n="contrib.title">Quản lý Contributor SSO</h2>
      <p class="muted" data-i18n="contrib.subtitle">Tạo tài khoản Contributor mới (đăng nhập SSO) hoặc phân quyền từ danh sách người dùng bên dưới.</p>
    </div>
  </div>

  <div id="contributor-feedback" class="alert hidden" role="status" aria-live="polite"></div>

  <form id="create-contributor-form" class="contributor-form">
    <div class="contributor-grid">
      <div class="form-group">
        <label for="contrib-email" data-i18n="contrib.email">Email</label>
        <input id="contrib-email" name="email" type="email" required placeholder="contributor@hcmut.edu.vn">
      </div>
      <div class="form-group">
        <label for="contrib-full-name" data-i18n="contrib.fullName">Họ và tên</label>
        <input id="contrib-full-name" name="full_name" type="text" required maxlength="120" placeholder="Nguyễn Văn B" data-i18n-placeholder="contrib.fullNamePlaceholder">
      </div>
      <div class="form-group">
        <label for="contrib-password" data-i18n="contrib.password">Mật khẩu SSO</label>
        <input id="contrib-password" name="password" type="password" required minlength="4" maxlength="128" placeholder="Ít nhất 4 ký tự" data-i18n-placeholder="contrib.passwordPlaceholder">
      </div>
      <div class="form-group contributor-submit-wrap">
        <button type="submit" class="btn btn-primary btn-block" id="btn-create-contributor" data-i18n="contrib.submit">Tạo Contributor</button>
      </div>
    </div>
  </form>
</section>`
    : "";

  const analyticsPanelHtml = canViewStats
    ? `<section class="portal-panel${defaultTab === "analytics" ? " is-active" : " hidden"}" id="panel-analytics" data-panel="analytics">
  <!-- KPI Cards -->
  <section class="kpi-grid" aria-label="System overview">
    <article class="card kpi-card">
      <div class="kpi-label" data-i18n="kpi.totalUsers">Total Registered Accounts</div>
      <div class="kpi-value" id="kpi-total-users">${escapeHtml(data.totalUsers)}</div>
      <div class="kpi-meta" data-i18n="kpi.totalUsersMeta">Tài khoản đã đăng ký trên hệ thống</div>
    </article>

    <article class="card kpi-card">
      <div class="kpi-label" data-i18n="kpi.uniqueEmails">Unique Logged-in Emails</div>
      <div class="kpi-value" id="kpi-unique-emails">${escapeHtml(data.uniqueEmailsCount)}</div>
      <div class="kpi-meta" data-i18n="kpi.uniqueEmailsMeta">Email duy nhất từng đăng nhập</div>
    </article>

    <article class="card kpi-card">
      <div class="kpi-header">
        <span class="kpi-label" data-i18n="kpi.syncStatus">Timetable Sync Status</span>
        <span
          id="kpi-demo-badge"
          class="badge ${isDemoEnabled ? "badge-emerald" : "badge-off"}"
        >
          ${isDemoEnabled ? "Active" : "Off"}
        </span>
      </div>
      <div class="kpi-value" id="kpi-demo-count">${escapeHtml(
        currentDemoCount
      )} <span class="kpi-unit" data-i18n="kpi.unitCourses">lớp</span></div>
      <div class="kpi-meta" id="kpi-demo-meta">
        ${kpiDemoMeta}
      </div>
    </article>
  </section>

  ${contributorManagerHtml}

  <!-- Searchable User & Login History Tables -->
  <section class="card">
    <div class="section-header">
      <div>
        <h2 data-i18n="users.title">Quản lý người dùng &amp; Lịch sử đăng nhập</h2>
        <p class="muted" data-i18n="users.subtitle">Tìm kiếm nhanh theo email, họ tên, username, nhà cung cấp hoặc tài khoản HCMUT.</p>
      </div>
      <div class="search-box">
        <input
          type="search"
          id="user-search-input"
          placeholder="Tìm email, họ tên, username, device..."
          data-i18n-placeholder="users.searchPlaceholder"
          aria-label="Tìm kiếm người dùng"
        >
      </div>
    </div>

    ${
      isAdmin
        ? ""
        : '<div id="contributor-feedback" class="alert hidden" role="status" aria-live="polite"></div>'
    }

    <div class="user-tables-stack">
      <div class="subtable-block">
        <div class="subtable-heading">
          <h3><span data-i18n="users.uniqueHeading">Unique Logged-in Emails</span> (<span id="unique-emails-visible-count">${escapeHtml(
            data.uniqueEmails.length
          )}</span>)</h3>
        </div>
        <div class="table-wrap">
          <table id="unique-emails-table">
            <thead>
              <tr>
                <th data-i18n="users.colEmail">Email</th>
                <th data-i18n="users.colLoginCount">Login Count</th>
                <th data-i18n="users.colFirstLogin">First Login</th>
                <th data-i18n="users.colLastLogin">Last Login</th>
                <th data-i18n="users.colDevice">Device ID</th>
              </tr>
            </thead>
            <tbody>
              ${uniqueEmailRowsHtml}
            </tbody>
          </table>
        </div>
      </div>

      <div class="subtable-block">
        <div class="subtable-heading">
          <h3><span data-i18n="users.registeredHeading">Registered Accounts</span> (<span id="registered-users-visible-count">${escapeHtml(
            data.users.length
          )}</span>)</h3>
        </div>
        <div class="table-wrap">
          <table id="registered-users-table">
            <thead>
              <tr>
                <th data-i18n="users.colUsername">Username</th>
                <th data-i18n="users.colFullName">Full Name</th>
                <th data-i18n="users.colEmail">Email</th>
                <th data-i18n="users.colProvider">Provider</th>
                <th data-i18n="users.colRole">Role</th>
                <th data-i18n="users.colHcmut">HCMUT Linked</th>
                <th data-i18n="users.colSchedules">Schedules Count</th>
                ${isAdmin ? '<th data-i18n="users.colActions">Actions</th>' : ""}
              </tr>
            </thead>
            <tbody>
              ${userRowsHtml}
            </tbody>
          </table>
        </div>
      </div>
    </div>
  </section>
</section>`
    : "";

  const importedAlertHtml = hasImportedCount
    ? `<div class="alert alert-success">
        Successfully imported <strong>${escapeHtml(data.importedCount)}</strong> schedule row(s).
      </div>`
    : "";

  const importErrorsHtml = importErrors.length
    ? `<div class="alert alert-error">
        <strong>Import warnings / errors:</strong>
        <ul class="error-list">
          ${importErrors.map((err) => `<li>${escapeHtml(err)}</li>`).join("")}
        </ul>
      </div>`
    : "";

  const legacyImportHtml = isAdmin
    ? `
<!-- Collapsible Legacy Bulk Import (Admin-only) -->
<section class="card">
  <details class="legacy-details"${legacyOpenAttr}>
    <summary class="legacy-summary">
      <span data-i18n="legacy.title">Legacy Bulk Schedule Import (.csv / .xlsx)</span>
      <span class="muted" data-i18n="legacy.subtitle">Nhập lịch hàng loạt theo định dạng cũ cho từng tài khoản</span>
    </summary>

    <div class="legacy-body">
      <p class="muted" data-i18n="legacy.hint">Download a formatted template, fill in student schedule rows, and upload <code>.csv</code> or <code>.xlsx</code>.</p>

      ${importedAlertHtml}
      ${importErrorsHtml}

      <div class="toolbar">
        <a class="btn btn-secondary btn-sm" href="/admin/template.csv" data-i18n="legacy.dlCsv">Download Template (.csv)</a>
        <a class="btn btn-secondary btn-sm" href="/admin/demo/template.xlsx" data-i18n="legacy.dlXlsx">Download Demo Template (.xlsx)</a>
      </div>

      <form method="post" action="/admin/import" enctype="multipart/form-data" class="legacy-import-form">
        <div class="form-group">
          <label for="file" data-i18n="legacy.uploadLabel">Upload Schedule File (.csv or .xlsx)</label>
          <input id="file" name="file" type="file" accept=".csv,.xlsx" required>
        </div>
        <button type="submit" class="btn btn-primary" data-i18n="legacy.submit">Import Schedules</button>
      </form>
    </div>
  </details>
</section>`
    : "";

  const schedulePanelHtml = `<section class="portal-panel${defaultTab === "schedule" ? " is-active" : " hidden"}" id="panel-schedule" data-panel="schedule">
  <!-- Excel Timetable Manager (Multi-User) -->
  <section
    class="card demo-manager-card"
    id="demo-manager"
    data-demo-enabled="${isDemoEnabled ? "true" : "false"}"
    data-demo-show-badge="${isDemoShowBadge ? "true" : "false"}"
    data-demo-semester="${escapeHtml(currentDemoSemester)}"
    data-demo-filename="${escapeHtml(currentDemoFilename)}"
    data-default-semester="${escapeHtml(suggestedSemester)}"
  >
    <div class="section-header">
      <div>
        <h2 data-i18n="demo.title">Quản lý Thời khóa biểu Excel</h2>
        <p class="muted" data-i18n="demo.subtitle">
          Tải lên file Excel (.xlsx) thời khóa biểu, xem trước theo từng tuần ISO và bật đồng bộ trực tiếp sang ứng dụng BK Cal của bạn.
        </p>
      </div>
      <a class="btn btn-secondary btn-sm" href="/admin/demo/template.xlsx" data-i18n="demo.downloadTemplate">
        Tải file mẫu (.xlsx)
      </a>
    </div>

    <!-- Status & Toggle Bar -->
    <div class="demo-status-bar">
      <div class="demo-status-left">
        <label class="toggle-switch" for="demo-toggle-input">
          <input
            type="checkbox"
            id="demo-toggle-input"
            role="switch"
            aria-label="Bật hoặc tắt đồng bộ thời khóa biểu Excel"
            ${isDemoEnabled ? "checked" : ""}
          >
          <span class="toggle-slider" aria-hidden="true"></span>
          <span class="toggle-text" id="demo-toggle-label" data-i18n="${
            isDemoEnabled ? "demo.toggleOn" : "demo.toggleOff"
          }">
            ${isDemoEnabled ? "Đang Bật Đồng Bộ" : "Đang Tắt Đồng Bộ"}
          </span>
        </label>

        <label class="badge-toggle-check" for="demo-show-badge-input" data-i18n-title="demo.showBadgeTitle" title="Bật để hiển thị nhãn [Demo] trên app mobile; tắt để lưu thành lịch học chính thức có nhắc nhở.">
          <input
            type="checkbox"
            id="demo-show-badge-input"
            ${isDemoShowBadge ? "checked" : ""}
          >
          <span data-i18n="demo.showBadge">Hiện nhãn [Demo]</span>
        </label>

        <span class="pill" id="demo-active-pill">
          ${activePillText}
        </span>
      </div>

      <div class="demo-status-actions">
        <button type="button" class="btn btn-secondary btn-sm" id="btn-view-saved-demo" data-i18n="demo.viewSaved">
          Xem lịch đang lưu
        </button>
        <button
          type="button"
          class="btn btn-danger-outline btn-sm"
          id="btn-delete-demo"
          data-i18n="demo.delete"
          ${currentDemoCount === 0 && !currentDemoFilename ? "disabled" : ""}
        >
          Xóa lịch Excel
        </button>
      </div>
    </div>

    <!-- Feedback Banner for Demo Actions -->
    <div id="demo-feedback" class="alert hidden" role="status" aria-live="polite"></div>

    <!-- Upload & Preview Form -->
    <form id="demo-preview-form" class="demo-upload-form" novalidate>
      <div class="demo-upload-grid">
        <div class="dropzone" id="demo-dropzone" tabindex="0" role="button" aria-label="Chọn hoặc kéo thả file Excel .xlsx">
          <input type="file" id="demo-file-input" name="file" accept=".xlsx" class="sr-only">
          <div class="dropzone-icon" aria-hidden="true">
            <svg width="28" height="28" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"></path>
              <polyline points="14 2 14 8 20 8"></polyline>
              <line x1="12" y1="18" x2="12" y2="12"></line>
              <polyline points="9 15 12 12 15 15"></polyline>
            </svg>
          </div>
          <div class="dropzone-copy">
            <strong id="demo-file-name" data-i18n="demo.dropTitle">Kéo thả file .xlsx vào đây hoặc nhấn để chọn</strong>
            <span class="muted" id="demo-file-hint" data-i18n="demo.dropHint">Hỗ trợ bảng Google Sheets / Excel thời khóa biểu (.xlsx)</span>
          </div>
        </div>

        <div class="demo-upload-controls">
          <div class="form-group">
            <label for="demo-semester-input" data-i18n="demo.semesterLabel">Học kỳ (Semester)</label>
            <input
              id="demo-semester-input"
              name="semester"
              type="text"
              value="${escapeHtml(suggestedSemester)}"
              placeholder="e.g. 20262"
              maxlength="20"
            >
          </div>
          <button type="submit" class="btn btn-primary btn-block" id="btn-preview-demo" data-i18n="demo.previewBtn">
            Xem trước thời khóa biểu
          </button>
        </div>
      </div>
    </form>

    <!-- Interactive Preview Area -->
    <div id="demo-preview-area" class="demo-preview-area hidden">
      <div id="demo-mode-banner" class="mode-banner"></div>
      <div id="demo-warnings-banner" class="alert alert-warning hidden"></div>

      <div class="week-toolbar">
        <div class="week-nav">
          <button type="button" class="btn btn-secondary btn-sm" id="btn-week-prev" aria-label="Tuần trước" data-i18n="demo.prevWeek">
            &lsaquo; Trước
          </button>
          <div id="week-chips" class="week-chips" role="tablist" aria-label="Chọn tuần ISO"></div>
          <button type="button" class="btn btn-secondary btn-sm" id="btn-week-next" aria-label="Tuần sau" data-i18n="demo.nextWeek">
            Sau &rsaquo;
          </button>
        </div>
        <div class="week-summary muted" id="week-summary"></div>
      </div>

      <div class="calendar-wrap">
        <div id="demo-calendar-grid" class="calendar-grid"></div>
        <div id="demo-course-popover" class="course-popover hidden" role="dialog" aria-modal="false">
          <div class="popover-header">
            <strong id="popover-title"></strong>
            <button type="button" class="popover-close" id="popover-close" aria-label="Đóng chi tiết">&times;</button>
          </div>
          <div id="popover-body" class="popover-body"></div>
        </div>
      </div>

      <div class="parsed-rows-section">
        <div class="parsed-rows-header">
          <h3 data-i18n="demo.parsedHeading">Danh sách môn học đã phân tích</h3>
          <span class="muted" id="parsed-rows-count"></span>
        </div>
        <div class="table-wrap">
          <table>
            <thead>
              <tr>
                <th data-i18n="demo.colDay">Thứ</th>
                <th data-i18n="demo.colPeriod">Tiết</th>
                <th data-i18n="demo.colTime">Khung giờ</th>
                <th data-i18n="demo.colCode">Mã MH</th>
                <th data-i18n="demo.colSubject">Môn học</th>
                <th data-i18n="demo.colCredits">TC</th>
                <th data-i18n="demo.colGroup">Nhóm</th>
                <th data-i18n="demo.colRoom">Phòng</th>
                <th data-i18n="demo.colWeeks">Tuần học</th>
              </tr>
            </thead>
            <tbody id="demo-parsed-tbody"></tbody>
          </table>
        </div>
      </div>

      <div id="demo-draft-actions" class="draft-action-bar hidden">
        <div class="draft-action-info">
          <strong data-i18n="demo.draftReady">Sẵn sàng áp dụng?</strong>
          <span class="muted" data-i18n="demo.draftNote">Xác nhận sẽ thay thế lịch Excel đang lưu và tự động bật đồng bộ cho tài khoản của bạn.</span>
        </div>
        <div class="draft-action-buttons">
          <button type="button" class="btn btn-secondary" id="btn-cancel-preview" data-i18n="demo.cancelPreview">Hủy xem trước</button>
          <button type="button" class="btn btn-primary" id="btn-confirm-demo" data-i18n="demo.confirmSave">Xác nhận &amp; Lưu TKB</button>
        </div>
      </div>
    </div>
  </section>

  ${legacyImportHtml}
</section>`;

  const securityPanelHtml = `<section class="portal-panel hidden" id="panel-security" data-panel="security">
  <section class="card" id="passkey-manager">
    <div class="section-header">
      <div>
        <h2 data-i18n="passkey.title">Bảo mật &amp; Passkey</h2>
        <p class="muted" data-i18n="passkey.subtitle">Đăng ký Passkey (vân tay, Face ID, khóa bảo mật hoặc trình quản lý mật khẩu) để đăng nhập nhanh không cần mật khẩu.</p>
      </div>
    </div>

    <div id="passkey-feedback" class="alert hidden" role="status" aria-live="polite"></div>

    <form id="passkey-register-form" class="passkey-register-form">
      <div class="form-group">
        <label for="passkey-device-name" data-i18n="passkey.deviceNameLabel">Tên thiết bị (tùy chọn)</label>
        <input
          id="passkey-device-name"
          name="device_name"
          type="text"
          maxlength="120"
          placeholder="Ví dụ: Laptop Chrome, Pixel 9"
          data-i18n-placeholder="passkey.deviceNamePlaceholder"
        >
      </div>
      <div class="passkey-register-actions">
        <button type="button" class="btn btn-primary" id="btn-register-passkey" data-i18n="passkey.registerBtn">Đăng ký Passkey mới</button>
      </div>
    </form>

    <div class="passkey-list-section">
      <h3 data-i18n="passkey.listHeading">Passkey đã đăng ký</h3>
      <div id="passkey-list" class="passkey-list">
        <p class="muted" data-i18n="passkey.loading">Đang tải danh sách Passkey...</p>
      </div>
    </div>
  </section>
</section>`;

  const content = `${analyticsPanelHtml}
${schedulePanelHtml}
${securityPanelHtml}`;

  const scripts = `<script src="https://cdn.sheetjs.com/xlsx-0.20.3/package/dist/xlsx.full.min.js" defer></script>
<script src="/static/admin_demo.js" defer></script>`;

  return renderLayout({
    title: isAdmin ? "Admin Dashboard — BK Cal" : "Web Portal — BK Cal",
    adminEmail: data.currentUser.full_name || data.adminEmail,
    userRole: data.currentUser.role,
    isAdmin,
    canViewStats,
    defaultTab,
    portalUser: {
      email: data.currentUser.email,
      full_name: data.currentUser.full_name,
      username: data.currentUser.username,
      role: data.currentUser.role,
      avatar_url: data.currentUser.avatar_url,
    },
    content,
    scripts,
  });
}
