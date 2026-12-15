set -e
mkdir -p app/src/main/java/com/jarvis/app
cat > app/src/main/java/com/jarvis/app/Free.kt <<'JARVIS_EOF'
package com.jarvis.app

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.Locale

// Free skills that need no API key: chat, calculator, weather, Wikipedia answers, sample code.
object Free {
    private val jokes = listOf(
        "Why do programmers prefer dark mode? Because light attracts bugs.",
        "I would tell you a UDP joke, but you might not get it.",
        "There are ten kinds of people: those who understand binary and those who do not.",
        "A SQL query walks into a bar, walks up to two tables and asks, can I join you?"
    )

    private class Calc(val s: String) {
        var i = 0
        fun parse(): Double {
            val v = expr()
            skip()
            if (i < s.length) throw Exception("bad")
            return v
        }

        fun skip() {
            while (i < s.length && s[i] == ' ') i++
        }

        fun expr(): Double {
            var v = term()
            while (true) {
                skip()
                if (i < s.length && s[i] == '+') { i++; v += term() }
                else if (i < s.length && s[i] == '-') { i++; v -= term() }
                else return v
            }
        }

        fun term(): Double {
            var v = pow()
            while (true) {
                skip()
                if (i < s.length && s[i] == '*') { i++; v *= pow() }
                else if (i < s.length && s[i] == '/') { i++; v /= pow() }
                else return v
            }
        }

        fun pow(): Double {
            val b = unary()
            skip()
            if (i < s.length && s[i] == '^') { i++; return Math.pow(b, pow()) }
            return b
        }

        fun unary(): Double {
            skip()
            if (i < s.length && s[i] == '-') { i++; return -unary() }
            if (i < s.length && s[i] == '(') {
                i++
                val v = expr()
                skip()
                if (i < s.length && s[i] == ')') i++ else throw Exception("bad")
                return v
            }
            val st = i
            while (i < s.length && (s[i].isDigit() || s[i] == '.')) i++
            if (st == i) throw Exception("bad")
            return s.substring(st, i).toDouble()
        }
    }

    private fun calc(text: String): String? {
        var e = " " + text.lowercase(Locale.ROOT) + " "
        e = e.replace("divided by", "/").replace(" by ", "/").replace(" plus ", "+").replace(" minus ", "-")
            .replace(" times ", "*").replace(" multiplied ", "*").replace(" into ", "*").replace(" x ", "*")
            .replace(" power ", "^").replace("calculate", "").replace("calc", "")
            .replace("what is", "").replace("what's", "").replace("how much is", "").replace("=", "")
        e = e.trim()
        if (!Regex("""^[0-9+\-*/().^\s]+$""").matches(e) || !e.any { it.isDigit() }) return null
        if (!e.any { it in "+-*/^" }) return null
        return try {
            val v = Calc(e).parse()
            if (v.isNaN() || v.isInfinite()) "not a number"
            else if (v % 1.0 == 0.0 && Math.abs(v) < 1e15) v.toLong().toString()
            else "%.6f".format(Locale.US, v).trimEnd('0').trimEnd('.')
        } catch (ex: Exception) {
            null
        }
    }

    private fun get(url: String): String {
        val cn = URL(url).openConnection() as HttpURLConnection
        cn.connectTimeout = 10000
        cn.readTimeout = 15000
        cn.setRequestProperty("User-Agent", "JarvisApp/1.0")
        cn.setRequestProperty("Accept", "application/json")
        return cn.inputStream.bufferedReader().readText()
    }

    private fun wiki(q: String) {
        Thread {
            try {
                val l = Voice.lang.take(2)
                val found = JSONObject(get("https://" + l + ".wikipedia.org/w/rest.php/v1/search/title?q=" + URLEncoder.encode(q, "UTF-8") + "&limit=1")).getJSONArray("pages")
                if (found.length() == 0) {
                    Voice.say("I could not find anything about $q.")
                    return@Thread
                }
                val key = found.getJSONObject(0).getString("key")
                val j = JSONObject(get("https://" + l + ".wikipedia.org/api/rest_v1/page/summary/" + URLEncoder.encode(key, "UTF-8")))
                val extract = j.optString("extract", "")
                val shortText = extract.split(". ").take(2).joinToString(". ").take(380)
                Voice.say(if (shortText.isEmpty()) "I found nothing useful about $q." else shortText)
            } catch (e: Exception) {
                Voice.say("I could not reach the internet.")
            }
        }.start()
    }

    private fun weather(city: String) {
        Thread {
            try {
                val g = JSONObject(get("https://geocoding-api.open-meteo.com/v1/search?count=1&name=" + URLEncoder.encode(city, "UTF-8")))
                val r = g.optJSONArray("results")
                if (r == null || r.length() == 0) {
                    Voice.say("I could not find $city.")
                    return@Thread
                }
                val o = r.getJSONObject(0)
                val place = o.getString("name")
                val url = "https://api.open-meteo.com/v1/forecast?latitude=" + o.getDouble("latitude") +
                    "&longitude=" + o.getDouble("longitude") + "&current=temperature_2m,wind_speed_10m"
                val cur = JSONObject(get(url)).getJSONObject("current")
                val temp = cur.getDouble("temperature_2m")
                val wind = cur.getDouble("wind_speed_10m")
                Voice.say("In $place it is $temp degrees Celsius, wind $wind kilometres per hour.")
            } catch (e: Exception) {
                Voice.say("I could not get the weather. Check your internet.")
            }
        }.start()
    }

    private fun writeCode(c: Context, t: String) {
        val java = t.contains("java") && !t.contains("javascript")
        val key = when {
            t.contains("clock") -> "clock"
            t.contains("calculator") -> "calculator"
            t.contains("guess") || t.contains("game") -> "guess"
            t.contains("todo") || t.contains("to-do") || t.contains("to do") -> "todo"
            t.contains("hello") -> "hello"
            else -> ""
        }
        val pair = Templates.map[key]
        if (pair == null) {
            Voice.say("Without an AI key I can write these: wall clock, calculator, guess game, to do list and hello world, in Python or Java. Say for example: create a Java wall clock.")
            return
        }
        var code = if (java) pair.second else pair.first
        var useJava = java
        if (code.isEmpty()) {
            code = pair.first
            useJava = false
        }
        val name = key + (if (useJava) ".java" else ".py")
        val fileName = if (useJava && key == "clock") "WallClock.java" else if (useJava) "Main.java" else name
        try {
            File(c.getExternalFilesDir(null), fileName).writeText(code)
        } catch (e: Exception) {
        }
        try {
            (c.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(ClipData.newPlainText("code", code))
        } catch (e: Exception) {
        }
        Voice.log(code)
        Voice.say("Your $key code is ready. It is copied to the clipboard and saved as $fileName in the Jarvis folder.")
    }

    fun ask(c: Context, raw: String, code: Boolean) {
        if (Ai.key(c).isNotEmpty()) {
            Ai.ask(c, raw, code)
            return
        }
        val t = raw.lowercase(Locale.ROOT).trim()
        var m: MatchResult?

        if (code) {
            writeCode(c, t)
            return
        }
        if (Regex("""^(hello|hi|hey|namaste|good (morning|afternoon|evening))\b""").containsMatchIn(t)) {
            Voice.say("Hello sir. How can I help?")
            return
        }
        if (t.contains("how are you")) {
            Voice.say("All systems are running well, sir.")
            return
        }
        if (t.contains("thank")) {
            Voice.say("You are welcome, sir.")
            return
        }
        if (t.contains("your name") || t.contains("who are you")) {
            Voice.say("I am Jarvis, your personal assistant.")
            return
        }
        if (t.contains("joke")) {
            Voice.say(jokes.random())
            return
        }
        val answer = calc(t)
        if (answer != null) {
            Voice.say("The answer is $answer.")
            return
        }
        m = Regex("""weather(?: in| at| of| for)?\s+(.+)$""").find(t)
        if (m != null) {
            weather(m.groupValues[1].trim())
            return
        }
        m = Regex("""^(?:who is|who was|what is|what are|what was|tell me about|define|meaning of|explain)\s+(.+)$""").find(t)
        if (m != null) {
            wiki(m.groupValues[1].replace(Regex("""^(a|an|the)\s+"""), "").trim())
            return
        }
        Voice.say("I did not understand. I can call, open apps, play songs, set alarms, calculate, tell the weather, answer who or what questions, and write sample code.")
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

    val pyCalc = """while True:
    expr = input("Calculate (q to quit): ")
    if expr.strip().lower() == "q":
        break
    try:
        print(eval(expr, {"__builtins__": {}}))
    except Exception:
        print("Invalid expression")
"""

    val javaCalc = """import java.util.Scanner;

public class Main {
    public static void main(String[] args) {
        Scanner in = new Scanner(System.in);
        System.out.print("First number: ");
        double a = in.nextDouble();
        System.out.print("Operator (+ - * /): ");
        char op = in.next().charAt(0);
        System.out.print("Second number: ");
        double b = in.nextDouble();
        double r;
        switch (op) {
            case '+': r = a + b; break;
            case '-': r = a - b; break;
            case '*': r = a * b; break;
            case '/': r = a / b; break;
            default:
                System.out.println("Unknown operator");
                return;
        }
        System.out.println("Result: " + r);
    }
}
"""

    val pyGuess = """import random

secret = random.randint(1, 100)
tries = 0
print("I picked a number from 1 to 100.")
while True:
    tries += 1
    guess = int(input("Your guess: "))
    if guess < secret:
        print("Higher")
    elif guess > secret:
        print("Lower")
    else:
        print("Correct! You needed", tries, "tries.")
        break
"""

    val javaGuess = """import java.util.Random;
import java.util.Scanner;

public class Main {
    public static void main(String[] args) {
        int secret = new Random().nextInt(100) + 1;
        Scanner in = new Scanner(System.in);
        int tries = 0;
        System.out.println("I picked a number from 1 to 100.");
        while (true) {
            tries++;
            System.out.print("Your guess: ");
            int guess = in.nextInt();
            if (guess < secret) System.out.println("Higher");
            else if (guess > secret) System.out.println("Lower");
            else {
                System.out.println("Correct! Tries: " + tries);
                break;
            }
        }
    }
}
"""

    val pyTodo = """import os

FILE = "todo.txt"
items = open(FILE).read().splitlines() if os.path.exists(FILE) else []

while True:
    print("\n1 Show  2 Add  3 Done  4 Quit")
    choice = input("Choose: ")
    if choice == "1":
        for n, item in enumerate(items, 1):
            print(n, item)
    elif choice == "2":
        items.append(input("Task: "))
    elif choice == "3":
        n = int(input("Number: ")) - 1
        if 0 <= n < len(items):
            items.pop(n)
    elif choice == "4":
        break
    open(FILE, "w").write("\n".join(items))
"""

    val pyHello = """print("Hello from Jarvis!")
"""

    val javaHello = """public class Main {
    public static void main(String[] args) {
        System.out.println("Hello from Jarvis!");
    }
}
"""

    val map: Map<String, Pair<String, String>> = mapOf(
        "clock" to Pair(pyClock, javaClock),
        "calculator" to Pair(pyCalc, javaCalc),
        "guess" to Pair(pyGuess, javaGuess),
        "todo" to Pair(pyTodo, ""),
        "hello" to Pair(pyHello, javaHello)
    )
}
JARVIS_EOF
