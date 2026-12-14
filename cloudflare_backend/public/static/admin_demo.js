(function () {
  "use strict";

  const HOUR_START = 6;
  const HOUR_END = 21;
  const HOUR_HEIGHT = 52;
  const DAY_LABELS = {
    1: "T2",
    2: "T3",
    3: "T4",
    4: "T5",
    5: "T6",
    6: "T7",
    7: "CN",
  };
  const DAY_FULL_LABELS = {
    1: "Thứ 2",
    2: "Thứ 3",
    3: "Thứ 4",
    4: "Thứ 5",
    5: "Thứ 6",
    6: "Thứ 7",
    7: "Chủ nhật",
  };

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

  async function workbookFileToRows(file) {
    if (!window.XLSX || typeof window.XLSX.read !== "function") {
      throw new Error("Thư viện đọc Excel (SheetJS) chưa tải xong. Vui lòng thử lại.");
    }
    const buf = await file.arrayBuffer();
    const workbook = window.XLSX.read(buf, { type: "array", cellDates: true });
    const firstSheetName = workbook.SheetNames && workbook.SheetNames[0];
    if (!firstSheetName) {
      throw new Error("File Excel không có sheet nào.");
    }
    const sheet = workbook.Sheets[firstSheetName];
    const rawRows = window.XLSX.utils.sheet_to_json(sheet, {
      header: 1,
      raw: true,
      defval: "",
    });
    return rawRows.map((row) =>
      (Array.isArray(row) ? row : []).map((cell) => {
        if (cell instanceof Date && !Number.isNaN(cell.getTime())) {
          const year = cell.getFullYear();
          if (year < 1990) {
            const hh = String(cell.getHours()).padStart(2, "0");
            const mm = String(cell.getMinutes()).padStart(2, "0");
            return `${hh}:${mm}`;
          }
          const yyyy = String(year).padStart(4, "0");
          const mo = String(cell.getMonth() + 1).padStart(2, "0");
          const dd = String(cell.getDate()).padStart(2, "0");
          return { __excelDate: `${yyyy}-${mo}-${dd}` };
        }
        return cell;
      })
    );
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
          : `Yêu cầu thất bại (HTTP ${response.status})`;
      const err = new Error(detail);
      err.status = response.status;
      throw err;
    }
    return payload;
  }

  // Legacy Bulk Import Form (.xlsx client-side SheetJS interception; .csv uses standard multipart form)
  const legacyForm = document.querySelector('form[action="/admin/import"]');
  if (legacyForm) {
    legacyForm.addEventListener("submit", async (event) => {
      const fileEl = legacyForm.querySelector('input[type="file"][name="file"]');
      const file = fileEl && fileEl.files && fileEl.files[0];
      if (!file || !file.name.toLowerCase().endsWith(".xlsx")) {
        return;
      }
      event.preventDefault();
      const submitBtn = legacyForm.querySelector('button[type="submit"]');
      const prevText = submitBtn ? submitBtn.textContent : "";
      if (submitBtn) {
        submitBtn.disabled = true;
        submitBtn.textContent = "Đang nhập...";
      }
      try {
        const rows = await workbookFileToRows(file);
        const resp = await fetch("/admin/import", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ filename: file.name, rows }),
        });
        const html = await resp.text();
        document.open();
        document.write(html);
        document.close();
      } catch (err) {
        window.alert(err && err.message ? err.message : "Nhập file .xlsx thất bại.");
        if (submitBtn) {
          submitBtn.disabled = false;
          submitBtn.textContent = prevText;
        }
      }
    });
  }

  // DOM References
  const manager = document.getElementById("demo-manager");
  if (!manager) return;

  const kpiBadge = document.getElementById("kpi-demo-badge");
  const kpiCount = document.getElementById("kpi-demo-count");
  const kpiMeta = document.getElementById("kpi-demo-meta");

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

  const searchInput = document.getElementById("user-search-input");

  // Application State
  const state = {
    saved: {
      demo_enabled: manager.dataset.demoEnabled === "true",
      show_demo_badge: manager.dataset.demoShowBadge !== "false",
      semester: manager.dataset.demoSemester || null,
      filename: manager.dataset.demoFilename || null,
      entries_count: 0,
      weeks: [],
      entries: [],
    },
    draft: null, // { filename, semester, entries_count, raw_row_count, weeks, warnings, entries }
    mode: "none", // "none" | "saved" | "draft"
    selectedWeek: null, // number | null ("all")
    selectedFile: null,
    renderedEntries: [],
  };

  function showFeedback(message, type) {
    if (!message) {
      feedbackEl.className = "alert hidden";
      feedbackEl.textContent = "";
      return;
    }
    const kind = type === "error" ? "alert-error" : type === "info" ? "alert-info" : "alert-success";
    feedbackEl.className = `alert ${kind}`;
    feedbackEl.textContent = message;
  }

  function hidePopover() {
    popoverEl.classList.add("hidden");
  }

  function showCoursePopover(entry) {
    const weekday = DAY_FULL_LABELS[entry.iso_weekday] || `Thứ ${entry.iso_weekday}`;
    const timeStr = `${entry.start_time || "?"} – ${entry.end_time || "?"}`;
    const periodStr = entry.period_range ? `Tiết ${entry.period_range}` : "—";
    const weeksList = Array.isArray(entry.specific_weeks) && entry.specific_weeks.length
      ? entry.specific_weeks.join(", ")
      : "—";
    const color = sanitizeHexColor(entry.color_hex);

    popoverEl.style.borderLeft = `5px solid ${color}`;
    popoverTitleEl.textContent = entry.subject_name || entry.course_code || "Chi tiết môn học";
    popoverBodyEl.innerHTML = `
      <div class="popover-row"><strong>Mã MH:</strong><span>${escapeHtml(entry.course_code || "—")}${entry.group_section ? ` · Nhóm ${escapeHtml(entry.group_section)}` : ""}</span></div>
      <div class="popover-row"><strong>Thời gian:</strong><span>${escapeHtml(weekday)}, ${escapeHtml(timeStr)} (${escapeHtml(periodStr)})</span></div>
      <div class="popover-row"><strong>Phòng:</strong><span>${escapeHtml(entry.room || "—")}</span></div>
      <div class="popover-row"><strong>Học kỳ:</strong><span>${escapeHtml(entry.semester || "—")}</span></div>
      <div class="popover-row"><strong>Tuần học:</strong><span>${escapeHtml(weeksList)}</span></div>
    `;
    popoverEl.classList.remove("hidden");
  }

  function updateStatusChrome() {
    const saved = state.saved;
    const enabled = Boolean(saved.demo_enabled);
    const showBadge = saved.show_demo_badge !== false;
    const hasSaved = (saved.entries_count || 0) > 0 || Boolean(saved.filename);

    toggleInput.checked = enabled;
    toggleLabel.textContent = enabled ? "Đang Bật Đồng Bộ" : "Đang Tắt Đồng Bộ";
    if (showBadgeInput) {
      showBadgeInput.checked = showBadge;
    }

    if (kpiBadge) {
      kpiBadge.className = `badge ${enabled ? "badge-emerald" : "badge-off"}`;
      kpiBadge.textContent = enabled ? "Active" : "Off";
    }
    if (kpiCount) {
      kpiCount.innerHTML = `${escapeHtml(saved.entries_count || 0)} <span class="kpi-unit">lớp</span>`;
    }
    if (kpiMeta) {
      if (saved.filename) {
        kpiMeta.textContent = saved.semester
          ? `${saved.filename} · HK ${saved.semester}`
          : saved.filename;
      } else {
        kpiMeta.textContent = "Chưa có thời khóa biểu Excel";
      }
    }

    if (saved.filename) {
      const semPrefix = saved.semester ? `HK ${saved.semester} · ` : "";
      activePill.textContent = `${semPrefix}${saved.filename} (${saved.entries_count || 0} lớp)`;
    } else {
      activePill.textContent = "Chưa lưu lịch Excel";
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

    // Group overlapping events into connected clusters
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

    let headerHtml = `<div class="calendar-gutter-head">Giờ / Tiết</div>`;
    for (const d of days) {
      headerHtml += `<div class="calendar-day-head">${escapeHtml(DAY_LABELS[d])}</div>`;
    }

    let gutterTicksHtml = "";
    for (let hour = HOUR_START; hour <= HOUR_END; hour++) {
      const top = (hour - HOUR_START) * HOUR_HEIGHT;
      const period = hour - 5;
      const hourLabel = `${String(hour).padStart(2, "0")}:00`;
      const periodHtml =
        hour < HOUR_END
          ? `<span class="time-tick-period">(${period})</span>`
          : "";
      const style = hour === HOUR_END ? `top: ${top - 14}px;` : `top: ${top}px;`;
      gutterTicksHtml += `
        <div class="time-tick" style="${style}">
          <span class="time-tick-hour">${hourLabel}</span>
          ${periodHtml}
        </div>
      `;
    }

    let dayColsHtml = "";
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
        const bgTint = hexToRgba(color, 0.13);
        const title = entry.subject_name || entry.course_code || "Môn học";
        const codeGroup = [entry.course_code, entry.group_section]
          .filter(Boolean)
          .join(" · ");
        const timeText = `${entry.start_time || ""} – ${entry.end_time || ""}`;
        const weeksCompact = formatWeeksCompact(entry.specific_weeks);
        const tooltipText = `${title} | ${codeGroup} | Phòng: ${entry.room || "—"} | ${timeText} | Tuần: ${weeksCompact}`;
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
          <td colspan="8" class="muted">Không có lịch học trong tuần đang chọn.</td>
        </tr>
      `;
      parsedCountEl.textContent = "0 dòng";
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
        const dayLabel = DAY_LABELS[entry.iso_weekday] || String(entry.iso_weekday || "—");
        const timeStr = `${entry.start_time || ""} – ${entry.end_time || ""}`;
        const weeksStr = formatWeeksCompact(entry.specific_weeks);
        const color = sanitizeHexColor(entry.color_hex);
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
            <td>${escapeHtml(entry.group_section || "—")}</td>
            <td>${escapeHtml(entry.room || "—")}</td>
            <td class="cell-mono">${escapeHtml(weeksStr)}</td>
          </tr>
        `;
      })
      .join("");

    parsedCountEl.textContent = `${sorted.length} dòng`;
  }

  function renderPreview() {
    hidePopover();

    const activeData =
      state.mode === "draft"
        ? state.draft
        : state.mode === "saved"
        ? state.saved
        : null;

    if (!activeData || !(activeData.entries || []).length) {
      previewArea.classList.add("hidden");
      return;
    }

    previewArea.classList.remove("hidden");

    const entries = activeData.entries || [];
    const weeks = getActiveWeeks(activeData);

    if (
      state.selectedWeek !== null &&
      !weeks.includes(state.selectedWeek)
    ) {
      state.selectedWeek = weeks.length > 0 ? weeks[0] : null;
    }

    // Mode Banner
    if (state.mode === "draft") {
      modeBanner.className = "mode-banner mode-banner-draft";
      modeBanner.innerHTML = `
        <span>Chế độ: <strong>Bản xem trước (chưa áp dụng)</strong> · ${escapeHtml(activeData.filename || "")}</span>
        <span>Học kỳ: <strong>${escapeHtml(semesterInput.value.trim() || activeData.semester || "—")}</strong> · ${entries.length} lớp</span>
      `;
      draftActionsEl.classList.remove("hidden");
    } else {
      const enabled = Boolean(state.saved.demo_enabled);
      modeBanner.className = enabled
        ? "mode-banner mode-banner-saved-active"
        : "mode-banner mode-banner-saved-off";
      modeBanner.innerHTML = `
        <span>Chế độ: <strong>Thời khóa biểu đang lưu</strong> (${enabled ? "Đang bật đồng bộ" : "Đang tắt đồng bộ"})</span>
        <span>${escapeHtml(activeData.filename || "—")} · HK ${escapeHtml(activeData.semester || "—")} · ${entries.length} lớp</span>
      `;
      draftActionsEl.classList.add("hidden");
    }

    // Warnings Banner
    const warnings = state.mode === "draft" ? activeData.warnings || [] : [];
    if (warnings.length > 0) {
      warningsBanner.classList.remove("hidden");
      warningsBanner.innerHTML = `
        <strong>Cảnh báo phân tích (${warnings.length}):</strong>
        <ul class="error-list">
          ${warnings.map((w) => `<li>${escapeHtml(w)}</li>`).join("")}
        </ul>
      `;
    } else {
      warningsBanner.classList.add("hidden");
      warningsBanner.innerHTML = "";
    }

    // Week Chips
    const allChipHtml = `
      <button
        type="button"
        class="week-chip ${state.selectedWeek === null ? "is-active" : ""}"
        data-week="all"
      >Tất cả tuần</button>
    `;
    const numberChipsHtml = weeks
      .map(
        (w) => `
          <button
            type="button"
            class="week-chip ${state.selectedWeek === w ? "is-active" : ""}"
            data-week="${w}"
          >Tuần ${w}</button>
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
        ? `Hiển thị tất cả ${filteredEntries.length} lớp`
        : `Tuần ${state.selectedWeek}: ${filteredEntries.length} lớp`;

    renderCalendarGrid(filteredEntries);
    renderParsedTable(filteredEntries);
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
      showFeedback("Vui lòng chọn file định dạng .xlsx.", "error");
      return;
    }
    state.selectedFile = file;
    fileNameLabel.textContent = file.name;
    const sizeKb = Math.max(1, Math.round(file.size / 1024));
    fileHintLabel.textContent = `Đã chọn (${sizeKb} KB) — nhấn "Xem trước thời khóa biểu" để phân tích.`;
  }

  // File Dropzone Events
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

  // Preview Upload Submit (Client-side SheetJS -> JSON POST /admin/demo/preview)
  previewForm.addEventListener("submit", async (event) => {
    event.preventDefault();
    const file = state.selectedFile || (fileInput.files && fileInput.files[0]);
    if (!file) {
      showFeedback("Vui lòng chọn file .xlsx trước khi xem trước.", "error");
      return;
    }
    if (!file.name.toLowerCase().endsWith(".xlsx")) {
      showFeedback("Vui lòng chọn file định dạng .xlsx.", "error");
      return;
    }

    btnPreview.disabled = true;
    const prevLabel = btnPreview.textContent;
    btnPreview.textContent = "Đang phân tích...";
    showFeedback("", "info");

    try {
      const rows = await workbookFileToRows(file);
      const preview = await apiJson("/admin/demo/preview", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          filename: file.name,
          semester: semesterInput.value.trim(),
          rows,
        }),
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
        `Đã phân tích ${preview.entries_count} lớp học từ "${preview.filename}". Kiểm tra lịch bên dưới rồi bấm "Xác nhận & Lưu TKB".`,
        "info"
      );
    } catch (err) {
      showFeedback(err.message, "error");
    } finally {
      btnPreview.disabled = false;
      btnPreview.textContent = prevLabel;
    }
  });

  // Confirm Draft Demo
  btnConfirmDemo.addEventListener("click", async () => {
    if (!state.draft) return;
    const semester = semesterInput.value.trim() || state.draft.semester || "";
    const entries = (state.draft.entries || []).map((entry) => ({
      ...entry,
      semester: semester || entry.semester || "",
    }));

    btnConfirmDemo.disabled = true;
    const prevText = btnConfirmDemo.textContent;
    btnConfirmDemo.textContent = "Đang lưu...";

    try {
      const showDemoBadge = showBadgeInput ? showBadgeInput.checked : true;
      const updated = await apiJson("/admin/demo/confirm", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          semester,
          filename: state.draft.filename || "demo.xlsx",
          show_demo_badge: showDemoBadge,
          entries,
        }),
      });
      state.saved = updated;
      state.draft = null;
      state.mode = "saved";
      updateStatusChrome();
      renderPreview();
      showFeedback(
        `Đã lưu và bật đồng bộ thời khóa biểu (${updated.entries_count} lớp, HK ${updated.semester || "—"}).`,
        "success"
      );
    } catch (err) {
      showFeedback(err.message, "error");
    } finally {
      btnConfirmDemo.disabled = false;
      btnConfirmDemo.textContent = prevText;
    }
  });

  // Cancel Draft Preview
  btnCancelPreview.addEventListener("click", () => {
    state.draft = null;
    if ((state.saved.entries || []).length > 0) {
      state.mode = "saved";
      const weeks = state.saved.weeks && state.saved.weeks.length
        ? state.saved.weeks
        : collectWeeks(state.saved.entries);
      state.selectedWeek = weeks.length > 0 ? weeks[0] : null;
    } else {
      state.mode = "none";
    }
    renderPreview();
    showFeedback("Đã hủy bản xem trước.", "info");
  });

  // View Saved Demo Button
  btnViewSaved.addEventListener("click", async () => {
    state.draft = null;
    await loadSavedState({ openPreviewIfPresent: false });
    if ((state.saved.entries || []).length > 0) {
      state.mode = "saved";
      const weeks = state.saved.weeks && state.saved.weeks.length
        ? state.saved.weeks
        : collectWeeks(state.saved.entries);
      state.selectedWeek = weeks.length > 0 ? weeks[0] : null;
      renderPreview();
      showFeedback("", "info");
    } else {
      state.mode = "none";
      renderPreview();
      showFeedback("Hiện chưa có lịch Demo nào được lưu.", "info");
    }
  });

  // Toggle ON/OFF (reverts on failure)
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
          ? "Đã bật đồng bộ thời khóa biểu Excel cho tài khoản của bạn."
          : "Đã tắt đồng bộ thời khóa biểu Excel (dữ liệu vẫn được giữ lại).",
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

  // Toggle Show [Demo] Badge
  if (showBadgeInput) {
    showBadgeInput.addEventListener("change", async () => {
      const desiredBadge = showBadgeInput.checked;
      const hasSaved =
        (state.saved.entries_count || 0) > 0 || Boolean(state.saved.filename);
      if (!hasSaved) {
        state.saved.show_demo_badge = desiredBadge;
        return;
      }

      showBadgeInput.disabled = true;
      try {
        const updated = await apiJson("/admin/demo/badge", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ show_demo_badge: desiredBadge }),
        });
        state.saved = updated;
        updateStatusChrome();
        if (state.mode === "saved") {
          renderPreview();
        }
        showFeedback(
          desiredBadge
            ? "Đã bật nhãn [Demo] cho thời khóa biểu Excel."
            : "Đã tắt nhãn [Demo] — lịch được lưu như lịch chính thức có nhắc nhở.",
          "success"
        );
      } catch (err) {
        showBadgeInput.checked = !desiredBadge;
        updateStatusChrome();
        showFeedback(err.message, "error");
      } finally {
        showBadgeInput.disabled = false;
      }
    });
  }

  // Delete Demo
  btnDeleteDemo.addEventListener("click", async () => {
    const confirmed = window.confirm(
      "Xác nhận xóa toàn bộ thời khóa biểu Demo đang lưu? Hành động này không thể hoàn tác."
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
      showFeedback("Đã xóa thời khóa biểu Demo khỏi hệ thống.", "success");
    } catch (err) {
      updateStatusChrome();
      showFeedback(err.message, "error");
    }
  });

  // Week Switcher Events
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

  // Course Block Popover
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

  // Client-side User Table Search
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

  // Contributor Management (Admin-only)
  const contributorForm = document.getElementById("create-contributor-form");
  const contributorFeedback = document.getElementById("contributor-feedback");
  const registeredUsersTable = document.getElementById("registered-users-table");

  function showContributorFeedback(message, isError) {
    if (!contributorFeedback) return;
    if (!message) {
      contributorFeedback.className = "alert hidden";
      contributorFeedback.textContent = "";
      return;
    }
    contributorFeedback.className = `alert ${isError ? "alert-error" : "alert-success"}`;
    contributorFeedback.textContent = message;
  }

  if (contributorForm) {
    contributorForm.addEventListener("submit", async (event) => {
      event.preventDefault();
      const emailEl = document.getElementById("contrib-email");
      const nameEl = document.getElementById("contrib-full-name");
      const pwEl = document.getElementById("contrib-password");
      const submitBtn = document.getElementById("btn-create-contributor");
      if (!emailEl || !nameEl || !pwEl) return;

      const prevText = submitBtn ? submitBtn.textContent : "";
      if (submitBtn) {
        submitBtn.disabled = true;
        submitBtn.textContent = "Đang tạo...";
      }
      showContributorFeedback("", false);

      try {
        const res = await apiJson("/admin/contributors", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            email: emailEl.value.trim(),
            full_name: nameEl.value.trim(),
            password: pwEl.value,
          }),
        });
        const u = res.user;
        if (registeredUsersTable && u) {
          const tbody = registeredUsersTable.querySelector("tbody");
          if (tbody) {
            const emptyRow = tbody.querySelector(".empty-state-row");
            if (emptyRow) emptyRow.remove();
            const tr = document.createElement("tr");
            tr.dataset.search = `${u.username} ${u.full_name} ${u.email} ${u.role} ${u.auth_provider}`;
            tr.innerHTML = `
              <td class="cell-strong">${escapeHtml(u.username)}</td>
              <td>${escapeHtml(u.full_name || "—")}</td>
              <td>${escapeHtml(u.email)}</td>
              <td><span class="badge">${escapeHtml(u.auth_provider || "sso")}</span></td>
              <td><span class="badge badge-emerald">${escapeHtml(u.role)}</span></td>
              <td><span class="muted">Not linked</span></td>
              <td><span class="badge">0</span></td>
              <td><button type="button" class="btn btn-secondary btn-sm btn-toggle-role" data-user-id="${escapeHtml(u.id)}" data-next-role="student">Hạ về Student</button></td>
            `;
            tbody.appendChild(tr);
          }
        }
        contributorForm.reset();
        showContributorFeedback(
          `Đã tạo tài khoản Contributor "${u ? u.email : ""}" thành công.`,
          false
        );
      } catch (err) {
        showContributorFeedback(err.message, true);
      } finally {
        if (submitBtn) {
          submitBtn.disabled = false;
          submitBtn.textContent = prevText;
        }
      }
    });
  }

  if (registeredUsersTable) {
    registeredUsersTable.addEventListener("click", async (event) => {
      const btn = event.target.closest(".btn-toggle-role");
      if (!btn) return;
      const userId = btn.dataset.userId;
      const nextRole = btn.dataset.nextRole;
      if (!userId || !nextRole) return;

      let password = "";
      if (nextRole === "contributor") {
        const prompted = window.prompt(
          "Nhập mật khẩu SSO cho Contributor (bỏ trống nếu giữ mật khẩu hiện tại):",
          ""
        );
        if (prompted === null) return;
        password = prompted;
      } else {
        const confirmed = window.confirm(
          "Xác nhận hạ tài khoản này về Student?"
        );
        if (!confirmed) return;
      }

      btn.disabled = true;
      try {
        const res = await apiJson(`/admin/users/${encodeURIComponent(userId)}/role`, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(
            password ? { role: nextRole, password } : { role: nextRole }
          ),
        });
        const updatedRole = res.user ? res.user.role : nextRole;
        const row = btn.closest("tr");
        if (row) {
          const roleCell = row.children[4];
          if (roleCell) {
            const cls = updatedRole === "contributor" ? "badge-emerald" : "";
            roleCell.innerHTML = `<span class="badge ${cls}">${escapeHtml(updatedRole)}</span>`;
          }
          if (updatedRole === "contributor") {
            btn.dataset.nextRole = "student";
            btn.textContent = "Hạ về Student";
          } else {
            btn.dataset.nextRole = "contributor";
            btn.textContent = "Cấp Contributor";
          }
        }
        showContributorFeedback(
          `Đã cập nhật quyền thành "${updatedRole}".`,
          false
        );
      } catch (err) {
        showContributorFeedback(err.message, true);
      } finally {
        btn.disabled = false;
      }
    });
  }

  // Initial Hydration
  loadSavedState({ openPreviewIfPresent: true });
})();
