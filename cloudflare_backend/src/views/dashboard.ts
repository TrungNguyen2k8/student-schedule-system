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
  currentUser: {
    id: number;
    email: string;
    username: string;
    full_name: string;
    role: string;
    auth_provider: string;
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
  const isDemoEnabled = Boolean(data.demoEnabled);
  const isDemoShowBadge = Boolean(data.demoShowBadge);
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
    : "Chưa có thời khóa biểu Excel";

  const activePillText = currentDemoFilename
    ? `${currentDemoSemester ? `HK ${escapeHtml(currentDemoSemester)} · ` : ""}${escapeHtml(
        currentDemoFilename
      )} (${escapeHtml(currentDemoCount)} lớp)`
    : "Chưa lưu lịch Excel";

  const kpiGridHtml = isAdmin
    ? `<!-- Row 1: 3 Simple User Count KPI Cards -->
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
      <span class="kpi-label">Timetable Sync Status</span>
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
</section>`
    : "";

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
          const roleClass =
            row.role === "admin"
              ? "badge-admin"
              : row.role === "contributor"
              ? "badge-emerald"
              : "";
          const hcmutCell = row.hcmut_username
            ? `<span class="badge badge-emerald">${escapeHtml(row.hcmut_username)}</span>`
            : `<span class="muted">Not linked</span>`;
          const actionCell =
            row.role === "admin"
              ? `<span class="muted">Admin</span>`
              : row.role === "contributor"
              ? `<button type="button" class="btn btn-secondary btn-sm btn-toggle-role" data-user-id="${escapeHtml(
                  row.id
                )}" data-next-role="student">Hạ về Student</button>`
              : `<button type="button" class="btn btn-secondary btn-sm btn-toggle-role" data-user-id="${escapeHtml(
                  row.id
                )}" data-next-role="contributor">Cấp Contributor</button>`;

          return `
            <tr data-search="${escapeHtml(row.username)} ${escapeHtml(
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
              <td>${actionCell}</td>
            </tr>`;
        })
        .join("")
    : `
            <tr class="empty-state-row">
              <td colspan="8" class="muted">No registered users yet.</td>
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

  const adminSectionsHtml = isAdmin
    ? `
<!-- Row 3: Contributor Management -->
<section class="card" id="contributor-manager">
  <div class="section-header">
    <div>
      <h2>Quản lý Contributor SSO</h2>
      <p class="muted">Tạo tài khoản Contributor mới (đăng nhập SSO) hoặc phân quyền từ danh sách người dùng bên dưới.</p>
    </div>
  </div>

  <div id="contributor-feedback" class="alert hidden" role="status" aria-live="polite"></div>

  <form id="create-contributor-form" class="contributor-form">
    <div class="contributor-grid">
      <div class="form-group">
        <label for="contrib-email">Email</label>
        <input id="contrib-email" name="email" type="email" required placeholder="contributor@hcmut.edu.vn">
      </div>
      <div class="form-group">
        <label for="contrib-full-name">Họ và tên</label>
        <input id="contrib-full-name" name="full_name" type="text" required maxlength="120" placeholder="Nguyễn Văn B">
      </div>
      <div class="form-group">
        <label for="contrib-password">Mật khẩu SSO</label>
        <input id="contrib-password" name="password" type="password" required minlength="4" maxlength="128" placeholder="Ít nhất 4 ký tự">
      </div>
      <div class="form-group contributor-submit-wrap">
        <button type="submit" class="btn btn-primary btn-block" id="btn-create-contributor">Tạo Contributor</button>
      </div>
    </div>
  </form>
</section>

<!-- Row 4: Clean Searchable User Tables -->
<section class="card">
  <div class="section-header">
    <div>
      <h2>Quản lý người dùng &amp; Lịch sử đăng nhập</h2>
      <p class="muted">Tìm kiếm nhanh theo email, họ tên, username, nhà cung cấp hoặc tài khoản HCMUT.</p>
    </div>
    <div class="search-box">
      <input
        type="search"
        id="user-search-input"
        placeholder="Tìm email, họ tên, username, device..."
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
              <th>Full Name</th>
              <th>Email</th>
              <th>Provider</th>
              <th>Role</th>
              <th>HCMUT Linked</th>
              <th>Schedules Count</th>
              <th>Actions</th>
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

<!-- Row 5: Collapsible Legacy Bulk Import -->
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
        <a class="btn btn-secondary btn-sm" href="/admin/demo/template.xlsx">Download Demo Template (.xlsx)</a>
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
</section>`
    : "";

  const content = `${kpiGridHtml}

<!-- Row 2: Excel Timetable Manager (Multi-User) -->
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
      <h2>Quản lý Thời khóa biểu Excel</h2>
      <p class="muted">
        Tải lên file Excel (.xlsx) thời khóa biểu, xem trước theo từng tuần ISO và bật đồng bộ trực tiếp sang ứng dụng BK Cal của bạn.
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
          aria-label="Bật hoặc tắt đồng bộ thời khóa biểu Excel"
          ${isDemoEnabled ? "checked" : ""}
        >
        <span class="toggle-slider" aria-hidden="true"></span>
        <span class="toggle-text" id="demo-toggle-label">
          ${isDemoEnabled ? "Đang Bật Đồng Bộ" : "Đang Tắt Đồng Bộ"}
        </span>
      </label>

      <label class="badge-toggle-check" for="demo-show-badge-input" title="Bật để hiển thị nhãn [Demo] trên app mobile; tắt để lưu thành lịch học chính thức có nhắc nhở.">
        <input
          type="checkbox"
          id="demo-show-badge-input"
          ${isDemoShowBadge ? "checked" : ""}
        >
        <span>Hiện nhãn [Demo]</span>
      </label>

      <span class="pill" id="demo-active-pill">
        ${activePillText}
      </span>
    </div>

    <div class="demo-status-actions">
      <button type="button" class="btn btn-secondary btn-sm" id="btn-view-saved-demo">
        Xem lịch đang lưu
      </button>
      <button
        type="button"
        class="btn btn-danger-outline btn-sm"
        id="btn-delete-demo"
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
        <span class="muted">Xác nhận sẽ thay thế lịch Excel đang lưu và tự động bật đồng bộ cho tài khoản của bạn.</span>
      </div>
      <div class="draft-action-buttons">
        <button type="button" class="btn btn-secondary" id="btn-cancel-preview">Hủy xem trước</button>
        <button type="button" class="btn btn-primary" id="btn-confirm-demo">Xác nhận &amp; Lưu TKB</button>
      </div>
    </div>
  </div>
</section>
${adminSectionsHtml}`;

  const scripts = `<script src="https://cdn.sheetjs.com/xlsx-0.20.3/package/dist/xlsx.full.min.js" defer></script>
<script src="/static/admin_demo.js" defer></script>`;

  return renderLayout({
    title: isAdmin ? "Admin Dashboard — BK Cal" : "Web Portal — BK Cal",
    adminEmail: data.currentUser.full_name || data.adminEmail,
    userRole: data.currentUser.role,
    isAdmin,
    content,
    scripts,
  });
}
