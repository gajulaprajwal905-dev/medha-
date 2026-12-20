import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:video_player/video_player.dart';
import 'package:external_app_launcher/external_app_launcher.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:image_picker/image_picker.dart';
import 'package:geolocator/geolocator.dart';
import 'package:android_intent_plus/android_intent.dart';
import 'package:file_picker/file_picker.dart';

void main() => runApp(MaterialApp(
      title: 'MEDHA AI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(scaffoldBackgroundColor: const Color(0xFF0F111A)),
      home: const MedhaHome(),
    ));

class MedhaHome extends StatefulWidget {
  const MedhaHome({super.key});
  @override
  State<MedhaHome> createState() => _MedhaHomeState();
}

class _MedhaHomeState extends State<MedhaHome> {
  final String _envKey = const String.fromEnvironment('GEMINI_API_KEY');
  final String _newsKey = "pub_eb8f60c673fd487a88601b985462b486";
  String _customKey = "";
  String get _apiKey => _customKey.trim().isNotEmpty ? _customKey.trim() : _envKey.trim();

  final _speech = stt.SpeechToText();
  final _tts = FlutterTts();
  final _txt = TextEditingController();
  final _keyCtrl = TextEditingController();

  int _tab = 0;
  bool _listening = false, _loading = false, _wake = false, _speakOn = true;
  double _rate = 0.5;
  String _lang = "English";
  final List<Map<String, String>> _chat = [], _lib = [];
  VideoPlayerController? _vid;

  final _langs = {
    "English": ["en-IN", "en"],
    "Telugu": ["te-IN", "te"],
    "Kannada": ["kn-IN", "kn"],
    "Hindi": ["hi-IN", "hi"],
    "Tamil": ["ta-IN", "ta"],
  };

  String _detectLang(String t) {
    if (RegExp(r'[\u0C00-\u0C7F]').hasMatch(t)) return "Telugu";
    if (RegExp(r'[\u0C80-\u0CFF]').hasMatch(t)) return "Kannada";
    if (RegExp(r'[\u0900-\u097F]').hasMatch(t)) return "Hindi";
    if (RegExp(r'[\u0B80-\u0BFF]').hasMatch(t)) return "Tamil";
    return _lang;
  }

  void _add(String text, {bool user = false, String img = "", bool save = false}) {
    setState(() {
      final item = {"text": text, "user": user ? "1" : "0", "img": img};
      _chat.add(item);
      if (save && !user) _lib.insert(0, item);
    });
  }

  Future<void> _say(String text, [String? l]) async {
    if (!_speakOn) return;
    await _tts.stop();
    await _tts.setLanguage(_langs[l ?? _lang]![0]);
    await _tts.setSpeechRate(_rate);
    await _tts.awaitSpeakCompletion(true);
    await _tts.speak(text);
    if (_wake && mounted) _startWake();
  }

  Future<void> _startWake() async {
    if (!_wake || _listening) return;
    if (await _speech.initialize(onStatus: (s) {
      if ((s == 'done' || s == 'notListening') && _wake && !_listening && mounted) {
        Future.delayed(const Duration(milliseconds: 400), _startWake);
      }
    })) {
      _speech.listen(
        localeId: _langs[_lang]![0],
        onResult: (v) async {
          final h = v.recognizedWords.toLowerCase();
          if (h.contains("hey medha") || h.contains("medha") || h.contains("మేధ")) {
            await _speech.stop();
            final cmd = h.replaceAll(RegExp(r'(hey\s+)?medha|మేధ'), '').trim();
            if (cmd.isNotEmpty) {
              _run(cmd);
            } else {
              await _say("Yes, I am listening");
              _toggleMic();
            }
          }
        },
      );
    }
  }

  Future<void> _toggleMic() async {
    await _tts.stop();
    if (!_listening && await _speech.initialize()) {
      setState(() => _listening = true);
      _speech.listen(
        localeId: _langs[_lang]![0],
        onResult: (v) {
          setState(() => _txt.text = v.recognizedWords);
          if (v.finalResult) {
            setState(() => _listening = false);
            final q = v.recognizedWords.trim();
            _txt.clear();
            if (q.isNotEmpty) _run(q);
          }
        },
      );
    } else {
      setState(() => _listening = false);
      _speech.stop();
    }
  }

  Future<String> _gemini(String prompt, [Map<String, dynamic>? filePart]) async {
    final host = 'generativelanguage.' + 'googleapis.com';
    final parts = <Map<String, dynamic>>[{"text": prompt}];
    if (filePart != null) parts.add(filePart);
    final res = await http.post(
      Uri.https(host, '/v1beta/models/gemini-3.5-flash-lite:generateContent', {'key': _apiKey}),
      headers: {"Content-Type": "application/json"},
      body: jsonEncode({
        "systemInstruction": {
          "parts": [{"text": "You are Medha AI, a friendly personal assistant. Greet warmly when greeted and follow commands directly in the user's language (or $_lang). NEVER state or explain what language was detected. Keep replies concise (2-3 short sentences) without asterisks."}]
        },
        "contents": [{"role": "user", "parts": parts}]
      }),
    );
    final data = jsonDecode(res.body);
    if (data["candidates"] == null) throw Exception(data["error"]?["message"] ?? res.body);
    return data["candidates"][0]["content"]["parts"][0]["text"].toString().replaceAll("*", "");
  }

  Future<void> _pickFile(bool isPdf) async {
    String? path;
    if (isPdf) {
      final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf']);
      if (r.isNotEmpty) path = r.single.path;
    } else {
      final img = await ImagePicker().pickImage(source: ImageSource.gallery);
      path = img?.path;
    }
    if (path == null) return;
    final q = _txt.text.trim().isNotEmpty ? _txt.text.trim() : (isPdf ? "Summarize this PDF in $_lang." : "Explain this image in $_lang.");
    _txt.clear();
    _add(isPdf ? "Uploaded PDF" : "Uploaded Photo", user: true);
    setState(() => _loading = true);
    try {
      final b64 = base64Encode(await File(path).readAsBytes());
      final ans = await _gemini(q, {"inline_data": {"mime_type": isPdf ? "application/pdf" : "image/jpeg", "data": b64}});
      _add(ans, save: true);
      await _say(ans, _detectLang(ans));
    } catch (e) {
      _add("Error: $e");
    } finally {
      setState(() => _loading = false);
    }
  }

  Future<Map<String, String>?> _findContact(String name) async {
    final st = await FlutterContacts.permissions.request(PermissionType.read);
    if (st != PermissionStatus.granted && st != PermissionStatus.limited) return null;
    final list = await FlutterContacts.getAll(properties: {ContactProperty.phone});
    final q = name.toLowerCase().trim();
    for (final c in list) {
      if ((c.displayName ?? "").toLowerCase().contains(q) && c.phones.isNotEmpty) {
        var n = c.phones.first.number.replaceAll(RegExp(r'[^0-9+]'), '');
        if (n.length == 10) n = '+91$n';
        return {"name": c.displayName ?? name, "phone": n};
      }
    }
    return null;
  }

  Future<void> _run(String prompt) async {
    final l = _detectLang(prompt);
    _add(prompt, user: true);
    setState(() { _loading = true; _vid?.dispose(); _vid = null; });
    final low = prompt.toLowerCase().trim();
    try {
      if (low.startsWith("play ") || low.contains("youtube") || low.startsWith("యూట్యూబ్")) {
        final q = prompt.replaceAll(RegExp(r'^(play|youtube|యూట్యూబ్‌లో)\s+|\s+(on|in)\s+youtube$', caseSensitive: false), '').trim();
        _add("Playing '$q' on YouTube...");
        await _say("Playing $q on YouTube");
        await launchUrl(Uri.https('youtube.com', '/results', {'search_query': q}), mode: LaunchMode.externalApplication);
      } else if (low.startsWith("call ") || low.startsWith("కాల్ ")) {
        final name = prompt.replaceFirst(RegExp(r'^(call|కాల్)\s+', caseSensitive: false), '').trim();
        final c = await _findContact(name);
        if (c != null) {
          _add("Calling ${c["name"]}...");
          await _say("Calling ${c["name"]}");
          await launchUrl(Uri.parse("tel:${c["phone"]}"));
        } else {
          _add("Contact '$name' not found.");
          await _say("Contact $name not found");
        }
      } else if (low.startsWith("whatsapp ")) {
        final parts = prompt.substring(9).trim().split(" ");
        final c = await _findContact(parts.first);
        if (c != null) {
          await launchUrl(Uri.https('wa.me', '/${c["phone"]!.replaceAll("+", "")}', {'text': parts.skip(1).join(" ")}), mode: LaunchMode.externalApplication);
        } else {
          _add("Contact not found.");
        }
      } else if (low.startsWith("open ")) {
        final apps = {"whatsapp": "com.whatsapp", "youtube": "com.google.android.youtube", "instagram": "com.instagram.android", "chrome": "com.android.chrome", "maps": "com.google.android.apps.maps", "spotify": "com.spotify.music", "settings": "com.android.settings"};
        final pkg = apps[low.substring(5).trim()];
        if (pkg != null) await LaunchApp.openApp(androidPackageName: pkg);
        else _add("App shortcut not found.");
      } else if (low.contains("alarm")) {
        final m = RegExp(r'(\d{1,2})(?::(\d{2}))?').firstMatch(low);
        if (m != null) {
          await AndroidIntent(action: 'android.intent.action.SET_ALARM', arguments: {'android.intent.extra.alarm.HOUR': int.parse(m.group(1)!), 'android.intent.extra.alarm.MINUTES': int.parse(m.group(2) ?? "0")}).launch();
          _add("Alarm set.");
        }
      } else if (low.contains("weather")) {
        if (await Geolocator.requestPermission() != LocationPermission.denied) {
          final p = await Geolocator.getCurrentPosition();
          final w = jsonDecode((await http.get(Uri.https('api.' + 'open-meteo.com', '/v1/forecast', {'latitude': '${p.latitude}', 'longitude': '${p.longitude}', 'current_weather': 'true'}))).body)["current_weather"];
                    final ans = await _gemini("Weather is ${w["temperature"]}°C, wind ${w["windspeed"]} km/h. Report briefly in $l.");
          _add(ans);
          await _say(ans, l);
        }
      } else if (low.contains("photo") || low.contains("image") || low.contains("draw")) {
        final subj = prompt.replaceAll(RegExp(r'^(generate|create|draw|make)\s+(an?\s+)?(image|photo|picture)\s+(of\s+)?', caseSensitive: false), '').trim();
        final url = Uri.https('image.' + 'pollinations.ai', '/prompt/${Uri.encodeComponent(subj)}', {'width': '768', 'height': '768', 'nologo': 'true'}).toString();
        _add("Generated image for: $subj", img: url, save: true);
        await _say("Here is your generated image.");
      } else if (low.contains("video")) {
        _vid = VideoPlayerController.networkUrl(Uri.https('commondatastorage.' + 'googleapis.com', '/gtv-videos-bucket/sample/ForBiggerBlazes.mp4'));
        await _vid!.initialize();
        _vid!.play();
        _add("Playing video preview.");
      } else if (low.contains("news")) {
        final res = jsonDecode((await http.get(Uri.https('newsdata.' + 'io', '/api/1/news', {'apikey': _newsKey, 'country': 'in', 'language': _langs[l]![1]}))).body);
        final h = (res["results"] as List? ?? []).take(3).map((e) => e["title"]).join(". ");
        _add(h.isNotEmpty ? h : "No headlines found.", save: true);
        if (h.isNotEmpty) await _say(h, l);
      } else {
        final today = DateTime.now().toString().split(" ")[0];
        final q = (low.contains("panchang") || low.contains("పంచాంగం")) ? "Today's Hindu Panchang for $today in Bengaluru in $l (3 short sentences)." : prompt;
        final ans = await _gemini(q);
        _add(ans, save: ans.length > 80);
        await _say(ans, _detectLang(ans));
      }
    } catch (e) {
      _add("Error: $e");
    } finally {
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(["MEDHA AI", "Library", "Settings"][_tab]),
        backgroundColor: Colors.transparent,
        actions: [
          IconButton(icon: const Icon(Icons.add_comment_outlined), onPressed: () => setState(() { _chat.clear(); _tab = 0; })),
          IconButton(icon: Icon(_wake ? Icons.hearing : Icons.hearing_disabled, color: _wake ? Colors.greenAccent : Colors.white54), onPressed: () { setState(() => _wake = !_wake); _wake ? _startWake() : _speech.stop(); }),
          IconButton(icon: const Icon(Icons.volume_off, color: Colors.orangeAccent), onPressed: _tts.stop),
        ],
      ),
      drawer: Drawer(
        backgroundColor: const Color(0xFF141724),
        child: ListView(children: [
          const DrawerHeader(child: Text("MEDHA AI", style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold))),
          ListTile(leading: const Icon(Icons.chat), title: const Text("Chat"), onTap: () { setState(() => _tab = 0); Navigator.pop(context); }),
          ListTile(leading: const Icon(Icons.photo_library), title: const Text("Library"), onTap: () { setState(() => _tab = 1); Navigator.pop(context); }),
          ListTile(leading: const Icon(Icons.settings), title: const Text("Settings"), onTap: () { setState(() => _tab = 2); Navigator.pop(context); }),
        ]),
      ),
      body: IndexedStack(index: _tab, children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(children: [
            Expanded(
              child: ListView(children: [
                ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.asset('assets/banner.png', errorBuilder: (_, __, ___) => const Text("Welcome to Medha AI"))),
                const SizedBox(height: 10),
                Wrap(spacing: 6, alignment: WrapAlignment.center, children: ["Today's News", "Today's Panchang", "Play Believer on YouTube", "Weather", "Set alarm 6:30"].map((e) => ActionChip(label: Text(e, style: const TextStyle(fontSize: 11)), onPressed: () => _run(e))).toList()),
                ..._chat.map((m) => Align(
                  alignment: m["user"] == "1" ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 5),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: m["user"] == "1" ? Colors.deepPurpleAccent : const Color(0xFF1C1F2E), borderRadius: BorderRadius.circular(14)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(m["text"]!),
                      if (m["img"]!.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Image.network(m["img"]!)),
                    ]),
                  ),
                )),
                if (_vid != null && _vid!.value.isInitialized) AspectRatio(aspectRatio: _vid!.value.aspectRatio, child: VideoPlayer(_vid!)),
                if (_loading) const Center(child: Padding(padding: EdgeInsets.all(10), child: CircularProgressIndicator())),
              ]),
            ),
            Row(children: [
              IconButton(icon: const Icon(Icons.add_photo_alternate, color: Colors.deepPurpleAccent), onPressed: () => _pickFile(false)),
              IconButton(icon: const Icon(Icons.picture_as_pdf, color: Colors.redAccent), onPressed: () => _pickFile(true)),
              Expanded(
                child: TextField(
                  controller: _txt,
                  textInputAction: TextInputAction.send,
                  decoration: InputDecoration(
                    hintText: "Ask, call, or play YouTube...",
                    filled: true,
                    fillColor: const Color(0xFF1C1F2E),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: BorderSide.none),
                    suffixIcon: IconButton(icon: const Icon(Icons.send, color: Colors.deepPurpleAccent), onPressed: () { final q = _txt.text.trim(); _txt.clear(); if (q.isNotEmpty) _run(q); }),
                  ),
                  onSubmitted: (v) { _txt.clear(); if (v.trim().isNotEmpty) _run(v.trim()); },
                ),
              ),
              const SizedBox(width: 6),
              FloatingActionButton.small(onPressed: _toggleMic, backgroundColor: _listening ? Colors.redAccent : Colors.deepPurpleAccent, child: Icon(_listening ? Icons.mic : Icons.mic_none)),
            ]),
          ]),
        ),
        _lib.isEmpty
            ? const Center(child: Text("Your Library is empty."))
            : ListView.builder(padding: const EdgeInsets.all(12), itemCount: _lib.length, itemBuilder: (_, i) => Card(color: const Color(0xFF1C1F2E), child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [Text(_lib[i]["text"]!), if (_lib[i]["img"]!.isNotEmpty) Image.network(_lib[i]["img"]!)])))),
        ListView(padding: const EdgeInsets.all(16), children: [
          SwitchListTile(title: const Text("Auto-Speak Replies"), value: _speakOn, onChanged: (v) => setState(() => _speakOn = v)),
          ListTile(title: const Text("Speech Speed"), subtitle: Slider(value: _rate, min: 0.25, max: 0.9, onChanged: (v) => setState(() => _rate = v))),
          ListTile(title: const Text("Default Language"), trailing: DropdownButton<String>(value: _lang, items: _langs.keys.map((k) => DropdownMenuItem(value: k, child: Text(k))).toList(), onChanged: (v) => setState(() => _lang = v!))),
          TextField(controller: _keyCtrl, obscureText: true, decoration: const InputDecoration(labelText: "Custom Gemini API Key (Optional)")),
          ElevatedButton(onPressed: () { setState(() => _customKey = _keyCtrl.text); ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Saved!"))); }, child: const Text("Save Key")),
        ]),
      ]),
    );
  }
}
4
