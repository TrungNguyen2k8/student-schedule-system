import { escapeHtml, renderLayout } from "./layout";

export interface LoginViewOptions {
  error?: string | null;
}

export function renderLoginPage(options: LoginViewOptions = {}): string {
  const errorBanner = options.error
    ? `<div class="alert alert-error" role="alert">${escapeHtml(options.error)}</div>`
    : "";

  const content = `<section class="login-wrap">
  <div class="card login-card">
    <div class="login-header">
      <div class="login-badge">HCMUT Admin</div>
      <h1>Admin Sign In</h1>
      <p class="muted">Sign in with an administrator account to manage schedules and demo timetables.</p>
    </div>

    ${errorBanner}

    <form method="post" action="/admin/login" class="login-form">
      <div class="form-group">
        <label for="identifier">Email or Username</label>
        <input
          id="identifier"
          name="identifier"
          type="text"
          required
          autocomplete="username"
          placeholder="admin@schedule.local"
          autofocus
        >
      </div>
      <div class="form-group">
        <label for="password">Password</label>
        <input
          id="password"
          name="password"
          type="password"
          required
          autocomplete="current-password"
          placeholder="••••••••"
        >
      </div>
      <button type="submit" class="btn btn-primary btn-block">Sign In</button>
    </form>
  </div>
</section>`;

  return renderLayout({
    title: "Admin Login — BK Cal",
    adminEmail: null,
    content,
  });
}
