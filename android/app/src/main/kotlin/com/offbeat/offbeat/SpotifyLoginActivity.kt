package com.offbeat.offbeat

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Typeface
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.webkit.CookieManager
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebStorage
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView

/**
 * Embedded Spotify WebView login window that captures the `sp_dc` session cookie
 * after a single normal Spotify sign-in (supporting email/password, OTP, and Google sign-in).
 */
class SpotifyLoginActivity : Activity() {
    private var webView: WebView? = null
    private var progressBar: ProgressBar? = null
    private var completed = false
    private val pollHandler = Handler(Looper.getMainLooper())

    private val cookiePollRunnable = object : Runnable {
        override fun run() {
            if (completed || isFinishing) return
            if (checkAndSubmitCookie()) return
            pollHandler.postDelayed(this, 450L)
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.setFlags(
            WindowManager.LayoutParams.FLAG_SECURE,
            WindowManager.LayoutParams.FLAG_SECURE,
        )

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.parseColor("#111111"))
            layoutParams = ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            )
            setOnApplyWindowInsetsListener { v, insets ->
                @Suppress("DEPRECATION")
                val top = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.R) {
                    insets.getInsets(
                        android.view.WindowInsets.Type.systemBars() or
                            android.view.WindowInsets.Type.displayCutout(),
                    ).top
                } else {
                    insets.systemWindowInsetTop
                }
                @Suppress("DEPRECATION")
                val bottom = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.R) {
                    insets.getInsets(
                        android.view.WindowInsets.Type.systemBars() or
                            android.view.WindowInsets.Type.ime(),
                    ).bottom
                } else {
                    insets.systemWindowInsetBottom
                }
                v.setPadding(0, top, 0, bottom)
                insets
            }
        }

        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(Color.parseColor("#181818"))
            val padH = dp(14)
            val padV = dp(12)
            setPadding(padH, padV, padH, padV)
        }

        val cancelBtn = TextView(this).apply {
            text = "Cancel"
            textSize = 14f
            setTextColor(Color.parseColor("#B3B3B3"))
            setPadding(dp(4), dp(4), dp(12), dp(4))
            setOnClickListener {
                setResult(RESULT_CANCELED)
                finish()
            }
        }

        val titleView = TextView(this).apply {
            text = "Sign in to Spotify"
            textSize = 16f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Color.WHITE)
            layoutParams = LinearLayout.LayoutParams(
                0,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                1f,
            )
        }

        header.addView(cancelBtn)
        header.addView(titleView)

        val progress = ProgressBar(
            this,
            null,
            android.R.attr.progressBarStyleHorizontal,
        ).apply {
            isIndeterminate = true
            visibility = View.VISIBLE
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                dp(3),
            )
        }
        progressBar = progress

        val webContainer = FrameLayout(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                0,
                1f,
            )
        }

        val wv = WebView(this).apply {
            val currentWebView = this
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT,
            )
            CookieManager.getInstance().apply {
                setAcceptCookie(true)
                setAcceptThirdPartyCookies(currentWebView, true)
            }
            settings.apply {
                javaScriptEnabled = true
                domStorageEnabled = true
                databaseEnabled = true
                mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
                allowFileAccess = false
                allowContentAccess = false
                cacheMode = WebSettings.LOAD_DEFAULT
                // Strip `; wv)` token so Google OAuth ("Continue with Google") works cleanly.
                val defaultUa = WebSettings.getDefaultUserAgent(this@SpotifyLoginActivity)
                userAgentString = defaultUa.replace("; wv)", ")")
            }
            webChromeClient = object : WebChromeClient() {
                override fun onProgressChanged(view: WebView?, newProgress: Int) {
                    progressBar?.visibility = if (newProgress in 1..99) View.VISIBLE else View.GONE
                }
            }
            webViewClient = object : WebViewClient() {
                override fun onPageStarted(view: WebView?, url: String?, favicon: Bitmap?) {
                    progressBar?.visibility = View.VISIBLE
                    val host = runCatching { Uri.parse(url).host?.lowercase() }.getOrNull()
                    if (view != null && isSpotifyHost(host)) {
                        view.evaluateJavascript(REQUESTED_WITH_OVERRIDE_JS, null)
                    }
                }

                override fun onPageFinished(view: WebView?, url: String?) {
                    progressBar?.visibility = View.GONE
                    checkAndSubmitCookie()
                }

                override fun shouldOverrideUrlLoading(
                    view: WebView?,
                    request: WebResourceRequest?,
                ): Boolean {
                    val uri = request?.url ?: return false
                    val target = uri.toString()
                    if (isTrustedInAppLoginUrl(target)) {
                        return false
                    }
                    val scheme = uri.scheme?.lowercase()
                    if (scheme == "https" || scheme == "http") {
                        runCatching {
                            startActivity(Intent(Intent.ACTION_VIEW, uri))
                        }
                    }
                    return true
                }

                override fun onRenderProcessGone(
                    view: WebView?,
                    detail: RenderProcessGoneDetail?,
                ): Boolean {
                    if (!completed) {
                        completed = true
                        pollHandler.removeCallbacks(cookiePollRunnable)
                        setResult(RESULT_CANCELED)
                        finish()
                    }
                    return true
                }
            }
        }
        webView = wv
        webContainer.addView(wv)

        root.addView(header)
        root.addView(progress)
        root.addView(webContainer)
        setContentView(root)

        wv.loadUrl(SPOTIFY_LOGIN_URL)
        pollHandler.postDelayed(cookiePollRunnable, 500L)
    }

    private fun checkAndSubmitCookie(): Boolean {
        if (completed) return true
        val rawCookie = CookieManager.getInstance().getCookie(SPOTIFY_OPEN_URL) ?: return false
        val spDc = extractCookieValue(rawCookie, "sp_dc") ?: return false
        val spT = extractCookieValue(rawCookie, "sp_t")
        completed = true
        pollHandler.removeCallbacks(cookiePollRunnable)
        CookieManager.getInstance().flush()
        val data = Intent().apply {
            putExtra(EXTRA_SP_DC, spDc)
            if (spT != null) putExtra(EXTRA_SP_T, spT)
        }
        setResult(RESULT_OK, data)
        finish()
        return true
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        val wv = webView
        if (wv != null && wv.canGoBack()) {
            wv.goBack()
        } else {
            setResult(RESULT_CANCELED)
            super.onBackPressed()
        }
    }

    override fun onPause() {
        pollHandler.removeCallbacks(cookiePollRunnable)
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        if (!completed && !isFinishing) {
            pollHandler.removeCallbacks(cookiePollRunnable)
            pollHandler.postDelayed(cookiePollRunnable, 450L)
        }
    }

    override fun onDestroy() {
        pollHandler.removeCallbacks(cookiePollRunnable)
        webView?.apply {
            stopLoading()
            (parent as? ViewGroup)?.removeView(this)
            removeAllViews()
            destroy()
        }
        webView = null
        super.onDestroy()
    }

    private fun dp(value: Int): Int =
        (value * resources.displayMetrics.density).toInt()

    companion object {
        const val EXTRA_SP_DC = "spDc"
        const val EXTRA_SP_T = "spT"

        private const val SPOTIFY_OPEN_URL = "https://open.spotify.com/"
        private const val SPOTIFY_LOGIN_URL =
            "https://accounts.spotify.com/login?continue=https%3A%2F%2Fopen.spotify.com%2F"

        private val SPOTIFY_WEB_PAGES = listOf(
            "https://accounts.spotify.com/",
            "https://open.spotify.com/",
            "https://www.spotify.com/",
        )

        private val REGIONAL_GOOGLE_ACCOUNTS = Regex("""accounts\.google\.(com?\.)?[a-z]{2}""")

        fun forgetSpotifyWebSession() {
            val cookies = CookieManager.getInstance()
            SPOTIFY_WEB_PAGES.forEach { page ->
                cookies
                    .getCookie(page)
                    .orEmpty()
                    .split(';')
                    .map { it.substringBefore('=').trim() }
                    .filter { it.isNotEmpty() }
                    .forEach { name ->
                        cookies.setCookie(page, "$name=; Max-Age=0; Path=/; Domain=.spotify.com; Secure")
                        cookies.setCookie(page, "$name=; Max-Age=0; Path=/; Secure")
                    }
            }
            cookies.flush()
            runCatching { WebStorage.getInstance().deleteAllData() }
        }

        private fun extractCookieValue(cookieHeader: String, targetName: String): String? {
            for (part in cookieHeader.split(';')) {
                val sep = part.indexOf('=')
                if (sep <= 0) continue
                val name = part.substring(0, sep).trim()
                if (name == targetName) {
                    val value = part.substring(sep + 1).trim()
                    if (value.isNotEmpty()) return value
                }
            }
            return null
        }

        private fun isSpotifyHost(host: String?): Boolean =
            host == "spotify.com" || host?.endsWith(".spotify.com") == true

        private fun isTrustedInAppLoginUrl(url: String): Boolean {
            val uri = runCatching { Uri.parse(url) }.getOrNull() ?: return false
            if (uri.scheme?.lowercase() != "https") return false
            val host = uri.host?.lowercase() ?: return false
            if (isSpotifyHost(host)) return true
            if (host == "accounts.youtube.com" ||
                host == "google.com" ||
                host.endsWith(".google.com") ||
                REGIONAL_GOOGLE_ACCOUNTS.matches(host)
            ) {
                return true
            }
            if (host == "challenges.cloudflare.com" ||
                host.endsWith(".hcaptcha.com") ||
                host == "hcaptcha.com" ||
                host.endsWith(".recaptcha.net")
            ) {
                return true
            }
            return false
        }

        /** Sets `X-Requested-With: XMLHttpRequest` on Spotify's same-origin fetch/XHR requests. */
        private const val REQUESTED_WITH_OVERRIDE_JS = """
(() => {
  if (window.__offbeatRequestedWith) return;
  window.__offbeatRequestedWith = true;
  const value = 'XMLHttpRequest';
  const sameOrigin = (url) => {
    try { return new URL(url, location.href).origin === location.origin; } catch (e) { return false; }
  };
  const originalFetch = window.fetch;
  if (originalFetch) {
    window.fetch = function (input, init) {
      const request = new Request(input, init);
      if (!sameOrigin(request.url) || request.headers.has('X-Requested-With')) {
        return originalFetch.call(this, request);
      }
      const headers = new Headers(request.headers);
      headers.set('X-Requested-With', value);
      return originalFetch.call(this, new Request(request, { headers }));
    };
  }
  const open = XMLHttpRequest.prototype.open;
  const send = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.open = function (method, url) {
    this.__offbeatSameOrigin = sameOrigin(url);
    return open.apply(this, arguments);
  };
  XMLHttpRequest.prototype.send = function () {
    if (this.__offbeatSameOrigin) {
      try { this.setRequestHeader('X-Requested-With', value); } catch (e) {}
    }
    return send.apply(this, arguments);
  };
})();
"""
    }
}
