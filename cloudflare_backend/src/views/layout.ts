export function escapeHtml(value: unknown): string {
  return String(value ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

export interface PortalUserSummary {
  email: string;
  full_name?: string | null;
  username?: string | null;
  role: string;
  avatar_url?: string | null;
}

export interface LayoutOptions {
  title?: string;
  adminEmail?: string | null;
  userRole?: string | null;
  isAdmin?: boolean;
  canViewStats?: boolean;
  portalUser?: PortalUserSummary | null;
  defaultTab?: "analytics" | "schedule" | "security";
  head?: string;
  content: string;
  scripts?: string;
}

const HEAD_PREFS_BOOTSTRAP_SCRIPT = `<script>
(function () {
  try {
    var pref = localStorage.getItem("bkcal_theme") || "system";
    if (pref !== "light" && pref !== "dark" && pref !== "system") {
      pref = "system";
    }
    var prefersDark =
      window.matchMedia &&
      window.matchMedia("(prefers-color-scheme: dark)").matches;
    var resolved =
      pref === "dark" ? "dark" : pref === "light" ? "light" : prefersDark ? "dark" : "light";
    var root = document.documentElement;
    root.dataset.themePref = pref;
    root.dataset.theme = resolved;

    var storedLang = localStorage.getItem("bkcal_lang");
    var lang =
      storedLang === "vi" || storedLang === "en"
        ? storedLang
        : (navigator.language || "").toLowerCase().indexOf("vi") === 0
        ? "vi"
        : "en";
    root.lang = lang;
    root.dataset.lang = lang;
  } catch (e) {}
})();
</script>`;

function computeInitials(name: string): string {
  const parts = name.trim().split(/\s+/).filter(Boolean);
  if (parts.length === 0) return "BK";
  if (parts.length === 1) {
    return parts[0].slice(0, 2).toUpperCase();
  }
  return (parts[0][0] + parts[parts.length - 1][0]).toUpperCase();
}

function renderThemeSwitcherHtml(compact = false): string {
  return `<div class="segmented-control${compact ? " segmented-control-compact" : ""}" role="group" aria-label="Theme">
  <button type="button" class="seg-btn" data-theme-value="light" data-i18n="theme.light">Sáng</button>
  <button type="button" class="seg-btn" data-theme-value="dark" data-i18n="theme.dark">Tối</button>
  <button type="button" class="seg-btn" data-theme-value="system" data-i18n="theme.system">Hệ thống</button>
</div>`;
}

function renderLangSwitcherHtml(compact = false): string {
  return `<div class="segmented-control${compact ? " segmented-control-compact" : ""}" role="group" aria-label="Language">
  <button type="button" class="seg-btn" data-lang-value="vi">VI</button>
  <button type="button" class="seg-btn" data-lang-value="en">EN</button>
</div>`;
}

export function renderLayout(options: LayoutOptions): string {
  const title = escapeHtml(options.title || "BK Cal Portal");
  const portalUser = options.portalUser ?? null;
  const legacyEmail = options.adminEmail ? options.adminEmail.trim() : "";
  const isLoggedIn = Boolean(portalUser || legacyEmail);

  const headHtml = `<meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>${title}</title>
  ${HEAD_PREFS_BOOTSTRAP_SCRIPT}
  <link rel="stylesheet" href="/static/admin.css">
  <script src="/static/portal_ui.js" defer></script>
  ${options.head || ""}`;

  if (!isLoggedIn) {
    return `<!DOCTYPE html>
<html lang="vi">
<head>
  ${headHtml}
</head>
<body>
  <header class="topbar">
    <div class="topbar-inner">
      <a href="/login" class="topbar-brand">
        <span class="brand-mark" aria-hidden="true">BK</span>
        <span class="brand-text">
          <span class="brand-title">BK Cal</span>
          <span class="brand-sub" data-i18n="brand.webPortal">Web Portal</span>
        </span>
      </a>
      <div class="topbar-actions topbar-prefs">
        ${renderThemeSwitcherHtml(true)}
        ${renderLangSwitcherHtml(true)}
      </div>
    </div>
  </header>

  <main class="container">
    ${options.content}
  </main>

  ${options.scripts || ""}
</body>
</html>`;
  }

  const role = (
    portalUser?.role ||
    options.userRole ||
    (options.isAdmin ? "admin" : "student")
  ).toLowerCase();
  const isAdmin = options.isAdmin ?? role === "admin";
  const canViewStats =
    options.canViewStats ?? (role === "admin" || role === "contributor");
  const email = (portalUser?.email || legacyEmail).trim();
  const fullName = (portalUser?.full_name || "").trim();
  const username = (portalUser?.username || "").trim();
  const displayName = fullName || username || email || "BK Cal User";
  const avatarUrl = (portalUser?.avatar_url || "").trim();
  const initials = computeInitials(displayName);

  const brandSubKey =
    role === "admin"
      ? "brand.adminConsole"
      : role === "contributor"
      ? "brand.contributorPortal"
      : "brand.studentPortal";
  const brandSubLabel =
    role === "admin"
      ? "Admin Console"
      : role === "contributor"
      ? "Contributor Portal"
      : "Student Portal";
  const brandHref = isAdmin ? "/admin" : "/portal";

  const roleBadgeClass =
    role === "admin"
      ? "badge-admin"
      : role === "contributor"
      ? "badge-emerald"
      : "";

  const defaultTab: "analytics" | "schedule" | "security" =
    options.defaultTab === "security"
      ? "security"
      : options.defaultTab === "analytics" && canViewStats
      ? "analytics"
      : options.defaultTab === "schedule"
      ? "schedule"
      : canViewStats
      ? "analytics"
      : "schedule";

  const avatarHtml = avatarUrl
    ? `<img src="${escapeHtml(avatarUrl)}" alt="" class="sidebar-avatar-img">`
    : `<span class="sidebar-avatar-initials" aria-hidden="true">${escapeHtml(initials)}</span>`;

  const analyticsNavHtml = canViewStats
    ? `<button
          type="button"
          class="sidebar-nav-item${defaultTab === "analytics" ? " is-active" : ""}"
          data-nav-tab="analytics"
          ${defaultTab === "analytics" ? 'aria-current="page"' : ""}
        >
          <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
            <path d="M3 3v18h18"></path>
            <path d="M18 17V9"></path>
            <path d="M13 17V5"></path>
            <path d="M8 17v-3"></path>
          </svg>
          <span data-i18n="nav.analytics">Thống kê &amp; Quản trị</span>
        </button>`
    : "";

  const scheduleNavHtml = `<button
        type="button"
        class="sidebar-nav-item${defaultTab === "schedule" ? " is-active" : ""}"
        data-nav-tab="schedule"
        ${defaultTab === "schedule" ? 'aria-current="page"' : ""}
      >
        <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
          <rect x="3" y="4" width="18" height="18" rx="2" ry="2"></rect>
          <line x1="16" y1="2" x2="16" y2="6"></line>
          <line x1="8" y1="2" x2="8" y2="6"></line>
          <line x1="3" y1="10" x2="21" y2="10"></line>
        </svg>
        <span data-i18n="nav.schedule">Thời khóa biểu Excel</span>
      </button>`;

  const securityNavHtml = `<button
        type="button"
        class="sidebar-nav-item${defaultTab === "security" ? " is-active" : ""}"
        data-nav-tab="security"
        ${defaultTab === "security" ? 'aria-current="page"' : ""}
      >
        <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
          <rect x="3" y="11" width="18" height="11" rx="2" ry="2"></rect>
          <path d="M7 11V7a5 5 0 0 1 10 0v4"></path>
        </svg>
        <span data-i18n="nav.security">Bảo mật &amp; Passkey</span>
      </button>`;

  return `<!DOCTYPE html>
<html lang="vi">
<head>
  ${headHtml}
</head>
<body>
  <div class="portal-shell" data-default-tab="${defaultTab}">
    <header class="mobile-topbar">
      <button
        type="button"
        class="mobile-menu-btn"
        id="sidebar-toggle-btn"
        aria-label="Toggle navigation"
        data-i18n-aria-label="nav.toggle"
        aria-controls="portal-sidebar"
        aria-expanded="false"
      >
        <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" aria-hidden="true">
          <line x1="3" y1="6" x2="21" y2="6"></line>
          <line x1="3" y1="12" x2="21" y2="12"></line>
          <line x1="3" y1="18" x2="21" y2="18"></line>
        </svg>
      </button>
      <a href="${brandHref}" class="mobile-topbar-brand">
        <span class="brand-mark brand-mark-sm" aria-hidden="true">BK</span>
        <span class="mobile-brand-title">BK Cal</span>
      </a>
    </header>

    <div class="sidebar-backdrop" id="sidebar-backdrop" aria-hidden="true"></div>

    <aside class="portal-sidebar" id="portal-sidebar" aria-label="Sidebar">
      <div class="sidebar-top">
        <a href="${brandHref}" class="sidebar-brand">
          <span class="brand-mark" aria-hidden="true">BK</span>
          <span class="brand-text">
            <span class="brand-title">BK Cal</span>
            <span class="brand-sub" data-i18n="${brandSubKey}">${brandSubLabel}</span>
          </span>
        </a>

        <div class="sidebar-user-card">
          <div class="sidebar-avatar">${avatarHtml}</div>
          <div class="sidebar-user-meta">
            <div class="sidebar-user-name" title="${escapeHtml(displayName)}">${escapeHtml(displayName)}</div>
            <div class="sidebar-user-email" title="${escapeHtml(email)}">${escapeHtml(email)}</div>
            <div class="sidebar-user-role">
              <span class="badge ${roleBadgeClass}">${escapeHtml(role)}</span>
            </div>
          </div>
        </div>

        <nav class="sidebar-nav" aria-label="Portal navigation">
          ${analyticsNavHtml}
          ${scheduleNavHtml}
          ${securityNavHtml}
        </nav>
      </div>

      <div class="sidebar-footer">
        <div class="pref-group">
          <span class="pref-label" data-i18n="pref.theme">Giao diện</span>
          ${renderThemeSwitcherHtml(false)}
        </div>

        <div class="pref-group">
          <span class="pref-label" data-i18n="pref.language">Ngôn ngữ</span>
          ${renderLangSwitcherHtml(false)}
        </div>

        <form method="post" action="/logout" class="sidebar-logout-form">
          <button type="submit" class="btn btn-secondary btn-block sidebar-logout-btn" data-i18n="auth.logout">Đăng xuất</button>
        </form>
      </div>
    </aside>

    <main class="portal-main">
      <div class="portal-content">
        ${options.content}
      </div>
    </main>
  </div>

  ${options.scripts || ""}
</body>
</html>`;
}
