set -e
mkdir -p app/src/main
cat > app/src/main/AndroidManifest.xml <<'JARVIS_EOF'
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android">

    <uses-permission android:name="android.permission.INTERNET" />
    <uses-permission android:name="android.permission.RECORD_AUDIO" />
    <uses-permission android:name="android.permission.CALL_PHONE" />
    <uses-permission android:name="android.permission.ANSWER_PHONE_CALLS" />
    <uses-permission android:name="android.permission.READ_PHONE_STATE" />
    <uses-permission android:name="android.permission.READ_CONTACTS" />
    <uses-permission android:name="android.permission.SEND_SMS" />
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
    <uses-permission android:name="android.permission.SYSTEM_ALERT_WINDOW" />
    <uses-permission android:name="android.permission.QUERY_ALL_PACKAGES" />
    <uses-permission android:name="android.permission.WAKE_LOCK" />
    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED" />
    <uses-permission android:name="com.android.alarm.permission.SET_ALARM" />

    <uses-feature android:name="android.hardware.telephony" android:required="false" />

    <application
        android:label="Jarvis"
        android:icon="@mipmap/ic_launcher"
        android:roundIcon="@mipmap/ic_launcher"
        android:allowBackup="false"
        android:theme="@android:style/Theme.DeviceDefault.NoActionBar">

        <activity
            android:name=".MainActivity"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>

        <receiver
            android:name=".BootReceiver"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED" />
            </intent-filter>
        </receiver>

        <service
            android:name=".JarvisService"
            android:exported="false"
            android:foregroundServiceType="microphone" />

        <service
            android:name=".NotifService"
            android:exported="true"
            android:label="Jarvis"
            android:permission="android.permission.BIND_NOTIFICATION_LISTENER_SERVICE">
            <intent-filter>
                <action android:name="android.service.notification.NotificationListenerService" />
            </intent-filter>
        </service>
    </application>
</manifest>
JARVIS_EOF
mkdir -p app/src/main/res/values
cat > app/src/main/res/values/colors.xml <<'JARVIS_EOF'
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_bg">#05090A</color>
</resources>
JARVIS_EOF
mkdir -p app/src/main/res/drawable
cat > app/src/main/res/drawable/ic_fg.xml <<'JARVIS_EOF'
<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path
        android:fillColor="#0F1C17"
        android:strokeColor="#2EE59D"
        android:strokeWidth="2.5"
        android:pathData="M54,22 C41,22 33,28 31,41 L31,60 C31,71 39,80 54,87 C69,80 77,71 77,60 L77,41 C75,28 67,22 54,22 Z" />
    <path
        android:fillColor="#3CFFB0"
        android:pathData="M37,45 L51,49 L51,55 L37,51 Z" />
    <path
        android:fillColor="#3CFFB0"
        android:pathData="M71,45 L57,49 L57,55 L71,51 Z" />
    <path
        android:strokeColor="#2EE59D"
        android:strokeWidth="1.8"
        android:pathData="M54,24 L54,44 M44,70 L64,70 M46,75 L62,75 M48,80 L60,80" />
    <path
        android:strokeColor="#1E8F63"
        android:strokeWidth="1.2"
        android:pathData="M36,36 L48,32 M72,36 L60,32" />
</vector>
JARVIS_EOF
mkdir -p app/src/main/res/mipmap-anydpi-v26
cat > app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml <<'JARVIS_EOF'
<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_bg" />
    <foreground android:drawable="@drawable/ic_fg" />
</adaptive-icon>
JARVIS_EOF
mkdir -p app/src/main/java/com/jarvis/app
cat > app/src/main/java/com/jarvis/app/JarvisService.kt <<'JARVIS_EOF'
package com.jarvis.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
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
    private var wl: PowerManager.WakeLock? = null

    companion object {
        @Volatile
        var isRunning = false
    }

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
        isRunning = true
        if (wl == null) {
            val pm = getSystemService(POWER_SERVICE) as PowerManager
            wl = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "jarvis:listen")
            wl?.acquire()
        }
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
        isRunning = false
        try {
            wl?.release()
        } catch (e: Exception) {
        }
        wl = null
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

// Tries to start Jarvis after the phone restarts. Some Android versions block this; if so, open the app once.
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        if (i.action == Intent.ACTION_BOOT_COMPLETED && Prefs.get(c, "auto") != "off") {
            try {
                c.startForegroundService(Intent(c, JarvisService::class.java))
            } catch (e: Exception) {
            }
        }
    }
}
JARVIS_EOF
