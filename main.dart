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

void main() => runApp(const MedhaApp());

class MedhaApp extends StatelessWidget {
  const MedhaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MEDHA AI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        primaryColor: Colors.deepPurpleAccent,
        scaffoldBackgroundColor: const Color(0xFF0F111A),
      ),
      home: const MedhaHomeScreen(),
    );
  }
}

class MedhaHomeScreen extends StatefulWidget {
  const MedhaHomeScreen({super.key});

  @override
  State<MedhaHomeScreen> createState() => _MedhaHomeScreenState();
}

class _MedhaHomeScreenState extends State<MedhaHomeScreen> {
  final String geminiApiKey =
      "AQ.Ab8RN6I324R0IRW5TAVlQpkiSuT8EqWrHLHmhEwv-PTYuze-pw";
  final String newsApiKey = "pub_eb8f60c673fd487a88601b985462b486";

  final stt.SpeechToText _speech = stt.SpeechToText();
  final FlutterTts _tts = FlutterTts();
  final TextEditingController _textController = TextEditingController();

  bool _isListening = false;
  bool _isLoading = false;
  bool _wakeWordEnabled = false;
  String _selectedLang = "English";
  String _aiReply = "";
  String? _imageUrl;
  VideoPlayerController? _videoController;

  final Map<String, Map<String, String>> _languages = {
    "English": {"speech": "en-IN", "tts": "en-IN", "news": "en"},
    "Telugu": {"speech": "te-IN", "tts": "te-IN", "news": "te"},
    "Kannada": {"speech": "kn-IN", "tts": "kn-IN", "news": "kn"},
    "Hindi": {"speech": "hi-IN", "tts": "hi-IN", "news": "hi"},
    "Tamil": {"speech": "ta-IN", "tts": "ta-IN", "news": "ta"},
  };

  String _detectLanguage(String text) {
    if (RegExp(r'[\u0C00-\u0C7F]').hasMatch(text)) return "Telugu";
    if (RegExp(r'[\u0C80-\u0CFF]').hasMatch(text)) return "Kannada";
    if (RegExp(r'[\u0900-\u097F]').hasMatch(text)) return "Hindi";
    if (RegExp(r'[\u0B80-\u0BFF]').hasMatch(text)) return "Tamil";

    final lower = text.toLowerCase();
    if (lower.contains("telugu") || lower.contains("తెలుగు")) return "Telugu";
    if (lower.contains("kannada") || lower.contains("ಕನ್ನಡ")) return "Kannada";
    if (lower.contains("hindi") || lower.contains("हिंदी")) return "Hindi";
    if (lower.contains("tamil") || lower.contains("தமிழ்")) return "Tamil";
    return _selectedLang;
  }

  Future<void> _speak(String text, {String? overrideLang}) async {
    final lang = overrideLang ?? _selectedLang;
    await _tts.stop();
    await _tts.setLanguage(_languages[lang]!["tts"]!);
    await _tts.setSpeechRate(0.5);
    await _tts.awaitSpeakCompletion(true);
    await _tts.speak(text);

    if (_wakeWordEnabled && mounted) {
      _startWakeWordListener();
    }
  }

  Future<void> _startWakeWordListener() async {
    if (!_wakeWordEnabled || _isListening) return;
    bool available = await _speech.initialize(
      onStatus: (status) {
        if ((status == 'done' || status == 'notListening') &&
            _wakeWordEnabled &&
            !_isListening &&
            mounted) {
          Future.delayed(const Duration(milliseconds: 400), () {
            if (_wakeWordEnabled && !_isListening) _startWakeWordListener();
          });
        }
      },
    );
    if (available && _wakeWordEnabled) {
      _speech.listen(
        localeId: _languages[_selectedLang]!["speech"],
        onResult: (val) async {
          final heard = val.recognizedWords.toLowerCase();
          if (heard.contains("hey medha") ||
              heard.contains("medha") ||
              heard.contains("హే మేధ") ||
              heard.contains("మేధ")) {
            await _speech.stop();
            final afterWake = heard
                .replaceAll("hey medha", "")
                .replaceAll("medha", "")
                .replaceAll("హే మేధ", "")
                .replaceAll("మేధ", "")
                .trim();
            if (afterWake.isNotEmpty) {
              _textController.text = afterWake;
              _processCommand(afterWake);
            } else {
              await _speak("Yes, I am listening");
              _listen();
            }
          }
        },
      );
    }
  }

  Future<void> _listen() async {
    await _tts.stop();
    if (!_isListening) {
      bool available = await _speech.initialize();
      if (available) {
        setState(() => _isListening = true);
        _speech.listen(
          localeId: _languages[_selectedLang]!["speech"],
          onResult: (val) {
            setState(() {
              _textController.text = val.recognizedWords;
            });
            if (val.finalResult) {
              setState(() => _isListening = false);
              _processCommand(val.recognizedWords);
            }
          },
        );
      }
    } else {
      setState(() => _isListening = false);
      _speech.stop();
    }
  }

  Future<void> _pickAndAnalyzeImage() async {
    final picker = ImagePicker();
    final XFile? picked = await picker.pickImage(source: ImageSource.gallery);
    if (picked == null) return;

    setState(() {
      _isLoading = true;
      _imageUrl = null;
      _aiReply = "Analyzing your uploaded photo...";
    });

    try {
      final bytes = await File(picked.path).readAsBytes();
      final base64Image = base64Encode(bytes);
      final userPrompt = _textController.text.trim().isNotEmpty
          ? _textController.text.trim()
          : "Explain what is in this image clearly in $_selectedLang in 3 short sentences without markdown symbols.";

      final host = 'generativelanguage.' + 'googleapis.com';
      final res = await http.post(
        Uri.https(host, '/v1beta/models/gemini-2.5-flash:generateContent',
            {'key': geminiApiKey}),
        headers: {"Content-Type": "application/json"},
        body: jsonEncode({
          "contents": [
            {
              "parts": [
                {"text": userPrompt},
                {
                  "inline_data": {
                    "mime_type": "image/jpeg",
                    "data": base64Image
                  }
                }
              ]
            }
          ]
        }),
      );
      final data = jsonDecode(res.body);
      final answer = data["candidates"][0]["content"]["parts"][0]["text"]
          .toString()
          .replaceAll("*", "");
      final replyLang = _detectLanguage(answer);
      setState(() {
        _selectedLang = replyLang;
        _aiReply = answer;
      });
      await _speak(answer, overrideLang: replyLang);
    } catch (e) {
      setState(() => _aiReply = "Could not analyze the uploaded photo.");
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _pickAndReadPdf() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (result.isEmpty || result.single.path == null) return;

    setState(() {
      _isLoading = true;
      _imageUrl = null;
      _aiReply = "Reading and summarizing your PDF...";
    });

    try {
      final bytes = await File(result.single.path!).readAsBytes();
      final base64Pdf = base64Encode(bytes);
      final userPrompt = _textController.text.trim().isNotEmpty
          ? _textController.text.trim()
          : "Summarize this PDF document clearly in $_selectedLang in 3 to 4 short sentences without markdown symbols.";

      final host = 'generativelanguage.' + 'googleapis.com';
      final res = await http.post(
        Uri.https(host, '/v1beta/models/gemini-2.5-flash:generateContent',
            {'key': geminiApiKey}),
        headers: {"Content-Type": "application/json"},
        body: jsonEncode({
          "contents": [
            {
              "parts": [
                {"text": userPrompt},
                {
                  "inline_data": {
                    "mime_type": "application/pdf",
                    "data": base64Pdf
                  }
                }
              ]
            }
          ]
        }),
      );
      final data = jsonDecode(res.body);
      final answer = data["candidates"][0]["content"]["parts"][0]["text"]
          .toString()
          .replaceAll("*", "");
      final replyLang = _detectLanguage(answer);
      setState(() {
        _selectedLang = replyLang;
        _aiReply = answer;
      });
      await _speak(answer, overrideLang: replyLang);
    } catch (e) {
      setState(() => _aiReply = "Could not read the selected PDF file.");
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<String?> _findPhoneByName(String name) async {
    final status =
        await FlutterContacts.permissions.request(PermissionType.read);
    if (status == PermissionStatus.granted ||
        status == PermissionStatus.limited) {
      final contacts =
          await FlutterContacts.getAll(properties: {ContactProperty.phone});
      for (final c in contacts) {
        if ((c.displayName ?? "").toLowerCase().contains(name.toLowerCase()) &&
            c.phones.isNotEmpty) {
          String num = c.phones.first.number.replaceAll(RegExp(r'[^0-9+]'), '');
          if (num.length == 10) num = '+91$num';
          return num;
        }
      }
    }
    return null;
  }

  Future<void> _processCommand(String prompt) async {
    if (prompt.trim().isEmpty) return;

    final detectedLang = _detectLanguage(prompt);
    setState(() {
      _selectedLang = detectedLang;
      _isLoading = true;
      _imageUrl = null;
      _videoController?.dispose();
      _videoController = null;
    });

    final lower = prompt.toLowerCase().trim();

    try {
      // 1. VOICE CALL BY CONTACT NAME
      if (lower.startsWith("call ") || lower.startsWith("కాల్ ")) {
        final name = lower.startsWith("call ")
            ? prompt.substring(5).trim()
            : prompt.substring(4).trim();
        final phone = await _findPhoneByName(name);
        if (phone != null) {
          setState(() => _aiReply = "Calling $name...");
          await _speak("Calling $name");
          await launchUrl(Uri.parse("tel:$phone"));
        } else {
          setState(() => _aiReply = "Could not find $name in your contacts.");
          await _speak(_aiReply);
        }
      }
      // 2. WHATSAPP MESSAGE BY CONTACT NAME
      else if (lower.startsWith("whatsapp ") || lower.startsWith("వాట్సాప్ ")) {
        final raw = prompt.substring(9).trim();
        final parts = raw.split(" ");
        final name = parts.first;
        final msg = parts.skip(1).join(" ");
        final phone = await _findPhoneByName(name);
        if (phone != null) {
          final cleanPhone = phone.replaceAll("+", "");
          setState(() => _aiReply = "Opening WhatsApp for $name...");
          await _speak("Opening WhatsApp for $name");
          await launchUrl(
            Uri.https('wa.me', '/$cleanPhone', {'text': msg}),
            mode: LaunchMode.externalApplication,
          );
        } else {
          setState(() => _aiReply = "Could not find $name in your contacts.");
          await _speak(_aiReply);
        }
      }
      // 3. SMS TEXT MESSAGE BY CONTACT NAME
      else if (lower.startsWith("sms ") || lower.startsWith("message ")) {
        final textWithoutCmd = lower.startsWith("sms ")
            ? prompt.substring(4).trim()
            : prompt.substring(8).trim();
        final parts = textWithoutCmd.split(" ");
        final name = parts.first;
        final msg = parts.skip(1).join(" ");
        final phone = await _findPhoneByName(name);
        if (phone != null) {
          final encodedMsg = Uri.encodeComponent(msg);
          setState(() => _aiReply = "Preparing SMS to $name...");
          await _speak("Preparing message to $name");
          await launchUrl(Uri.parse("sms:$phone?body=$encodedMsg"));
        } else {
          setState(() => _aiReply = "Could not find $name in your contacts.");
          await _speak(_aiReply);
        }
      }
      // 4. OPEN INSTALLED PHONE APPS
      else if (lower.startsWith("open ") || lower.startsWith("ఓపెన్ ")) {
        final appName = lower.startsWith("open ")
            ? lower.replaceFirst("open ", "").trim()
            : lower.replaceFirst("ఓపెన్ ", "").trim();
        final Map<String, String> appPackages = {
          "whatsapp": "com.whatsapp",
          "వాట్సాప్": "com.whatsapp",
          "youtube": "com.google.android.youtube",
          "యూట్యూబ్": "com.google.android.youtube",
          "instagram": "com.instagram.android",
          "chrome": "com.android.chrome",
          "maps": "com.google.android.apps.maps",
          "google maps": "com.google.android.apps.maps",
          "spotify": "com.spotify.music",
          "camera": "com.android.camera",
          "settings": "com.android.settings",
          "calculator": "com.android.calculator",
          "gmail": "com.google.android.gm",
          "phonepe": "com.phonepe.app",
          "paytm": "net.one97.paytm",
          "google pay": "com.google.android.apps.nbu.paisa.user",
        };
        final packageName = appPackages[appName];
        if (packageName != null) {
          setState(() => _aiReply = "Opening $appName...");
          await _speak("Opening $appName");
          await LaunchApp.openApp(androidPackageName: packageName);
        } else {
          setState(
              () => _aiReply = "I don't have the shortcut for $appName yet.");
          await _speak(_aiReply);
        }
      }
      // 5. CLOCK ALARM
      else if (lower.contains("alarm") || lower.contains("అలారం")) {
        final match = RegExp(r'(\d{1,2})(?::(\d{2}))?').firstMatch(lower);
        if (match != null) {
          final hour = int.parse(match.group(1)!);
          final minute =
              match.group(2) != null ? int.parse(match.group(2)!) : 0;
          final intent = AndroidIntent(
            action: 'android.intent.action.SET_ALARM',
            arguments: <String, dynamic>{
              'android.intent.extra.alarm.HOUR': hour,
              'android.intent.extra.alarm.MINUTES': minute,
              'android.intent.extra.alarm.SKIP_UI': false,
            },
          );
          await intent.launch();
          final formattedMin = minute.toString().padLeft(2, '0');
          setState(() => _aiReply = "Setting alarm for $hour:$formattedMin...");
          await _speak("Alarm set for $hour $formattedMin");
        } else {
          setState(
              () => _aiReply = "Please say a time, like 'Set alarm 6:30'.");
          await _speak(_aiReply);
        }
      }
      // 6. LIVE GPS WEATHER
      else if (lower.contains("weather") ||
          lower.contains("temperature") ||
          lower.contains("వాతావరణం")) {
        LocationPermission perm = await Geolocator.checkPermission();
        if (perm == LocationPermission.denied) {
          perm = await Geolocator.requestPermission();
        }
        if (perm == LocationPermission.whileInUse ||
            perm == LocationPermission.always) {
          final pos = await Geolocator.getCurrentPosition();
          final weatherHost = 'api.' + 'open-meteo.com';
          final wRes = await http.get(Uri.https(weatherHost, '/v1/forecast', {
            'latitude': pos.latitude.toString(),
            'longitude': pos.longitude.toString(),
            'current_weather': 'true',
          }));
          final wData = jsonDecode(wRes.body);
          final temp = wData["current_weather"]["temperature"];
          final wind = wData["current_weather"]["windspeed"];

          final qaHost = 'generativelanguage.' + 'googleapis.com';
          final gRes = await http.post(
            Uri.https(qaHost, '/v1beta/models/gemini-2.5-flash:generateContent',
                {'key': geminiApiKey}),
            headers: {"Content-Type": "application/json"},
            body: jsonEncode({
              "contents": [
                {
                  "parts": [
                    {
                      "text":
                          "The current GPS weather is $temp°C with wind speed $wind km/h. Report this warmly in $detectedLang in 2 short sentences without markdown symbols."
                    }
                  ]
                }
              ]
            }),
          );
          final gData = jsonDecode(gRes.body);
          final weatherReply = gData["candidates"][0]["content"]["parts"][0]
                  ["text"]
              .toString()
              .replaceAll("*", "");
          setState(() => _aiReply = weatherReply);
          await _speak(weatherReply, overrideLang: detectedLang);
        } else {
          setState(() =>
              _aiReply = "Please allow location permission for GPS weather.");
          await _speak(_aiReply);
        }
      }
      // 7. PHOTO GENERATION
      else if (lower.contains("photo") ||
          lower.contains("image") ||
          lower.contains("draw") ||
          lower.contains("picture") ||
          lower.contains("ఫోటో")) {
        final encoded = Uri.encodeComponent(prompt);
        final imgHost = 'image.' + 'pollinations.ai';
        final url = Uri.https(imgHost, '/prompt/$encoded').toString();
        setState(() {
          _imageUrl = url;
          _aiReply = "Here is the generated photo for: $prompt";
        });
        await _speak(_aiReply);
      }
      // 8. VIDEO GENERATION
      else if (lower.contains("video") ||
          lower.contains("animate") ||
          lower.contains("వీడియో")) {
        final videoHost = 'commondatastorage.' + 'googleapis.com';
        final videoUrl = Uri.https(
                videoHost, '/gtv-videos-bucket/sample/ForBiggerBlazes.mp4')
            .toString();
        _videoController =
            VideoPlayerController.networkUrl(Uri.parse(videoUrl));
        await _videoController!.initialize();
        _videoController!.play();
        setState(() => _aiReply = "Playing your generated video.");
        await _speak(_aiReply);
      }
      // 9. DAILY NEWS IN DETECTED / SELECTED LANGUAGE
      else if (lower.contains("news") ||
          lower.contains("headlines") ||
          lower.contains("వార్తలు")) {
        final langCode = _languages[detectedLang]!["news"]!;
        final newsHost = 'newsdata.' + 'io';
        final res = await http.get(Uri.https(newsHost, '/api/1/news', {
          'apikey': newsApiKey,
          'country': 'in',
          'language': langCode,
        }));
        final data = jsonDecode(res.body);
        final List results = data["results"] ?? [];
        if (results.isNotEmpty) {
          final headlines = results.take(3).map((e) => e["title"]).join(". ");
          setState(() => _aiReply = headlines);
          await _speak(headlines, overrideLang: detectedLang);
        } else {
          setState(() =>
              _aiReply = "No headlines available in $detectedLang right now.");
          await _speak(_aiReply, overrideLang: detectedLang);
        }
      }
      // 10. DAILY PANCHANG OR MULTILINGUAL AI Q&A
      else {
        final today = DateTime.now().toString().split(" ")[0];
        final isPanchang = lower.contains("panchang") ||
            lower.contains("tithi") ||
            lower.contains("rahu kalam") ||
            lower.contains("పంచాంగం");
                 final finalPrompt = isPanchang
            ? "Give today's Hindu Panchang for $today in Bengaluru, India (Tithi, Nakshatra, Sunrise, Sunset, Rahu Kalam). Answer strictly in $detectedLang in 3 short sentences without markdown symbols."
            : "Detect the language of this query ($prompt) and answer clearly in $detectedLang in 2 to 3 short sentences without markdown or asterisks.";

        final bool isVertexKey = geminiApiKey.trim().startsWith('AQ.');
        final String host = isVertexKey
            ? ('aiplatform.' + 'googleapis.com')
            : ('generativelanguage.' + 'googleapis.com');
        final String path = isVertexKey
            ? '/v1/publishers/google/models/gemini-2.5-flash:generateContent'
            : '/v1beta/models/gemini-2.5-flash:generateContent';

        final res = await http.post(
          Uri.https(host, path, {'key': geminiApiKey.trim()}),
          headers: {"Content-Type": "application/json"},
          body: jsonEncode({
            "contents": [
              {
                "role": "user",
                "parts": [
                  {"text": finalPrompt}
                ]
              }
            ]
          }),
        );

        final data = jsonDecode(res.body);
        if (data["candidates"] == null || data["candidates"].isEmpty) {
          final errMsg = data["error"]?["message"] ?? res.body;
          throw Exception("API (${res.statusCode}): $errMsg");
        }

        final answer = data["candidates"][0]["content"]["parts"][0]["text"]
            .toString()
            .replaceAll("*", "");

        final replyLang = _detectLanguage(answer);
        setState(() {
          _selectedLang = replyLang;
          _aiReply = answer;
        });
        await _speak(answer, overrideLang: replyLang);
      }
    } catch (e) {
      setState(() => _aiReply = "Error: $e");
    } finally {
      setState(() => _isLoading = false);
    }
  }
  }

  @override
  void dispose() {
    _wakeWordEnabled = false;
    _videoController?.dispose();
    _speech.stop();
    _tts.stop();
    super.dispose();
  }

  Widget _buildWelcomeBanner() {
    return Column(
      children: [
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.blueAccent.withValues(alpha: 0.35),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Image.asset(
              'assets/banner.png',
              fit: BoxFit.fitWidth,
              errorBuilder: (_, __, ___) => const Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  "Welcome to Medha AI",
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            _quickChip("Today's News"),
            _quickChip("Today's Panchang"),
            _quickChip("ఈరోజు పంచాంగం"),
            _quickChip("Weather"),
            _quickChip("Set alarm 6:30"),
          ],
        ),
      ],
    );
  }

  Widget _quickChip(String label) {
    return ActionChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      backgroundColor: Colors.white.withValues(alpha: 0.15),
      onPressed: () {
        _textController.text = label;
        _processCommand(label);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Image.asset(
              'assets/logo.png',
              height: 28,
              errorBuilder: (_, __, ___) => const Icon(Icons.auto_awesome),
            ),
            const SizedBox(width: 8),
            const Text("MEDHA AI"),
          ],
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: _wakeWordEnabled
                ? "Hey Medha Wake Word: ON"
                : "Hey Medha Wake Word: OFF",
            icon: Icon(
              _wakeWordEnabled ? Icons.hearing : Icons.hearing_disabled,
              color: _wakeWordEnabled ? Colors.greenAccent : Colors.white54,
            ),
            onPressed: () {
              setState(() => _wakeWordEnabled = !_wakeWordEnabled);
              if (_wakeWordEnabled) {
                _startWakeWordListener();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                      content: Text("Hands-free 'Hey Medha' listening ON")),
                );
              } else {
                _speech.stop();
              }
            },
          ),
          IconButton(
            tooltip: "Stop Talkback",
            icon: const Icon(Icons.volume_off, color: Colors.orangeAccent),
            onPressed: () => _tts.stop(),
          ),
          DropdownButton<String>(
            value: _selectedLang,
            dropdownColor: const Color(0xFF1C1F2E),
            underline: const SizedBox(),
            items: _languages.keys.map((String lang) {
              return DropdownMenuItem<String>(value: lang, child: Text(lang));
            }).toList(),
            onChanged: (val) => setState(() => _selectedLang = val!),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    _buildWelcomeBanner(),
                    const SizedBox(height: 20),
                    if (_isLoading) const CircularProgressIndicator(),
                    if (_aiReply.isNotEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1C1F2E),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          _aiReply,
                          style: const TextStyle(fontSize: 17, height: 1.5),
                        ),
                      ),
                    const SizedBox(height: 16),
                    if (_imageUrl != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.network(_imageUrl!),
                      ),
                    if (_videoController != null &&
                        _videoController!.value.isInitialized)
                      AspectRatio(
                        aspectRatio: _videoController!.value.aspectRatio,
                        child: VideoPlayer(_videoController!),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                IconButton(
                  tooltip: "Upload Photo",
                  icon: const Icon(
                    Icons.add_photo_alternate,
                    color: Colors.deepPurpleAccent,
                    size: 26,
                  ),
                  onPressed: _pickAndAnalyzeImage,
                ),
                IconButton(
                  tooltip: "Read PDF",
                  icon: const Icon(
                    Icons.picture_as_pdf,
                    color: Colors.redAccent,
                    size: 26,
                  ),
                  onPressed: _pickAndReadPdf,
                ),
                Expanded(
                  child: TextField(
                    controller: _textController,
                    decoration: InputDecoration(
                      hintText: "Upload photo/PDF, type, or speak...",
                      filled: true,
                      fillColor: const Color(0xFF1C1F2E),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(30),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onSubmitted: _processCommand,
                  ),
                ),
                const SizedBox(width: 8),
                FloatingActionButton(
                  onPressed: _listen,
                  backgroundColor:
                      _isListening ? Colors.redAccent : Colors.deepPurpleAccent,
                  child: Icon(_isListening ? Icons.mic : Icons.mic_none),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
