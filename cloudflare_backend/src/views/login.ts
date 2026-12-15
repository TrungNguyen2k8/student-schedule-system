import { escapeHtml, renderLayout } from "./layout";

export interface LoginViewOptions {
  error?: string | null;
  googleEnabled?: boolean;
}

export interface GoogleOnboardingViewOptions {
  pendingToken: string;
  email: string;
  suggestedName?: string;
  picture?: string;
  error?: string | null;
}

export function renderLoginPage(options: LoginViewOptions = {}): string {
  const errorBanner = options.error
    ? `<div class="alert alert-error" role="alert">${escapeHtml(options.error)}</div>`
    : "";

  const googleNote =
    options.googleEnabled === false
      ? `<p class="muted auth-hint" data-i18n="login.googleDisabled">Google OAuth chưa được cấu hình trên máy chủ này.</p>`
      : "";

  const content = `<section class="login-wrap">
  <div class="card login-card">
    <div class="login-header">
      <div class="login-badge" data-i18n="login.badge">BK Cal Web Portal</div>
      <h1 data-i18n="login.title">Đăng nhập BK Cal</h1>
      <p class="muted" data-i18n="login.subtitle">Nhập thời khóa biểu Excel (.xlsx) và đồng bộ trực tiếp sang ứng dụng BK Cal trên điện thoại.</p>
    </div>

    ${errorBanner}

    <div class="auth-section">
      <a href="/api/auth/google/start?client=web" class="btn btn-google btn-block">
        <svg width="18" height="18" viewBox="0 0 24 24" aria-hidden="true">
          <path fill="#4285F4" d="M23.745 12.27c0-.7-.06-1.4-.19-2.07H12v4.51h6.6c-.29 1.52-1.14 2.82-2.4 3.68v3.05h3.88c2.27-2.09 3.665-5.17 3.665-9.17Z"/>
          <path fill="#34A853" d="M12 24c3.3 0 6.08-1.09 8.11-2.96l-3.88-3.05c-1.08.72-2.46 1.15-4.23 1.15-3.25 0-6-2.19-6.98-5.14H1.01v3.14C3.03 21.15 7.21 24 12 24Z"/>
          <path fill="#FBBC05" d="M5.02 14c-.25-.72-.39-1.5-.39-2.3s.14-1.58.39-2.3V6.26H1.01A11.98 11.98 0 0 0 0 11.7c0 1.93.46 3.75 1.01 5.44l4.01-3.14Z"/>
          <path fill="#EA4335" d="M12 4.75c1.79 0 3.4.62 4.67 1.83l3.5-3.5C18.07 1.19 15.3 0 12 0 7.21 0 3.03 2.85 1.01 6.86l4.01 3.14c.98-2.95 3.73-5.25 6.98-5.25Z"/>
        </svg>
        <span data-i18n="login.googleBtn">Đăng nhập bằng Google</span>
      </a>
      ${googleNote}
      <button type="button" id="btn-passkey-login" class="btn btn-secondary btn-block passkey-login-btn">
        <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
          <path d="M2 18v3c0 .6.4 1 1 1h4v-3h3v-3h2l1.4-1.4a6.5 6.5 0 1 0-4-4Z"></path>
          <circle cx="16.5" cy="7.5" r=".5" fill="currentColor"></circle>
        </svg>
        <span data-i18n="login.passkeyBtn">Đăng nhập bằng Passkey</span>
      </button>
      <div id="passkey-login-error" class="alert alert-error hidden passkey-login-error" role="alert"></div>
    </div>

    <div class="auth-divider"><span data-i18n="login.dividerCode">hoặc mã đăng nhập từ App (HCMUT / Google)</span></div>

    <form method="post" action="/login/code" class="login-form auth-section">
      <div class="form-group">
        <label for="app-login-code" data-i18n="login.codeLabel">Mã 6 chữ số từ BK Cal App</label>
        <input
          id="app-login-code"
          name="code"
          type="text"
          inputmode="numeric"
          pattern="[0-9]{6}"
          maxlength="6"
          required
          autocomplete="one-time-code"
          placeholder="000000"
        >
      </div>
      <button type="submit" class="btn btn-secondary btn-block" data-i18n="login.codeBtn">Đăng nhập bằng mã App</button>
    </form>

    <div class="auth-divider"><span data-i18n="login.dividerSso">Admin &amp; Contributor SSO</span></div>

    <form method="post" action="/admin/login" class="login-form">
      <div class="form-group">
        <label for="identifier" data-i18n="login.identifierLabel">Email or Username</label>
        <input
          id="identifier"
          name="identifier"
          type="text"
          required
          autocomplete="username"
          placeholder="admin@schedule.local"
        >
      </div>
      <div class="form-group">
        <label for="password" data-i18n="login.passwordLabel">Password</label>
        <input
          id="password"
          name="password"
          type="password"
          required
          autocomplete="current-password"
          placeholder="••••••••"
        >
      </div>
      <button type="submit" class="btn btn-primary btn-block" data-i18n="login.ssoBtn">Sign In (SSO)</button>
    </form>
  </div>
</section>`;

  return renderLayout({
    title: "Login — BK Cal",
    adminEmail: null,
    content,
  });
}

export function renderGoogleOnboardingPage(
  options: GoogleOnboardingViewOptions
): string {
  const errorBanner = options.error
    ? `<div class="alert alert-error" role="alert">${escapeHtml(options.error)}</div>`
    : "";

  const avatarHtml = options.picture
    ? `<img src="${escapeHtml(options.picture)}" alt="" class="onboarding-avatar">`
    : "";

  const content = `<section class="login-wrap">
  <div class="card login-card">
    <div class="login-header">
      <div class="login-badge" data-i18n="onboard.badge">Hoàn tất tài khoản Google</div>
      <h1 data-i18n="onboard.title">Chào mừng đến với BK Cal</h1>
      <p class="muted" data-i18n="onboard.subtitle">Vui lòng xác nhận họ và tên hiển thị của bạn để hoàn tất đăng nhập.</p>
    </div>

    <div class="onboarding-profile">
      ${avatarHtml}
      <div class="pill">${escapeHtml(options.email)}</div>
    </div>

    ${errorBanner}

    <form method="post" action="/portal/google-onboarding" class="login-form">
      <input type="hidden" name="pending_token" value="${escapeHtml(options.pendingToken)}">
      <div class="form-group">
        <label for="full_name" data-i18n="onboard.fullNameLabel">Họ và tên (Full Name)</label>
        <input
          id="full_name"
          name="full_name"
          type="text"
          required
          maxlength="120"
          value="${escapeHtml(options.suggestedName || "")}"
          placeholder="Nguyễn Văn A"
          data-i18n-placeholder="onboard.fullNamePlaceholder"
          autofocus
        >
      </div>
      <button type="submit" class="btn btn-primary btn-block" data-i18n="onboard.submitBtn">Hoàn tất &amp; Vào Portal</button>
    </form>

    <div class="auth-back-link">
      <a href="/login" class="btn btn-secondary btn-block" data-i18n="onboard.backBtn">Quay lại trang đăng nhập</a>
    </div>
  </div>
</section>`;

  return renderLayout({
    title: "Complete Profile — BK Cal",
    adminEmail: null,
    content,
  });
}
