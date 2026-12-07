import 'package:flutter/material.dart';
import '../core/services/salah_focus_service.dart';
import '../models/app_blocker_model.dart';

class AppBlockerProvider extends ChangeNotifier {
  final SalahFocusService _service = SalahFocusService();

  List<BlockedAppInfo> _apps = [];
  bool _isLoading = false;
  bool _isServiceEnabled = true;
  int _todayPausesCompleted = 0;
  PauseType _selectedPauseType = PauseType.dhikr;
  RuleType _activeRuleType = RuleType.salahFocus;

  // Pre-configured Islamic Pause Content
  final List<DhikrItem> dhikrList = [
    DhikrItem(arabic: 'سُبْحَانَ اللَّهِ', transliteration: 'SubhanAllah', translation: 'Glory be to Allah', targetCount: 33),
    DhikrItem(arabic: 'الْحَمْدُ لِلَّهِ', transliteration: 'Alhamdulillah', translation: 'Praise be to Allah', targetCount: 33),
    DhikrItem(arabic: 'اللَّهُ أَكْبَرُ', transliteration: 'Allahu Akbar', translation: 'Allah is the Greatest', targetCount: 33),
    DhikrItem(arabic: 'أَسْتَغْفِرُ اللَّهَ', transliteration: 'Astaghfirullah', translation: 'I seek forgiveness from Allah', targetCount: 33),
  ];

  final List<QuranAyahItem> quranList = [
    QuranAyahItem(
      surahName: 'Al-Baqarah',
      surahNumber: 2,
      ayahNumber: 152,
      arabicText: 'فَاذْكُرُونِي أَذْكُرْكُمْ وَاشْكُرُوا لِي وَلَا تَكْفُرُونِ',
      transliteration: 'Fadhkurooni adhkurkum washkuroo lee wala takfuroon',
      translation: 'Remember Me; I will remember you. Be grateful to Me, and never be ungrateful.',
    ),
    QuranAyahItem(
      surahName: 'Ar-Ra\'d',
      surahNumber: 13,
      ayahNumber: 28,
      arabicText: 'أَلَا بِذِكْرِ اللَّهِ تَطْمَئِنُّ الْقُلُوبُ',
      transliteration: 'Ala bidhikrillahi tatma\'innul quloob',
      translation: 'Unquestionably, by the remembrance of Allah do hearts find rest.',
    ),
    QuranAyahItem(
      surahName: 'Al-Inshirah',
      surahNumber: 94,
      ayahNumber: 5,
      arabicText: 'فَإِنَّ مَعَ الْعُسْرِ يُسْرًا',
      transliteration: 'Fa inna ma\'al \'usri yusra',
      translation: 'For indeed, with hardship comes ease.',
    ),
  ];

  final List<QuizQuestion> quizList = [
    QuizQuestion(
      question: 'Which daily prayer is offered at dawn before sunrise?',
      options: ['Fajr', 'Dhuhr', 'Asr', 'Isha'],
      correctIndex: 0,
      explanation: 'Fajr is the morning prayer performed before sunrise.',
    ),
    QuizQuestion(
      question: 'What is the virtue of remembering Allah before opening an app?',
      options: ['Saves time', 'Clears distraction and earns reward (Dhikr)', 'Increases screen time', 'None'],
      correctIndex: 1,
      explanation: 'Turning mindless scrolling into Dhikr brings peace and spiritual reward.',
    ),
    QuizQuestion(
      question: 'How many compulsory (Farz) prayers are there in a day?',
      options: ['3', '4', '5', '7'],
      correctIndex: 2,
      explanation: 'Muslims perform 5 daily obligatory prayers.',
    ),
  ];

  // Getters
  List<BlockedAppInfo> get apps => _apps;
  bool get isLoading => _isLoading;
  bool get isServiceEnabled => _isServiceEnabled;
  int get todayPausesCompleted => _todayPausesCompleted;
  PauseType get selectedPauseType => _selectedPauseType;
  RuleType get activeRuleType => _activeRuleType;
  int get blockedAppsCount => _apps.where((a) => a.isBlocked).length;

  AppBlockerProvider() {
    init();
  }

  Future<void> init() async {
    _isLoading = true;
    notifyListeners();

    _apps = await _service.loadBlockedApps();
    _todayPausesCompleted = await _service.getTodayPausesCount();
    _isServiceEnabled = await _service.isAppBlockingEnabled();

    _isLoading = false;
    notifyListeners();
  }

  /// Toggle app block status
  Future<void> toggleAppBlock(String packageName) async {
    final index = _apps.indexWhere((a) => a.packageName == packageName);
    if (index != -1) {
      _apps[index].isBlocked = !_apps[index].isBlocked;
      notifyListeners();
      await _service.saveBlockedApps(_apps);
    }
  }

  /// Change active Rule Type (Salah Focus, All Day, Daily Limit, Schedule, Presets)
  void setActiveRule(RuleType ruleType) {
    _activeRuleType = ruleType;
    notifyListeners();
  }

  /// Set preferred pause intervention type
  void setPauseType(PauseType type) {
    _selectedPauseType = type;
    notifyListeners();
  }

  /// Record completed pause intervention
  Future<void> recordCompletedPause() async {
    _todayPausesCompleted = await _service.incrementTodayPauses();
    notifyListeners();
  }

  /// Request permissions on device
  Future<bool> requestPermissions() async {
    final granted = await _service.requestPlatformPermissions();
    _isServiceEnabled = granted;
    notifyListeners();
    return granted;
  }

  /// Get current Prayer Lock status info
  Map<String, dynamic> getPrayerLockStatus() {
    return _service.getCurrentPrayerLockInfo();
  }
}
