import { escapeHtml, renderLayout } from "./layout";

export interface UniqueLoginEmailRow {
  email: string;
  login_count: number;
  first_login_at: string;
  last_login_at: string;
  last_device_id: string | null;
}

export interface DashboardUserRow {
  username: string;
  email: string;
  role: string;
  hcmut_username: string | null;
  schedule_count: number;
}

export interface DashboardViewData {
  adminEmail: string;
  uniqueEmails: UniqueLoginEmailRow[];
  users: DashboardUserRow[];
  totalUsers: number;
  uniqueEmailsCount: number;
  demoEnabled: boolean;
  demoSemester: string;
  demoFilename: string | null;
  demoEntriesCount: number;
  defaultDemoSemester: string;
  importedCount?: number | null;
  importErrors?: string[];
}

export function renderDashboardPage(data: DashboardViewData): string {
  const isDemoEnabled = Boolean(data.demoEnabled);
  const currentDemoSemester = data.demoSemester || "";
  const currentDemoFilename = data.demoFilename || "";
  const currentDemoCount = Number(data.demoEntriesCount || 0);
  const suggestedSemester = currentDemoSemester || data.defaultDemoSemester || "";
  const importErrors = data.importErrors || [];
  const hasImportedCount = data.importedCount !== undefined && data.importedCount !== null;
  const legacyOpenAttr = hasImportedCount || importErrors.length > 0 ? " open" : "";

  const kpiDemoMeta = currentDemoFilename
    ? `${escapeHtml(currentDemoFilename)}${
        currentDemoSemester ? ` · HK ${escapeHtml(currentDemoSemester)}` : ""
      }`
    : "Chưa có thời khóa biểu Demo";

  const activePillText = currentDemoFilename
    ? `${currentDemoSemester ? `HK ${escapeHtml(currentDemoSemester)} · ` : ""}${escapeHtml(
        currentDemoFilename
      )} (${escapeHtml(currentDemoCount)} lớp)`
    : "Chưa lưu lịch Demo";

  const uniqueEmailRowsHtml = data.uniqueEmails.length
    ? data.uniqueEmails
        .map(
          (entry) => `
            <tr data-search="${escapeHtml(entry.email)} ${escapeHtml(entry.last_device_id || "")}">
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
              <td colspan="5" class="muted">No user logins recorded yet.</td>
            </tr>`;

  const userRowsHtml = data.users.length
    ? data.users
        .map((row) => {
          const roleClass = row.role === "admin" ? "badge-admin" : "";
          const hcmutCell = row.hcmut_username
            ? `<span class="badge badge-emerald">${escapeHtml(row.hcmut_username)}</span>`
            : `<span class="muted">Not linked</span>`;
          return `
            <tr data-search="${escapeHtml(row.username)} ${escapeHtml(row.email)} ${escapeHtml(
            row.role
          )} ${escapeHtml(row.hcmut_username || "")}">
              <td class="cell-strong">${escapeHtml(row.username)}</td>
              <td>${escapeHtml(row.email)}</td>
              <td>
                <span class="badge ${roleClass}">${escapeHtml(row.role)}</span>
              </td>
              <td>${hcmutCell}</td>
              <td><span class="badge">${escapeHtml(row.schedule_count)}</span></td>
            </tr>`;
        })
        .join("")
    : `
            <tr class="empty-state-row">
              <td colspan="5" class="muted">No registered users yet.</td>
            </tr>`;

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

  const content = `<!-- Row 1: 3 Simple User Count KPI Cards -->
<section class="kpi-grid" aria-label="System overview">
  <article class="card kpi-card">
    <div class="kpi-label">Total Registered Accounts</div>
    <div class="kpi-value">${escapeHtml(data.totalUsers)}</div>
    <div class="kpi-meta">Tài khoản đã đăng ký trên hệ thống</div>
  </article>

  <article class="card kpi-card">
    <div class="kpi-label">Unique Logged-in Emails</div>
    <div class="kpi-value">${escapeHtml(data.uniqueEmailsCount)}</div>
    <div class="kpi-meta">Email duy nhất từng đăng nhập</div>
  </article>

  <article class="card kpi-card">
    <div class="kpi-header">
      <span class="kpi-label">Demo Timetable Status</span>
      <span
        id="kpi-demo-badge"
        class="badge ${isDemoEnabled ? "badge-emerald" : "badge-off"}"
      >
        ${isDemoEnabled ? "Active" : "Off"}
      </span>
    </div>
    <div class="kpi-value" id="kpi-demo-count">${escapeHtml(
      currentDemoCount
    )} <span class="kpi-unit">lớp</span></div>
    <div class="kpi-meta" id="kpi-demo-meta">
      ${kpiDemoMeta}
    </div>
  </article>
</section>

<!-- Row 2: Unofficial Timetable Demo Manager -->
<section
  class="card demo-manager-card"
  id="demo-manager"
  data-demo-enabled="${isDemoEnabled ? "true" : "false"}"
  data-demo-semester="${escapeHtml(currentDemoSemester)}"
  data-demo-filename="${escapeHtml(currentDemoFilename)}"
  data-default-semester="${escapeHtml(suggestedSemester)}"
>
  <div class="section-header">
    <div>
      <h2>Unofficial Timetable Demo Manager</h2>
      <p class="muted">
        Tải lên file Excel (.xlsx) thời khóa biểu dự kiến, xem trước theo từng tuần ISO và bật đồng bộ Demo riêng cho tài khoản Admin trên app mobile.
      </p>
    </div>
    <a class="btn btn-secondary btn-sm" href="/admin/demo/template.xlsx">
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
          aria-label="Bật hoặc tắt thời khóa biểu Demo"
          ${isDemoEnabled ? "checked" : ""}
        >
        <span class="toggle-slider" aria-hidden="true"></span>
        <span class="toggle-text" id="demo-toggle-label">
          ${isDemoEnabled ? "Demo Đang Bật" : "Demo Đang Tắt"}
        </span>
      </label>

      <span class="pill" id="demo-active-pill">
        ${activePillText}
      </span>
    </div>

    <div class="demo-status-actions">
      <button type="button" class="btn btn-secondary btn-sm" id="btn-view-saved-demo">
        Xem lịch Demo đang lưu
      </button>
      <button
        type="button"
        class="btn btn-danger-outline btn-sm"
        id="btn-delete-demo"
        ${currentDemoCount === 0 && !currentDemoFilename ? "disabled" : ""}
      >
        Xóa Demo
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
          <strong id="demo-file-name">Kéo thả file .xlsx vào đây hoặc nhấn để chọn</strong>
          <span class="muted" id="demo-file-hint">Hỗ trợ bảng Google Sheets / Excel thời khóa biểu (.xlsx)</span>
        </div>
      </div>

      <div class="demo-upload-controls">
        <div class="form-group">
          <label for="demo-semester-input">Học kỳ (Semester)</label>
          <input
            id="demo-semester-input"
            name="semester"
            type="text"
            value="${escapeHtml(suggestedSemester)}"
            placeholder="e.g. 20262"
            maxlength="20"
          >
        </div>
        <button type="submit" class="btn btn-primary btn-block" id="btn-preview-demo">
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
        <button type="button" class="btn btn-secondary btn-sm" id="btn-week-prev" aria-label="Tuần trước">
          &lsaquo; Trước
        </button>
        <div id="week-chips" class="week-chips" role="tablist" aria-label="Chọn tuần ISO"></div>
        <button type="button" class="btn btn-secondary btn-sm" id="btn-week-next" aria-label="Tuần sau">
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
        <h3>Danh sách môn học đã phân tích</h3>
        <span class="muted" id="parsed-rows-count"></span>
      </div>
      <div class="table-wrap">
        <table>
          <thead>
            <tr>
              <th>Thứ</th>
              <th>Tiết</th>
              <th>Khung giờ</th>
              <th>Mã MH</th>
              <th>Môn học</th>
              <th>Nhóm</th>
              <th>Phòng</th>
              <th>Tuần học</th>
            </tr>
          </thead>
          <tbody id="demo-parsed-tbody"></tbody>
        </table>
      </div>
    </div>

    <div id="demo-draft-actions" class="draft-action-bar hidden">
      <div class="draft-action-info">
        <strong>Sẵn sàng áp dụng?</strong>
        <span class="muted">Xác nhận sẽ thay thế lịch Demo đang lưu và tự động bật đồng bộ cho Admin.</span>
      </div>
      <div class="draft-action-buttons">
        <button type="button" class="btn btn-secondary" id="btn-cancel-preview">Hủy xem trước</button>
        <button type="button" class="btn btn-primary" id="btn-confirm-demo">Xác nhận &amp; Bật Demo</button>
      </div>
    </div>
  </div>
</section>

<!-- Row 3: Clean Searchable User Tables -->
<section class="card">
  <div class="section-header">
    <div>
      <h2>Quản lý người dùng &amp; Lịch sử đăng nhập</h2>
      <p class="muted">Tìm kiếm nhanh theo email, username, thiết bị hoặc tài khoản HCMUT.</p>
    </div>
    <div class="search-box">
      <input
        type="search"
        id="user-search-input"
        placeholder="Tìm email, username, device..."
        aria-label="Tìm kiếm người dùng"
      >
    </div>
  </div>

  <div class="user-tables-stack">
    <div class="subtable-block">
      <div class="subtable-heading">
        <h3>Unique Logged-in Emails (<span id="unique-emails-visible-count">${escapeHtml(
          data.uniqueEmails.length
        )}</span>)</h3>
      </div>
      <div class="table-wrap">
        <table id="unique-emails-table">
          <thead>
            <tr>
              <th>Email</th>
              <th>Login Count</th>
              <th>First Login</th>
              <th>Last Login</th>
              <th>Device ID</th>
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
        <h3>Registered Accounts (<span id="registered-users-visible-count">${escapeHtml(
          data.users.length
        )}</span>)</h3>
      </div>
      <div class="table-wrap">
        <table id="registered-users-table">
          <thead>
            <tr>
              <th>Username</th>
              <th>Email</th>
              <th>Role</th>
              <th>HCMUT Linked</th>
              <th>Schedules Count</th>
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

<!-- Row 4: Collapsible Legacy Bulk Import -->
<section class="card">
  <details class="legacy-details"${legacyOpenAttr}>
    <summary class="legacy-summary">
      <span>Legacy Bulk Schedule Import (.csv / .xlsx)</span>
      <span class="muted">Nhập lịch hàng loạt theo định dạng cũ cho từng tài khoản</span>
    </summary>

    <div class="legacy-body">
      <p class="muted">Download a formatted template, fill in student schedule rows, and upload <code>.csv</code> or <code>.xlsx</code>.</p>

      ${importedAlertHtml}
      ${importErrorsHtml}

      <div class="toolbar">
        <a class="btn btn-secondary btn-sm" href="/admin/template.csv">Download Template (.csv)</a>
        <a class="btn btn-secondary btn-sm" href="/admin/template.xlsx">Download Template (.xlsx)</a>
      </div>

      <form method="post" action="/admin/import" enctype="multipart/form-data" class="legacy-import-form">
        <div class="form-group">
          <label for="file">Upload Schedule File (.csv or .xlsx)</label>
          <input id="file" name="file" type="file" accept=".csv,.xlsx" required>
        </div>
        <button type="submit" class="btn btn-primary">Import Schedules</button>
      </form>
    </div>
  </details>
</section>`;

  const scripts = `<script src="https://cdn.sheetjs.com/xlsx-0.20.3/package/dist/xlsx.full.min.js" defer></script>
<script src="/static/admin_demo.js" defer></script>`;

  return renderLayout({
    title: "Admin Dashboard — BK Cal",
    adminEmail: data.adminEmail,
    content,
    scripts,
  });
}
