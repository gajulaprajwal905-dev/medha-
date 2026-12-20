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

class ChatMessage {
  final String text;
  final bool isUser;
  final String? imageUrl;
  final DateTime timestamp;

  ChatMessage({
    required this.text,
    required this.isUser,
    this.imageUrl,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();
}

class MedhaHomeScreen extends StatefulWidget {
  const MedhaHomeScreen({super.key});

  @override
  State<MedhaHomeScreen> createState() => _MedhaHomeScreenState();
}

class _MedhaHomeScreenState extends State<MedhaHomeScreen> {
  final String _defaultGeminiKey =
      const String.fromEnvironment('GEMINI_API_KEY');
  String _customGeminiKey = "";
  String get geminiApiKey => _customGeminiKey.trim().isNotEmpty
      ? _customGeminiKey.trim()
      : _defaultGeminiKey.trim();

  final String newsApiKey = "pub_eb8f60c673fd487a88601b985462b486";

  final stt.SpeechToText _speech = stt.SpeechToText();
  final FlutterTts _tts = FlutterTts();
  final TextEditingController _textController = TextEditingController();
  final TextEditingController _customKeyController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  int _currentTab = 0; // 0 = Chat, 1 = Library, 2 = Settings
  bool _isListening = false;
  bool _isLoading = false;
  bool _wakeWordEnabled = false;
  bool _autoSpeak = true;
  double _speechRate = 0.5;
  String _selectedLang = "English";

  final List<ChatMessage> _messages = [];
  final List<ChatMessage> _libraryItems = [];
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
    return _selectedLang;
  }

  void _addMessage(String text,
      {required bool isUser, String? imageUrl, bool saveToLibrary = false}) {
    setState(() {
      final msg = ChatMessage(text: text, isUser: isUser, imageUrl: imageUrl);
      _messages.add(msg);
      if (saveToLibrary && !isUser) {
        _libraryItems.insert(0, msg);
      }
    });
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _speak(String text, {String? overrideLang}) async {
    if (!_autoSpeak) return;
    final lang = overrideLang ?? _selectedLang;
    await _tts.stop();
    await _tts.setLanguage(_languages[lang]!["tts"]!);
    await _tts.setSpeechRate(_speechRate);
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
              final text = val.recognizedWords.trim();
              if (text.isNotEmpty) {
                _textController.clear();
                _processCommand(text);
              }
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

    final userPrompt = _textController.text.trim().isNotEmpty
        ? _textController.text.trim()
        : "Explain what is in this image clearly in $_selectedLang in 3 short sentences without markdown symbols.";
    _textController.clear();

    _addMessage("Uploaded a photo: $userPrompt", isUser: true);
    setState(() => _isLoading = true);

    try {
      final bytes = await File(picked.path).readAsBytes();
      final base64Image = base64Encode(bytes);

      final host = 'generativelanguage.' + 'googleapis.com';
      final res = await http.post(
        Uri.https(host, '/v1beta/models/gemini-3.5-flash-lite:generateContent',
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
      _addMessage(answer, isUser: false, saveToLibrary: true);
      await _speak(answer, overrideLang: replyLang);
    } catch (e) {
      _addMessage("Could not analyze the uploaded photo: $e", isUser: false);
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

    final userPrompt = _textController.text.trim().isNotEmpty
        ? _textController.text.trim()
        : "Summarize this PDF document clearly in $_selectedLang in 3 to 4 short sentences without markdown symbols.";
    _textController.clear();

    _addMessage("Uploaded PDF: ${result.single.name}", isUser: true);
    setState(() => _isLoading = true);

    try {
      final bytes = await File(result.single.path!).readAsBytes();
      final base64Pdf = base64Encode(bytes);

      final host = 'generativelanguage.' + 'googleapis.com';
      final res = await http.post(
        Uri.https(host, '/v1beta/models/gemini-3.5-flash-lite:generateContent',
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

class ChatMessage {
  final String text;
  final bool isUser;
  final String? imageUrl;
  final DateTime timestamp;

  ChatMessage({
    required this.text,
    required this.isUser,
    this.imageUrl,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();
}

class MedhaHomeScreen extends StatefulWidget {
  const MedhaHomeScreen({super.key});

  @override
  State<MedhaHomeScreen> createState() => _MedhaHomeScreenState();
}

class _MedhaHomeScreenState extends State<MedhaHomeScreen> {
  final String _defaultGeminiKey =
      const String.fromEnvironment('GEMINI_API_KEY');
  String _customGeminiKey = "";
  String get geminiApiKey => _customGeminiKey.trim().isNotEmpty
      ? _customGeminiKey.trim()
      : _defaultGeminiKey.trim();

  final String newsApiKey = "pub_eb8f60c673fd487a88601b985462b486";

  final stt.SpeechToText _speech = stt.SpeechToText();
  final FlutterTts _tts = FlutterTts();
  final TextEditingController _textController = TextEditingController();
  final TextEditingController _customKeyController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  int _currentTab = 0; // 0 = Chat, 1 = Library, 2 = Settings
  bool _isListening = false;
  bool _isLoading = false;
  bool _wakeWordEnabled = false;
  bool _autoSpeak = true;
  double _speechRate = 0.5;
  String _selectedLang = "English";

  final List<ChatMessage> _messages = [];
  final List<ChatMessage> _libraryItems = [];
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
    return _selectedLang;
  }

  void _addMessage(String text,
      {required bool isUser, String? imageUrl, bool saveToLibrary = false}) {
    setState(() {
      final msg = ChatMessage(text: text, isUser: isUser, imageUrl: imageUrl);
      _messages.add(msg);
      if (saveToLibrary && !isUser) {
        _libraryItems.insert(0, msg);
      }
    });
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _speak(String text, {String? overrideLang}) async {
    if (!_autoSpeak) return;
    final lang = overrideLang ?? _selectedLang;
    await _tts.stop();
    await _tts.setLanguage(_languages[lang]!["tts"]!);
    await _tts.setSpeechRate(_speechRate);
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
              final text = val.recognizedWords.trim();
              if (text.isNotEmpty) {
                _textController.clear();
                _processCommand(text);
              }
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

    final userPrompt = _textController.text.trim().isNotEmpty
        ? _textController.text.trim()
        : "Explain what is in this image clearly in $_selectedLang in 3 short sentences without markdown symbols.";
    _textController.clear();

    _addMessage("Uploaded a photo: $userPrompt", isUser: true);
    setState(() => _isLoading = true);

    try {
      final bytes = await File(picked.path).readAsBytes();
      final base64Image = base64Encode(bytes);

      final host = 'generativelanguage.' + 'googleapis.com';
      final res = await http.post(
        Uri.https(host, '/v1beta/models/gemini-3.5-flash-lite:generateContent',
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
      _addMessage(answer, isUser: false, saveToLibrary: true);
      await _speak(answer, overrideLang: replyLang);
    } catch (e) {
      _addMessage("Could not analyze the uploaded photo: $e", isUser: false);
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

    final userPrompt = _textController.text.trim().isNotEmpty
        ? _textController.text.trim()
        : "Summarize this PDF document clearly in $_selectedLang in 3 to 4 short sentences without markdown symbols.";
    _textController.clear();

    _addMessage("Uploaded PDF: ${result.single.name}", isUser: true);
    setState(() => _isLoading = true);

    try {
      final bytes = await File(result.single.path!).readAsBytes();
      final base64Pdf = base64Encode(bytes);

      final host = 'generativelanguage.' + 'googleapis.com';
      final res = await http.post(
        Uri.https(host, '/v1beta/models/gemini-3.5-flash-lite:generateContent',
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
