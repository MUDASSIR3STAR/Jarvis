set -e
mkdir -p app/src/main/java/com/jarvis/app
cat > app/src/main/java/com/jarvis/app/MainActivity.kt <<'JARVIS_EOF'
package com.jarvis.app

import android.Manifest
import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.PorterDuff
import android.graphics.drawable.BitmapDrawable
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
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest

class MainActivity : Activity() {
    private lateinit var scroll: ScrollView
    private lateinit var log: TextView
    private lateinit var titleView: TextView
    private lateinit var hint: TextView
    private lateinit var cmd: EditText
    private lateinit var keyBox: EditText
    private lateinit var root: LinearLayout
    private var pausedAt = 0L

    private val names = arrayOf("English (India)", "हिन्दी", "தமிழ்", "తెలుగు", "ಕನ್ನಡ", "മലയാളം", "मराठी", "বাংলা", "ગુજરાતી", "ਪੰਜਾਬੀ")
    private val codes = arrayOf("en-IN", "hi-IN", "ta-IN", "te-IN", "kn-IN", "ml-IN", "mr-IN", "bn-IN", "gu-IN", "pa-IN")
    private val themeNames = arrayOf("Dark HUD", "Green Matrix", "Deep Blue", "Pure Black", "Crimson", "Light")
    private val themeBg = intArrayOf(
        Color.parseColor("#070D14"), Color.parseColor("#04120A"), Color.parseColor("#08122B"),
        Color.parseColor("#000000"), Color.parseColor("#14070A"), Color.parseColor("#EEF4F9")
    )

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
        applyBackground()
        unlock()
    }

    private fun buildUi() {
        scroll = ScrollView(this)
        root = LinearLayout(this)
        root.orientation = LinearLayout.VERTICAL
        root.setPadding(dp(16), dp(36), dp(16), dp(24))
        scroll.addView(root)
        setContentView(scroll)

        titleView = TextView(this)
        titleView.text = "JARVIS"
        titleView.textSize = 30f
        root.addView(titleView)

        hint = TextView(this)
        hint.text = "Jarvis starts listening by itself. Just say \"Jarvis\" to wake me and \"bye\" to sleep."
        root.addView(hint)

        root.addView(btn("Start Jarvis") {
            Prefs.put(this, "auto", "on")
            startJarvis()
        })
        root.addView(btn("Stop Jarvis") {
            Prefs.put(this, "auto", "off")
            stopService(Intent(this, JarvisService::class.java))
            Voice.log("Jarvis stopped.")
        })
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
                    Toast.makeText(this@MainActivity, "Tap Stop then Start Jarvis to change listening language", Toast.LENGTH_SHORT).show()
                }
            }

            override fun onNothingSelected(p: AdapterView<*>?) {}
        }
        root.addView(sp)

        val themeLabel = TextView(this)
        themeLabel.text = "Background"
        root.addView(themeLabel)
        val ts = Spinner(this)
        ts.adapter = ArrayAdapter(this, android.R.layout.simple_spinner_dropdown_item, themeNames)
        ts.setSelection(Prefs.get(this, "theme", "0").toIntOrNull() ?: 0)
        ts.onItemSelectedListener = object : AdapterView.OnItemSelectedListener {
            override fun onItemSelected(p: AdapterView<*>?, v: View?, pos: Int, id: Long) {
                if (Prefs.get(this@MainActivity, "theme", "0") != pos.toString() || Prefs.get(this@MainActivity, "bg") == "photo") {
                    if (Prefs.get(this@MainActivity, "theme", "0") != pos.toString()) {
                        Prefs.put(this@MainActivity, "theme", pos.toString())
                        Prefs.put(this@MainActivity, "bg", "color")
                        applyBackground()
                    }
                }
            }

            override fun onNothingSelected(p: AdapterView<*>?) {}
        }
        root.addView(ts)
        root.addView(btn("Choose a photo as background") {
            val i = Intent(Intent.ACTION_GET_CONTENT)
            i.type = "image/*"
            try {
                startActivityForResult(i, 200)
            } catch (e: Exception) {
                Toast.makeText(this, "No gallery app found", Toast.LENGTH_SHORT).show()
            }
        })
        root.addView(btn("Use colour background again") {
            Prefs.put(this, "bg", "color")
            applyBackground()
        })

        keyBox = EditText(this)
        keyBox.hint = "Claude API key (optional)"
        keyBox.inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
        keyBox.setText(Prefs.get(this, "key"))
        root.addView(keyBox)
        root.addView(btn("Save API key") {
            Prefs.put(this, "key", keyBox.text.toString().trim())
            Toast.makeText(this, "Saved", Toast.LENGTH_SHORT).show()
        })

        cmd = EditText(this)
        cmd.hint = "Type a command"
        root.addView(cmd)
        root.addView(btn("Go") {
            val t = cmd.text.toString()
            cmd.setText("")
            if (t.isNotBlank()) Brain.handle(this, t)
        })
        root.addView(btn("Speak one command") { speakOnce() })

        log = TextView(this)
        log.setPadding(0, dp(16), 0, 0)
        root.addView(log)
    }

    private fun applyBackground() {
        val idx = (Prefs.get(this, "theme", "0").toIntOrNull() ?: 0).coerceIn(0, themeBg.size - 1)
        var photo = false
        if (Prefs.get(this, "bg") == "photo") {
            val f = File(filesDir, "bg.jpg")
            if (f.exists()) {
                try {
                    val bmp = BitmapFactory.decodeFile(f.absolutePath)
                    if (bmp != null) {
                        val d = BitmapDrawable(resources, bmp)
                        d.setColorFilter(Color.argb(160, 0, 0, 0), PorterDuff.Mode.SRC_ATOP)
                        scroll.background = d
                        root.setBackgroundColor(Color.TRANSPARENT)
                        photo = true
                    }
                } catch (e: Exception) {
                }
            }
        }
        if (!photo) {
            scroll.setBackgroundColor(themeBg[idx])
            root.setBackgroundColor(themeBg[idx])
        }
        val light = !photo && idx == 5
        val fg = if (light) Color.parseColor("#10202E") else Color.parseColor("#DBE9F5")
        val mute = if (light) Color.parseColor("#58728A") else Color.parseColor("#9FB4C7")
        val accent = if (light) Color.parseColor("#067E8E") else Color.parseColor("#27D3E6")
        titleView.setTextColor(accent)
        hint.setTextColor(mute)
        log.setTextColor(fg)
        cmd.setTextColor(fg)
        cmd.setHintTextColor(mute)
        keyBox.setTextColor(fg)
        keyBox.setHintTextColor(mute)
    }

    private fun savePhoto(uri: Uri) {
        try {
            val bounds = BitmapFactory.Options()
            bounds.inJustDecodeBounds = true
            contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
            var sample = 1
            while (bounds.outWidth / sample > 1400 || bounds.outHeight / sample > 1400) sample *= 2
            val opts = BitmapFactory.Options()
            opts.inSampleSize = sample
            val bmp: Bitmap? = contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, opts) }
            if (bmp == null) {
                Toast.makeText(this, "Could not read that picture", Toast.LENGTH_SHORT).show()
                return
            }
            FileOutputStream(File(filesDir, "bg.jpg")).use { bmp.compress(Bitmap.CompressFormat.JPEG, 85, it) }
            Prefs.put(this, "bg", "photo")
            applyBackground()
        } catch (e: Exception) {
            Toast.makeText(this, "Could not use that picture", Toast.LENGTH_SHORT).show()
        }
    }

    private fun startJarvis() {
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            Toast.makeText(this, "Grant permissions first", Toast.LENGTH_LONG).show()
            return
        }
        startForegroundService(Intent(this, JarvisService::class.java))
        Voice.log("Jarvis is listening. Say \"Jarvis\".")
    }

    // Hands-free: Jarvis starts by itself every time the app opens.
    private fun autoStart() {
        if (Prefs.get(this, "auto") == "off") return
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) return
        if (!JarvisService.isRunning) startJarvis()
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

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        autoStart()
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
        if (requestCode == 200 && resultCode == RESULT_OK) {
            val u = data?.data
            if (u != null) savePhoto(u)
        }
    }

    private fun hash(p: String): String =
        MessageDigest.getInstance("SHA-256").digest(("jarvis$p").toByteArray()).joinToString("") { "%02x".format(it) }

    private fun opened() {
        root.visibility = View.VISIBLE
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) askPermissions()
        else autoStart()
    }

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
                        opened()
                    } else {
                        unlock()
                    }
                } else if (hash(p) == stored) {
                    opened()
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
