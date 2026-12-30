package com.altrobyte.altron

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.PixelFormat
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.ContactsContract
import org.json.JSONArray
import android.util.Log
import android.view.Gravity
import android.view.WindowManager
import android.webkit.JavascriptInterface
import android.webkit.PermissionRequest
import android.webkit.WebChromeClient
import android.webkit.WebView
import android.widget.FrameLayout
import org.json.JSONObject
import org.vosk.Model
import org.vosk.Recognizer
import org.vosk.android.RecognitionListener
import org.vosk.android.SpeechService
import org.vosk.android.StorageService
import java.net.HttpURLConnection
import java.net.URL

/** Jarvis, the founder's assistant, on the phone, all of it in one place (named Jarvis on 25 Oct 2026; the learners'
 *  trainer stays Altron).
 *
 *  Listening: Vosk, offline, Indian English model in assets/model-en-in. Saying "Jarvis" wakes it (founder: also
 *  "Jarvish", "Jaarvis", with or without "hey"). The grammar holds "jarvis" plus look-alike words (service, Travis,
 *  nervous, harvest, serve, office, purpose): those sounds land on their own word instead of on "jarvis", and a wake
 *  needs "jarvis" at confidence 0.8 or more. In tests every Jarvis / Jarvish / Jaarvis / Hey Jarvis woke it and none of
 *  service, Travis, nervous, harvest, serve, "call Ravi" did. Adding near-twins (jervis, jarvi) split the confidence and
 *  lost the real word, so they are left out.
 *
 *  Talking: on a wake the microphone is let go and a see-through circular orb (OrbView, founder 21 Nov: "transparent
 *  futuristic circular") appears over any app (a system overlay, so it stays when the founder moves between apps). It
 *  sits top right at first; drag it anywhere and it stays there next time. Under the orb, out of sight, one WebView
 *  runs Altron's live voice page in founder mode. Only one: a second wake while talking does nothing. When the page
 *  rests (5 s of quiet) or the orb is tapped, the WebView is destroyed (the voice and its bill stop with it) and
 *  listening starts again.
 *
 *  A tap on the orb ends the talk and listening goes on (founder, 25 Oct: after closing, "Jarvis" must still wake it).
 *  Off: Stop in the notification, or swiping the app away, ends everything: no listening, no voice. */
class WakeService : Service(), RecognitionListener {
    companion object {
        const val ACTION_TALK = "com.altrobyte.altron.TALK"
        const val ACTION_STOP = "com.altrobyte.altron.STOP"
        const val ACTION_CALLS = "com.altrobyte.altron.CALLS"
        private const val CHANNEL = "altron_listening"
        private const val NOTE_ID = 7
        // 10 Dec 2026: renamed Altron. "altron" is not in the model's words, so it is heard as "all tron" / "al tron";
        // look-alikes (electron, patron, control, metro, petrol, throne, turn, train, ultra, alter) catch the near sounds,
        // and both words need 0.88 so talk in the room does not wake it.
        private const val GRAMMAR = "[\"jarvis\", \"jervis\", \"davis\", \"travis\", \"all tron\", \"al tron\", \"ul tron\", \"el tron\", \"electron\", " +
            "\"control\", \"metro\", \"petrol\", \"throne\", \"turn\", \"train\", \"alter\", \"all\", \"service\", " +
            "\"nervous\", \"harvest\", \"serve\", \"office\", \"purpose\", \"[unk]\"]"
        private const val MIN_CONF = 0.65
        private val ONE_WORD = setOf("jarvis", "jervis", "davis", "travis", "electron")   // Jarvis / Jaarvis / Javis, Eltron
        private val FIRST = setOf("all", "al", "ul", "el")           // "Altron", "Ultron", "Eltron" = first + "tron"
        private const val PAGE = "https://altrobytelab.com/live/v2/index.html?founder=1&lang=hi&compact=1&autostart=1"
        @Volatile var running = false
    }

    private val main = Handler(Looper.getMainLooper())
    private var model: Model? = null
    private var speech: SpeechService? = null
    private var strip: FrameLayout? = null
    private var glow: OrbView? = null
    private var web: WebView? = null
    private var talkWhenReady = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        running = true
        goForeground()
        val f = android.content.IntentFilter(android.telephony.TelephonyManager.ACTION_PHONE_STATE_CHANGED)
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(rings, f, Context.RECEIVER_EXPORTED) else registerReceiver(rings, f)
        StorageService.unpack(this, "model-en-in", "model",
            { m -> model = m; if (talkWhenReady) talk() else listen() },
            { e -> Log.w("Altron", "wake model not ready: ${e.message}") })
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        intent?.getStringExtra("key")?.let { k ->
            getSharedPreferences("altron", MODE_PRIVATE).edit()
                .putString("key", k).putString("api", intent.getStringExtra("api") ?: "").apply()
        }
        // 31 Dec 2026 (founder): a name of the user's own to call Altron by, set in the app's settings
        intent?.getStringExtra("wake")?.let { w ->
            val clean = w.lowercase().replace(Regex("[^a-z ]"), " ").trim().replace(Regex(" +"), " ")
            val p = getSharedPreferences("altron", MODE_PRIVATE)
            if (clean != (p.getString("wake", "") ?: "")) {
                p.edit().putString("wake", clean).apply()
                if (speech != null) { quiet(); listen() }   // hear the new name from now on
            }
        }
        // the plain "Sir, aapka phone aa raha hai" ready before any ring, so the first words come at once
        if (!voiceFile("").exists()) Thread { fetchVoice("") }.start()
        when (intent?.action) {
            ACTION_STOP -> { off(); return START_NOT_STICKY }
            ACTION_CALLS -> {
                val p = getSharedPreferences("altron", MODE_PRIVATE)
                p.edit().putBoolean("announce_calls", !callsOn()).apply()
                if (!callsOn()) callOver()
                goForeground()                     // the button shows the new state
                return START_STICKY
            }
            ACTION_TALK -> if (model == null) talkWhenReady = true else talk()
        }
        return START_STICKY
    }

    /** Swiping the app away is the founder saying "off". */
    override fun onTaskRemoved(rootIntent: Intent?) {
        off()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        running = false
        try { unregisterReceiver(rings) } catch (_: Exception) {}
        player?.release(); player = null
        quiet()
        endTalk()
        model?.close()
        super.onDestroy()
    }

    private fun off() {
        endTalk()
        quiet()
        stopForeground(true)
        stopSelf()
    }

    // ── listening ──

    private fun listen() {
        val m = model ?: return
        if (speech != null || web != null || inCall) return
        try {
            val r = Recognizer(m, 16000.0f, grammar()).apply { setWords(true) }
            speech = SpeechService(r, 16000.0f).also { it.startListening(this) }
        } catch (e: Exception) {
            // The voice page that just closed can hold the microphone a moment longer: try again shortly.
            Log.w("Altron", "could not listen yet: ${e.message}")
            quiet()
            main.postDelayed({ listen() }, 1500)
        }
    }

    private fun quiet() {
        speech?.stop()
        speech?.shutdown()
        speech = null
    }

    private fun heard(json: String?) {
        val words = try { JSONObject(json ?: "{}").optJSONArray("result") } catch (e: Exception) { null } ?: return
        for (i in 0 until words.length()) {
            val w = words.getJSONObject(i)
            val a = if (i > 0) words.getJSONObject(i - 1) else null
            val one = w.optString("word") in ONE_WORD && w.optDouble("conf") >= MIN_CONF
            val two = a != null && a.optString("word") in FIRST && w.optString("word") == "tron" &&
                a.optDouble("conf") >= MIN_CONF && w.optDouble("conf") >= MIN_CONF
            if (one || two || custom(words, i)) {
                main.post { talk() }
                return
            }
        }
    }

    /** The custom name's words, from the settings ("" when none). Altron and Jarvis keep working beside it. */
    private fun wakeWords(): List<String> =
        (getSharedPreferences("altron", MODE_PRIVATE).getString("wake", "") ?: "").split(" ").filter { it.length >= 2 }

    /** The fixed grammar plus the custom name's words. A word the offline model does not know is dropped by Vosk, so a
     *  rare name may not wake it: the settings screen says to pick a common English-sounding name in that case. */
    private fun grammar(): String {
        val extra = wakeWords().filter { !GRAMMAR.contains("\"$it\"") }
        if (extra.isEmpty()) return GRAMMAR
        return GRAMMAR.dropLast(1) + extra.joinToString("") { ", \"$it\"" } + "]"
    }

    /** Word i ends the custom name, every word of it heard in order at MIN_CONF or more. */
    private fun custom(words: org.json.JSONArray, i: Int): Boolean {
        val name = wakeWords()
        if (name.isEmpty() || i + 1 < name.size) return false
        for (k in name.indices) {
            val w = words.getJSONObject(i - name.size + 1 + k)
            if (w.optString("word") != name[k] || w.optDouble("conf") < MIN_CONF) return false
        }
        return true
    }

    override fun onResult(hypothesis: String?) = heard(hypothesis)
    override fun onFinalResult(hypothesis: String?) = heard(hypothesis)
    override fun onPartialResult(hypothesis: String?) {}
    override fun onError(exception: Exception?) { quiet(); main.postDelayed({ listen() }, 1500) }
    override fun onTimeout() { quiet(); listen() }

    // ── talking ──

    // Backstop (21 Nov 2026): the page rests by itself after 25 s without words, but on one phone it never did and the
    // talk stayed open for 20 minutes in call mode. With no "talk" from the page for 45 s, the app ends it itself.
    private var lastLife = 0L
    private val watchdog = object : Runnable {
        override fun run() {
            if (strip == null) return
            if (System.currentTimeMillis() - lastLife > 45000) { endTalk(); main.postDelayed({ listen() }, 800); return }
            main.postDelayed(this, 5000)
        }
    }

    private fun talk() {
        talkWhenReady = false
        if (inCall) return                         // never during a phone call
        if (web != null) return                    // already talking: one voice only
        lastLife = System.currentTimeMillis()
        main.removeCallbacks(watchdog); main.postDelayed(watchdog, 5000)
        quiet()                                    // the voice page needs the microphone now
        showStrip()
        val prefs = getSharedPreferences("altron", MODE_PRIVATE)
        val key = prefs.getString("key", "") ?: ""
        val api = prefs.getString("api", "") ?: ""
        Thread {
            val token = try {
                val c = URL("$api/founder/key-login").openConnection() as HttpURLConnection
                c.requestMethod = "POST"
                c.setRequestProperty("X-Founder-Key", key)
                c.connectTimeout = 15000; c.readTimeout = 15000
                if (c.responseCode == 200) JSONObject(c.inputStream.bufferedReader().readText()).optString("token") else null
            } catch (e: Exception) { null }
            main.post {
                if (strip == null) return@post     // closed meanwhile
                if (token.isNullOrEmpty()) { glow?.problem = true; main.postDelayed({ endTalk(); listen() }, 4000); return@post }
                openVoice(token)
            }
        }.start()
    }

    @SuppressLint("SetJavaScriptEnabled", "JavascriptInterface")
    private fun openVoice(token: String) {
        val box = strip ?: return
        val w = WebView(this)
        w.settings.javaScriptEnabled = true
        w.settings.domStorageEnabled = true
        w.settings.mediaPlaybackRequiresUserGesture = false
        w.webChromeClient = object : WebChromeClient() {
            override fun onPermissionRequest(request: PermissionRequest) = request.grant(request.resources)
        }
        w.addJavascriptInterface(object {
            @JavascriptInterface
            fun postMessage(s: String) {
                val m = try { JSONObject(s) } catch (e: Exception) { return }
                if (m.optString("type") != "state") return
                val st = m.optString("state")
                Log.i("Altron", "page state: $st")
                main.post {
                    if (st == "paused" || st == "error" || st == "out_of_minutes") { endTalk(); main.postDelayed({ listen() }, 800) }
                    else {
                        glow?.speaking = st == "talk"
                        if (st == "talk") lastLife = System.currentTimeMillis()
                    }
                }
            }

            /** Altron asked to phone someone: a number, or a name from the contacts. Answers what happened, for Altron
             *  to say. One match calls at once; several come back as names for Altron to ask which. */
            @JavascriptInterface
            fun call(name: String, phone: String): String = placeCall(name.trim(), phone.trim())
        }, "AltronHost")
        w.alpha = 0.01f                            // the voice page runs out of sight, under the light
        box.addView(w, 0, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        w.loadUrl("$PAGE#t=${Uri.encode(token)}")
        web = w
    }

    private fun placeCall(name: String, phone: String): String {
        if (checkSelfPermission(android.Manifest.permission.CALL_PHONE) != android.content.pm.PackageManager.PERMISSION_GRANTED)
            return JSONObject().put("error", "Calls are not allowed for Altron yet. Open the Altron app once to allow them.").toString()
        var number = phone.filter { it.isDigit() || it == '+' }
        var who = name
        if (number.length < 6) {
            if (name.isEmpty()) return JSONObject().put("error", "Say whom to call.").toString()
            if (checkSelfPermission(android.Manifest.permission.READ_CONTACTS) != android.content.pm.PackageManager.PERMISSION_GRANTED)
                return JSONObject().put("error", "Altron cannot read the contacts yet. Open the Altron app once to allow it.").toString()
            val found = linkedMapOf<String, String>()          // name -> first number
            contentResolver.query(ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                arrayOf(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME, ContactsContract.CommonDataKinds.Phone.NUMBER),
                "${ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME} LIKE ?", arrayOf("%$name%"),
                "${ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME} ASC")?.use { c ->
                while (c.moveToNext() && found.size < 8) {
                    val n = c.getString(0) ?: continue
                    if (!found.containsKey(n)) found[n] = c.getString(1) ?: ""
                }
            }
            val exact = found.keys.firstOrNull { it.equals(name, ignoreCase = true) }
            when {
                found.isEmpty() -> return JSONObject().put("found", 0).put("say", "No contact named $name.").toString()
                exact == null && found.size > 1 -> return JSONObject().put("found", found.size)
                    .put("ask_which", JSONArray(found.keys.take(5))).toString()
            }
            who = exact ?: found.keys.first()
            number = found[who]!!.filter { it.isDigit() || it == '+' }
        }
        main.post {
            endTalk()                               // the call needs the microphone; listening comes back after
            startActivity(Intent(Intent.ACTION_CALL, Uri.parse("tel:$number")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            main.postDelayed({ listen() }, 3000)
        }
        return JSONObject().put("calling", who.ifEmpty { number }).toString()
    }

    // ── who is calling (founder: "Sir, Ravi ka phone aa raha hai" the moment the phone rings, instead of the ringtone) ──
    // Rebuilt 21 Nov 2026 from how the lost version worked: instant, the ringtone silent while Jarvis speaks it (again
    // every few seconds until the call is answered or ends), and "Calls" on/off in the notification. The ring's number
    // comes with READ_PHONE_STATE + READ_CALL_LOG, the name from the contacts. Each voice is kept on the phone, so a name
    // heard once plays at once; the plain "Sir, aapka phone aa raha hai" is fetched ahead and covers a new name until its
    // own voice arrives. Muting the ring needs Do Not Disturb access (asked once by the app).

    private var player: android.media.MediaPlayer? = null
    @Volatile private var inCall = false
    @Volatile private var ringing = false
    private var ringMuted = false
    private var lastRing = ""
    private var lastRingAt = 0L
    private var ringName = ""
    private var plays = 0
    private var token = ""
    private var tokenAt = 0L

    private fun callsOn() = getSharedPreferences("altron", MODE_PRIVATE).getBoolean("announce_calls", true)

    private val rings = object : android.content.BroadcastReceiver() {
        override fun onReceive(ctx: Context, i: Intent) {
            when (i.getStringExtra(android.telephony.TelephonyManager.EXTRA_STATE)) {
                android.telephony.TelephonyManager.EXTRA_STATE_IDLE -> {
                    callOver()
                    if (inCall) { inCall = false; main.postDelayed({ listen() }, 2000) }
                    return
                }
                android.telephony.TelephonyManager.EXTRA_STATE_OFFHOOK -> {
                    inCall = true; callOver(); endTalk(); quiet()
                    return
                }
                android.telephony.TelephonyManager.EXTRA_STATE_RINGING -> {
                    // a phone call comes first: the voice and the microphone are let go (a talk left open broke calling)
                    inCall = true; endTalk(); quiet()
                    if (!callsOn()) return
                    if (!ringing) { ringing = true; plays = 0; ringName = ""; playVoice(voiceFile("")) }
                }
                else -> return
            }
            @Suppress("DEPRECATION")
            val number = i.getStringExtra(android.telephony.TelephonyManager.EXTRA_INCOMING_NUMBER) ?: return
            val now = System.currentTimeMillis()
            if (number == lastRing && now - lastRingAt < 30000) return    // Android sends each ring more than once
            lastRing = number; lastRingAt = now
            val name = contactName(number)
            ringName = name
            val f = voiceFile(name)
            if (f.exists()) playVoice(f)                                   // a known name: straight away
            else Thread { if (fetchVoice(name)) main.post { if (ringing && player == null) playVoice(f) } }.start()
        }
    }

    private fun callOver() {
        ringing = false
        main.removeCallbacks(again)
        player?.release(); player = null
        muteRing(false)
    }

    private fun muteRing(on: Boolean) {
        if (on == ringMuted) return
        val am = getSystemService(Context.AUDIO_SERVICE) as android.media.AudioManager
        try {
            am.adjustStreamVolume(android.media.AudioManager.STREAM_RING,
                if (on) android.media.AudioManager.ADJUST_MUTE else android.media.AudioManager.ADJUST_UNMUTE, 0)
            ringMuted = on
        } catch (e: Exception) { Log.w("Altron", "ring not muted (Do Not Disturb access?): ${e.message}") }
    }

    private val again = Runnable {
        if (ringing && player == null && plays < 8) playVoice(voiceFile(ringName).takeIf { it.exists() } ?: voiceFile(""))
    }

    private fun playVoice(f: java.io.File) {
        if (!ringing || !f.exists()) return
        try {
            main.removeCallbacks(again)
            muteRing(true)                         // only once Jarvis really has something to say: else it rings as usual
            player?.release()
            player = android.media.MediaPlayer().apply {
                setAudioAttributes(android.media.AudioAttributes.Builder()
                    .setUsage(android.media.AudioAttributes.USAGE_ASSISTANT)
                    .setContentType(android.media.AudioAttributes.CONTENT_TYPE_SPEECH).build())
                setDataSource(f.absolutePath)
                setOnCompletionListener { p ->
                    p.release(); if (player === p) player = null
                    main.postDelayed(again, 1500)          // again until answered or ended, like a ringtone
                }
                prepare(); start()
            }
            plays++
        } catch (e: Exception) { Log.w("Altron", "caller voice failed: ${e.message}"); player = null }
    }

    private fun contactName(number: String): String {
        if (checkSelfPermission(android.Manifest.permission.READ_CONTACTS) != android.content.pm.PackageManager.PERMISSION_GRANTED) return ""
        return try {
            contentResolver.query(Uri.withAppendedPath(ContactsContract.PhoneLookup.CONTENT_FILTER_URI, Uri.encode(number)),
                arrayOf(ContactsContract.PhoneLookup.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) c.getString(0) ?: "" else ""
            } ?: ""
        } catch (e: Exception) { "" }
    }

    private fun voiceFile(name: String): java.io.File {
        val dir = java.io.File(filesDir, "voices").apply { mkdirs() }
        val id = java.security.MessageDigest.getInstance("SHA-1").digest(name.trim().lowercase().toByteArray())
            .joinToString("") { "%02x".format(it) }
        return java.io.File(dir, "$id.wav")
    }

    /** A sign-in for the server, kept 20 minutes so a ring does not wait for one. */
    private fun signIn(): String {
        if (token.isNotEmpty() && System.currentTimeMillis() - tokenAt < 20 * 60 * 1000) return token
        val prefs = getSharedPreferences("altron", MODE_PRIVATE)
        val key = prefs.getString("key", "") ?: ""
        val api = prefs.getString("api", "") ?: ""
        if (key.isEmpty() || api.isEmpty()) return ""
        val c = URL("$api/founder/key-login").openConnection() as HttpURLConnection
        c.requestMethod = "POST"
        c.setRequestProperty("X-Founder-Key", key)
        c.connectTimeout = 8000; c.readTimeout = 8000
        if (c.responseCode != 200) return ""
        token = JSONObject(c.inputStream.bufferedReader().readText()).optString("token"); tokenAt = System.currentTimeMillis()
        return token
    }

    /** Jarvis's voice for this caller from the server, kept on the phone. */
    private fun fetchVoice(name: String): Boolean = try {
        val t = signIn()
        val api = getSharedPreferences("altron", MODE_PRIVATE).getString("api", "") ?: ""
        if (t.isEmpty()) false else {
            val c = URL("$api/founder/caller-announcement").openConnection() as HttpURLConnection
            c.requestMethod = "POST"
            c.doOutput = true
            c.setRequestProperty("Authorization", "Bearer $t")
            c.setRequestProperty("Content-Type", "application/json")
            c.connectTimeout = 8000; c.readTimeout = 20000
            c.outputStream.use { it.write(JSONObject().put("name", name).toString().toByteArray()) }
            if (c.responseCode != 200) { Log.w("Altron", "caller voice: ${c.responseCode}"); false }
            else {
                val f = voiceFile(name)
                val tmp = java.io.File(f.path + ".part")
                c.inputStream.use { inp -> tmp.outputStream().use { inp.copyTo(it) } }
                tmp.renameTo(f)
            }
        }
    } catch (e: Exception) { Log.w("Altron", "caller voice failed: ${e.message}"); false }


    private fun endTalk() {
        main.removeCallbacks(watchdog)
        web?.let { it.loadUrl("about:blank"); it.destroy() }
        web = null
        strip?.let { try { (getSystemService(WINDOW_SERVICE) as WindowManager).removeView(it) } catch (_: Exception) {} }
        strip = null
        glow = null
    }

    // ── the orb ──

    @SuppressLint("ClickableViewAccessibility")
    private fun showStrip() {
        if (strip != null) return
        val d = resources.displayMetrics.density
        val size = (120 * d).toInt()
        val prefs = getSharedPreferences("altron", MODE_PRIVATE)
        val wm = getSystemService(WINDOW_SERVICE) as WindowManager
        val box = FrameLayout(this)
        val g = OrbView(this)
        box.addView(g, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        val type = if (Build.VERSION.SDK_INT >= 26) WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
                   else @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE
        val lp = WindowManager.LayoutParams(size, size, type,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT).apply {
            gravity = Gravity.TOP or Gravity.START
            x = prefs.getInt("orb_x", resources.displayMetrics.widthPixels - size - (12 * d).toInt())
            y = prefs.getInt("orb_y", (56 * d).toInt())
        }
        // Drag to move (the place is kept); a tap without moving ends the talk and listening goes on.
        val slop = 8 * d
        var downX = 0f; var downY = 0f; var startX = 0; var startY = 0; var moved = false
        g.setOnTouchListener { _, ev ->
            when (ev.actionMasked) {
                android.view.MotionEvent.ACTION_DOWN -> {
                    downX = ev.rawX; downY = ev.rawY; startX = lp.x; startY = lp.y; moved = false
                }
                android.view.MotionEvent.ACTION_MOVE -> {
                    val dx = ev.rawX - downX; val dy = ev.rawY - downY
                    if (moved || dx * dx + dy * dy > slop * slop) {
                        moved = true
                        lp.x = startX + dx.toInt(); lp.y = startY + dy.toInt()
                        try { wm.updateViewLayout(box, lp) } catch (_: Exception) {}
                    }
                }
                android.view.MotionEvent.ACTION_UP -> {
                    if (moved) prefs.edit().putInt("orb_x", lp.x).putInt("orb_y", lp.y).apply()
                    else { endTalk(); listen() }   // "Jarvis" still wakes it (Stop in the notification = off)
                }
            }
            true
        }
        try {
            wm.addView(box, lp)
            strip = box; glow = g
        } catch (e: Exception) {
            Log.w("Altron", "no orb (display over other apps not allowed?): ${e.message}")
        }
    }

    private fun goForeground() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "Altron listening", NotificationManager.IMPORTANCE_LOW))
        }
        val talkNow = PendingIntent.getService(this, 0, Intent(this, WakeService::class.java).setAction(ACTION_TALK),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val stop = PendingIntent.getService(this, 1, Intent(this, WakeService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE)
        val calls = PendingIntent.getService(this, 2, Intent(this, WakeService::class.java).setAction(ACTION_CALLS),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL) else @Suppress("DEPRECATION") Notification.Builder(this)
        val note = b.setContentTitle("Altron is listening")
            .setContentText("Say \"Altron\". Stop turns it off completely.")
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setOngoing(true)
            .setContentIntent(talkNow)
            .addAction(Notification.Action.Builder(null, if (callsOn()) "Calls: ON" else "Calls: OFF", calls).build())
            .addAction(Notification.Action.Builder(null, "Stop", stop).build())
            .build()
        // Android 14+ refuses a microphone service started from the background (a restart after an update): stop
        // quietly instead of crashing; opening the app starts it again.
        try {
            if (Build.VERSION.SDK_INT >= 30) startForeground(NOTE_ID, note, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
            else startForeground(NOTE_ID, note)
        } catch (e: Exception) {
            Log.w("Altron", "could not start listening in the background: ${e.message}")
            stopSelf()
        }
    }
}
