enum RuleType { salahFocus, allDay, dailyLimit, schedule, preset }
enum PauseType { dhikr, quran, quiz, reflection, dua }

class BlockedAppInfo {
  final String appName;
  final String packageName; // Android package or iOS Bundle ID
  final String category;
  bool isBlocked;
  int dailyLimitMinutes;
  int todayUsageMinutes;
  final String? iconUrl;

  BlockedAppInfo({
    required this.appName,
    required this.packageName,
    required this.category,
    this.isBlocked = false,
    this.dailyLimitMinutes = 60,
    this.todayUsageMinutes = 0,
    this.iconUrl,
  });

  Map<String, dynamic> toJson() => {
        'appName': appName,
        'packageName': packageName,
        'category': category,
        'isBlocked': isBlocked,
        'dailyLimitMinutes': dailyLimitMinutes,
        'todayUsageMinutes': todayUsageMinutes,
        'iconUrl': iconUrl,
      };

  factory BlockedAppInfo.fromJson(Map<String, dynamic> json) => BlockedAppInfo(
        appName: json['appName'] ?? '',
        packageName: json['packageName'] ?? '',
        category: json['category'] ?? 'General',
        isBlocked: json['isBlocked'] ?? false,
        dailyLimitMinutes: json['dailyLimitMinutes'] ?? 60,
        todayUsageMinutes: json['todayUsageMinutes'] ?? 0,
        iconUrl: json['iconUrl'],
      );
}

class AppBlockerRule {
  final String id;
  final String name;
  final String description;
  final RuleType ruleType;
  bool isActive;
  final String iconName;
  final String timeDetails;

  AppBlockerRule({
    required this.id,
    required this.name,
    required this.description,
    required this.ruleType,
    this.isActive = true,
    required this.iconName,
    required this.timeDetails,
  });
}

class DhikrItem {
  final String arabic;
  final String transliteration;
  final String translation;
  final int targetCount;

  DhikrItem({
    required this.arabic,
    required this.transliteration,
    required this.translation,
    this.targetCount = 33,
  });
}

class QuranAyahItem {
  final String surahName;
  final int surahNumber;
  final int ayahNumber;
  final String arabicText;
  final String transliteration;
  final String translation;

  QuranAyahItem({
    required this.surahName,
    required this.surahNumber,
    required this.ayahNumber,
    required this.arabicText,
    required this.transliteration,
    required this.translation,
  });
}

class QuizQuestion {
  final String question;
  final List<String> options;
  final int correctIndex;
  final String explanation;

  QuizQuestion({
    required this.question,
    required this.options,
    required this.correctIndex,
    required this.explanation,
  });
}
