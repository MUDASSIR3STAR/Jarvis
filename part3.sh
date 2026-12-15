mkdir -p app/src/main/java/com/jarvis/app
cat > app/src/main/java/com/jarvis/app/JarvisService.kt <<'JARVIS_EOF'
package com.jarvis.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer

// Always-listening wake word loop: say "Jarvis" to wake, "bye" to sleep.
class JarvisService : Service(), RecognitionListener {
    private var recognizer: SpeechRecognizer? = null
    private val handler = Handler(Looper.getMainLooper())
    private var awake = false
    private var running = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        nm.createNotificationChannel(NotificationChannel("jarvis", "Jarvis", NotificationManager.IMPORTANCE_LOW))
        val n = Notification.Builder(this, "jarvis")
            .setContentTitle("Jarvis is listening")
            .setContentText("Say Jarvis to wake me")
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .build()
        startForeground(1, n)
        Voice.init(this)
        Voice.lang = Prefs.get(this, "lang", "en-IN")
        running = true
        listen()
        return START_STICKY
    }

    private fun listen() {
        if (!running) return
        handler.post {
            try {
                recognizer?.destroy()
                val r = SpeechRecognizer.createSpeechRecognizer(this)
                r.setRecognitionListener(this)
                val i = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                i.putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                i.putExtra(RecognizerIntent.EXTRA_LANGUAGE, Voice.lang)
                i.putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
                i.putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, false)
                recognizer = r
                r.startListening(i)
            } catch (e: Exception) {
                handler.postDelayed({ listen() }, 3000)
            }
        }
    }

    private fun process(text: String) {
        if (Voice.speaking) return
        val low = text.lowercase()
        val wake = Regex("""jarvis|जार्विस|जारविस|ஜார்விஸ்|జార్విస్""")
        val bye = Regex("""\b(bye|goodbye|good bye)\b|बाय|अलविदा""")
        if (!awake) {
            if (wake.containsMatchIn(low)) {
                awake = true
                val rest = wake.replace(low, "").trim(' ', ',', '.')
                Voice.say("Yes sir.")
                if (rest.isNotEmpty()) Brain.handle(this, rest)
            }
            return
        }
        if (bye.containsMatchIn(low)) {
            awake = false
            Voice.say("Goodbye sir.")
            return
        }
        Brain.handle(this, wake.replace(low, "").trim())
    }

    override fun onResults(results: Bundle?) {
        val t = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()
        if (!t.isNullOrBlank()) process(t)
        handler.postDelayed({ listen() }, 500)
    }

    override fun onError(error: Int) {
        val delay = if (error == SpeechRecognizer.ERROR_RECOGNIZER_BUSY) 2500L else 800L
        handler.postDelayed({ listen() }, delay)
    }

    override fun onReadyForSpeech(params: Bundle?) {}
    override fun onBeginningOfSpeech() {}
    override fun onRmsChanged(rmsdB: Float) {}
    override fun onBufferReceived(buffer: ByteArray?) {}
    override fun onEndOfSpeech() {}
    override fun onPartialResults(partialResults: Bundle?) {}
    override fun onEvent(eventType: Int, params: Bundle?) {}

    override fun onDestroy() {
        running = false
        handler.removeCallbacksAndMessages(null)
        recognizer?.destroy()
        super.onDestroy()
    }
}

// Lets Jarvis read new WhatsApp, Gmail and SMS notifications aloud on request.
class NotifService : NotificationListenerService() {
    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        val apps = mapOf(
            "com.whatsapp" to "WhatsApp",
            "com.google.android.gm" to "Gmail",
            "com.google.android.apps.messaging" to "Messages",
            "com.android.mms" to "Messages"
        )
        val app = apps[sbn.packageName] ?: return
        val e = sbn.notification.extras
        val title = e.getCharSequence("android.title")?.toString() ?: return
        val text = e.getCharSequence("android.text")?.toString() ?: ""
        NotifStore.add("$app from $title: $text")
    }
}
JARVIS_EOF
mkdir -p app/src/main/java/com/jarvis/app
cat > app/src/main/java/com/jarvis/app/MainActivity.kt <<'JARVIS_EOF'
package com.jarvis.app

import android.Manifest
import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.net.Uri
import android.os.Bundle
import android.provider.Settings
import android.speech.RecognizerIntent
import android.text.InputType
import android.view.View
import android.widget.AdapterView
import android.widget.ArrayAdapter
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.Spinner
import android.widget.TextView
import android.widget.Toast
import java.security.MessageDigest

class MainActivity : Activity() {
    private lateinit var scroll: ScrollView
    private lateinit var log: TextView
    private lateinit var root: LinearLayout
    private var pausedAt = 0L

    private val names = arrayOf("English (India)", "हिन्दी", "தமிழ்", "తెలుగు", "ಕನ್ನಡ", "മലയാളം", "मराठी", "বাংলা", "ગુજરાતી", "ਪੰਜਾਬੀ")
    private val codes = arrayOf("en-IN", "hi-IN", "ta-IN", "te-IN", "kn-IN", "ml-IN", "mr-IN", "bn-IN", "gu-IN", "pa-IN")

    private fun dp(n: Int) = (n * resources.displayMetrics.density).toInt()

    private fun btn(label: String, onClick: () -> Unit): Button {
        val b = Button(this)
        b.text = label
        b.isAllCaps = false
        b.setOnClickListener { onClick() }
        return b
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Voice.init(this)
        Voice.lang = Prefs.get(this, "lang", "en-IN")
        buildUi()
        unlock()
    }

    private fun buildUi() {
        scroll = ScrollView(this)
        root = LinearLayout(this)
        root.orientation = LinearLayout.VERTICAL
        root.setPadding(dp(16), dp(36), dp(16), dp(24))
        root.setBackgroundColor(Color.parseColor("#070D14"))
        scroll.setBackgroundColor(Color.parseColor("#070D14"))
        scroll.addView(root)
        setContentView(scroll)

        val title = TextView(this)
        title.text = "JARVIS"
        title.textSize = 30f
        title.setTextColor(Color.parseColor("#27D3E6"))
        root.addView(title)

        val hint = TextView(this)
        hint.text = "Tap Start, then say \"Jarvis\" to wake me and \"bye\" to sleep."
        hint.setTextColor(Color.parseColor("#7F97AD"))
        root.addView(hint)

        val start = btn("Start Jarvis (always listening)") { startJarvis() }
        root.addView(start)
        root.addView(btn("Stop Jarvis") { stopService(Intent(this, JarvisService::class.java)); Voice.log("Jarvis stopped.") })
        root.addView(btn("1. Grant permissions") { askPermissions() })
        root.addView(btn("2. Allow display over apps (needed to open apps by voice)") {
            startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName")))
        })
        root.addView(btn("3. Allow notification access (read WhatsApp, Gmail)") {
            startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
        })
        root.addView(btn("4. Keep running in background (battery)") {
            startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
        })

        val sp = Spinner(this)
        sp.adapter = ArrayAdapter(this, android.R.layout.simple_spinner_dropdown_item, names)
        sp.setSelection(codes.indexOf(Voice.lang).coerceAtLeast(0))
        sp.onItemSelectedListener = object : AdapterView.OnItemSelectedListener {
            override fun onItemSelected(p: AdapterView<*>?, v: View?, pos: Int, id: Long) {
                if (Voice.lang != codes[pos]) {
                    Voice.lang = codes[pos]
                    Prefs.put(this@MainActivity, "lang", codes[pos])
                    Voice.apply()
                    Toast.makeText(this@MainActivity, "Restart Jarvis to change listening language", Toast.LENGTH_SHORT).show()
                }
            }

            override fun onNothingSelected(p: AdapterView<*>?) {}
        }
        root.addView(sp)

        val key = EditText(this)
        key.hint = "Claude API key (for AI answers and auto coding)"
        key.setTextColor(Color.WHITE)
        key.setHintTextColor(Color.parseColor("#7F97AD"))
        key.inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
        key.setText(Prefs.get(this, "key"))
        root.addView(key)
        root.addView(btn("Save API key") { Prefs.put(this, "key", key.text.toString().trim()); Toast.makeText(this, "Saved", Toast.LENGTH_SHORT).show() })

        val cmd = EditText(this)
        cmd.hint = "Type a command"
        cmd.setTextColor(Color.WHITE)
        cmd.setHintTextColor(Color.parseColor("#7F97AD"))
        root.addView(cmd)
        root.addView(btn("Go") { val t = cmd.text.toString(); cmd.setText(""); if (t.isNotBlank()) Brain.handle(this, t) })
        root.addView(btn("Speak one command") { speakOnce() })

        log = TextView(this)
        log.setTextColor(Color.parseColor("#DBE9F5"))
        log.setPadding(0, dp(16), 0, 0)
        root.addView(log)
    }

    private fun startJarvis() {
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            Toast.makeText(this, "Grant permissions first", Toast.LENGTH_LONG).show()
            return
        }
        startForegroundService(Intent(this, JarvisService::class.java))
        Voice.log("Jarvis is listening. Say \"Jarvis\".")
    }

    private fun askPermissions() {
        requestPermissions(
            arrayOf(
                Manifest.permission.RECORD_AUDIO,
                Manifest.permission.CALL_PHONE,
                Manifest.permission.ANSWER_PHONE_CALLS,
                Manifest.permission.READ_PHONE_STATE,
                Manifest.permission.READ_CONTACTS,
                Manifest.permission.SEND_SMS,
                "android.permission.POST_NOTIFICATIONS"
            ), 1
        )
    }

    private fun speakOnce() {
        val i = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
        i.putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
        i.putExtra(RecognizerIntent.EXTRA_LANGUAGE, Voice.lang)
        try {
            startActivityForResult(i, 100)
        } catch (e: Exception) {
            Toast.makeText(this, "Speech recognition is not available", Toast.LENGTH_LONG).show()
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 100 && resultCode == RESULT_OK) {
            val r = data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
            val t = r?.firstOrNull()
            if (t != null) Brain.handle(this, t)
        }
    }

    private fun hash(p: String): String =
        MessageDigest.getInstance("SHA-256").digest(("jarvis$p").toByteArray()).joinToString("") { "%02x".format(it) }

    private fun unlock() {
        root.visibility = View.INVISIBLE
        val stored = Prefs.get(this, "pin")
        val et = EditText(this)
        et.inputType = InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_VARIATION_PASSWORD
        AlertDialog.Builder(this)
            .setTitle(if (stored.isEmpty()) "Set a PIN (4+ digits)" else "Enter PIN")
            .setView(et)
            .setCancelable(false)
            .setPositiveButton("OK") { _, _ ->
                val p = et.text.toString()
                if (stored.isEmpty()) {
                    if (p.length >= 4) {
                        Prefs.put(this, "pin", hash(p))
                        root.visibility = View.VISIBLE
                    } else {
                        unlock()
                    }
                } else if (hash(p) == stored) {
                    root.visibility = View.VISIBLE
                } else {
                    finish()
                }
            }
            .show()
    }

    override fun onResume() {
        super.onResume()
        if (pausedAt != 0L && System.currentTimeMillis() - pausedAt > 120000) unlock()
        log.text = Voice.history().joinToString("\n\n")
        Voice.onLog = { s ->
            log.append(s + "\n\n")
            scroll.post { scroll.fullScroll(View.FOCUS_DOWN) }
        }
    }

    override fun onPause() {
        super.onPause()
        pausedAt = System.currentTimeMillis()
        Voice.onLog = null
    }
}
JARVIS_EOF