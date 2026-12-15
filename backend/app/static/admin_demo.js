(function () {
  "use strict";

  const HOUR_START = 6;
  const HOUR_END = 22;
  const HOUR_HEIGHT = 52;

  function t(key, params, fallback) {
    if (window.BKCalI18n && typeof window.BKCalI18n.t === "function") {
      return window.BKCalI18n.t(key, params, fallback);
    }
    if (!params) return fallback || key;
    return String(fallback || key).replace(/\{(\w+)\}/g, (_m, k) =>
      Object.prototype.hasOwnProperty.call(params, k) ? String(params[k]) : `{${k}}`
    );
  }

  function escapeHtml(value) {
    return String(value ?? "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#39;");
  }

  function sanitizeHexColor(value) {
    const text = String(value ?? "").trim();
    return /^#[0-9a-fA-F]{6}$/.test(text) ? text : "#3B82F6";
  }

  function hexToRgba(hex, alpha) {
    const clean = sanitizeHexColor(hex).slice(1);
    const r = parseInt(clean.slice(0, 2), 16);
    const g = parseInt(clean.slice(2, 4), 16);
    const b = parseInt(clean.slice(4, 6), 16);
    return `rgba(${r}, ${g}, ${b}, ${alpha})`;
  }

  function parseTimeToMinutes(hhmm) {
    const match = /^\s*(\d{1,2}):(\d{2})/.exec(String(hhmm ?? ""));
    if (!match) return null;
    const h = parseInt(match[1], 10);
    const m = parseInt(match[2], 10);
    if (Number.isNaN(h) || Number.isNaN(m)) return null;
    return h * 60 + m;
  }

  function getActiveWeeks(activeData) {
    if (!activeData) return [];
    if (Array.isArray(activeData.weeks) && activeData.weeks.length > 0) {
      return Array.from(new Set(activeData.weeks.map(Number)))
        .filter((w) => Number.isInteger(w) && w >= 1 && w <= 53)
        .sort((a, b) => a - b);
    }
    return collectWeeks(activeData.entries || []);
  }

  function collectWeeks(entries) {
    const set = new Set();
    for (const entry of entries || []) {
      for (const w of entry.specific_weeks || []) {
        const num = Number(w);
        if (Number.isInteger(num) && num >= 1 && num <= 53) {
          set.add(num);
        }
      }
    }
    return Array.from(set).sort((a, b) => a - b);
  }

  function formatWeeksCompact(weeks) {
    if (!Array.isArray(weeks) || weeks.length === 0) return "—";
    const sorted = Array.from(new Set(weeks.map(Number))).sort((a, b) => a - b);
    const ranges = [];
    let start = sorted[0];
    let prev = sorted[0];
    for (let i = 1; i < sorted.length; i++) {
      if (sorted[i] === prev + 1) {
        prev = sorted[i];
      } else {
        ranges.push(start === prev ? `${start}` : `${start}–${prev}`);
        start = sorted[i];
        prev = sorted[i];
      }
    }
    ranges.push(start === prev ? `${start}` : `${start}–${prev}`);
    return ranges.join(", ");
  }

  async function apiJson(url, options) {
    const response = await fetch(url, options);
    const contentType = response.headers.get("content-type") || "";
    let payload = null;
    if (contentType.includes("application/json")) {
      payload = await response.json();
    } else {
      const text = await response.text();
      payload = { detail: text || `HTTP ${response.status}` };
    }
    if (!response.ok) {
      const detail =
        payload && typeof payload.detail === "string"
          ? payload.detail
          : t("msg.requestFailed", { status: response.status }, `Yêu cầu thất bại (HTTP ${response.status})`);
      const err = new Error(detail);
      err.status = response.status;
      throw err;
    }
    return payload;
  }

  function getDayShortLabel(day) {
    return t(`calendar.dayShort.${day}`, null, String(day));
  }

  function getDayFullLabel(day) {
    return t(`calendar.dayFull.${day}`, { day }, `Thứ ${day}`);
  }

  // DOM References
  const manager = document.getElementById("demo-manager");
  const kpiTotalUsersEl = document.getElementById("kpi-total-users");
  const kpiUniqueEmailsEl = document.getElementById("kpi-unique-emails");
  const kpiBadge = document.getElementById("kpi-demo-badge");
  const kpiCount = document.getElementById("kpi-demo-count");
  const kpiMeta = document.getElementById("kpi-demo-meta");

  const contribForm = document.getElementById("contributor-create-form");
  const contribFeedbackEl = document.getElementById("contributor-feedback");
  const usersFeedbackEl = document.getElementById("users-feedback");
  const searchInput = document.getElementById("user-search-input");
  const registeredUsersTable = document.getElementById("registered-users-table");
  const uniqueEmailsTable = document.getElementById("unique-emails-table");

  function showAlert(el, message, type) {
    if (!el) return;
    if (!message) {
      el.className = "alert hidden";
      el.textContent = "";
      return;
    }
    const kind = type === "error" ? "alert-error" : type === "info" ? "alert-info" : "alert-success";
    el.className = `alert ${kind}`;
    el.textContent = message;
  }

  // Client-side User Table Search & Counts
  function updateTableCounts() {
    const uniqueVisibleEl = document.getElementById("unique-emails-visible-count");
    const usersVisibleEl = document.getElementById("registered-users-visible-count");

    if (uniqueEmailsTable && uniqueVisibleEl) {
      const visibleEmailRows = Array.from(
        uniqueEmailsTable.querySelectorAll("tbody tr:not(.empty-state-row)")
      ).filter((r) => r.style.display !== "none").length;
      uniqueVisibleEl.textContent = String(visibleEmailRows);
    }

    if (registeredUsersTable && usersVisibleEl) {
      const visibleUserRows = Array.from(
        registeredUsersTable.querySelectorAll("tbody tr:not(.empty-state-row)")
      ).filter((r) => r.style.display !== "none").length;
      usersVisibleEl.textContent = String(visibleUserRows);
    }
  }

  function updateKpiUserCounts() {
    if (registeredUsersTable && kpiTotalUsersEl) {
      const totalUsers = registeredUsersTable.querySelectorAll(
        "tbody tr:not(.empty-state-row)"
      ).length;
      kpiTotalUsersEl.textContent = String(totalUsers);
    }
    if (uniqueEmailsTable && kpiUniqueEmailsEl) {
      const totalEmails = uniqueEmailsTable.querySelectorAll(
        "tbody tr:not(.empty-state-row)"
      ).length;
      kpiUniqueEmailsEl.textContent = String(totalEmails);
    }
  }

  function filterTable(tableId, countSpanId, query) {
    const table = document.getElementById(tableId);
    const countSpan = document.getElementById(countSpanId);
    if (!table) return;
    const rows = Array.from(table.querySelectorAll("tbody tr")).filter(
      (row) => !row.classList.contains("empty-state-row")
    );
    let visible = 0;
    for (const row of rows) {
      const haystack = (row.dataset.search || row.textContent || "").toLowerCase();
      const match = !query || haystack.includes(query);
      row.style.display = match ? "" : "none";
      if (match) visible += 1;
    }
    if (countSpan) {
      countSpan.textContent = String(visible);
    }
  }

  if (searchInput) {
    searchInput.addEventListener("input", () => {
      const q = searchInput.value.trim().toLowerCase();
      filterTable("unique-emails-table", "unique-emails-visible-count", q);
      filterTable("registered-users-table", "registered-users-visible-count", q);
    });
  }

  function buildRoleBadgeHtml(role) {
    const cls = role === "admin" ? "badge-admin" : role === "contributor" ? "badge-emerald" : "";
    return `<span class="badge ${cls}">${escapeHtml(role)}</span>`;
  }

  function buildUserActionsHtml(user) {
    if (user.role === "admin") {
      return `<span class="muted" data-i18n="users.roleAdmin">${escapeHtml(t("users.roleAdmin", null, "Admin"))}</span>`;
    }
    const nextRole = user.role === "contributor" ? "student" : "contributor";
    const toggleKey = nextRole === "student" ? "users.demoteStudent" : "users.makeContributor";
    const toggleLabel = t(toggleKey, null, nextRole === "student" ? "Demote to Student" : "Make Contributor");
    const deleteLabel = t("users.deleteUser", null, "Xóa");

    return `
      <div class="action-buttons">
        <button
          type="button"
          class="btn btn-secondary btn-sm btn-toggle-role"
          data-user-id="${escapeHtml(user.id)}"
          data-next-role="${escapeHtml(nextRole)}"
          data-i18n="${toggleKey}"
        >${escapeHtml(toggleLabel)}</button>
        <button
          type="button"
          class="btn btn-danger-outline btn-sm btn-delete-user"
          data-user-id="${escapeHtml(user.id)}"
          data-user-email="${escapeHtml(user.email)}"
          data-i18n="users.deleteUser"
        >${escapeHtml(deleteLabel)}</button>
      </div>
    `;
  }

  if (contribForm) {
    contribForm.addEventListener("submit", async (event) => {
      event.preventDefault();
      const email = document.getElementById("contrib-email").value.trim();
      const fullName = document.getElementById("contrib-full-name").value.trim();
      const password = document.getElementById("contrib-password").value;
      showAlert(contribFeedbackEl, "", "info");

      try {
        const res = await apiJson("/admin/contributors", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ email, full_name: fullName, password }),
        });

        const created = res && res.user ? res.user : null;
        if (created && registeredUsersTable) {
          const tbody = registeredUsersTable.querySelector("tbody");
          if (tbody) {
            const emptyRow = tbody.querySelector(".empty-state-row");
            if (emptyRow) emptyRow.remove();

            const isAdmin = registeredUsersTable.dataset.isAdmin === "true";
            const tr = document.createElement("tr");
            tr.dataset.userId = String(created.id);
            tr.dataset.email = created.email || "";
            tr.dataset.search = `${created.username || ""} ${created.full_name || ""} ${created.email || ""} ${created.auth_provider || "sso"} ${created.role || ""} ${created.hcmut_username || ""}`;

            const hcmutCell = created.hcmut_username
              ? `<span class="badge badge-emerald">${escapeHtml(created.hcmut_username)}</span>`
              : `<span class="muted" data-i18n="users.notLinked">${escapeHtml(t("users.notLinked", null, "Not linked"))}</span>`;

            tr.innerHTML = `
              <td class="cell-strong">${escapeHtml(created.username)}</td>
              <td>${escapeHtml(created.full_name || "—")}</td>
              <td>${escapeHtml(created.email)}</td>
              <td><span class="badge">${escapeHtml(created.auth_provider || "sso")}</span></td>
              <td>${buildRoleBadgeHtml(created.role)}</td>
              <td>${hcmutCell}</td>
              <td><span class="badge">0</span></td>
              ${isAdmin ? `<td>${buildUserActionsHtml(created)}</td>` : ""}
            `;
            tbody.appendChild(tr);

            if (searchInput && searchInput.value.trim()) {
              filterTable(
                "registered-users-table",
                "registered-users-visible-count",
                searchInput.value.trim().toLowerCase()
              );
            } else {
              updateTableCounts();
            }
            updateKpiUserCounts();
          }
          contribForm.reset();
          showAlert(
            contribFeedbackEl,
            t("msg.contribCreated", { email: created.email }, `Đã tạo tài khoản Contributor "${created.email}".`),
            "success"
          );
        } else {
          window.location.reload();
        }
      } catch (err) {
        showAlert(contribFeedbackEl, err.message, "error");
      }
    });
  }

  if (registeredUsersTable) {
    registeredUsersTable.addEventListener("click", async (event) => {
      const toggleBtn = event.target.closest(".btn-toggle-role");
      if (toggleBtn) {
        const userId = toggleBtn.dataset.userId;
        const nextRole = toggleBtn.dataset.nextRole;
        if (!userId || !nextRole) return;
        toggleBtn.disabled = true;
        try {
          const updated = await apiJson(`/admin/users/${encodeURIComponent(userId)}/role`, {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({ role: nextRole }),
          });
          const row = toggleBtn.closest("tr");
          if (row && updated && updated.user) {
            const u = updated.user;
            row.dataset.search = `${u.username || ""} ${u.full_name || ""} ${u.email || ""} ${u.auth_provider || "sso"} ${u.role || ""} ${u.hcmut_username || ""}`;
            const roleTd = row.children[4];
            const actionsTd = row.children[7];
            if (roleTd) roleTd.innerHTML = buildRoleBadgeHtml(u.role);
            if (actionsTd) actionsTd.innerHTML = buildUserActionsHtml(u);
          } else {
            window.location.reload();
          }
        } catch (err) {
          toggleBtn.disabled = false;
          showAlert(usersFeedbackEl, err.message, "error");
        }
        return;
      }

      const deleteBtn = event.target.closest(".btn-delete-user");
      if (deleteBtn) {
        const userId = deleteBtn.dataset.userId;
        const email = deleteBtn.dataset.userEmail || "";
        if (!userId) return;

        const confirmed = window.confirm(
          t(
            "confirm.deleteUser",
            { email },
            `Xác nhận xóa vĩnh viễn tài khoản "${email}" (bao gồm toàn bộ lịch và lịch sử đăng nhập)?`
          )
        );
        if (!confirmed) return;

        deleteBtn.disabled = true;
        showAlert(usersFeedbackEl, "", "info");
        try {
          const res = await apiJson(`/admin/users/${encodeURIComponent(userId)}`, {
            method: "DELETE",
          });
          const deletedEmail = ((res && res.email) || email).toLowerCase();

          const userRow = registeredUsersTable.querySelector(
            `tbody tr[data-user-id="${CSS.escape(String(userId))}"]`
          );
          if (userRow) userRow.remove();

          const userTbody = registeredUsersTable.querySelector("tbody");
          if (userTbody && userTbody.querySelectorAll("tr:not(.empty-state-row)").length === 0) {
            const isAdmin = registeredUsersTable.dataset.isAdmin === "true";
            userTbody.innerHTML = `<tr class="empty-state-row"><td colspan="${isAdmin ? 8 : 7}" class="muted" data-i18n="users.noAccounts">${escapeHtml(t("users.noAccounts", null, "No registered users yet."))}</td></tr>`;
          }

          if (uniqueEmailsTable && deletedEmail) {
            const emailRows = Array.from(
              uniqueEmailsTable.querySelectorAll("tbody tr:not(.empty-state-row)")
            );
            for (const row of emailRows) {
              if ((row.dataset.email || "").toLowerCase() === deletedEmail) {
                row.remove();
              }
            }
            const emailTbody = uniqueEmailsTable.querySelector("tbody");
            if (emailTbody && emailTbody.querySelectorAll("tr:not(.empty-state-row)").length === 0) {
              emailTbody.innerHTML = `<tr class="empty-state-row"><td colspan="5" class="muted" data-i18n="users.noLogins">${escapeHtml(t("users.noLogins", null, "No user logins recorded yet."))}</td></tr>`;
            }
          }

          updateTableCounts();
          updateKpiUserCounts();
          showAlert(
            usersFeedbackEl,
            t("msg.userDeleted", { email: (res && res.email) || email }, `Đã xóa tài khoản "${email}".`),
            "success"
          );
        } catch (err) {
          deleteBtn.disabled = false;
          showAlert(usersFeedbackEl, err.message, "error");
        }
      }
    });
  }

  if (!manager) return;

  const toggleInput = document.getElementById("demo-toggle-input");
  const toggleLabel = document.getElementById("demo-toggle-label");
  const showBadgeInput = document.getElementById("demo-show-badge-input");
  const activePill = document.getElementById("demo-active-pill");
  const btnViewSaved = document.getElementById("btn-view-saved-demo");
  const btnDeleteDemo = document.getElementById("btn-delete-demo");
  const feedbackEl = document.getElementById("demo-feedback");

  const previewForm = document.getElementById("demo-preview-form");
  const dropzone = document.getElementById("demo-dropzone");
  const fileInput = document.getElementById("demo-file-input");
  const fileNameLabel = document.getElementById("demo-file-name");
  const fileHintLabel = document.getElementById("demo-file-hint");
  const semesterInput = document.getElementById("demo-semester-input");
  const btnPreview = document.getElementById("btn-preview-demo");

  const previewArea = document.getElementById("demo-preview-area");
  const modeBanner = document.getElementById("demo-mode-banner");
  const warningsBanner = document.getElementById("demo-warnings-banner");
  const weekChipsEl = document.getElementById("week-chips");
  const btnWeekPrev = document.getElementById("btn-week-prev");
  const btnWeekNext = document.getElementById("btn-week-next");
  const weekSummaryEl = document.getElementById("week-summary");
  const calendarGridEl = document.getElementById("demo-calendar-grid");
  const parsedTbodyEl = document.getElementById("demo-parsed-tbody");
  const parsedCountEl = document.getElementById("parsed-rows-count");
  const draftActionsEl = document.getElementById("demo-draft-actions");
  const btnCancelPreview = document.getElementById("btn-cancel-preview");
  const btnConfirmDemo = document.getElementById("btn-confirm-demo");

  const popoverEl = document.getElementById("demo-course-popover");
  const popoverTitleEl = document.getElementById("popover-title");
  const popoverBodyEl = document.getElementById("popover-body");
  const popoverCloseBtn = document.getElementById("popover-close");

  // Application State
  const state = {
    saved: {
      demo_enabled: manager.dataset.demoEnabled === "true",
      show_demo_badge: manager.dataset.showDemoBadge !== "false",
      semester: manager.dataset.demoSemester || null,
      filename: manager.dataset.demoFilename || null,
      entries_count: 0,
      weeks: [],
      entries: [],
    },
    draft: null,
    mode: "none", // "none" | "saved" | "draft"
    selectedWeek: null,
    selectedFile: null,
    renderedEntries: [],
    popoverEntry: null,
  };

  function showFeedback(message, type) {
    showAlert(feedbackEl, message, type);
  }

  function hidePopover() {
    state.popoverEntry = null;
    popoverEl.classList.add("hidden");
  }

  function showCoursePopover(entry) {
    state.popoverEntry = entry;
    const weekday = getDayFullLabel(entry.iso_weekday);
    const timeStr = `${entry.start_time || "?"} – ${entry.end_time || "?"}`;
    const periodStr = entry.period_range
      ? `${t("popover.periodPrefix", null, "Tiết")} ${entry.period_range}`
      : "—";
    const weeksList =
      Array.isArray(entry.specific_weeks) && entry.specific_weeks.length
        ? entry.specific_weeks.join(", ")
        : "—";
    const color = sanitizeHexColor(entry.color_hex);
    const creditsStr =
      entry.credits !== null &&
      entry.credits !== undefined &&
      entry.credits !== "" &&
      Number.isFinite(Number(entry.credits))
        ? String(Number(entry.credits))
        : "—";

    popoverEl.style.borderLeft = `5px solid ${color}`;
    popoverTitleEl.textContent =
      entry.subject_name || entry.course_code || t("popover.defaultTitle", null, "Chi tiết môn học");
    popoverBodyEl.innerHTML = `
      <div class="popover-row"><strong>${escapeHtml(t("popover.code", null, "Mã MH:"))}</strong><span>${escapeHtml(entry.course_code || "—")}${entry.group_section ? ` · ${escapeHtml(t("popover.groupPrefix", null, "Nhóm"))} ${escapeHtml(entry.group_section)}` : ""}</span></div>
      <div class="popover-row"><strong>${escapeHtml(t("demo.popoverCredits", null, "Số tín chỉ:"))}</strong><span>${escapeHtml(creditsStr)}</span></div>
      <div class="popover-row"><strong>${escapeHtml(t("popover.time", null, "Thời gian:"))}</strong><span>${escapeHtml(weekday)}, ${escapeHtml(timeStr)} (${escapeHtml(periodStr)})</span></div>
      <div class="popover-row"><strong>${escapeHtml(t("popover.room", null, "Phòng:"))}</strong><span>${escapeHtml(entry.room || "—")}</span></div>
      <div class="popover-row"><strong>${escapeHtml(t("popover.semester", null, "Học kỳ:"))}</strong><span>${escapeHtml(entry.semester || "—")}</span></div>
      <div class="popover-row"><strong>${escapeHtml(t("popover.weeks", null, "Tuần học:"))}</strong><span>${escapeHtml(weeksList)}</span></div>
    `;
    popoverEl.classList.remove("hidden");
  }

  function updateStatusChrome() {
    const saved = state.saved;
    const enabled = Boolean(saved.demo_enabled);
    const hasSaved = (saved.entries_count || 0) > 0 || Boolean(saved.filename);

    toggleInput.checked = enabled;
    toggleLabel.textContent = enabled
      ? t("status.syncOn", null, "Đồng bộ Đang Bật")
      : t("status.syncOff", null, "Đồng bộ Đang Tắt");
    if (showBadgeInput && state.mode !== "draft") {
      showBadgeInput.checked = saved.show_demo_badge !== false;
    }

    if (kpiBadge) {
      kpiBadge.className = `badge ${enabled ? "badge-emerald" : "badge-off"}`;
      kpiBadge.textContent = enabled
        ? t("kpi.active", null, "Active")
        : t("kpi.off", null, "Off");
    }
    if (kpiCount) {
      kpiCount.innerHTML = `${escapeHtml(saved.entries_count || 0)} <span class="kpi-unit">${escapeHtml(t("kpi.classesUnit", null, "lớp"))}</span>`;
    }
    if (kpiMeta) {
      if (saved.filename) {
        kpiMeta.textContent = saved.semester
          ? t("status.kpiMetaWithSem", { filename: saved.filename, semester: saved.semester }, `${saved.filename} · HK ${saved.semester}`)
          : t("status.kpiMetaNoSem", { filename: saved.filename }, saved.filename);
      } else {
        kpiMeta.textContent = t("kpi.noSchedule", null, "Chưa có thời khóa biểu Excel");
      }
    }

    if (saved.filename) {
      activePill.textContent = saved.semester
        ? t(
            "status.savedPill",
            { semester: saved.semester, filename: saved.filename, count: saved.entries_count || 0 },
            `HK ${saved.semester} · ${saved.filename} (${saved.entries_count || 0} lớp)`
          )
        : t(
            "status.savedPillNoSem",
            { filename: saved.filename, count: saved.entries_count || 0 },
            `${saved.filename} (${saved.entries_count || 0} lớp)`
          );
    } else {
      activePill.textContent = t("status.noSaved", null, "Chưa lưu lịch Excel");
    }

    btnDeleteDemo.disabled = !hasSaved;
    btnViewSaved.disabled = !hasSaved;
  }

  function computeDayLayout(dayEntries) {
    const items = dayEntries
      .map((entry) => {
        const rawStart = parseTimeToMinutes(entry.start_time);
        const rawEnd = parseTimeToMinutes(entry.end_time);
        const minStart = HOUR_START * 60;
        const maxEnd = HOUR_END * 60;
        const start = Math.max(minStart, Math.min(maxEnd - 30, rawStart ?? minStart));
        const end = Math.max(start + 30, Math.min(maxEnd, rawEnd ?? start + 50));
        return { entry, start, end, col: 0, totalCols: 1 };
      })
      .sort((a, b) => a.start - b.start || b.end - a.end);

    let cluster = [];
    let clusterEnd = -1;

    function finalizeCluster(group) {
      if (group.length === 0) return;
      const colEnds = [];
      for (const item of group) {
        let placedCol = -1;
        for (let c = 0; c < colEnds.length; c++) {
          if (colEnds[c] <= item.start) {
            placedCol = c;
            colEnds[c] = item.end;
            break;
          }
        }
        if (placedCol === -1) {
          placedCol = colEnds.length;
          colEnds.push(item.end);
        }
        item.col = placedCol;
      }
      const totalCols = Math.max(1, colEnds.length);
      for (const item of group) {
        item.totalCols = totalCols;
      }
    }

    for (const item of items) {
      if (cluster.length === 0 || item.start < clusterEnd) {
        cluster.push(item);
        clusterEnd = Math.max(clusterEnd, item.end);
      } else {
        finalizeCluster(cluster);
        cluster = [item];
        clusterEnd = item.end;
      }
    }
    finalizeCluster(cluster);
    return items;
  }

  function renderCalendarGrid(filteredEntries) {
    const hasSunday = filteredEntries.some((e) => Number(e.iso_weekday) === 7);
    const days = hasSunday ? [1, 2, 3, 4, 5, 6, 7] : [1, 2, 3, 4, 5, 6];
    const gridTemplate = `68px repeat(${days.length}, minmax(0, 1fr))`;
    const bodyHeight = (HOUR_END - HOUR_START) * HOUR_HEIGHT;

    let headerHtml = `<div class="calendar-gutter-head">${escapeHtml(t("calendar.hourPeriod", null, "Giờ / Tiết"))}</div>`;
    for (const d of days) {
      headerHtml += `<div class="calendar-day-head">${escapeHtml(getDayShortLabel(d))}</div>`;
    }

    let gutterTicksHtml = "";
    for (let hour = HOUR_START; hour <= HOUR_END; hour++) {
      const top = (hour - HOUR_START) * HOUR_HEIGHT;
      const period = hour - 5;
      const hourLabel = `${String(hour).padStart(2, "0")}:00`;
      const periodHtml =
        hour < HOUR_END ? `<span class="time-tick-period">(${period})</span>` : "";
      const style = hour === HOUR_END ? `top: ${top - 14}px;` : `top: ${top}px;`;
      gutterTicksHtml += `
        <div class="time-tick" style="${style}">
          <span class="time-tick-hour">${hourLabel}</span>
          ${periodHtml}
        </div>
      `;
    }

    let dayColsHtml = "";
    const roomPrefix = t("calendar.roomLabel", null, "Phòng");
    const weekPrefix = t("calendar.weekLabel", null, "Tuần");
    for (const d of days) {
      const dayItems = computeDayLayout(
        filteredEntries.filter((e) => Number(e.iso_weekday) === d)
      );
      let cardsHtml = "";
      for (const item of dayItems) {
        const { entry, start, end, col, totalCols } = item;
        const topPx = ((start - HOUR_START * 60) / 60) * HOUR_HEIGHT;
        const heightPx = Math.max(42, ((end - start) / 60) * HOUR_HEIGHT - 2);
        const widthPct = 100 / totalCols;
        const leftPct = col * widthPct;
        const color = sanitizeHexColor(entry.color_hex);
        const bgTint = hexToRgba(color, 0.16);
        const title = entry.subject_name || entry.course_code || t("calendar.courseFallback", null, "Môn học");
        const codeGroup = [entry.course_code, entry.group_section]
          .filter(Boolean)
          .join(" · ");
        const timeText = `${entry.start_time || ""} – ${entry.end_time || ""}`;
        const weeksCompact = formatWeeksCompact(entry.specific_weeks);
        const tooltipText = `${title} | ${codeGroup} | ${roomPrefix}: ${entry.room || "—"} | ${timeText} | ${weekPrefix}: ${weeksCompact}`;
        const entryIndex = state.renderedEntries.indexOf(entry);

        cardsHtml += `
          <button
            type="button"
            class="course-block"
            data-entry-index="${entryIndex}"
            title="${escapeHtml(tooltipText)}"
            style="
              top: ${topPx.toFixed(1)}px;
              height: ${heightPx.toFixed(1)}px;
              left: calc(${leftPct.toFixed(2)}% + 2px);
              width: calc(${widthPct.toFixed(2)}% - 4px);
              border-left-color: ${escapeHtml(color)};
              background-color: ${escapeHtml(bgTint)};
            "
          >
            <span class="course-block-title">${escapeHtml(title)}</span>
            ${codeGroup ? `<span class="course-block-meta">${escapeHtml(codeGroup)}</span>` : ""}
            ${entry.room ? `<span class="course-block-room">${escapeHtml(entry.room)}</span>` : ""}
            <span class="course-block-time">${escapeHtml(timeText)}</span>
          </button>
        `;
      }
      dayColsHtml += `<div class="calendar-day-col" style="height: ${bodyHeight}px;">${cardsHtml}</div>`;
    }

    calendarGridEl.innerHTML = `
      <div class="calendar-header" style="grid-template-columns: ${gridTemplate};">
        ${headerHtml}
      </div>
      <div class="calendar-body" style="grid-template-columns: ${gridTemplate}; height: ${bodyHeight}px;">
        <div class="calendar-time-gutter" style="height: ${bodyHeight}px;">
          ${gutterTicksHtml}
        </div>
        ${dayColsHtml}
      </div>
    `;
  }

  function renderParsedTable(filteredEntries) {
    if (!filteredEntries.length) {
      parsedTbodyEl.innerHTML = `
        <tr>
          <td colspan="9" class="muted">${escapeHtml(t("calendar.noClassesInWeek", null, "Không có lịch học trong tuần đang chọn."))}</td>
        </tr>
      `;
      parsedCountEl.textContent = t("calendar.rowsCount", { count: 0 }, "0 dòng");
      return;
    }

    const sorted = [...filteredEntries].sort((a, b) => {
      return (
        Number(a.iso_weekday) - Number(b.iso_weekday) ||
        String(a.start_time || "").localeCompare(String(b.start_time || "")) ||
        String(a.course_code || "").localeCompare(String(b.course_code || ""))
      );
    });

    parsedTbodyEl.innerHTML = sorted
      .map((entry) => {
        const dayLabel = getDayShortLabel(entry.iso_weekday);
        const timeStr = `${entry.start_time || ""} – ${entry.end_time || ""}`;
        const weeksStr = formatWeeksCompact(entry.specific_weeks);
        const color = sanitizeHexColor(entry.color_hex);
        const creditsStr =
          entry.credits !== null &&
          entry.credits !== undefined &&
          entry.credits !== "" &&
          Number.isFinite(Number(entry.credits))
            ? String(Number(entry.credits))
            : "—";
        return `
          <tr>
            <td><span class="badge">${escapeHtml(dayLabel)}</span></td>
            <td class="cell-mono">${escapeHtml(entry.period_range || "—")}</td>
            <td class="cell-mono">${escapeHtml(timeStr)}</td>
            <td class="cell-strong">
              <span style="display:inline-block;width:8px;height:8px;border-radius:50%;background:${escapeHtml(color)};margin-right:6px;"></span>
              ${escapeHtml(entry.course_code || "—")}
            </td>
            <td class="cell-strong">${escapeHtml(entry.subject_name || "—")}</td>
            <td class="cell-mono">${escapeHtml(creditsStr)}</td>
            <td>${escapeHtml(entry.group_section || "—")}</td>
            <td>${escapeHtml(entry.room || "—")}</td>
            <td class="cell-mono">${escapeHtml(weeksStr)}</td>
          </tr>
        `;
      })
      .join("");

    parsedCountEl.textContent = t("calendar.rowsCount", { count: sorted.length }, `${sorted.length} dòng`);
  }

  function renderPreview() {
    const activePopoverEntry = state.popoverEntry;
    if (!activePopoverEntry) {
      hidePopover();
    }

    const activeData =
      state.mode === "draft"
        ? state.draft
        : state.mode === "saved"
        ? state.saved
        : null;

    if (!activeData || !(activeData.entries || []).length) {
      previewArea.classList.add("hidden");
      hidePopover();
      return;
    }

    previewArea.classList.remove("hidden");

    const entries = activeData.entries || [];
    const weeks = getActiveWeeks(activeData);

    if (state.selectedWeek !== null && !weeks.includes(state.selectedWeek)) {
      state.selectedWeek = weeks.length > 0 ? weeks[0] : null;
    }

    if (state.mode === "draft") {
      modeBanner.className = "mode-banner mode-banner-draft";
      const semVal = semesterInput.value.trim() || activeData.semester || "—";
      modeBanner.innerHTML = `
        <span>${t("banner.draftMode", { filename: escapeHtml(activeData.filename || "") }, `Chế độ: <strong>Bản xem trước (chưa áp dụng)</strong> · ${escapeHtml(activeData.filename || "")}`)}</span>
        <span>${t("banner.draftSem", { semester: escapeHtml(semVal), count: entries.length }, `Học kỳ: <strong>${escapeHtml(semVal)}</strong> · ${entries.length} lớp`)}</span>
      `;
      draftActionsEl.classList.remove("hidden");
    } else {
      const enabled = Boolean(state.saved.demo_enabled);
      const stateText = enabled
        ? t("banner.savedSyncOn", null, "Đang bật đồng bộ")
        : t("banner.savedSyncOff", null, "Đang tắt đồng bộ");
      modeBanner.className = enabled
        ? "mode-banner mode-banner-saved-active"
        : "mode-banner mode-banner-saved-off";
      modeBanner.innerHTML = `
        <span>${t("banner.savedMode", { stateText: escapeHtml(stateText) }, `Chế độ: <strong>Lịch Excel đang lưu</strong> (${escapeHtml(stateText)})`)}</span>
        <span>${escapeHtml(activeData.filename || "—")} · ${escapeHtml(activeData.semester || "—")} · ${entries.length} ${escapeHtml(t("kpi.classesUnit", null, "lớp"))}</span>
      `;
      draftActionsEl.classList.add("hidden");
    }

    const warnings = state.mode === "draft" ? activeData.warnings || [] : [];
    if (warnings.length > 0) {
      warningsBanner.classList.remove("hidden");
      warningsBanner.innerHTML = `
        <strong>${escapeHtml(t("calendar.warningsTitle", { count: warnings.length }, `Cảnh báo phân tích (${warnings.length}):`))}</strong>
        <ul class="error-list">
          ${warnings.map((w) => `<li>${escapeHtml(w)}</li>`).join("")}
        </ul>
      `;
    } else {
      warningsBanner.classList.add("hidden");
      warningsBanner.innerHTML = "";
    }

    const allChipHtml = `
      <button
        type="button"
        class="week-chip ${state.selectedWeek === null ? "is-active" : ""}"
        data-week="all"
      >${escapeHtml(t("calendar.allWeeks", null, "Tất cả tuần"))}</button>
    `;
    const numberChipsHtml = weeks
      .map(
        (w) => `
          <button
            type="button"
            class="week-chip ${state.selectedWeek === w ? "is-active" : ""}"
            data-week="${w}"
          >${escapeHtml(t("calendar.weekChip", { week: w }, `Tuần ${w}`))}</button>
        `
      )
      .join("");
    weekChipsEl.innerHTML = allChipHtml + numberChipsHtml;

    const currentIdx = state.selectedWeek === null ? -1 : weeks.indexOf(state.selectedWeek);
    btnWeekPrev.disabled = weeks.length === 0 || (state.selectedWeek === null ? false : currentIdx <= 0);
    btnWeekNext.disabled = weeks.length === 0 || (state.selectedWeek !== null && currentIdx >= weeks.length - 1);

    const filteredEntries =
      state.selectedWeek === null
        ? entries
        : entries.filter((e) =>
            (e.specific_weeks || []).map(Number).includes(state.selectedWeek)
          );

    state.renderedEntries = filteredEntries;
    weekSummaryEl.textContent =
      state.selectedWeek === null
        ? t("calendar.summaryAll", { count: filteredEntries.length }, `Hiển thị tất cả ${filteredEntries.length} lớp`)
        : t("calendar.summaryWeek", { week: state.selectedWeek, count: filteredEntries.length }, `Tuần ${state.selectedWeek}: ${filteredEntries.length} lớp`);

    renderCalendarGrid(filteredEntries);
    renderParsedTable(filteredEntries);

    if (activePopoverEntry && !popoverEl.classList.contains("hidden")) {
      showCoursePopover(activePopoverEntry);
    }
  }

  async function loadSavedState({ openPreviewIfPresent = true } = {}) {
    try {
      const data = await apiJson("/admin/demo/state", { method: "GET" });
      state.saved = data;
      updateStatusChrome();

      if (data.semester && !semesterInput.value.trim()) {
        semesterInput.value = data.semester;
      }

      if (openPreviewIfPresent && (data.entries || []).length > 0 && state.mode !== "draft") {
        state.mode = "saved";
        const weeks = data.weeks && data.weeks.length ? data.weeks : collectWeeks(data.entries);
        state.selectedWeek = weeks.length > 0 ? weeks[0] : null;
        renderPreview();
      } else if (state.mode === "saved") {
        if ((data.entries || []).length === 0) {
          state.mode = "none";
        }
        renderPreview();
      }
    } catch (err) {
      showFeedback(err.message, "error");
    }
  }

  function setSelectedFile(file) {
    if (!file) return;
    if (!file.name.toLowerCase().endsWith(".xlsx")) {
      showFeedback(t("msg.selectXlsxError", null, "Vui lòng chọn file định dạng .xlsx."), "error");
      return;
    }
    state.selectedFile = file;
    fileNameLabel.textContent = file.name;
    const sizeKb = Math.max(1, Math.round(file.size / 1024));
    fileHintLabel.textContent = t(
      "msg.fileSelectedHint",
      { sizeKb },
      `Đã chọn (${sizeKb} KB) — nhấn "Xem trước thời khóa biểu" để phân tích.`
    );
  }

  dropzone.addEventListener("click", () => fileInput.click());
  dropzone.addEventListener("keydown", (event) => {
    if (event.key === "Enter" || event.key === " ") {
      event.preventDefault();
      fileInput.click();
    }
  });
  fileInput.addEventListener("change", () => {
    if (fileInput.files && fileInput.files[0]) {
      setSelectedFile(fileInput.files[0]);
    }
  });
  dropzone.addEventListener("dragover", (event) => {
    event.preventDefault();
    dropzone.classList.add("is-dragover");
  });
  dropzone.addEventListener("dragleave", () => {
    dropzone.classList.remove("is-dragover");
  });
  dropzone.addEventListener("drop", (event) => {
    event.preventDefault();
    dropzone.classList.remove("is-dragover");
    const file = event.dataTransfer && event.dataTransfer.files && event.dataTransfer.files[0];
    if (file) {
      setSelectedFile(file);
    }
  });

  previewForm.addEventListener("submit", async (event) => {
    event.preventDefault();
    const file = state.selectedFile || (fileInput.files && fileInput.files[0]);
    if (!file) {
      showFeedback(t("msg.chooseFileBeforePreview", null, "Vui lòng chọn file .xlsx trước khi xem trước."), "error");
      return;
    }

    const formData = new FormData();
    formData.append("file", file);
    formData.append("semester", semesterInput.value.trim());

    btnPreview.disabled = true;
    btnPreview.textContent = t("msg.parsingBtn", null, "Đang phân tích...");
    showFeedback("", "info");

    try {
      const preview = await apiJson("/admin/demo/preview", {
        method: "POST",
        body: formData,
      });
      state.draft = preview;
      state.mode = "draft";
      if (preview.semester && !semesterInput.value.trim()) {
        semesterInput.value = preview.semester;
      }
      const weeks = preview.weeks && preview.weeks.length ? preview.weeks : collectWeeks(preview.entries);
      state.selectedWeek = weeks.length > 0 ? weeks[0] : null;
      renderPreview();
      showFeedback(
        t(
          "msg.previewLoaded",
          { count: preview.entries_count, filename: preview.filename },
          `Đã phân tích ${preview.entries_count} lớp học từ "${preview.filename}". Kiểm tra lịch bên dưới rồi bấm "Xác nhận & Bật đồng bộ".`
        ),
        "info"
      );
    } catch (err) {
      showFeedback(err.message, "error");
    } finally {
      btnPreview.disabled = false;
      btnPreview.textContent = t("schedule.previewBtn", null, "Xem trước thời khóa biểu");
    }
  });

  btnConfirmDemo.addEventListener("click", async () => {
    if (!state.draft) return;
    const semester = semesterInput.value.trim() || state.draft.semester || "";
    const entries = (state.draft.entries || []).map((entry) => ({
      ...entry,
      semester: semester || entry.semester || "",
    }));

    btnConfirmDemo.disabled = true;
    btnConfirmDemo.textContent = t("msg.savingBtn", null, "Đang lưu...");

    try {
      const updated = await apiJson("/admin/demo/confirm", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          semester,
          filename: state.draft.filename || "demo.xlsx",
          show_demo_badge: showBadgeInput ? showBadgeInput.checked : true,
          entries,
        }),
      });
      state.saved = updated;
      state.draft = null;
      state.mode = "saved";
      updateStatusChrome();
      renderPreview();
      showFeedback(
        t(
          "msg.confirmSaved",
          { count: updated.entries_count, semester: updated.semester || "—" },
          `Đã lưu và bật thời khóa biểu (${updated.entries_count} lớp, HK ${updated.semester || "—"}).`
        ),
        "success"
      );
    } catch (err) {
      showFeedback(err.message, "error");
    } finally {
      btnConfirmDemo.disabled = false;
      btnConfirmDemo.textContent = t("schedule.confirmSave", null, "Xác nhận & Bật đồng bộ");
    }
  });

  btnCancelPreview.addEventListener("click", () => {
    state.draft = null;
    if ((state.saved.entries || []).length > 0) {
      state.mode = "saved";
      const weeks =
        state.saved.weeks && state.saved.weeks.length
          ? state.saved.weeks
          : collectWeeks(state.saved.entries);
      state.selectedWeek = weeks.length > 0 ? weeks[0] : null;
    } else {
      state.mode = "none";
    }
    renderPreview();
    showFeedback(t("msg.previewCancelled", null, "Đã hủy bản xem trước."), "info");
  });

  btnViewSaved.addEventListener("click", async () => {
    state.draft = null;
    await loadSavedState({ openPreviewIfPresent: false });
    if ((state.saved.entries || []).length > 0) {
      state.mode = "saved";
      const weeks =
        state.saved.weeks && state.saved.weeks.length
          ? state.saved.weeks
          : collectWeeks(state.saved.entries);
      state.selectedWeek = weeks.length > 0 ? weeks[0] : null;
      renderPreview();
      showFeedback("", "info");
    } else {
      state.mode = "none";
      renderPreview();
      showFeedback(t("msg.noSavedSchedule", null, "Hiện chưa có lịch Excel nào được lưu."), "info");
    }
  });

  toggleInput.addEventListener("change", async () => {
    const desired = toggleInput.checked;
    toggleInput.disabled = true;

    try {
      const updated = await apiJson("/admin/demo/toggle", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ enabled: desired }),
      });
      state.saved = updated;
      updateStatusChrome();
      if (state.mode === "saved") {
        renderPreview();
      }
      showFeedback(
        desired
          ? t("msg.syncEnabled", null, "Đã bật đồng bộ thời khóa biểu cho tài khoản của bạn.")
          : t("msg.syncDisabled", null, "Đã tắt đồng bộ thời khóa biểu (dữ liệu vẫn được giữ lại)."),
        "success"
      );
    } catch (err) {
      toggleInput.checked = !desired;
      updateStatusChrome();
      showFeedback(err.message, "error");
    } finally {
      toggleInput.disabled = false;
    }
  });

  if (showBadgeInput) {
    showBadgeInput.addEventListener("change", async () => {
      const desired = showBadgeInput.checked;
      if (state.mode === "draft") {
        return;
      }
      showBadgeInput.disabled = true;
      try {
        const updated = await apiJson("/admin/demo/badge", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ show_demo_badge: desired }),
        });
        state.saved = updated;
        updateStatusChrome();
        if (state.mode === "saved") {
          renderPreview();
        }
        showFeedback(
          desired
            ? t("msg.badgeOn", null, "Đã bật nhãn [Demo] cho các lớp nhập từ Excel.")
            : t("msg.badgeOff", null, "Đã chuyển các lớp nhập từ Excel thành môn học thường (có nhắc nhở)."),
          "success"
        );
      } catch (err) {
        showBadgeInput.checked = !desired;
        updateStatusChrome();
        showFeedback(err.message, "error");
      } finally {
        showBadgeInput.disabled = false;
      }
    });
  }

  btnDeleteDemo.addEventListener("click", async () => {
    const confirmed = window.confirm(
      t("confirm.deleteDemo", null, "Xác nhận xóa toàn bộ thời khóa biểu Excel đang lưu? Hành động này không thể hoàn tác.")
    );
    if (!confirmed) return;

    btnDeleteDemo.disabled = true;
    try {
      const updated = await apiJson("/admin/demo", { method: "DELETE" });
      state.saved = updated;
      if (state.mode === "saved") {
        state.mode = "none";
      }
      updateStatusChrome();
      renderPreview();
      showFeedback(t("msg.deletedSchedule", null, "Đã xóa thời khóa biểu Excel khỏi tài khoản."), "success");
    } catch (err) {
      updateStatusChrome();
      showFeedback(err.message, "error");
    }
  });

  weekChipsEl.addEventListener("click", (event) => {
    const btn = event.target.closest(".week-chip");
    if (!btn) return;
    const raw = btn.dataset.week;
    state.selectedWeek = raw === "all" ? null : parseInt(raw, 10);
    renderPreview();
  });

  btnWeekPrev.addEventListener("click", () => {
    const activeData = state.mode === "draft" ? state.draft : state.saved;
    const weeks = getActiveWeeks(activeData);
    if (!weeks.length) return;
    if (state.selectedWeek === null) {
      state.selectedWeek = weeks[weeks.length - 1];
    } else {
      const idx = weeks.indexOf(state.selectedWeek);
      if (idx > 0) state.selectedWeek = weeks[idx - 1];
    }
    renderPreview();
  });

  btnWeekNext.addEventListener("click", () => {
    const activeData = state.mode === "draft" ? state.draft : state.saved;
    const weeks = getActiveWeeks(activeData);
    if (!weeks.length) return;
    if (state.selectedWeek === null) {
      state.selectedWeek = weeks[0];
    } else {
      const idx = weeks.indexOf(state.selectedWeek);
      if (idx >= 0 && idx < weeks.length - 1) state.selectedWeek = weeks[idx + 1];
    }
    renderPreview();
  });

  calendarGridEl.addEventListener("click", (event) => {
    const block = event.target.closest(".course-block");
    if (!block) return;
    const idx = parseInt(block.dataset.entryIndex, 10);
    const entry = state.renderedEntries[idx];
    if (entry) {
      showCoursePopover(entry);
    }
  });

  popoverCloseBtn.addEventListener("click", hidePopover);
  document.addEventListener("keydown", (event) => {
    if (event.key === "Escape") {
      hidePopover();
    }
  });

  window.addEventListener("bkcal:langchange", () => {
    updateStatusChrome();
    if (state.mode !== "none") {
      renderPreview();
    }
    if (state.selectedFile) {
      const sizeKb = Math.max(1, Math.round(state.selectedFile.size / 1024));
      fileHintLabel.textContent = t(
        "msg.fileSelectedHint",
        { sizeKb },
        `Đã chọn (${sizeKb} KB) — nhấn "Xem trước thời khóa biểu" để phân tích.`
      );
    }
  });

  // Initial Hydration
  loadSavedState({ openPreviewIfPresent: true });
})();
