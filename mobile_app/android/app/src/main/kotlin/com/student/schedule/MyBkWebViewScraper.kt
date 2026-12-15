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
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayInputStream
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
    private var jsonApiStarted: Boolean = false
    private var jsonApiFailed: Boolean = false
    private var jsonProfileStarted: Boolean = false
    private var jsonProfileFailed: Boolean = false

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
            jsonApiStarted = false
            jsonApiFailed = false
            jsonProfileStarted = false
            jsonProfileFailed = false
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
            jsonApiStarted = false
            jsonApiFailed = false
            jsonProfileStarted = false
            jsonProfileFailed = false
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
        settings.loadsImagesAutomatically = false
        settings.blockNetworkImage = true

        val cookieManager = CookieManager.getInstance()
        cookieManager.setAcceptCookie(true)
        cookieManager.setAcceptThirdPartyCookies(wv, true)

        wv.webChromeClient = WebChromeClient()
        wv.webViewClient = object : WebViewClient() {
            override fun shouldInterceptRequest(
                view: WebView?,
                request: WebResourceRequest?
            ): WebResourceResponse? {
                if (request != null && !request.isForMainFrame) {
                    val uri = request.url
                    val host = (uri.host ?: "").lowercase()
                    val path = (uri.path ?: "").lowercase()
                    val isTrackerHost = host.contains("google-analytics.com") ||
                        host.contains("googletagmanager.com") ||
                        host.contains("facebook.com") ||
                        host.contains("connect.facebook.net") ||
                        host.contains("tiktok.com") ||
                        host.contains("doubleclick.net") ||
                        host.contains("fonts.googleapis.com") ||
                        host.contains("fonts.gstatic.com")
                    val isHeavyStaticAsset = path.endsWith(".png") ||
                        path.endsWith(".jpg") ||
                        path.endsWith(".jpeg") ||
                        path.endsWith(".gif") ||
                        path.endsWith(".webp") ||
                        path.endsWith(".ico") ||
                        path.endsWith(".svg") ||
                        path.endsWith(".woff") ||
                        path.endsWith(".woff2") ||
                        path.endsWith(".ttf") ||
                        path.endsWith(".eot") ||
                        path.endsWith(".mp4") ||
                        path.endsWith(".mp3")
                    if (isTrackerHost || isHeavyStaticAsset) {
                        return WebResourceResponse(
                            "text/plain",
                            "utf-8",
                            204,
                            "No Content",
                            emptyMap(),
                            ByteArrayInputStream(ByteArray(0))
                        )
                    }
                }
                return super.shouldInterceptRequest(view, request)
            }

            override fun onPageStarted(view: WebView?, url: String?, favicon: Bitmap?) {
                pageLoadSettled = false
            }

            override fun onPageFinished(view: WebView?, url: String?) {
                pageLoadSettled = true
                val safeUrl = url ?: ""
                if (safeUrl.contains("mybk.hcmut.edu.vn/app", ignoreCase = true) &&
                    !safeUrl.contains("/login/cas", ignoreCase = true)
                ) {
                    injectJwtInterceptor(view)
                }
                handlePageFinished(safeUrl)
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
                if (!jsonProfileFailed) {
                    tryFetchProfileViaJsonApi(wv)
                }
                tryExtractProfileFullName(wv)
            }

            Phase.LOAD_TKB -> {
                if (currentUrl.contains("sso.hcmut.edu.vn/cas/login", ignoreCase = true)) {
                    finishError("AUTH_FAILED", "HCMUT CAS login failed. Check username or password.")
                    return
                }
                if (currentUrl.contains("/tkb", ignoreCase = true) && !jsonApiFailed) {
                    tryFetchScheduleViaJsonApi(wv)
                }
                if (pageLoadSettled && currentUrl.contains("/tkb", ignoreCase = true)) {
                    enterPhase(Phase.SELECT_TKB_SEMESTER)
                } else if (phaseElapsedMs() > 18_000L) {
                    finishError("SCRAPE_ERROR", "Timed out loading MyBK timetable page.")
                }
            }

            Phase.SELECT_TKB_SEMESTER -> {
                if (!jsonApiFailed) {
                    tryFetchScheduleViaJsonApi(wv)
                }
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
                if (!jsonApiFailed) {
                    tryFetchScheduleViaJsonApi(wv)
                }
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

    private fun injectJwtInterceptor(wv: WebView?) {
        wv ?: return
        val js = """
            (function() {
              if (window.__bkCalJwtHooked) return;
              window.__bkCalJwtHooked = true;
              var jwtRe = /eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}/;
              function capture(v) {
                if (typeof v !== 'string') return;
                var m = v.match(jwtRe);
                if (m) window.__bkCalJwt = m[0];
              }
              if (window.XMLHttpRequest && XMLHttpRequest.prototype.setRequestHeader) {
                var origSetHdr = XMLHttpRequest.prototype.setRequestHeader;
                XMLHttpRequest.prototype.setRequestHeader = function(name, value) {
                  if (name && name.toLowerCase() === 'authorization') capture(value);
                  return origSetHdr.apply(this, arguments);
                };
              }
              if (window.fetch) {
                var origFetch = window.fetch;
                window.fetch = function(input, init) {
                  try {
                    if (init && init.headers) {
                      if (init.headers.get) capture(init.headers.get('authorization') || init.headers.get('Authorization'));
                      else capture(init.headers.Authorization || init.headers.authorization);
                    }
                  } catch (_) {}
                  return origFetch.apply(this, arguments);
                };
              }
            })();
        """.trimIndent()
        wv.evaluateJavascript(js, null)
    }

    private fun tryFetchProfileViaJsonApi(wv: WebView) {
        val js = """
            (function() {
              if (window.__bkCalProfileState) return JSON.stringify(window.__bkCalProfileState);
              var jwtRe = /eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}/;
              var jwt = window.__bkCalJwt || null;
              if (!jwt) {
                for (var s = 0; s < 2 && !jwt; s++) {
                  var st = s === 0 ? window.localStorage : window.sessionStorage;
                  if (!st) continue;
                  for (var i = 0; i < st.length; i++) {
                    var v = st.getItem(st.key(i)) || '';
                    var m = v.match(jwtRe);
                    if (m) { jwt = m[0]; break; }
                  }
                }
              }
              if (!jwt) {
                var hid = document.querySelector('#hid_Token, input[name="hid_Token"]');
                if (hid && hid.value && jwtRe.test(hid.value)) jwt = hid.value.match(jwtRe)[0];
              }
              if (!jwt && document.cookie && jwtRe.test(document.cookie)) {
                jwt = document.cookie.match(jwtRe)[0];
              }
              if (!jwt) return JSON.stringify({ status: 'NO_JWT' });
              window.__bkCalProfileState = { status: 'LOADING' };
              fetch('https://mybk.hcmut.edu.vn/api/v1/student/get-student-info?null', {
                headers: { 'Accept': 'application/json', 'Accept-Language': 'vi', 'Authorization': jwt, 'Content-Type': 'application/json' }
              }).then(function(r) { return r.ok ? r.json() : Promise.reject(r.status); })
                .then(function(body) {
                  var info = (body && body.data) ? body.data : body;
                  var full = ((info && info.lastName) ? info.lastName : '') + ' ' + ((info && info.firstName) ? info.firstName : '');
                  full = full.replace(/\s+/g, ' ').trim();
                  if (!full) throw new Error('empty name');
                  window.__bkCalProfileState = { status: 'DONE', fullName: full };
                })
                .catch(function() { window.__bkCalProfileState = { status: 'ERROR' }; });
              return JSON.stringify(window.__bkCalProfileState);
            })();
        """.trimIndent()
        wv.evaluateJavascript(js) { raw ->
            if (finished.get() || phase != Phase.FETCH_PROFILE) return@evaluateJavascript
            val obj = try { JSONObject(unquoteJsString(raw)) } catch (_: Exception) { null }
                ?: return@evaluateJavascript
            when (obj.optString("status")) {
                "DONE" -> {
                    val fullName = obj.optString("fullName", "")
                        .replace(Regex("\\s+"), " ")
                        .trim()
                    if (fullName.isNotEmpty()) {
                        finishSuccess(mapOf("fullName" to fullName, "casUsername" to targetUsername))
                    } else {
                        jsonProfileFailed = true
                    }
                }
                "ERROR" -> jsonProfileFailed = true
            }
        }
    }

    private fun tryFetchScheduleViaJsonApi(wv: WebView) {
        val reqSemJs = JSONObject.quote(requestedSemester ?: "")
        val js = """
            (function() {
              if (window.__bkCalScrapeState) return JSON.stringify(window.__bkCalScrapeState);
              var jwtRe = /eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}/;
              var jwt = window.__bkCalJwt || null;
              if (!jwt) {
                for (var s = 0; s < 2 && !jwt; s++) {
                  var st = s === 0 ? window.localStorage : window.sessionStorage;
                  if (!st) continue;
                  for (var i = 0; i < st.length; i++) {
                    var v = st.getItem(st.key(i)) || '';
                    var m = v.match(jwtRe);
                    if (m) { jwt = m[0]; break; }
                  }
                }
              }
              if (!jwt) {
                var hid = document.querySelector('#hid_Token, input[name="hid_Token"]');
                if (hid && hid.value && jwtRe.test(hid.value)) jwt = hid.value.match(jwtRe)[0];
              }
              if (!jwt && document.cookie && jwtRe.test(document.cookie)) {
                jwt = document.cookie.match(jwtRe)[0];
              }
              if (!jwt) return JSON.stringify({ status: 'NO_JWT' });
              window.__bkCalScrapeState = { status: 'LOADING' };
              var hdrs = { 'Accept': 'application/json', 'Accept-Language': 'vi', 'Authorization': jwt, 'Content-Type': 'application/json' };
              function unwrap(p) { return (p && typeof p === 'object' && !Array.isArray(p) && 'data' in p) ? p.data : p; }
              Promise.all([
                fetch('https://mybk.hcmut.edu.vn/api/v1/student/get-student-info?null', { headers: hdrs }).then(function(r){ if(!r.ok) throw r.status; return r.json(); }),
                fetch('https://mybk.hcmut.edu.vn/api/v1/semester-year/short?null', { headers: hdrs }).then(function(r){ if(!r.ok) throw r.status; return r.json(); })
              ]).then(function(res) {
                var info = unwrap(res[0]);
                var sems = unwrap(res[1]) || [];
                if (!info || !info.id) throw 'no-info';
                var reqSem = ($reqSemJs || '').trim();
                var semCode = '';
                if (reqSem) {
                  for (var i = 0; i < sems.length; i++) {
                    var sc = String(sems[i].code || '');
                    if (sc === reqSem || String(sems[i].nameVi || '').indexOf(reqSem) !== -1) { semCode = sc; break; }
                  }
                  if (!semCode && /^\d{5}/.test(reqSem)) semCode = reqSem;
                } else {
                  for (var j = 0; j < sems.length; j++) {
                    if (sems[j].isCurrent) { semCode = String(sems[j].code || ''); break; }
                  }
                  if (!semCode) {
                    var codes = sems.map(function(x){ return parseInt(x.code, 10) || 0; }).filter(function(n){ return n >= 10000; });
                    if (codes.length) semCode = String(Math.max.apply(null, codes));
                  }
                }
                if (!semCode) throw 'no-sem';
                var schedUrl = 'https://mybk.hcmut.edu.vn/api/v1/student/schedule?studentId=' + encodeURIComponent(info.id) + '&semesterYear=' + encodeURIComponent(semCode) + '&null';
                var masv = String(info.code || '').trim();
                var namhoc = semCode.substring(0, 4);
                var hocky = semCode.substring(4);
                var examUrl = 'https://mybk.hcmut.edu.vn/api/thoi-khoa-bieu/lich-thi-sinh-vien/v1?masv=' + encodeURIComponent(masv) + '&namhoc=' + encodeURIComponent(namhoc) + '&hocky=' + encodeURIComponent(hocky) + '&null';
                var schedPromise = fetch(schedUrl, { headers: hdrs }).then(function(r){ if(!r.ok) throw r.status; return r.json(); });
                var examPromise = masv ? fetch(examUrl, { headers: hdrs }).then(function(r){ if(!r.ok) throw r.status; return r.json(); }).then(function(p){ return { ok: true, data: unwrap(p) || [] }; }).catch(function(){ return { ok: false, data: [] }; }) : Promise.resolve({ ok: false, data: [] });
                return Promise.all([schedPromise, examPromise]).then(function(both) {
                  var cls = unwrap(both[0]);
                  if (!Array.isArray(cls)) throw 'bad-sched';
                  window.__bkCalScrapeState = { status: 'DONE', semester: semCode, classJson: cls, examJson: Array.isArray(both[1].data) ? both[1].data : [], examsLoaded: !!both[1].ok };
                });
              }).catch(function() { window.__bkCalScrapeState = { status: 'ERROR' }; });
              return JSON.stringify(window.__bkCalScrapeState);
            })();
        """.trimIndent()

        if (!jsonApiStarted) {
            jsonApiStarted = true
        }
        wv.evaluateJavascript(js) { raw ->
            if (finished.get() ||
                (phase != Phase.LOAD_TKB &&
                    phase != Phase.SELECT_TKB_SEMESTER &&
                    phase != Phase.WAIT_TKB_TABLE)
            ) {
                return@evaluateJavascript
            }
            val obj = try { JSONObject(unquoteJsString(raw)) } catch (_: Exception) { null }
                ?: return@evaluateJavascript
            when (obj.optString("status")) {
                "DONE" -> {
                    val sem = obj.optString("semester", resolvedSemester)
                    val classArr = obj.optJSONArray("classJson") ?: JSONArray()
                    val examArr = obj.optJSONArray("examJson") ?: JSONArray()
                    val examsOk = obj.optBoolean("examsLoaded", true)
                    val payload: Map<String, Any> = mapOf(
                        "semester" to sem,
                        "classJson" to jsonArrayToNativeList(classArr),
                        "examJson" to jsonArrayToNativeList(examArr),
                        "examsLoaded" to examsOk
                    )
                    finishSuccess(payload)
                }
                "ERROR" -> jsonApiFailed = true
            }
        }
    }

    private fun jsonArrayToNativeList(arr: JSONArray): List<Any?> {
        val list = ArrayList<Any?>(arr.length())
        for (i in 0 until arr.length()) {
            list.add(jsonValueToNative(arr.opt(i)))
        }
        return list
    }

    private fun jsonObjectToNativeMap(obj: JSONObject): Map<String, Any?> {
        val map = HashMap<String, Any?>()
        val keys = obj.keys()
        while (keys.hasNext()) {
            val k = keys.next()
            map[k] = jsonValueToNative(obj.opt(k))
        }
        return map
    }

    private fun jsonValueToNative(v: Any?): Any? {
        return when (v) {
            null, JSONObject.NULL -> null
            is JSONObject -> jsonObjectToNativeMap(v)
            is JSONArray -> jsonArrayToNativeList(v)
            else -> v
        }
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
