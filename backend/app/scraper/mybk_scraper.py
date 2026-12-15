from __future__ import annotations

import re
import time

from bs4 import BeautifulSoup
from playwright.sync_api import TimeoutError as PlaywrightTimeoutError, sync_playwright

from app.scraper.mybk_api_client import (
    URL_EXAM_TPL,
    URL_SCHEDULE_TPL,
    URL_SEMESTER_SHORT,
    URL_STUDENT_INFO,
    MyBkAuthError,
    MyBkFallbackNeeded,
    fetch_mybk_json_api,
)
from app.scraper.parser import resolve_semester_from_short_list, unwrap_mybk_json_data

URL_LOGIN = "https://sso.hcmut.edu.vn/cas/login?service=https%3A%2F%2Fmybk.hcmut.edu.vn%2Fapp%2Flogin%2Fcas"
URL_TARGET = "https://mybk.hcmut.edu.vn/app/he-thong-quan-ly/sinh-vien/tkb"
URL_EXAM_TARGET = "https://mybk.hcmut.edu.vn/app/he-thong-quan-ly/sinh-vien/lich-thi"

SELECTOR_USER_INPUT = "#username"
SELECTOR_PASS_INPUT = "#password"
SELECTOR_SUBMIT_BTN = "input.btn-submit"

TABLE_ID = "tblStudentSchedule"
NEXT_BTN_ID = "#tblStudentSchedule_next"


def extract_raw_table_html(page_content: str, table_id: str | None = TABLE_ID) -> str:
    """Extract the exact <table>...</table> HTML block matching table_id or first DataTable."""
    soup = BeautifulSoup(page_content, "html.parser")
    if table_id:
        table = soup.find("table", id=table_id)
        if table:
            return str(table)
    table = soup.find("table", class_=re.compile(r"\bdataTable\b"))
    if table:
        return str(table)
    table = soup.find("table")
    return str(table) if table else ""


def parse_table_to_clean_data(all_tables_html: list[str]) -> list[list]:
    """Parse scraped MyBK table HTML pages into clean row lists."""
    structured_rows: list[list] = []

    for table_html in all_tables_html:
        if not table_html:
            continue

        soup = BeautifulSoup(table_html, "html.parser")
        table = soup.find("table")
        if not table:
            continue

        tbody = table.find("tbody")
        rows_container = tbody.find_all("tr") if tbody else table.find_all("tr")

        for tr in rows_container:
            if tr.find_parent("thead"):
                continue

            cols = tr.find_all(["td", "th"])
            if not cols:
                continue

            row_data: list = [col.get_text(strip=True) for col in cols]
            if any(row_data):
                if len(row_data) > 4:
                    for index in (3, 4):
                        if row_data[index].isdigit():
                            row_data[index] = int(row_data[index])
                structured_rows.append(row_data)

    return structured_rows


def normalize_semester_label(label: str) -> str:
    """Extract 5-digit semester code from Select2 option text if present."""
    cleaned = label.strip()
    match = re.match(r"^(\d{5})\s*-", cleaned)
    if match:
        return match.group(1)
    if cleaned.casefold() in {"tất cả học kì", "tất cả học kỳ"}:
        return "Tất cả học kì"
    return ""


def _find_next_button(page, active_table_id: str | None):
    """Locate the DataTables Next button element (<li> or <a>)."""
    candidates = []
    if active_table_id:
        candidates.append(f"#{active_table_id}_next")
    candidates.extend([
        NEXT_BTN_ID,
        ".dataTables_paginate li.next",
        ".dataTables_paginate a.paginate_button.next",
    ])
    for selector in candidates:
        el = page.query_selector(selector)
        if el:
            return el
    return None


def scrape_schedule_pages(page, preferred_table_id: str | None = TABLE_ID) -> list[str]:
    """Iterate DataTables pagination and collect all table HTML pages."""
    all_tables_html: list[str] = []
    table_selector = f"#{preferred_table_id}" if preferred_table_id else "table.dataTable, table"

    while True:
        try:
            page.wait_for_selector(table_selector, timeout=10000)
        except PlaywrightTimeoutError:
            break

        active_table_id = preferred_table_id
        if not active_table_id:
            table_el = page.query_selector("table.dataTable") or page.query_selector("table")
            if table_el:
                active_table_id = table_el.get_attribute("id") or None

        page_html = page.content()
        table_html = extract_raw_table_html(page_html, active_table_id)
        if table_html:
            all_tables_html.append(table_html)

        next_el = _find_next_button(page, active_table_id)
        if not next_el:
            break

        classes_str = next_el.get_attribute("class") or ""
        if "disabled" in classes_str.split():
            break

        next_anchor = next_el.query_selector("a") or next_el
        next_anchor.click()
        time.sleep(1)
        page.wait_for_load_state("networkidle")

    return all_tables_html


def _select_semester_on_page(page, semester: str | None) -> str | None:
    """Open the Select2 semester dropdown on the current page and pick the target semester."""
    page.wait_for_selector(".select2-selection", timeout=15000)
    page.click(".select2-selection")
    page.wait_for_selector("ul.select2-results__options", timeout=10000)

    options = [
        opt.strip()
        for opt in page.locator("li.select2-results__option").all_inner_texts()
        if opt.strip()
    ]
    if not options:
        return None

    requested = semester.strip() if semester else ""
    matching_index: int | None = None
    if requested:
        matching_index = next(
            (
                idx
                for idx, label in enumerate(options)
                if normalize_semester_label(label) == requested or requested in label
            ),
            None,
        )
    else:
        matching_index = next(
            (
                idx
                for idx, label in enumerate(options)
                if "hiện hành" in label.casefold()
            ),
            None,
        )
        if matching_index is None:
            matching_index = next(
                (
                    idx
                    for idx, label in enumerate(options)
                    if re.match(r"^\d{5}\s*-", label)
                ),
                None,
            )

    if matching_index is None:
        # Close dropdown cleanly if no match
        page.keyboard.press("Escape")
        return None

    selected_label = options[matching_index]
    resolved_semester = (
        normalize_semester_label(selected_label) or requested or selected_label
    )
    page.locator("li.select2-results__option").nth(matching_index).click()
    page.wait_for_load_state("networkidle")
    return resolved_semester


def _try_playwright_json_api(
    page, jwt: str, semester: str | None
) -> tuple[str, list[dict], list[dict]] | None:
    """Invoke MyBK JSON endpoints from inside an authenticated Playwright page."""
    try:
        info_payload = page.evaluate(
            """async (args) => {
                const res = await fetch(args.url, {
                    headers: {
                        'Accept': 'application/json',
                        'Accept-Language': 'vi',
                        'Authorization': args.jwt,
                        'Content-Type': 'application/json'
                    }
                });
                if (!res.ok) return null;
                return await res.json();
            }""",
            {"url": URL_STUDENT_INFO, "jwt": jwt},
        )
        info_data = unwrap_mybk_json_data(info_payload)
        if not isinstance(info_data, dict) or not info_data.get("id"):
            return None
        student_id = info_data["id"]
        masv = str(info_data.get("code") or "").strip()

        sem_payload = page.evaluate(
            """async (args) => {
                const res = await fetch(args.url, {
                    headers: {
                        'Accept': 'application/json',
                        'Accept-Language': 'vi',
                        'Authorization': args.jwt,
                        'Content-Type': 'application/json'
                    }
                });
                if (!res.ok) return null;
                return await res.json();
            }""",
            {"url": URL_SEMESTER_SHORT, "jwt": jwt},
        )
        resolved_semester = resolve_semester_from_short_list(sem_payload, semester)
        if not resolved_semester:
            return None

        sched_url = URL_SCHEDULE_TPL.format(
            student_id=student_id, semester=resolved_semester
        )
        sched_payload = page.evaluate(
            """async (args) => {
                const res = await fetch(args.url, {
                    headers: {
                        'Accept': 'application/json',
                        'Accept-Language': 'vi',
                        'Authorization': args.jwt,
                        'Content-Type': 'application/json'
                    }
                });
                if (!res.ok) return null;
                return await res.json();
            }""",
            {"url": sched_url, "jwt": jwt},
        )
        sched_data = unwrap_mybk_json_data(sched_payload)
        if not isinstance(sched_data, list):
            return None
        class_items = [item for item in sched_data if isinstance(item, dict)]

        exam_items: list[dict] = []
        if masv and len(resolved_semester) >= 5 and resolved_semester[:4].isdigit():
            exam_url = URL_EXAM_TPL.format(
                masv=masv,
                namhoc=resolved_semester[:4],
                hocky=resolved_semester[4:],
            )
            exam_payload = page.evaluate(
                """async (args) => {
                    const res = await fetch(args.url, {
                        headers: {
                            'Accept': 'application/json',
                            'Accept-Language': 'vi',
                            'Authorization': args.jwt,
                            'Content-Type': 'application/json'
                        }
                    });
                    if (!res.ok) return null;
                    return await res.json();
                }""",
                {"url": exam_url, "jwt": jwt},
            )
            exam_data = unwrap_mybk_json_data(exam_payload)
            if isinstance(exam_data, list):
                exam_items = [item for item in exam_data if isinstance(item, dict)]

        return resolved_semester, class_items, exam_items
    except Exception:
        return None


def fetch_mybk_schedules_and_exams(
    username: str,
    password: str,
    semester: str | None = None,
) -> tuple[str, list, list]:
    """Fetch MyBK classes + exams via fast HTTP JSON API, falling back to Playwright."""
    if not username or not password:
        raise ValueError("HCMUT username and password are required.")

    try:
        return fetch_mybk_json_api(username, password, semester)
    except MyBkAuthError as exc:
        raise RuntimeError(str(exc)) from exc
    except MyBkFallbackNeeded:
        pass

    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(headless=True)
        page = browser.new_page()
        captured_jwt: dict[str, str | None] = {"token": None}

        def _capture_auth(request) -> None:
            auth = request.headers.get("authorization") or ""
            if auth.startswith("eyJ") and auth.count(".") >= 2:
                captured_jwt["token"] = auth.strip()

        page.on("request", _capture_auth)
        try:
            page.goto(URL_LOGIN, wait_until="networkidle")
            page.wait_for_selector(SELECTOR_USER_INPUT, timeout=15000)
            page.fill(SELECTOR_USER_INPUT, username)
            page.fill(SELECTOR_PASS_INPUT, password)
            page.click(SELECTOR_SUBMIT_BTN)
            page.wait_for_load_state("networkidle")

            if "sso.hcmut.edu.vn/cas/login" in page.url:
                raise RuntimeError("HCMUT CAS login failed. Check username or password.")

            # 1. Navigate to TKB to trigger/capture MyBK JWT or DOM table
            page.goto(URL_TARGET, wait_until="networkidle")
            jwt = captured_jwt["token"]
            if not jwt:
                jwt = page.evaluate(
                    """() => {
                        const jwtRe = /eyJ[A-Za-z0-9_-]{10,}\\.[A-Za-z0-9_-]{10,}\\.[A-Za-z0-9_-]{10,}/;
                        for (const store of [window.localStorage, window.sessionStorage]) {
                            if (!store) continue;
                            for (let i = 0; i < store.length; i++) {
                                const val = store.getItem(store.key(i)) || '';
                                const m = val.match(jwtRe);
                                if (m) return m[0];
                            }
                        }
                        const hid = document.querySelector('#hid_Token, input[name="hid_Token"]');
                        if (hid && hid.value && jwtRe.test(hid.value)) {
                            return hid.value.match(jwtRe)[0];
                        }
                        const htmlMatch = (document.documentElement.innerHTML || '').match(jwtRe);
                        return htmlMatch ? htmlMatch[0] : null;
                    }"""
                )

            if jwt:
                json_result = _try_playwright_json_api(page, jwt, semester)
                if json_result is not None:
                    return json_result

            resolved_semester = _select_semester_on_page(page, semester)
            if resolved_semester is None:
                raise RuntimeError(
                    f"Requested semester '{semester or 'current'}' not found in MyBK options."
                )

            all_class_tables = scrape_schedule_pages(page, preferred_table_id=TABLE_ID)
            if not all_class_tables:
                raise RuntimeError("No schedule table data found on MyBK.")
            class_rows = parse_table_to_clean_data(all_class_tables)

            # 2. Reuse authenticated session to scrape exam schedule (lich-thi)
            exam_rows: list[list] = []
            try:
                page.goto(URL_EXAM_TARGET, wait_until="networkidle")
                try:
                    _select_semester_on_page(page, resolved_semester)
                except PlaywrightTimeoutError:
                    # Some pages pre-load the active semester without Select2
                    pass
                all_exam_tables = scrape_schedule_pages(page, preferred_table_id=None)
                if all_exam_tables:
                    exam_rows = parse_table_to_clean_data(all_exam_tables)
            except Exception:
                # Exam schedule page may be empty/unavailable early in a semester; keep class sync working
                exam_rows = []

            return resolved_semester, class_rows, exam_rows
        finally:
            browser.close()


def fetch_mybk_schedule_rows(
    username: str,
    password: str,
    semester: str | None = None,
) -> tuple[str, list[list]]:
    """Backwards-compatible wrapper returning (resolved_semester, class_rows)."""
    resolved_semester, class_rows, _ = fetch_mybk_schedules_and_exams(
        username, password, semester
    )
    return resolved_semester, class_rows
