from __future__ import annotations

import re
from urllib.parse import urljoin

import httpx

from app.scraper.parser import (
    resolve_semester_from_short_list,
    unwrap_mybk_json_data,
)

URL_CAS_LOGIN = (
    "https://sso.hcmut.edu.vn/cas/login"
    "?service=https%3A%2F%2Fmybk.hcmut.edu.vn%2Fapp%2Flogin%2Fcas"
)
URL_APP_HOME = "https://mybk.hcmut.edu.vn/app/"
URL_TKB_PAGE = "https://mybk.hcmut.edu.vn/app/he-thong-quan-ly/sinh-vien/tkb"
URL_STUDENT_INFO = "https://mybk.hcmut.edu.vn/api/v1/student/get-student-info?null"
URL_SEMESTER_SHORT = "https://mybk.hcmut.edu.vn/api/v1/semester-year/short?null"
URL_SCHEDULE_TPL = (
    "https://mybk.hcmut.edu.vn/api/v1/student/schedule"
    "?studentId={student_id}&semesterYear={semester}&null"
)
URL_EXAM_TPL = (
    "https://mybk.hcmut.edu.vn/api/thoi-khoa-bieu/lich-thi-sinh-vien/v1"
    "?masv={masv}&namhoc={namhoc}&hocky={hocky}&null"
)

_LT_RE = re.compile(r'name=["\']lt["\'][^>]*value=["\']([^"\']+)["\']', re.I)
_EXECUTION_RE = re.compile(
    r'name=["\']execution["\'][^>]*value=["\']([^"\']+)["\']', re.I
)
_JWT_RE = re.compile(r"eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}")
_DEFAULT_UA = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
    "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
)


class MyBkAuthError(RuntimeError):
    """Raised when HCMUT CAS rejects the username/password."""


class MyBkFallbackNeeded(RuntimeError):
    """Raised when fast HTTP JSON flow cannot extract the JWT and Playwright is needed."""


def extract_jwt_from_text_or_headers(
    text: str, headers: httpx.Headers | None = None, url: str = ""
) -> str | None:
    """Scan redirect URLs, HTTP headers, and HTML/script payloads for a raw MyBK JWT."""
    if url:
        match = _JWT_RE.search(url)
        if match:
            return match.group(0)
    if headers is not None:
        for _, value in headers.multi_items():
            match = _JWT_RE.search(value)
            if match:
                return match.group(0)
    if text:
        match = _JWT_RE.search(text)
        if match:
            return match.group(0)
    return None


def _build_api_headers(jwt: str, referer: str) -> dict[str, str]:
    return {
        "Accept": "application/json",
        "Accept-Language": "vi",
        "Authorization": jwt,
        "Content-Type": "application/json",
        "Referer": referer,
        "User-Agent": _DEFAULT_UA,
    }


def _authenticate_cas_and_get_jwt(
    client: httpx.Client, username: str, password: str
) -> str:
    try:
        login_res = client.get(
            URL_CAS_LOGIN,
            headers={"User-Agent": _DEFAULT_UA},
            follow_redirects=False,
        )
    except httpx.HTTPError as exc:
        raise MyBkFallbackNeeded(f"HTTP error reaching CAS login: {exc}") from exc

    if login_res.status_code in {301, 302, 303, 307, 308}:
        location = login_res.headers.get("location", "")
        token = extract_jwt_from_text_or_headers("", login_res.headers, location)
        if token:
            return token

    if login_res.status_code != 200:
        raise MyBkFallbackNeeded(f"Unexpected CAS login status: {login_res.status_code}")

    lt_match = _LT_RE.search(login_res.text)
    exec_match = _EXECUTION_RE.search(login_res.text)
    if not lt_match or not exec_match:
        raise MyBkFallbackNeeded("Could not parse CAS hidden form fields (lt/execution).")

    form_data = {
        "username": username,
        "password": password,
        "lt": lt_match.group(1),
        "execution": exec_match.group(1),
        "_eventId": "submit",
        "submit": "Login",
    }

    try:
        post_res = client.post(
            URL_CAS_LOGIN,
            data=form_data,
            headers={
                "User-Agent": _DEFAULT_UA,
                "Referer": URL_CAS_LOGIN,
            },
            follow_redirects=False,
        )
    except httpx.HTTPError as exc:
        raise MyBkFallbackNeeded(f"HTTP error posting CAS login: {exc}") from exc

    if post_res.status_code == 200 and (
        "sso.hcmut.edu.vn/cas/login" in str(post_res.url)
        or 'id="password"' in post_res.text
        or "errors" in post_res.text.lower()
    ):
        raise MyBkAuthError("HCMUT CAS login failed. Check username or password.")

    token = extract_jwt_from_text_or_headers(
        post_res.text, post_res.headers, str(post_res.url)
    )
    if token:
        return token

    # Follow redirects manually across CAS -> /app/login/cas -> /app/
    current_res = post_res
    visited_urls: list[str] = [str(post_res.url)]
    for _ in range(10):
        if current_res.status_code not in {301, 302, 303, 307, 308}:
            break
        loc = current_res.headers.get("location")
        if not loc:
            break
        next_url = urljoin(str(current_res.url), loc)
        if "sso.hcmut.edu.vn/cas/login" in next_url and "ticket=" not in next_url:
            raise MyBkAuthError("HCMUT CAS login failed. Check username or password.")
        visited_urls.append(next_url)
        token = extract_jwt_from_text_or_headers("", current_res.headers, next_url)
        if token:
            return token
        try:
            current_res = client.get(
                next_url,
                headers={"User-Agent": _DEFAULT_UA},
                follow_redirects=False,
            )
        except httpx.HTTPError as exc:
            raise MyBkFallbackNeeded(f"Redirect hop failed: {exc}") from exc
        token = extract_jwt_from_text_or_headers(
            current_res.text, current_res.headers, str(current_res.url)
        )
        if token:
            return token

    if "sso.hcmut.edu.vn/cas/login" in str(current_res.url):
        raise MyBkAuthError("HCMUT CAS login failed. Check username or password.")

    # Inspect cookies in client jar, then /app/ and /tkb pages for embedded JWT
    for cookie in client.cookies.jar:
        if cookie.value:
            m = _JWT_RE.search(cookie.value)
            if m:
                return m.group(0)

    for probe_url in (URL_APP_HOME, URL_TKB_PAGE):
        try:
            probe_res = client.get(
                probe_url,
                headers={"User-Agent": _DEFAULT_UA},
                follow_redirects=False,
            )
        except httpx.HTTPError:
            continue
        token = extract_jwt_from_text_or_headers(
            probe_res.text, probe_res.headers, str(probe_res.url)
        )
        if token:
            return token

    raise MyBkFallbackNeeded(
        "CAS authenticated but MyBK JWT was not found in HTTP response."
    )


def fetch_mybk_json_api(
    username: str,
    password: str,
    semester: str | None = None,
    client: httpx.Client | None = None,
) -> tuple[str, list[dict], list[dict]]:
    """Fetch MyBK classes + exams directly over HTTP using MyBK's JSON REST API."""
    if not username or not password:
        raise ValueError("HCMUT username and password are required.")

    owns_client = client is None
    http_client = client or httpx.Client(timeout=15.0, follow_redirects=False)
    try:
        jwt = _authenticate_cas_and_get_jwt(http_client, username.strip(), password)

        # 1. Student info -> studentId + masv
        info_res = http_client.get(
            URL_STUDENT_INFO,
            headers=_build_api_headers(jwt, URL_APP_HOME),
        )
        if info_res.status_code != 200:
            raise MyBkFallbackNeeded(
                f"get-student-info failed with status {info_res.status_code}"
            )
        info_data = unwrap_mybk_json_data(info_res.json())
        if not isinstance(info_data, dict):
            raise MyBkFallbackNeeded("Unexpected get-student-info payload.")
        student_id = info_data.get("id")
        masv = str(info_data.get("code") or "").strip()
        if not student_id:
            raise MyBkFallbackNeeded("Missing studentId in get-student-info.")

        # 2. Semester short list -> resolve requested or isCurrent semester code
        sem_res = http_client.get(
            URL_SEMESTER_SHORT,
            headers=_build_api_headers(jwt, URL_TKB_PAGE),
        )
        if sem_res.status_code != 200:
            raise MyBkFallbackNeeded(
                f"semester-year/short failed with status {sem_res.status_code}"
            )
        resolved_semester = resolve_semester_from_short_list(sem_res.json(), semester)
        if not resolved_semester:
            raise RuntimeError(
                f"Requested semester '{semester or 'current'}' not found in MyBK options."
            )

        # 3. Timetable JSON
        sched_url = URL_SCHEDULE_TPL.format(
            student_id=student_id, semester=resolved_semester
        )
        sched_res = http_client.get(
            sched_url,
            headers=_build_api_headers(jwt, URL_TKB_PAGE),
        )
        if sched_res.status_code != 200:
            raise MyBkFallbackNeeded(
                f"student/schedule failed with status {sched_res.status_code}"
            )
        sched_data = unwrap_mybk_json_data(sched_res.json())
        if not isinstance(sched_data, list):
            raise MyBkFallbackNeeded("Unexpected student/schedule payload.")
        class_items = [item for item in sched_data if isinstance(item, dict)]

        # 4. Exam JSON (best effort: keep class sync working if exam API errors)
        exam_items: list[dict] = []
        if masv and len(resolved_semester) >= 5 and resolved_semester[:4].isdigit():
            namhoc = resolved_semester[:4]
            hocky = resolved_semester[4:]
            exam_url = URL_EXAM_TPL.format(
                masv=masv, namhoc=namhoc, hocky=hocky
            )
            try:
                exam_res = http_client.get(
                    exam_url,
                    headers=_build_api_headers(
                        jwt,
                        "https://mybk.hcmut.edu.vn/app/he-thong-quan-ly/sinh-vien/lich-thi",
                    ),
                )
                if exam_res.status_code == 200:
                    exam_data = unwrap_mybk_json_data(exam_res.json())
                    if isinstance(exam_data, list):
                        exam_items = [
                            item for item in exam_data if isinstance(item, dict)
                        ]
            except Exception:
                exam_items = []

        return resolved_semester, class_items, exam_items
    finally:
        if owns_client:
            http_client.close()
