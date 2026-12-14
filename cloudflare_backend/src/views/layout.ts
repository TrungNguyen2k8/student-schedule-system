export function escapeHtml(value: unknown): string {
  return String(value ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

export interface LayoutOptions {
  title?: string;
  adminEmail?: string | null;
  userRole?: string | null;
  isAdmin?: boolean;
  head?: string;
  content: string;
  scripts?: string;
}

export function renderLayout(options: LayoutOptions): string {
  const title = escapeHtml(options.title || "BK Cal Portal");
  const displayEmail = options.adminEmail ? options.adminEmail.trim() : "";
  const isAdmin = Boolean(options.isAdmin);
  const brandSub = isAdmin ? "Admin Console" : "Web Portal";
  const brandHref = displayEmail ? (isAdmin ? "/admin" : "/portal") : "/login";

  const topbarActions = displayEmail
    ? `
      <div class="topbar-actions">
        <span class="admin-email-badge" title="${escapeHtml(displayEmail)}">
          <span class="status-dot" aria-hidden="true"></span>
          ${escapeHtml(displayEmail)}
        </span>
        <form method="post" action="/logout" class="inline-form">
          <button type="submit" class="btn btn-topbar">Logout</button>
        </form>
      </div>`
    : "";

  return `<!DOCTYPE html>
<html lang="vi">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>${title}</title>
  <link rel="stylesheet" href="/static/admin.css">
  ${options.head || ""}
</head>
<body>
  <header class="topbar">
    <div class="topbar-inner">
      <a href="${brandHref}" class="topbar-brand">
        <span class="brand-mark" aria-hidden="true">BK</span>
        <span class="brand-text">
          <span class="brand-title">BK Cal</span>
          <span class="brand-sub">${brandSub}</span>
        </span>
      </a>${topbarActions}
    </div>
  </header>

  <main class="container">
    ${options.content}
  </main>

  ${options.scripts || ""}
</body>
</html>`;
}
