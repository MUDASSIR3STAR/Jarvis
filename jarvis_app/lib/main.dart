import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:url_launcher/url_launcher.dart';

void main() => runApp(const JarvisApp());

const kClaudeModel = 'claude-sonnet-5-5';
const kAccent = Color(0xFF2FD4FF);
const kBg = Color(0xFF050D14);
const kPanel = Color(0xFF0A1A26);

class Lang {
  final String label; // shown in the menu
  final String stt; // speech recognition locale
  final String tts; // speech output locale
  final String name; // English name, used in the Claude prompt
  const Lang(this.label, this.stt, this.tts, this.name);
}

const langs = [
  Lang('English', 'en_IN', 'en-IN', 'English'),
  Lang('தமிழ்', 'ta_IN', 'ta-IN', 'Tamil'),
  Lang('हिन्दी', 'hi_IN', 'hi-IN', 'Hindi'),
  Lang('اردو', 'ur_PK', 'ur-PK', 'Urdu'),
];

class AppTarget {
  final List<String> names;
  final String scheme;
  final String web;
  const AppTarget(this.names, this.scheme, this.web);
}

const apps = [
  AppTarget(['whatsapp', 'வாட்ஸ்அப்', 'व्हाट्सऐप', 'व्हाट्सएप', 'واٹس ایپ'], 'whatsapp://send', 'https://web.whatsapp.com'),
  AppTarget(['youtube', 'யூடியூப்', 'यूट्यूब', 'یوٹیوب'], 'vnd.youtube://', 'https://youtube.com'),
  AppTarget(['instagram', 'இன்ஸ்டாகிராம்', 'इंस्टाग्राम', 'انسٹاگرام'], 'instagram://app', 'https://instagram.com'),
  AppTarget(['facebook', 'ஃபேஸ்புக்', 'பேஸ்புக்', 'फेसबुक', 'فیس بک'], 'fb://feed', 'https://facebook.com'),
  AppTarget(['gmail', 'ஜிமெயில்', 'जीमेल', 'جی میل'], 'googlegmail://', 'https://mail.google.com'),
  AppTarget(['maps', 'மேப்ஸ்', 'मैप्स', 'نقشہ'], 'geo:0,0', 'https://maps.google.com'),
  AppTarget(['telegram', 'டெலிகிராம்', 'टेलीग्राम', 'ٹیلیگرام'], 'tg://', 'https://web.telegram.org'),
  AppTarget(['spotify', 'ஸ்பாடிஃபை', 'स्पॉटिफाई'], 'spotify://', 'https://open.spotify.com'),
  AppTarget(['twitter', 'x.com', 'ட்விட்டர்', 'ट्विटर'], 'twitter://', 'https://x.com'),
  AppTarget(['google', 'chrome', 'கூகிள்', 'क्रोम', 'गूगल'], 'https://google.com', 'https://google.com'),
];

const openVerbs = ['open', 'launch', 'start', 'திற', 'திறக்க', 'திறந்து', 'खोल', 'खोलो', 'کھول'];
const timeWords = ['time', 'நேரம்', 'समय', 'टाइम', 'وقت'];
const timerWords = ['timer', 'டைமர்', 'टाइमर', 'ٹائمر'];

class Msg {
  final String text;
  final bool fromUser;
  Msg(this.text, this.fromUser);
}

class JarvisApp extends StatelessWidget {
  const JarvisApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Jarvis',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: kBg,
        colorScheme: const ColorScheme.dark(primary: kAccent),
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with SingleTickerProviderStateMixin {
  final stt = SpeechToText();
  final tts = FlutterTts();
  final input = TextEditingController();
  final scroll = ScrollController();
  final msgs = <Msg>[];
  final history = <Map<String, String>>[];
  late final AnimationController pulse;

  Lang lang = langs[0];
  bool listening = false;
  bool speaking = false;
  bool voiceOut = true;
  String apiKey = '';

  @override
  void initState() {
    super.initState();
    pulse = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat(reverse: true);
    tts.setStartHandler(() => setState(() => speaking = true));
    tts.setCompletionHandler(() => setState(() => speaking = false));
    tts.setErrorHandler((_) => setState(() => speaking = false));
    _loadPrefs();
    WidgetsBinding.instance.addPostFrameCallback((_) => say(_greeting()));
  }

  @override
  void dispose() {
    pulse.dispose();
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> _loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    setState(() {
      apiKey = p.getString('apiKey') ?? '';
      final saved = p.getString('lang');
      lang = langs.firstWhere((l) => l.name == saved, orElse: () => langs[0]);
    });
  }

  String _greeting() {
    final h = DateTime.now().hour;
    final part = h < 12 ? 'Good morning' : (h < 18 ? 'Good afternoon' : 'Good evening');
    return '$part. I am Jarvis. Tap the mic and speak, or type a command.';
  }

  // ---------- output ----------

  Future<void> say(String text) async {
    setState(() => msgs.add(Msg(text, false)));
    _scrollDown();
    if (voiceOut) {
      try {
        await tts.stop();
        await tts.setLanguage(lang.tts);
        await tts.setSpeechRate(0.5);
        await tts.speak(text);
      } catch (_) {}
    }
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scroll.hasClients) {
        scroll.animateTo(scroll.position.maxScrollExtent + 80,
            duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  // ---------- input ----------

  Future<void> toggleListen() async {
    if (listening) {
      await stt.stop();
      setState(() => listening = false);
      return;
    }
    await tts.stop();
    final ok = await stt.initialize(
      onStatus: (s) {
        if (s == 'done' || s == 'notListening') setState(() => listening = false);
      },
      onError: (_) => setState(() => listening = false),
    );
    if (!ok) {
      say('I need microphone permission to listen. Please allow it in Settings.');
      return;
    }
    setState(() => listening = true);
    await stt.listen(
      localeId: lang.stt,
      listenFor: const Duration(seconds: 20),
      pauseFor: const Duration(seconds: 3),
      onResult: (r) {
        if (r.finalResult) {
          setState(() => listening = false);
          submit(r.recognizedWords);
        }
      },
    );
  }

  void submit(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return;
    setState(() => msgs.add(Msg(text, true)));
    input.clear();
    _scrollDown();
    handle(text);
  }

  // ---------- commands ----------

  Future<bool> _launch(String uri) async {
    try {
      return await launchUrl(Uri.parse(uri), mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  String _timeReply() {
    final n = DateTime.now();
    final h = n.hour % 12 == 0 ? 12 : n.hour % 12;
    final t = '$h:${n.minute.toString().padLeft(2, '0')} ${n.hour < 12 ? 'AM' : 'PM'}';
    switch (lang.name) {
      case 'Tamil':
        return 'இப்போது நேரம் $t.';
      case 'Hindi':
        return 'अभी समय $t है।';
      case 'Urdu':
        return 'اب وقت $t ہے۔';
      default:
        return 'It is $t.';
    }
  }

  Future<void> handle(String text) async {
    final t = text.toLowerCase();

    // Open an app
    if (openVerbs.any(t.contains)) {
      for (final a in apps) {
        if (a.names.any((n) => t.contains(n.toLowerCase()))) {
          final ok = await _launch(a.scheme) || await _launch(a.web);
          say(ok ? 'Opening ${a.names.first}.' : 'I could not open ${a.names.first}.');
          return;
        }
      }
    }

    // Call a number: opens the dialer, you press call
    final call = RegExp(r'(?:call|dial)\s+(\+?[\d\s]{6,15})').firstMatch(t);
    if (call != null) {
      final number = call.group(1)!.replaceAll(' ', '');
      final ok = await _launch('tel:$number');
      say(ok ? 'Opening the dialer for $number.' : 'I could not open the dialer.');
      return;
    }

    // Search / play
    if (t.startsWith('search ') || t.startsWith('google ')) {
      final q = text.replaceFirst(RegExp(r'^(search for|search|google)\s+', caseSensitive: false), '');
      await _launch('https://www.google.com/search?q=${Uri.encodeComponent(q)}');
      say('Searching for $q.');
      return;
    }
    if (t.startsWith('play ')) {
      final q = text.substring(5);
      await _launch('https://www.youtube.com/results?search_query=${Uri.encodeComponent(q)}');
      say('Looking for $q on YouTube.');
      return;
    }

    // Timer
    final tm = RegExp(r'(\d+)\s*(second|sec|minute|min|hour|hr)').firstMatch(t);
    if (timerWords.any(t.contains) && tm != null) {
      final n = int.parse(tm.group(1)!);
      final unit = tm.group(2)!;
      final secs = unit.startsWith('h') ? n * 3600 : (unit.startsWith('m') ? n * 60 : n);
      Timer(Duration(seconds: secs), () => say('Your timer has finished.'));
      say('Timer set for $n ${unit.startsWith('h') ? 'hour' : (unit.startsWith('m') ? 'minute' : 'second')}${n == 1 ? '' : 's'}.');
      return;
    }

    // Time
    if (timeWords.any(t.contains) && !timerWords.any(t.contains)) {
      say(_timeReply());
      return;
    }

    // Everything else goes to Claude
    await askClaude(text);
  }

  Future<void> askClaude(String text) async {
    if (apiKey.isEmpty) {
      say('I can answer anything once you add your Claude API key. Tap the key icon at the top.');
      return;
    }
    setState(() => msgs.add(Msg('...', false)));
    final thinkingIndex = msgs.length - 1;
    history.add({'role': 'user', 'content': text});
    try {
      final r = await http
          .post(
            Uri.parse('https://api.anthropic.com/v1/messages'),
            headers: {
              'x-api-key': apiKey,
              'anthropic-version': '2023-06-01',
              'content-type': 'application/json',
            },
            body: jsonEncode({
              'model': kClaudeModel,
              'max_tokens': 300,
              'system': 'You are J.A.R.V.I.S., a calm, dry-witted AI butler on a phone. '
                  'Reply in ${lang.name}. Answer in one to three short plain sentences suitable for speaking aloud. '
                  'No markdown, no emoji.',
              'messages': history.length > 8 ? history.sublist(history.length - 8) : history,
            }),
          )
          .timeout(const Duration(seconds: 30));
      if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
      final body = jsonDecode(utf8.decode(r.bodyBytes));
      final answer = (body['content'][0]['text'] as String).trim();
      history.add({'role': 'assistant', 'content': answer});
      setState(() => msgs.removeAt(thinkingIndex));
      say(answer);
    } catch (e) {
      history.removeLast();
      setState(() => msgs.removeAt(thinkingIndex));
      say('I could not reach Claude. Check your internet connection and API key.');
    }
  }

  // ---------- settings ----------

  Future<void> _setLang(Lang l) async {
    setState(() => lang = l);
    final p = await SharedPreferences.getInstance();
    await p.setString('lang', l.name);
  }

  Future<void> _keyDialog() async {
    final c = TextEditingController(text: apiKey);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kPanel,
        title: const Text('Claude API key'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text(
            'Stored only on this phone. Create a key at console.anthropic.com. '
            'Do not share this app with others while a key is saved.',
            style: TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 12),
          TextField(controller: c, obscureText: true, decoration: const InputDecoration(hintText: 'sk-ant-...')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () async {
              final p = await SharedPreferences.getInstance();
              await p.setString('apiKey', c.text.trim());
              setState(() => apiKey = c.text.trim());
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  // ---------- UI ----------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: kBg,
        title: const Text('J.A.R.V.I.S.', style: TextStyle(letterSpacing: 4, fontSize: 16)),
        actions: [
          DropdownButton<Lang>(
            value: lang,
            underline: const SizedBox(),
            dropdownColor: kPanel,
            items: [for (final l in langs) DropdownMenuItem(value: l, child: Text(l.label))],
            onChanged: (l) => l == null ? null : _setLang(l),
          ),
          IconButton(
            tooltip: 'Voice replies',
            icon: Icon(voiceOut ? Icons.volume_up : Icons.volume_off),
            onPressed: () {
              setState(() => voiceOut = !voiceOut);
              if (!voiceOut) tts.stop();
            },
          ),
          IconButton(tooltip: 'Claude API key', icon: const Icon(Icons.key), onPressed: _keyDialog),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          _reactor(),
          Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(color: kPanel, border: Border.all(color: const Color(0xFF12384D))),
              child: ListView.builder(
                controller: scroll,
                padding: const EdgeInsets.all(12),
                itemCount: msgs.length,
                itemBuilder: (_, i) {
                  final m = msgs[i];
                  return Align(
                    alignment: m.fromUser ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 5),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
                      decoration: BoxDecoration(
                        color: m.fromUser ? const Color(0xFF12384D) : Colors.transparent,
                        border: m.fromUser ? null : Border.all(color: const Color(0xFF12384D)),
                      ),
                      child: Text(m.text, style: const TextStyle(fontSize: 16, height: 1.3)),
                    ),
                  );
                },
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: input,
                  onSubmitted: submit,
                  textInputAction: TextInputAction.send,
                  decoration: InputDecoration(
                    hintText: 'Ask Jarvis...',
                    filled: true,
                    fillColor: kPanel,
                    border: OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide.none),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                style: IconButton.styleFrom(
                  backgroundColor: listening ? const Color(0xFFFFB340) : kAccent,
                  foregroundColor: kBg,
                  minimumSize: const Size(52, 52),
                ),
                tooltip: 'Speak',
                icon: Icon(listening ? Icons.hearing : Icons.mic),
                onPressed: toggleListen,
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _reactor() {
    return SizedBox(
      height: 130,
      child: Center(
        child: AnimatedBuilder(
          animation: pulse,
          builder: (_, __) {
            final fast = listening || speaking;
            final s = 0.9 + 0.1 * (fast ? (pulse.value * 2) % 1 : pulse.value);
            return Stack(alignment: Alignment.center, children: [
              Container(
                width: 110,
                height: 110,
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF12384D), width: 6)),
              ),
              Transform.scale(
                scale: s,
                child: Container(
                  width: 78,
                  height: 78,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: kAccent.withOpacity(0.15),
                    border: Border.all(color: kAccent, width: 2),
                    boxShadow: [BoxShadow(color: kAccent.withOpacity(0.35), blurRadius: fast ? 28 : 14)],
                  ),
                ),
              ),
              Container(width: 26, height: 26, decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFCDEEFA))),
            ]);
          },
        ),
      ),
    );
  }
}
