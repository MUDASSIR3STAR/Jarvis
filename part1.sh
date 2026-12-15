set -e
cat > settings.gradle.kts <<'JARVIS_EOF'
pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}
dependencyResolutionManagement {
    repositories {
        google()
        mavenCentral()
    }
}
rootProject.name = "Jarvis"
include(":app")
JARVIS_EOF
cat > build.gradle.kts <<'JARVIS_EOF'
plugins {
    id("com.android.application") version "8.2.2" apply false
    id("org.jetbrains.kotlin.android") version "1.9.22" apply false
}
JARVIS_EOF
cat > gradle.properties <<'JARVIS_EOF'
org.gradle.jvmargs=-Xmx2g
android.nonTransitiveRClass=true
JARVIS_EOF
mkdir -p app
cat > app/build.gradle.kts <<'JARVIS_EOF'
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.jarvis.app"
    compileSdk = 34

    defaultConfig {
        applicationId = "com.jarvis.app"
        minSdk = 26
        targetSdk = 33
        versionCode = 1
        versionName = "1.0"
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions {
        jvmTarget = "17"
    }
}
JARVIS_EOF
mkdir -p app/src/main/java/com/jarvis/app
cat > app/src/main/java/com/jarvis/app/Voice.kt <<'JARVIS_EOF'
package com.jarvis.app

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import java.util.Locale

object Prefs {
    fun get(c: Context, k: String, d: String = ""): String =
        c.applicationContext.getSharedPreferences("jarvis", 0).getString(k, d) ?: d

    fun put(c: Context, k: String, v: String) {
        c.applicationContext.getSharedPreferences("jarvis", 0).edit().putString(k, v).apply()
    }
}

object Voice {
    private var tts: TextToSpeech? = null
    private var ready = false
    var lang: String = "en-IN"

    @Volatile
    var speaking: Boolean = false

    private val lines = ArrayList<String>()
    var onLog: ((String) -> Unit)? = null

    fun init(c: Context) {
        if (tts != null) return
        tts = TextToSpeech(c.applicationContext) { status ->
            if (status == TextToSpeech.SUCCESS) {
                ready = true
                apply()
            }
        }
        tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(utteranceId: String?) {
                speaking = true
            }

            override fun onDone(utteranceId: String?) {
                speaking = false
            }

            override fun onError(utteranceId: String?) {
                speaking = false
            }
        })
    }

    // Deep, male-style voice: lower pitch, and a male voice when the phone has one.
    fun apply() {
        val t = tts ?: return
        val loc = Locale.forLanguageTag(lang)
        t.setLanguage(loc)
        t.setPitch(0.6f)
        t.setSpeechRate(0.95f)
        try {
            val v = t.voices?.firstOrNull {
                it.locale.language == loc.language &&
                    it.name.contains("male", true) &&
                    !it.name.contains("female", true)
            }
            if (v != null) t.setVoice(v)
        } catch (e: Exception) {
        }
    }

    fun say(text: String) {
        log("Jarvis: $text")
        if (ready) {
            speaking = true
            tts?.speak(text.take(400), TextToSpeech.QUEUE_FLUSH, null, "jarvis")
        }
    }

    fun log(s: String) {
        synchronized(lines) { lines.add(s) }
        val cb = onLog
        if (cb != null) Handler(Looper.getMainLooper()).post { cb(s) }
    }

    fun history(): List<String> = synchronized(lines) { ArrayList(lines) }
}
JARVIS_EOF
mkdir -p app/src/main/java/com/jarvis/app
cat > app/src/main/java/com/jarvis/app/Ai.kt <<'JARVIS_EOF'
package com.jarvis.app

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

object Ai {
    fun key(c: Context): String = Prefs.get(c, "key").trim()

    fun ask(c: Context, prompt: String, code: Boolean) {
        val ctx = c.applicationContext
        val k = key(ctx)
        if (k.isEmpty()) {
            Voice.say("For AI answers and auto coding, open the Jarvis app and save your Claude API key.")
            return
        }
        val langName = Voice.lang
        val system = if (code) {
            "You are Jarvis, a coding assistant. Write complete, runnable code for the request. " +
                "Reply with one short sentence in the language with code $langName, then ONE fenced code block with the full program. Nothing after the code."
        } else {
            "You are Jarvis, a calm male personal assistant. Answer in the language with code $langName in at most 3 short sentences. Plain text, no markdown."
        }
        Thread {
            try {
                val body = JSONObject()
                    .put("model", "claude-sonnet-5-5")
                    .put("max_tokens", 3000)
                    .put("system", system)
                    .put("messages", JSONArray().put(JSONObject().put("role", "user").put("content", prompt)))
                val conn = URL("https://api.anthropic.com/v1/messages").openConnection() as HttpURLConnection
                conn.requestMethod = "POST"
                conn.connectTimeout = 15000
                conn.readTimeout = 90000
                conn.setRequestProperty("content-type", "application/json")
                conn.setRequestProperty("x-api-key", k)
                conn.setRequestProperty("anthropic-version", "2023-06-01")
                conn.doOutput = true
                conn.outputStream.use { it.write(body.toString().toByteArray()) }
                val status = conn.responseCode
                val stream = if (status in 200..299) conn.inputStream else conn.errorStream
                val text = stream.bufferedReader().readText()
                if (status !in 200..299) {
                    Voice.say("The AI returned error $status. Check your API key.")
                    return@Thread
                }
                val reply = JSONObject(text).getJSONArray("content").getJSONObject(0).getString("text")
                if (code) {
                    val m = Regex("""```(\w+)?\n([\s\S]*?)```""").find(reply)
                    val intro = reply.substringBefore("```").trim().ifEmpty { "Here is your code." }
                    if (m != null) {
                        val lang = m.groupValues[1].lowercase()
                        val ext = when (lang) {
                            "python" -> "py"
                            "java" -> "java"
                            "kotlin" -> "kt"
                            "javascript" -> "js"
                            else -> "txt"
                        }
                        val f = File(ctx.getExternalFilesDir(null), "jarvis_code.$ext")
                        f.writeText(m.groupValues[2].trim())
                        Voice.log(m.groupValues[2].trim())
                        Voice.say("$intro Saved as jarvis_code.$ext in the Jarvis folder.")
                    } else {
                        Voice.say(intro)
                    }
                } else {
                    Voice.say(reply)
                }
            } catch (e: Exception) {
                Voice.say("I could not reach the AI. Check your internet.")
            }
        }.start()
    }
}
JARVIS_EOF
