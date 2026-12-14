package com.student.schedule

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.os.Handler
import android.os.Looper
import android.webkit.CookieManager
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.atomic.AtomicBoolean

class MyBkWebViewScraper(private val context: Context) {

    companion object {
        private const val URL_LOGIN =
            "https://sso.hcmut.edu.vn/cas/login?service=https%3A%2F%2Fmybk.hcmut.edu.vn%2Fapp%2Flogin%2Fcas"
        private const val URL_APP_HOME =
            "https://mybk.hcmut.edu.vn/app/"
        private const val URL_TARGET =
            "https://mybk.hcmut.edu.vn/app/he-thong-quan-ly/sinh-vien/tkb"
        private const val URL_EXAM_TARGET =
            "https://mybk.hcmut.edu.vn/app/he-thong-quan-ly/sinh-vien/lich-thi"

        private const val OVERALL_TIMEOUT_MS = 75_000L
        private const val PROFILE_TIMEOUT_MS = 25_000L
        private const val STEP_POLL_INTERVAL_MS = 350L
        private const val MAX_PAGES = 30
    }

    private enum class Phase {
        IDLE,
        LOGIN_PAGE,
        WAIT_LOGIN_REDIRECT,
        LOAD_APP_PROFILE,
        FETCH_PROFILE,
        LOAD_TKB,
        SELECT_TKB_SEMESTER,
        WAIT_TKB_TABLE,
        SCRAPE_TKB_PAGES,
        LOAD_LICH_THI,
        SELECT_EXAM_SEMESTER,
        WAIT_EXAM_TABLE,
        SCRAPE_EXAM_PAGES,
        DONE
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val finished = AtomicBoolean(false)

    private var webView: WebView? = null
    private var phase: Phase = Phase.IDLE
    private var phaseStartMs: Long = 0L
    private var pageLoadSettled: Boolean = false
    private var loginSubmitted: Boolean = false

    private var targetUsername: String = ""
    private var targetPassword: String = ""
    private var requestedSemester: String? = null
    private var resolvedSemester: String = ""
    private var profileMode: Boolean = false
    private var profileHomeLoadRequested: Boolean = false
    private var activeTimeoutMessage: String = "MyBK sync timed out after 75 seconds."

    private val classRows = mutableListOf<List<String>>()
    private val examRows = mutableListOf<List<String>>()
    private var examsLoaded: Boolean = false
    private var currentPageCount = 0
    private var lastTableSignature: String? = null
    private var waitingForNextPageSince: Long = 0L

    private var onSuccessCallback: ((Map<String, Any>) -> Unit)? = null
    private var onErrorCallback: ((String, String) -> Unit)? = null

    private val overallTimeoutRunnable = Runnable {
        finishError("TIMEOUT", activeTimeoutMessage)
    }

    private val pollRunnable = object : Runnable {
        override fun run() {
            if (finished.get() || webView == null) return
            try {
                tick()
            } catch (e: Exception) {
                if (isExamPhase()) {
                    completeWithResult(examsOk = false)
                } else {
                    finishError("SCRAPE_ERROR", e.message ?: "Unexpected MyBK scrape error")
                }
                return
            }
            if (!finished.get()) {
                mainHandler.postDelayed(this, STEP_POLL_INTERVAL_MS)
            }
        }
    }

    fun scrape(
        username: String,
        password: String,
        semester: String?,
        onSuccess: (Map<String, Any>) -> Unit,
        onError: (String, String) -> Unit
    ) {
        if (username.isBlank() || password.isBlank()) {
            mainHandler.post {
                onError("INVALID_ARGS", "HCMUT username and password are required.")
            }
            return
        }

        mainHandler.post {
            if (finished.get()) return@post
            profileMode = false
            profileHomeLoadRequested = false
            activeTimeoutMessage = "MyBK sync timed out after 75 seconds."
            targetUsername = username.trim()
            targetPassword = password
            requestedSemester = semester?.trim()?.takeIf { it.isNotEmpty() }
            resolvedSemester = ""
            classRows.clear()
            examRows.clear()
            examsLoaded = false
            currentPageCount = 0
            lastTableSignature = null
            waitingForNextPageSince = 0L
            loginSubmitted = false
            pageLoadSettled = false
            onSuccessCallback = onSuccess
            onErrorCallback = onError

            setupAndStart(OVERALL_TIMEOUT_MS)
        }
    }

    fun fetchProfile(
        username: String,
        password: String,
        onSuccess: (Map<String, Any>) -> Unit,
        onError: (String, String) -> Unit
    ) {
        if (username.isBlank() || password.isBlank()) {
            mainHandler.post {
                onError("INVALID_ARGS", "HCMUT username and password are required.")
            }
            return
        }

        mainHandler.post {
            if (finished.get()) return@post
            profileMode = true
            profileHomeLoadRequested = false
            activeTimeoutMessage = "MyBK profile authentication timed out after 25 seconds."
            targetUsername = username.trim()
            targetPassword = password
            requestedSemester = null
            resolvedSemester = ""
            classRows.clear()
            examRows.clear()
            examsLoaded = false
            currentPageCount = 0
            lastTableSignature = null
            waitingForNextPageSince = 0L
            loginSubmitted = false
            pageLoadSettled = false
            onSuccessCallback = onSuccess
            onErrorCallback = onError

            setupAndStart(PROFILE_TIMEOUT_MS)
        }
    }

    fun cancel() {
        finishError("CANCELLED", "MyBK sync cancelled.")
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun setupAndStart(timeoutMs: Long = OVERALL_TIMEOUT_MS) {
        val appContext = context.applicationContext
        val wv = WebView(appContext)
        webView = wv

        val settings = wv.settings
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        settings.databaseEnabled = true
        settings.cacheMode = WebSettings.LOAD_NO_CACHE
        settings.mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
        settings.javaScriptCanOpenWindowsAutomatically = false

        val cookieManager = CookieManager.getInstance()
        cookieManager.setAcceptCookie(true)
        cookieManager.setAcceptThirdPartyCookies(wv, true)

        wv.webChromeClient = WebChromeClient()
        wv.webViewClient = object : WebViewClient() {
            override fun onPageStarted(view: WebView?, url: String?, favicon: Bitmap?) {
                pageLoadSettled = false
            }

            override fun onPageFinished(view: WebView?, url: String?) {
                pageLoadSettled = true
                handlePageFinished(url ?: "")
            }

            override fun onReceivedError(
                view: WebView?,
                request: WebResourceRequest?,
                error: WebResourceError?
            ) {
                if (request?.isForMainFrame == true && !finished.get()) {
                    if (isExamPhase()) {
                        completeWithResult(examsOk = false)
                    } else {
                        val desc = error?.description?.toString() ?: "Network error loading MyBK"
                        finishError("NETWORK_ERROR", desc)
                    }
                }
            }
        }

        mainHandler.postDelayed(overallTimeoutRunnable, timeoutMs)

        cookieManager.removeAllCookies {
            if (finished.get()) return@removeAllCookies
            cookieManager.flush()
            enterPhase(Phase.LOGIN_PAGE)
            wv.loadUrl(URL_LOGIN)
            mainHandler.postDelayed(pollRunnable, STEP_POLL_INTERVAL_MS)
        }
    }

    private fun enterPhase(next: Phase) {
        phase = next
        phaseStartMs = System.currentTimeMillis()
    }

    private fun phaseElapsedMs(): Long = System.currentTimeMillis() - phaseStartMs

    private fun isExamPhase(): Boolean {
        return phase == Phase.LOAD_LICH_THI ||
            phase == Phase.SELECT_EXAM_SEMESTER ||
            phase == Phase.WAIT_EXAM_TABLE ||
            phase == Phase.SCRAPE_EXAM_PAGES
    }

    private fun isAppHomeUrl(url: String): Boolean {
        return url.contains("mybk.hcmut.edu.vn/app", ignoreCase = true) &&
            !url.contains("/login/cas", ignoreCase = true)
    }

    private fun proceedAfterLogin(wv: WebView?, currentUrl: String) {
        if (profileMode) {
            if (isAppHomeUrl(currentUrl)) {
                enterPhase(Phase.FETCH_PROFILE)
            } else {
                enterPhase(Phase.LOAD_APP_PROFILE)
                if (!profileHomeLoadRequested &&
                    !currentUrl.contains("mybk.hcmut.edu.vn/app/login/cas", ignoreCase = true)
                ) {
                    profileHomeLoadRequested = true
                    wv?.loadUrl(URL_APP_HOME)
                }
            }
        } else {
            enterPhase(Phase.LOAD_TKB)
            wv?.loadUrl(URL_TARGET)
        }
    }

    private fun handlePageFinished(url: String) {
        if (finished.get()) return
        when (phase) {
            Phase.WAIT_LOGIN_REDIRECT -> {
                if (!url.contains("sso.hcmut.edu.vn/cas/login", ignoreCase = true)) {
                    proceedAfterLogin(webView, url)
                }
            }
            Phase.LOAD_APP_PROFILE -> {
                if (isAppHomeUrl(url)) {
                    enterPhase(Phase.FETCH_PROFILE)
                }
            }
            Phase.LOAD_TKB -> {
                if (url.contains("/tkb", ignoreCase = true)) {
                    enterPhase(Phase.SELECT_TKB_SEMESTER)
                }
            }
            Phase.LOAD_LICH_THI -> {
                if (url.contains("/lich-thi", ignoreCase = true)) {
                    enterPhase(Phase.SELECT_EXAM_SEMESTER)
                }
            }
            else -> Unit
        }
    }

    private fun tick() {
        val wv = webView ?: return
        val currentUrl = wv.url ?: ""

        when (phase) {
            Phase.LOGIN_PAGE -> {
                if (currentUrl.isNotEmpty() &&
                    currentUrl.contains("mybk.hcmut.edu.vn", ignoreCase = true) &&
                    !currentUrl.contains("sso.hcmut.edu.vn/cas/login", ignoreCase = true)
                ) {
                    proceedAfterLogin(wv, currentUrl)
                    return
                }
                if (phaseElapsedMs() > 18_000L) {
                    finishError("NETWORK_ERROR", "Timed out loading HCMUT CAS login page.")
                    return
                }
                if (!loginSubmitted) {
                    trySubmitCasLogin(wv)
                }
            }

            Phase.WAIT_LOGIN_REDIRECT -> {
                if (currentUrl.isNotEmpty() &&
                    !currentUrl.contains("sso.hcmut.edu.vn/cas/login", ignoreCase = true)
                ) {
                    proceedAfterLogin(wv, currentUrl)
                    return
                }
                checkCasErrorOrTimeout(wv)
            }

            Phase.LOAD_APP_PROFILE -> {
                if (currentUrl.contains("sso.hcmut.edu.vn/cas/login", ignoreCase = true)) {
                    finishError("AUTH_FAILED", "HCMUT CAS login failed. Check username or password.")
                    return
                }
                if (isAppHomeUrl(currentUrl) && pageLoadSettled) {
                    enterPhase(Phase.FETCH_PROFILE)
                } else if (!profileHomeLoadRequested && phaseElapsedMs() > 3_500L) {
                    profileHomeLoadRequested = true
                    wv.loadUrl(URL_APP_HOME)
                } else if (phaseElapsedMs() > 14_000L) {
                    finishError("PROFILE_ERROR", "Timed out loading MyBK home page.")
                }
            }

            Phase.FETCH_PROFILE -> {
                if (currentUrl.contains("sso.hcmut.edu.vn/cas/login", ignoreCase = true)) {
                    finishError("AUTH_FAILED", "HCMUT CAS login failed. Check username or password.")
                    return
                }
                if (phaseElapsedMs() > 12_000L) {
                    finishError("PROFILE_ERROR", "Could not extract student full name from MyBK.")
                    return
                }
                tryExtractProfileFullName(wv)
            }

            Phase.LOAD_TKB -> {
                if (currentUrl.contains("sso.hcmut.edu.vn/cas/login", ignoreCase = true)) {
                    finishError("AUTH_FAILED", "HCMUT CAS login failed. Check username or password.")
                    return
                }
                if (pageLoadSettled && currentUrl.contains("/tkb", ignoreCase = true)) {
                    enterPhase(Phase.SELECT_TKB_SEMESTER)
                } else if (phaseElapsedMs() > 18_000L) {
                    finishError("SCRAPE_ERROR", "Timed out loading MyBK timetable page.")
                }
            }

            Phase.SELECT_TKB_SEMESTER -> {
                if (phaseElapsedMs() > 18_000L) {
                    finishError(
                        "SEMESTER_ERROR",
                        "Requested semester '${requestedSemester ?: "current"}' not found in MyBK options."
                    )
                    return
                }
                trySelectSemester(wv, requestedSemester, isExam = false)
            }

            Phase.WAIT_TKB_TABLE -> {
                if (phaseElapsedMs() > 16_000L) {
                    finishError("SCRAPE_ERROR", "No schedule table data found on MyBK.")
                    return
                }
                waitForTableReady(wv, preferredTableId = "tblStudentSchedule") {
                    currentPageCount = 0
                    lastTableSignature = null
                    waitingForNextPageSince = 0L
                    enterPhase(Phase.SCRAPE_TKB_PAGES)
                }
            }

            Phase.SCRAPE_TKB_PAGES -> {
                scrapeNextTablePage(
                    wv = wv,
                    preferredTableId = "tblStudentSchedule",
                    targetRows = classRows,
                    onAllPagesDone = { ok ->
                        if (!ok) {
                            finishError("SCRAPE_ERROR", "MyBK timetable pagination failed or timed out.")
                        } else if (classRows.isEmpty()) {
                            finishError("SCRAPE_ERROR", "No schedule table data found on MyBK.")
                        } else {
                            startExamPhase(wv)
                        }
                    }
                )
            }

            Phase.LOAD_LICH_THI -> {
                if (currentUrl.contains("sso.hcmut.edu.vn/cas/login", ignoreCase = true)) {
                    completeWithResult(examsOk = false)
                    return
                }
                if (phaseElapsedMs() > 12_000L) {
                    completeWithResult(examsOk = false)
                    return
                }
                if (pageLoadSettled && currentUrl.contains("/lich-thi", ignoreCase = true)) {
                    enterPhase(Phase.SELECT_EXAM_SEMESTER)
                }
            }

            Phase.SELECT_EXAM_SEMESTER -> {
                if (phaseElapsedMs() > 8_000L) {
                    // Some pages preload active semester without Select2
                    enterPhase(Phase.WAIT_EXAM_TABLE)
                    return
                }
                trySelectSemester(wv, resolvedSemester.ifEmpty { requestedSemester }, isExam = true)
            }

            Phase.WAIT_EXAM_TABLE -> {
                if (phaseElapsedMs() > 10_000L) {
                    completeWithResult(examsOk = false)
                    return
                }
                waitForTableReady(wv, preferredTableId = null) {
                    currentPageCount = 0
                    lastTableSignature = null
                    waitingForNextPageSince = 0L
                    enterPhase(Phase.SCRAPE_EXAM_PAGES)
                }
            }

            Phase.SCRAPE_EXAM_PAGES -> {
                scrapeNextTablePage(
                    wv = wv,
                    preferredTableId = null,
                    targetRows = examRows,
                    onAllPagesDone = { ok ->
                        completeWithResult(examsOk = ok)
                    }
                )
            }

            Phase.IDLE, Phase.DONE -> Unit
        }
    }

    private fun trySubmitCasLogin(wv: WebView) {
        val userJs = JSONObject.quote(targetUsername)
        val passJs = JSONObject.quote(targetPassword)
        val js = """
            (function() {
              var u = document.querySelector('#username');
              var p = document.querySelector('#password');
              var btn = document.querySelector('input.btn-submit');
              if (!u || !p || !btn) return 'WAIT';
              u.value = $userJs;
              u.dispatchEvent(new Event('input', { bubbles: true }));
              u.dispatchEvent(new Event('change', { bubbles: true }));
              p.value = $passJs;
              p.dispatchEvent(new Event('input', { bubbles: true }));
              p.dispatchEvent(new Event('change', { bubbles: true }));
              btn.click();
              return 'SUBMITTED';
            })();
        """.trimIndent()

        wv.evaluateJavascript(js) { raw ->
            if (finished.get() || phase != Phase.LOGIN_PAGE) return@evaluateJavascript
            if (unquoteJsString(raw) == "SUBMITTED") {
                loginSubmitted = true
                pageLoadSettled = false
                enterPhase(Phase.WAIT_LOGIN_REDIRECT)
            }
        }
    }

    private fun checkCasErrorOrTimeout(wv: WebView) {
        if (phaseElapsedMs() > 16_000L) {
            finishError("AUTH_FAILED", "HCMUT CAS login failed. Check username or password.")
            return
        }
        if (!pageLoadSettled || phaseElapsedMs() < 1200L) return

        val js = """
            (function() {
              var err = document.querySelector('.errors, #msg.errors, .alert-danger');
              if (err && err.innerText && err.innerText.trim().length > 0) {
                return 'ERROR:' + err.innerText.trim();
              }
              return 'OK';
            })();
        """.trimIndent()

        wv.evaluateJavascript(js) { raw ->
            if (finished.get() || phase != Phase.WAIT_LOGIN_REDIRECT) return@evaluateJavascript
            val valStr = unquoteJsString(raw)
            if (valStr.startsWith("ERROR:")) {
                finishError("AUTH_FAILED", "HCMUT CAS login failed. Check username or password.")
            }
        }
    }

    private fun trySelectSemester(wv: WebView, semester: String?, isExam: Boolean) {
        val reqJs = JSONObject.quote(semester ?: "")
        val js = """
            (function() {
              var requested = ($reqJs || '').trim();
              function normSem(label) {
                var cleaned = (label || '').trim();
                var m = cleaned.match(/^(\d{5})\s*-/);
                if (m) return m[1];
                var low = cleaned.toLowerCase();
                if (low === 'tất cả học kì' || low === 'tất cả học kỳ') return 'Tất cả học kì';
                return '';
              }
              function matchIndex(labels) {
                if (requested) {
                  for (var i = 0; i < labels.length; i++) {
                    if (normSem(labels[i]) === requested || labels[i].indexOf(requested) !== -1) {
                      return i;
                    }
                  }
                  return -1;
                }
                for (var j = 0; j < labels.length; j++) {
                  if (labels[j].toLowerCase().indexOf('hiện hành') !== -1) return j;
                }
                for (var k = 0; k < labels.length; k++) {
                  if (/^\d{5}\s*-/.test(labels[k])) return k;
                }
                return -1;
              }

              // 1. If Select2 dropdown options are currently open, click matching li
              var openOpts = Array.prototype.slice.call(
                document.querySelectorAll('ul.select2-results__options li.select2-results__option')
              ).filter(function(el) { return (el.innerText || '').trim().length > 0; });

              if (openOpts.length > 0) {
                var labels = openOpts.map(function(el) { return (el.innerText || '').trim(); });
                var idx = matchIndex(labels);
                if (idx >= 0) {
                  var picked = labels[idx];
                  var optEl = openOpts[idx];
                  optEl.dispatchEvent(new MouseEvent('mousedown', { bubbles: true }));
                  optEl.dispatchEvent(new MouseEvent('mouseup', { bubbles: true }));
                  optEl.click();
                  var res = normSem(picked) || requested || picked;
                  return JSON.stringify({ status: 'SELECTED', semester: res });
                }
                return JSON.stringify({ status: 'NO_MATCH' });
              }

              // 2. Try clicking Select2 trigger to open options
              var s2 = document.querySelector('.select2-selection');
              if (s2) {
                s2.dispatchEvent(new MouseEvent('mousedown', { bubbles: true }));
                s2.click();
                var openAfterClick = document.querySelectorAll('ul.select2-results__options li.select2-results__option');
                if (openAfterClick.length > 0) {
                  return JSON.stringify({ status: 'OPENED' });
                }
              }

              // 3. Fallback: inspect underlying <select> element directly
              var selects = Array.prototype.slice.call(document.querySelectorAll('select'));
              for (var s = 0; s < selects.length; s++) {
                var sel = selects[s];
                var opts = Array.prototype.slice.call(sel.options || []);
                if (opts.length < 2) continue;
                var optLabels = opts.map(function(o) { return (o.text || '').trim(); });
                var oIdx = matchIndex(optLabels);
                if (oIdx >= 0) {
                  var opt = opts[oIdx];
                  sel.value = opt.value;
                  if (window.jQuery) {
                    try { window.jQuery(sel).val(opt.value).trigger('change'); } catch (_) {}
                  }
                  sel.dispatchEvent(new Event('change', { bubbles: true }));
                  var sem = normSem(optLabels[oIdx]) || requested || optLabels[oIdx];
                  return JSON.stringify({ status: 'SELECTED', semester: sem });
                }
              }

              if (!s2 && selects.length === 0) {
                return JSON.stringify({ status: 'WAIT' });
              }
              return JSON.stringify({ status: 'WAIT' });
            })();
        """.trimIndent()

        wv.evaluateJavascript(js) { raw ->
            if (finished.get()) return@evaluateJavascript
            if (isExam && phase != Phase.SELECT_EXAM_SEMESTER) return@evaluateJavascript
            if (!isExam && phase != Phase.SELECT_TKB_SEMESTER) return@evaluateJavascript

            val jsonStr = unquoteJsString(raw)
            try {
                val obj = JSONObject(jsonStr)
                when (obj.optString("status")) {
                    "SELECTED" -> {
                        val sem = obj.optString("semester", "")
                        if (!isExam && sem.isNotEmpty()) {
                            resolvedSemester = sem
                        }
                        if (isExam) {
                            enterPhase(Phase.WAIT_EXAM_TABLE)
                        } else {
                            enterPhase(Phase.WAIT_TKB_TABLE)
                        }
                    }
                    "NO_MATCH" -> {
                        if (isExam) {
                            enterPhase(Phase.WAIT_EXAM_TABLE)
                        } else {
                            finishError(
                                "SEMESTER_ERROR",
                                "Requested semester '${requestedSemester ?: "current"}' not found in MyBK options."
                            )
                        }
                    }
                    else -> Unit
                }
            } catch (_: Exception) {
            }
        }
    }

    private fun waitForTableReady(
        wv: WebView,
        preferredTableId: String?,
        onReady: () -> Unit
    ) {
        val idJs = JSONObject.quote(preferredTableId ?: "")
        val js = """
            (function() {
              var prefId = $idJs;
              var table = prefId ? document.getElementById(prefId) : null;
              if (!table) table = document.querySelector('table.dataTable') || document.querySelector('table');
              if (!table) return 'NO_TABLE';
              var rows = table.querySelectorAll('tbody tr');
              if (!rows || rows.length === 0) return 'EMPTY';
              var processing = document.querySelector('.dataTables_processing');
              if (processing && processing.style && processing.style.display !== 'none') {
                return 'LOADING';
              }
              return 'READY';
            })();
        """.trimIndent()

        if (phaseElapsedMs() < 800L) return

        wv.evaluateJavascript(js) { raw ->
            if (finished.get()) return@evaluateJavascript
            if (unquoteJsString(raw) == "READY") {
                onReady()
            }
        }
    }

    private fun scrapeNextTablePage(
        wv: WebView,
        preferredTableId: String?,
        targetRows: MutableList<List<String>>,
        onAllPagesDone: (Boolean) -> Unit
    ) {
        if (waitingForNextPageSince > 0L) {
            val waitElapsed = System.currentTimeMillis() - waitingForNextPageSince
            if (waitElapsed > 8_000L) {
                onAllPagesDone(false)
                return
            }
        }

        val idJs = JSONObject.quote(preferredTableId ?: "")
        val js = """
            (function() {
              var prefId = $idJs;
              var table = prefId ? document.getElementById(prefId) : null;
              if (!table) table = document.querySelector('table.dataTable') || document.querySelector('table');
              if (!table) return JSON.stringify({ found: false });

              var activeId = table.id || prefId || '';
              var tbody = table.querySelector('tbody');
              var trs = tbody ? tbody.querySelectorAll('tr') : table.querySelectorAll('tr');
              var rows = [];
              for (var i = 0; i < trs.length; i++) {
                var tr = trs[i];
                if (tr.closest('thead')) continue;
                var cols = tr.querySelectorAll('td, th');
                if (!cols || cols.length === 0) continue;
                if (cols.length === 1 && cols[0].classList.contains('dataTables_empty')) continue;
                var rowData = [];
                var hasNonEmpty = false;
                for (var c = 0; c < cols.length; c++) {
                  var txt = (cols[c].innerText || cols[c].textContent || '').trim();
                  if (txt.length > 0) hasNonEmpty = true;
                  rowData.push(txt);
                }
                if (hasNonEmpty) rows.push(rowData);
              }

              var nextCandidates = [];
              if (activeId) nextCandidates.push('#' + activeId + '_next');
              nextCandidates.push('#tblStudentSchedule_next');
              nextCandidates.push('.dataTables_paginate li.next');
              nextCandidates.push('.dataTables_paginate a.paginate_button.next');

              var nextEl = null;
              for (var n = 0; n < nextCandidates.length; n++) {
                var cand = document.querySelector(nextCandidates[n]);
                if (cand) { nextEl = cand; break; }
              }

              var hasNext = false;
              if (nextEl) {
                var cls = (nextEl.className || '').split(/\s+/);
                var ariaDisabled = nextEl.getAttribute('aria-disabled') === 'true';
                if (cls.indexOf('disabled') === -1 && !ariaDisabled) {
                  hasNext = true;
                }
              }

              var sig = rows.length + '|' + (rows.length > 0 ? rows[0].join('|') : '');
              return JSON.stringify({
                found: true,
                rows: rows,
                hasNext: hasNext,
                signature: sig
              });
            })();
        """.trimIndent()

        wv.evaluateJavascript(js) { raw ->
            if (finished.get()) return@evaluateJavascript
            val jsonStr = unquoteJsString(raw)
            val obj = try {
                JSONObject(jsonStr)
            } catch (_: Exception) {
                null
            }

            if (obj == null || !obj.optBoolean("found", false)) {
                onAllPagesDone(false)
                return@evaluateJavascript
            }

            val signature = obj.optString("signature", "")
            if (waitingForNextPageSince > 0L) {
                if (signature == lastTableSignature) {
                    // Still waiting for next page DOM to update
                    return@evaluateJavascript
                }
                waitingForNextPageSince = 0L
            }

            lastTableSignature = signature
            val rowsJson = obj.optJSONArray("rows") ?: JSONArray()
            for (i in 0 until rowsJson.length()) {
                val arr = rowsJson.optJSONArray(i) ?: continue
                val row = ArrayList<String>(arr.length())
                for (j in 0 until arr.length()) {
                    row.add(arr.optString(j, ""))
                }
                targetRows.add(row)
            }

            currentPageCount += 1
            val hasNext = obj.optBoolean("hasNext", false)
            if (!hasNext || currentPageCount >= MAX_PAGES) {
                onAllPagesDone(true)
                return@evaluateJavascript
            }

            clickNextButton(wv, preferredTableId)
            waitingForNextPageSince = System.currentTimeMillis()
        }
    }

    private fun clickNextButton(wv: WebView, preferredTableId: String?) {
        val idJs = JSONObject.quote(preferredTableId ?: "")
        val js = """
            (function() {
              var prefId = $idJs;
              var table = prefId ? document.getElementById(prefId) : null;
              if (!table) table = document.querySelector('table.dataTable') || document.querySelector('table');
              var activeId = table && table.id ? table.id : prefId;
              var candidates = [];
              if (activeId) candidates.push('#' + activeId + '_next');
              candidates.push('#tblStudentSchedule_next');
              candidates.push('.dataTables_paginate li.next');
              candidates.push('.dataTables_paginate a.paginate_button.next');
              for (var i = 0; i < candidates.length; i++) {
                var el = document.querySelector(candidates[i]);
                if (el) {
                  var target = el.querySelector('a') || el;
                  target.click();
                  return true;
                }
              }
              return false;
            })();
        """.trimIndent()
        wv.evaluateJavascript(js, null)
    }

    private fun startExamPhase(wv: WebView) {
        pageLoadSettled = false
        enterPhase(Phase.LOAD_LICH_THI)
        wv.loadUrl(URL_EXAM_TARGET)
    }

    private fun tryExtractProfileFullName(wv: WebView) {
        val js = """
            (function() {
              var selectors = [
                'div.user-panel div.pull-left.info p.fullName',
                'aside.main-sidebar p.fullName',
                'p.fullName'
              ];
              for (var i = 0; i < selectors.length; i++) {
                var el = document.querySelector(selectors[i]);
                if (el) {
                  var txt = (el.innerText || el.textContent || '').replace(/\s+/g, ' ').trim();
                  if (txt.length > 0) {
                    return JSON.stringify({ found: true, fullName: txt });
                  }
                }
              }
              return JSON.stringify({ found: false });
            })();
        """.trimIndent()

        wv.evaluateJavascript(js) { raw ->
            if (finished.get() || phase != Phase.FETCH_PROFILE) return@evaluateJavascript
            val jsonStr = unquoteJsString(raw)
            val obj = try {
                JSONObject(jsonStr)
            } catch (_: Exception) {
                null
            } ?: return@evaluateJavascript

            if (obj.optBoolean("found", false)) {
                val fullName = obj.optString("fullName", "")
                    .replace(Regex("\\s+"), " ")
                    .trim()
                if (fullName.isNotEmpty()) {
                    finishSuccess(
                        mapOf(
                            "fullName" to fullName,
                            "casUsername" to targetUsername
                        )
                    )
                }
            }
        }
    }

    private fun completeWithResult(examsOk: Boolean) {
        examsLoaded = examsOk
        val payload: Map<String, Any> = mapOf(
            "semester" to resolvedSemester,
            "classRows" to classRows.map { ArrayList(it) },
            "examRows" to examRows.map { ArrayList(it) },
            "examsLoaded" to examsLoaded
        )
        finishSuccess(payload)
    }

    private fun finishSuccess(payload: Map<String, Any>) {
        if (!finished.compareAndSet(false, true)) return
        phase = Phase.DONE
        val callback = onSuccessCallback
        cleanupWebViewOnMain()
        callback?.invoke(payload)
    }

    private fun finishError(code: String, message: String) {
        if (!finished.compareAndSet(false, true)) return
        phase = Phase.DONE
        val callback = onErrorCallback
        cleanupWebViewOnMain()
        callback?.invoke(code, message)
    }

    private fun cleanupWebViewOnMain() {
        val cleanup = Runnable {
            mainHandler.removeCallbacks(overallTimeoutRunnable)
            mainHandler.removeCallbacks(pollRunnable)
            onSuccessCallback = null
            onErrorCallback = null
            try {
                webView?.apply {
                    stopLoading()
                    webViewClient = WebViewClient()
                    webChromeClient = null
                    loadUrl("about:blank")
                    clearHistory()
                    removeAllViews()
                    destroy()
                }
            } catch (_: Exception) {
            } finally {
                webView = null
            }
        }
        if (Looper.myLooper() == Looper.getMainLooper()) {
            cleanup.run()
        } else {
            mainHandler.post(cleanup)
        }
    }

    private fun unquoteJsString(raw: String?): String {
        if (raw == null || raw == "null") return ""
        return try {
            JSONArray("[$raw]").optString(0, "")
        } catch (_: Exception) {
            raw.trim('"')
        }
    }
}
