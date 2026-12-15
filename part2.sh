mkdir -p app/src/main/java/com/jarvis/app
cat > app/src/main/java/com/jarvis/app/Brain.kt <<'JARVIS_EOF'
package com.jarvis.app

import android.Manifest
import android.app.SearchManager
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.AlarmClock
import android.provider.ContactsContract
import android.telecom.TelecomManager
import android.telephony.SmsManager
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

object NotifStore {
    private val items = ArrayList<String>()

    fun add(s: String) {
        synchronized(items) {
            items.add(0, s)
            while (items.size > 10) items.removeAt(items.size - 1)
        }
    }

    fun recent(n: Int): List<String> = synchronized(items) { items.take(n) }
}

object Brain {

    private fun launch(c: Context, i: Intent): Boolean {
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return try {
            c.startActivity(i)
            true
        } catch (e: Exception) {
            false
        }
    }

    private fun has(c: Context, p: String) =
        c.checkSelfPermission(p) == PackageManager.PERMISSION_GRANTED

    private fun digits(s: String): String {
        val m = Regex("""[+\d][\d\s-]{5,}""").find(s)
        return m?.value?.replace(Regex("""[^+\d]"""), "") ?: ""
    }

    private fun number(c: Context, name: String): String {
        val d = digits(name)
        if (d.isNotEmpty()) return d
        if (!has(c, Manifest.permission.READ_CONTACTS)) return ""
        val uri = ContactsContract.CommonDataKinds.Phone.CONTENT_URI
        val cur = c.contentResolver.query(
            uri,
            arrayOf(ContactsContract.CommonDataKinds.Phone.NUMBER),
            ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME + " LIKE ?",
            arrayOf("%" + name.trim() + "%"),
            null
        )
        var out = ""
        if (cur != null) {
            if (cur.moveToFirst()) out = cur.getString(0).replace(Regex("""[^+\d]"""), "")
            cur.close()
        }
        return out
    }

    private fun intl(n: String): String {
        val d = n.replace(Regex("""[^\d]"""), "")
        return if (d.length == 10) "91$d" else d
    }

    // Hindi keywords mapped to the English command words used below.
    private fun norm(t: String): String {
        var s = t.lowercase(Locale.ROOT).trim()
        val map = listOf(
            "फोन करो" to "call", "कॉल करो" to "call", "कॉल" to "call", "खोलो" to "open",
            "बजाओ" to "play", "चलाओ" to "play", "खोजो" to "search", "समय" to "time",
            "फोन उठाओ" to "answer call", "कॉल काटो" to "end call"
        )
        for ((a, b) in map) s = s.replace(a, b)
        return s
    }

    fun handle(c: Context, raw: String, depth: Int = 0) {
        val ctx = c.applicationContext
        val t = norm(raw)
        if (t.isEmpty() || depth > 3) return
        if (depth == 0) Voice.log("You: $raw")
        var m: MatchResult?

        // ---- teach by voice ----
        m = Regex("""^(?:teach|learn|rule)[: ,]*(?:when i say |if i say )?(.+?)\s+(?:do|means|then)\s+(.+)$""").find(t)
        if (m != null) {
            Rules.add(ctx, m.groupValues[1].trim(), m.groupValues[2].trim())
            Voice.say("Learned. When you say ${m.groupValues[1].trim()}, I will ${m.groupValues[2].trim()}.")
            return
        }
        m = Regex("""^forget rule (.+)$""").find(t)
        if (m != null) {
            Rules.remove(ctx, m.groupValues[1].trim())
            Voice.say("Rule removed.")
            return
        }
        if (t == "list rules" || t == "show rules") {
            val r = Rules.all(ctx)
            Voice.say(if (r.isEmpty()) "You have no rules yet." else r.joinToString(". ") { it.first + " means " + it.second })
            return
        }
        for ((k, a) in Rules.all(ctx)) {
            if (t.contains(k) && t != a) {
                Voice.say("Rule: $k")
                handle(ctx, a, depth + 1)
                return
            }
        }

        // ---- calls ----
        if (Regex("""^(answer|pick up|accept)( the)?( call| phone)?$""").matches(t)) {
            try {
                (ctx.getSystemService(Context.TELECOM_SERVICE) as TelecomManager).acceptRingingCall()
                Voice.say("Call answered.")
            } catch (e: Exception) {
                Voice.say("I need the phone permission to answer calls.")
            }
            return
        }
        if (Regex("""^(end|cut|reject|hang up|decline)( the)?( call| phone)?$""").matches(t)) {
            try {
                (ctx.getSystemService(Context.TELECOM_SERVICE) as TelecomManager).endCall()
                Voice.say("Call ended.")
            } catch (e: Exception) {
                Voice.say("I need the phone permission to end calls.")
            }
            return
        }
        m = Regex("""^(?:call|dial|phone|ring)\s+(.+)$""").find(t)
        if (m != null) {
            val n = number(ctx, m.groupValues[1])
            if (n.isEmpty()) {
                Voice.say("I could not find a number for ${m.groupValues[1]}.")
                return
            }
            Voice.say("Calling ${m.groupValues[1]}.")
            if (!launch(ctx, Intent(Intent.ACTION_CALL, Uri.parse("tel:" + Uri.encode(n))))) Voice.say("Call permission is missing.")
            return
        }

        // ---- messages ----
        m = Regex("""^(?:sms|text|send sms)\s+(.+?)\s+(?:saying|say|that)\s+(.+)$""").find(t)
        if (m != null) {
            val n = number(ctx, m.groupValues[1])
            if (n.isEmpty() || !has(ctx, Manifest.permission.SEND_SMS)) {
                Voice.say("I need a number and the SMS permission.")
                return
            }
            try {
                val sm = if (android.os.Build.VERSION.SDK_INT >= 31) ctx.getSystemService(SmsManager::class.java) else SmsManager.getDefault()
                sm.sendTextMessage(n, null, m.groupValues[2], null, null)
                Voice.say("Message sent to ${m.groupValues[1]}.")
            } catch (e: Exception) {
                Voice.say("The message could not be sent.")
            }
            return
        }
        m = Regex("""^(?:whatsapp|send whatsapp|message)\s+(?:to\s+)?(.+?)\s+(?:saying|say|that)\s+(.+)$""").find(t)
        if (m != null) {
            val n = number(ctx, m.groupValues[1])
            val url = if (n.isNotEmpty()) "https://wa.me/" + intl(n) + "?text=" + Uri.encode(m.groupValues[2]) else "https://wa.me/?text=" + Uri.encode(m.groupValues[2])
            val i = Intent(Intent.ACTION_VIEW, Uri.parse(url)).setPackage("com.whatsapp")
            if (!launch(ctx, i)) launch(ctx, Intent(Intent.ACTION_VIEW, Uri.parse(url)))
            Voice.say("WhatsApp message is ready. Tap send.")
            return
        }
        m = Regex("""^(?:email|mail|gmail|send mail|send email)\s+(?:to\s+)?(\S+@\S+)?\s*(?:subject\s+(.+?))?\s*(?:saying|body|message|that)\s+(.+)$""").find(t)
        if (m != null) {
            val i = Intent(Intent.ACTION_SENDTO, Uri.parse("mailto:"))
            i.putExtra(Intent.EXTRA_EMAIL, arrayOf(m.groupValues[1]))
            i.putExtra(Intent.EXTRA_SUBJECT, m.groupValues[2])
            i.putExtra(Intent.EXTRA_TEXT, m.groupValues[3])
            val g = Intent(i).setPackage("com.google.android.gm")
            if (!launch(ctx, g)) launch(ctx, i)
            Voice.say("Gmail draft is ready. Tap send.")
            return
        }
        if (Regex("""^(read|check)( my)?( new)? (messages|notifications)$""").matches(t)) {
            val r = NotifStore.recent(5)
            Voice.say(if (r.isEmpty()) "No new messages. Turn on notification access for Jarvis if this stays empty." else r.joinToString(". "))
            return
        }

        // ---- media, search, apps ----
        m = Regex("""^(?:play|sing)\s+(.+)$""").find(t)
        if (m != null) {
            val q = m.groupValues[1]
            val web = Intent(Intent.ACTION_VIEW, Uri.parse("https://www.youtube.com/results?search_query=" + Uri.encode(q)))
            val yt = Intent(web).setPackage("com.google.android.youtube")
            if (!launch(ctx, yt)) launch(ctx, web)
            Voice.say("Playing $q.")
            return
        }
        m = Regex("""^(?:search|google|find|look up)\s+(.+)$""").find(t)
        if (m != null) {
            val i = Intent(Intent.ACTION_WEB_SEARCH).putExtra(SearchManager.QUERY, m.groupValues[1])
            if (!launch(ctx, i)) launch(ctx, Intent(Intent.ACTION_VIEW, Uri.parse("https://www.google.com/search?q=" + Uri.encode(m.groupValues[1]))))
            Voice.say("Searching ${m.groupValues[1]}.")
            return
        }
        m = Regex("""^(?:open|launch|start)\s+(.+)$""").find(t)
        if (m != null) {
            val want = m.groupValues[1].replace(Regex("""^(the|my)\s+"""), "").trim()
            val pm = ctx.packageManager
            val app = pm.getInstalledApplications(0).firstOrNull {
                pm.getApplicationLabel(it).toString().lowercase(Locale.ROOT).contains(want) && pm.getLaunchIntentForPackage(it.packageName) != null
            }
            if (app != null) {
                launch(ctx, pm.getLaunchIntentForPackage(app.packageName)!!)
                Voice.say("Opening ${pm.getApplicationLabel(app)}.")
            } else {
                Voice.say("I could not find an app called $want.")
            }
            return
        }

        // ---- time, timers, alarms ----
        if (Regex("""\btime\b""").containsMatchIn(t) && t.length < 30) {
            Voice.say("It is " + SimpleDateFormat("h:mm a", Locale.getDefault()).format(Date()))
            return
        }
        if (Regex("""\b(date|today)\b""").containsMatchIn(t) && t.length < 30) {
            Voice.say("Today is " + SimpleDateFormat("EEEE, d MMMM yyyy", Locale.getDefault()).format(Date()))
            return
        }
        m = Regex("""timer (?:for )?(\d+)\s*(second|sec|minute|min|hour|hr)""").find(t)
        if (m != null) {
            val n = m.groupValues[1].toInt()
            val u = m.groupValues[2]
            val secs = n * (if (u.startsWith("sec")) 1 else if (u.startsWith("min")) 60 else 3600)
            val i = Intent(AlarmClock.ACTION_SET_TIMER)
                .putExtra(AlarmClock.EXTRA_LENGTH, secs)
                .putExtra(AlarmClock.EXTRA_MESSAGE, "Jarvis")
                .putExtra(AlarmClock.EXTRA_SKIP_UI, true)
            launch(ctx, i)
            Voice.say("Timer set for $n $u.")
            return
        }
        m = Regex("""alarm (?:at |for )?(\d{1,2})(?:[: ](\d{2}))?\s*(am|pm)?""").find(t)
        if (m != null) {
            var h = m.groupValues[1].toInt()
            val mi = if (m.groupValues[2].isEmpty()) 0 else m.groupValues[2].toInt()
            if (m.groupValues[3] == "pm" && h < 12) h += 12
            if (m.groupValues[3] == "am" && h == 12) h = 0
            val i = Intent(AlarmClock.ACTION_SET_ALARM)
                .putExtra(AlarmClock.EXTRA_HOUR, h)
                .putExtra(AlarmClock.EXTRA_MINUTES, mi)
                .putExtra(AlarmClock.EXTRA_MESSAGE, "Jarvis")
                .putExtra(AlarmClock.EXTRA_SKIP_UI, true)
            launch(ctx, i)
            Voice.say("Alarm set for $h:" + mi.toString().padStart(2, '0') + ".")
            return
        }

        // ---- notes ----
        m = Regex("""^(?:note|remember|save note)[: ,]+(.+)$""").find(t)
        if (m != null) {
            Prefs.put(ctx, "notes", m.groupValues[1] + "\n" + Prefs.get(ctx, "notes"))
            Voice.say("Saved.")
            return
        }
        if (t == "read notes" || t == "show notes") {
            val n = Prefs.get(ctx, "notes").trim()
            Voice.say(if (n.isEmpty()) "No notes yet." else n.lines().take(5).joinToString(". "))
            return
        }

        // ---- security: nmap command for your own network (run it in Termux) ----
        if (t.startsWith("nmap") || t.startsWith("scan") || t.contains("open ports")) {
            val tgt = Regex("""\d{1,3}(?:\.\d{1,3}){3}(?:/\d+)?""").find(t)?.value
            val cmd = if (tgt == null) "nmap -sn 192.168.1.0/24"
            else if (t.contains("vuln")) "nmap -sT -sV --script vuln -T3 $tgt"
            else if (t.contains("service") || t.contains("version")) "nmap -sT -sV -T3 $tgt"
            else "nmap -sT -T3 --top-ports 1000 $tgt"
            (ctx.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(ClipData.newPlainText("nmap", cmd))
            Voice.log("Command copied: $cmd")
            Voice.say("Nmap command copied. Paste it in Termux. Scan only your own network.")
            val tp = ctx.packageManager.getLaunchIntentForPackage("com.termux")
            if (tp != null) launch(ctx, tp)
            return
        }

        // ---- code ----
        val wantsCode = Regex("""(create|write|make|build|generate|code|program|script)""").containsMatchIn(t) &&
            Regex("""(code|program|script|clock|game|calculator|app|java|python|design)""").containsMatchIn(t)
        if (wantsCode) {
            val lang = if (t.contains("java") && !t.contains("javascript")) "java" else "python"
            if (t.contains("clock") && Ai.key(ctx).isEmpty()) {
                val code = if (lang == "java") Templates.javaClock else Templates.pyClock
                val ext = if (lang == "java") "java" else "py"
                val name = if (lang == "java") "WallClock.java" else "wall_clock.py"
                val f = File(ctx.getExternalFilesDir(null), name)
                f.writeText(code)
                Voice.log(code)
                Voice.say("Wall clock code written. Saved as $name in the Jarvis folder.")
                return
            }
            Ai.ask(ctx, raw, true)
            return
        }

        // ---- everything else goes to Claude ----
        Ai.ask(ctx, raw, false)
    }
}

object Rules {
    fun all(c: Context): List<Pair<String, String>> =
        Prefs.get(c, "rules").lines().filter { it.contains("=>") }.map {
            Pair(it.substringBefore("=>"), it.substringAfter("=>"))
        }

    private fun save(c: Context, r: List<Pair<String, String>>) {
        Prefs.put(c, "rules", r.joinToString("\n") { it.first + "=>" + it.second })
    }

    fun add(c: Context, k: String, a: String) {
        save(c, all(c).filter { it.first != k } + Pair(k, a))
    }

    fun remove(c: Context, k: String) {
        save(c, all(c).filter { it.first != k })
    }
}

object Templates {
    val pyClock = """import tkinter as tk
import math
import time

root = tk.Tk()
root.title("Wall Clock")
c = tk.Canvas(root, width=400, height=400, bg="#101820", highlightthickness=0)
c.pack()


def hand(angle, length, width, color):
    x = 200 + length * math.sin(angle)
    y = 200 - length * math.cos(angle)
    c.create_line(200, 200, x, y, width=width, fill=color, capstyle="round")


def draw():
    c.delete("all")
    c.create_oval(20, 20, 380, 380, outline="#27d3e6", width=4)
    for i in range(12):
        a = i * math.pi / 6
        c.create_line(200 + 160 * math.sin(a), 200 - 160 * math.cos(a),
                      200 + 175 * math.sin(a), 200 - 175 * math.cos(a),
                      fill="white", width=3)
    t = time.localtime()
    hand((t.tm_hour % 12 + t.tm_min / 60) * math.pi / 6, 100, 6, "white")
    hand((t.tm_min + t.tm_sec / 60) * math.pi / 30, 140, 4, "white")
    hand(t.tm_sec * math.pi / 30, 155, 2, "#ff6b6b")
    root.after(1000, draw)


draw()
root.mainloop()
"""

    val javaClock = """import javax.swing.*;
import java.awt.*;
import java.time.LocalTime;

public class WallClock extends JPanel {
    public WallClock() {
        setPreferredSize(new Dimension(400, 400));
        setBackground(new Color(16, 24, 32));
        new Timer(1000, e -> repaint()).start();
    }

    protected void paintComponent(Graphics g0) {
        super.paintComponent(g0);
        Graphics2D g = (Graphics2D) g0;
        g.setRenderingHint(RenderingHints.KEY_ANTIALIASING, RenderingHints.VALUE_ANTIALIAS_ON);
        int cx = 200, cy = 200;
        g.setColor(new Color(39, 211, 230));
        g.setStroke(new BasicStroke(4));
        g.drawOval(20, 20, 360, 360);
        g.setColor(Color.WHITE);
        for (int i = 0; i < 12; i++) {
            double a = i * Math.PI / 6;
            g.drawLine((int) (cx + 160 * Math.sin(a)), (int) (cy - 160 * Math.cos(a)),
                       (int) (cx + 175 * Math.sin(a)), (int) (cy - 175 * Math.cos(a)));
        }
        LocalTime t = LocalTime.now();
        hand(g, cx, cy, (t.getHour() % 12 + t.getMinute() / 60.0) * Math.PI / 6, 100, 6, Color.WHITE);
        hand(g, cx, cy, (t.getMinute() + t.getSecond() / 60.0) * Math.PI / 30, 140, 4, Color.WHITE);
        hand(g, cx, cy, t.getSecond() * Math.PI / 30, 155, 2, new Color(255, 107, 107));
    }

    void hand(Graphics2D g, int cx, int cy, double a, int len, int w, Color c) {
        g.setColor(c);
        g.setStroke(new BasicStroke(w, BasicStroke.CAP_ROUND, BasicStroke.JOIN_ROUND));
        g.drawLine(cx, cy, (int) (cx + len * Math.sin(a)), (int) (cy - len * Math.cos(a)));
    }

    public static void main(String[] args) {
        JFrame f = new JFrame("Wall Clock");
        f.setDefaultCloseOperation(JFrame.EXIT_ON_CLOSE);
        f.add(new WallClock());
        f.pack();
        f.setVisible(true);
    }
}
"""
}
JARVIS_EOF
