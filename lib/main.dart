// ============================================================================
//  NANDU SPENDS  -  Voice-first smart spending tracker with Domain NER,
//                   "Hey Nandu" Hands-Free Wake Word, Conversational Analytics,
//                   Forecasting, What-If Engine & Scheduled Bill Notifications
// ============================================================================

import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter_timezone/flutter_timezone.dart';

typedef JsonMap = Map<String, dynamic>;
typedef JsonList = List<JsonMap>;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.init();
  runApp(const NanduSpendsApp());
}

// ============================================================================
// 1. SCHEDULED LOCAL NOTIFICATION SERVICE
// ============================================================================

class NotificationService {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static bool _initialized = false;

  static Future<void> init() async {
    if (_initialized) return;
    tz.initializeTimeZones();
    try {
      final String tzName = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(tzName));
    } catch (_) {
      tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
    }

    const androidInit = AndroidInitializationSettings('@mipmap/launcher_icon');
    const iosInit = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );
    const settings = InitializationSettings(android: androidInit, iOS: iosInit);
    try {
      await _plugin.initialize(settings);
    } catch (_) {
      const fallbackInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      await _plugin.initialize(
        const InitializationSettings(android: fallbackInit, iOS: iosInit),
      );
    }

    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    try {
      await androidImpl?.requestNotificationsPermission();
    } catch (_) {}
    try {
      await androidImpl?.requestExactAlarmsPermission();
    } catch (_) {}

    _initialized = true;
  }

  static Future<void> scheduleBillReminder({
    required int id,
    required String title,
    required double amount,
    required DateTime scheduledDateTime,
  }) async {
    await init();
    final now = DateTime.now();
    final target = scheduledDateTime.isAfter(now)
        ? scheduledDateTime
        : now.add(const Duration(seconds: 10));

    final tzScheduled = tz.TZDateTime.from(target, tz.local);

    const androidDetails = AndroidNotificationDetails(
      'nandu_bill_reminders',
      'Bill & Medicine Reminders',
      channelDescription: 'Scheduled alerts for upcoming bills and medicines',
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
      icon: '@mipmap/launcher_icon',
    );
    const details = NotificationDetails(
      android: androidDetails,
      iOS: DarwinNotificationDetails(),
    );

    try {
      await _plugin.zonedSchedule(
        id,
        'Bill Reminder: $title (${inr(amount)})',
        'Tap Nandu Spends to mark $title as paid.',
        tzScheduled,
        details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    } catch (_) {
      try {
        await _plugin.zonedSchedule(
          id,
          'Bill Reminder: $title (${inr(amount)})',
          'Tap Nandu Spends to mark $title as paid.',
          tzScheduled,
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
        );
      } catch (_) {}
    }
  }

  static Future<void> cancelReminder(int id) async {
    try {
      await _plugin.cancel(id);
    } catch (_) {}
  }
}

// ============================================================================
// 2. THEME, COLOURS, CATEGORY STYLES, HELPERS
// ============================================================================

class AppColors {
  static const Color seed = Color(0xFF6C4DFF);
  static const Color seedLight = Color(0xFF9C7BFF);
  static const Color pink = Color(0xFFFF6FA5);
}

class NanduSpendsApp extends StatelessWidget {
  const NanduSpendsApp({super.key});

  ThemeData _buildTheme(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.seed,
      brightness: brightness,
    );
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      scaffoldBackgroundColor: brightness == Brightness.light
          ? const Color(0xFFF5F2FF)
          : scheme.surface,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Nandu Spends',
      debugShowCheckedModeBanner: false,
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.1),
          ),
          child: child!,
        );
      },
      theme: _buildTheme(Brightness.light),
      darkTheme: _buildTheme(Brightness.dark),
      home: const HomeScreen(),
    );
  }
}

class CategoryStyle {
  final IconData icon;
  final Color color;
  const CategoryStyle(this.icon, this.color);

  static const Map<String, CategoryStyle> all = {
    'Food & Dining': CategoryStyle(Icons.restaurant_rounded, Color(0xFFFF7043)),
    'Groceries': CategoryStyle(Icons.local_grocery_store_rounded, Color(0xFF43A047)),
    'Travel & Transport': CategoryStyle(Icons.directions_car_rounded, Color(0xFF1E88E5)),
    'Utilities & Bills': CategoryStyle(Icons.receipt_long_rounded, Color(0xFF00897B)),
    'Shopping': CategoryStyle(Icons.shopping_bag_rounded, Color(0xFFEC407A)),
    'Entertainment': CategoryStyle(Icons.movie_rounded, Color(0xFF8E24AA)),
    'Others': CategoryStyle(Icons.category_rounded, Color(0xFF78909C)),
  };

  static CategoryStyle of(String category) => all[category] ?? all['Others']!;
}

String inr(num value) {
  final s = value.round().abs().toString();
  String out;
  if (s.length <= 3) {
    out = s;
  } else {
    final last3 = s.substring(s.length - 3);
    final rest = s.substring(0, s.length - 3).replaceAllMapped(
          RegExp(r'(\d)(?=(\d\d)+$)'),
          (m) => '${m[1]},',
        );
    out = '$rest,$last3';
  }
  return '${value < 0 ? '-' : ''}\u20B9$out';
}

String formatDateTimeFriendly(DateTime dt) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
  ];
  final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
  final min = dt.minute.toString().padLeft(2, '0');
  final ampm = dt.hour >= 12 ? 'PM' : 'AM';
  return '${dt.day} ${months[dt.month - 1]} ${dt.year} • $hour12:$min $ampm';
}

// ============================================================================
// 3. DOMAIN NER ENGINE + CONVERSATIONAL ANALYTICS + SQLITE
// ============================================================================

class ExtractedEntities {
  final double amount;
  final String category;
  final String? merchant;
  final String? paymentMethod;
  final String date;
  final String dateLabel;
  final String rawText;

  const ExtractedEntities({
    required this.amount,
    required this.category,
    this.merchant,
    this.paymentMethod,
    required this.date,
    required this.dateLabel,
    required this.rawText,
  });
}

class _DateWindow {
  final String key;
  final String label;
  final String startDate;
  final String endDate;
  const _DateWindow(this.key, this.label, this.startDate, this.endDate);
}

class LocalFinanceEngine {
  static Database? _db;

  static int? lastTxId;
  static JsonMap? lastTxSnapshot;
  static DateTime? lastTxTimestamp;

  static String lastQueryPeriod = 'month';
  static String? lastQueryCategory;
  static String? lastQuerySubKeyword;
  static JsonMap? lastReferencedTx;
  static int lastReferencedTxOffset = 0;
  static String lastQueryTopic = 'total';

  static const Map<String, List<String>> categoryRules = {
    "Food & Dining": [
      "lunch", "dinner", "breakfast", "coffee", "tea", "food",
      "restaurant", "burger", "pizza", "zomato", "swiggy", "cafe", "snack", "eat", "hotel"
    ],
    "Groceries": [
      "groceries", "grocery", "supermarket", "milk", "vegetables", "fruits",
      "mart", "provision", "bread", "eggs", "store", "bigbasket", "zepto", "blinkit"
    ],
    "Travel & Transport": [
      "cab", "uber", "ola", "taxi", "bus", "train", "flight", "metro", "transport", "travel",
      "petrol", "diesel", "fuel", "auto", "parking", "toll", "ride", "rapido"
    ],
    "Utilities & Bills": [
      "electricity", "water", "wifi", "internet", "recharge", "bescom", "utilities",
      "rent", "bill", "bills", "mobile", "gas", "medicine", "medicines", "pharmacy", "doctor", "tablet", "hospital"
    ],
    "Shopping": [
      "clothes", "shoes", "amazon", "flipkart", "mall", "myntra", "shopping",
      "electronics", "shirt", "pants", "dress", "watch"
    ],
    "Entertainment": [
      "movie", "movies", "cinema", "netflix", "game", "gaming", "concert",
      "ticket", "tickets", "bookmyshow", "entertainment", "theatre", "theater"
    ]
  };

  static const Map<String, String> paymentAliases = {
    'upi': 'UPI',
    'gpay': 'GPay (UPI)',
    'google pay': 'GPay (UPI)',
    'phonepe': 'PhonePe (UPI)',
    'paytm': 'Paytm (UPI)',
    'cash': 'Cash',
    'credit card': 'Credit Card',
    'debit card': 'Debit Card',
    'card': 'Card',
    'net banking': 'NetBanking',
    'wallet': 'Wallet',
  };

  static const List<String> knownMerchants = [
    'Swiggy', 'Zomato', 'Amazon', 'Flipkart', 'Uber', 'Ola', 'Rapido',
    'Apollo Pharmacy', 'MedPlus', 'BigBasket', 'Zepto', 'Blinkit',
    'Starbucks', 'DMart', 'Reliance Fresh', 'BookMyShow', 'Netflix', 'BESCOM'
  ];

  static const Map<String, int> _wordNums = {
    'zero': 0, 'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5,
    'six': 6, 'seven': 7, 'eight': 8, 'nine': 9, 'ten': 10, 'eleven': 11,
    'twelve': 12, 'thirteen': 13, 'fourteen': 14, 'fifteen': 15,
    'sixteen': 16, 'seventeen': 17, 'eighteen': 18, 'nineteen': 19,
    'twenty': 20, 'thirty': 30, 'forty': 40, 'fifty': 50, 'sixty': 60,
    'seventy': 70, 'eighty': 80, 'ninety': 90,
  };

  // ---------------------------------------------------------------- database
  static Future<Database> get database async {
    if (_db != null) return _db!;
    final dbPath = await getDatabasesPath();
    final path = p.join(dbPath, 'voicespend_v2.db');

    _db = await openDatabase(
      path,
      version: 3,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE transactions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            amount REAL NOT NULL,
            category TEXT NOT NULL,
            date TEXT NOT NULL,
            raw_text TEXT,
            merchant TEXT,
            payment_method TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE settings (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE reminders (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL,
            amount REAL NOT NULL,
            category TEXT NOT NULL,
            due_label TEXT NOT NULL,
            due_at TEXT
          )
        ''');
        await db.insert('settings', {'key': 'budget_limit', 'value': '10000.0'});
        await db.insert('reminders', {
          'title': 'Monthly Medicines',
          'amount': 850.0,
          'category': 'Utilities & Bills',
          'due_label': 'Due Monthly',
          'due_at': null,
        });
        await db.insert('reminders', {
          'title': 'Electricity Bill',
          'amount': 1200.0,
          'category': 'Utilities & Bills',
          'due_label': 'Due 5th of Month',
          'due_at': null,
        });
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('ALTER TABLE transactions ADD COLUMN merchant TEXT');
          await db.execute('ALTER TABLE transactions ADD COLUMN payment_method TEXT');
        }
        if (oldVersion < 3) {
          await db.execute('ALTER TABLE reminders ADD COLUMN due_at TEXT');
        }
      },
    );
    return _db!;
  }

  // ------------------------------------------------------- NER EXTRACTORS
  static String mapCategory(String text) {
    final lower = text.toLowerCase();
    for (final entry in categoryRules.entries) {
      for (final kw in entry.value) {
        final regex = RegExp(r'\b' + RegExp.escape(kw) + r'\b');
        if (regex.hasMatch(lower)) return entry.key;
      }
    }
    return "Others";
  }

  static List<String> extractAllCategories(String text) {
    final lower = text.toLowerCase();
    final List<String> found = [];
    for (final entry in categoryRules.entries) {
      for (final kw in entry.value) {
        if (RegExp(r'\b' + RegExp.escape(kw) + r'\b').hasMatch(lower)) {
          if (!found.contains(entry.key)) found.add(entry.key);
        }
      }
    }
    return found;
  }

  static const String _numWordPattern =
      r'(?:zero|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|'
      r'thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|'
      r'thirty|forty|fifty|sixty|seventy|eighty|ninety|hundred|thousand|lakh|lakhs)';

  static String _cleanForAmount(String text) {
    var t = text.toLowerCase().replaceAll(RegExp(r'(?<=\d),(?=\d{3})'), '');
    t = t.replaceAll(RegExp(r'[\u20B9?.!]'), ' ');
    t = t.replaceAll(RegExp(r'\b\d+\s+days?\s+ago\b'), ' ');
    t = t.replaceAll(RegExp(r'\bat\s+\d{1,2}(?::\d{2})?\s*(?:am|pm|a\.m\.|p\.m\.)?\b'), ' ');
    t = t.replaceAll(RegExp(r'\bin\s+\d+\s*(?:seconds?|secs?|minutes?|mins?|hours?|hrs?|days?)\b'), ' ');
    t = t.replaceAllMapped(
      RegExp('\\b($_numWordPattern)\\s+and\\s+(?=$_numWordPattern\\b)'),
      (m) => '${m[1]} ',
    );
    return t;
  }

  static double extractAmount(String text) {
    final t = _cleanForAmount(text);
    final match = RegExp(
      r'\b(\d+(?:\.\d{1,2})?)(?!\d)(?!\.\d)'
      r'(?!\s*(?:kgs?|gms?|g|litres?|liters?|l|ml|kms?|pcs|pieces|items|people|persons|days?|hours?|hrs?|mins?|minutes?|secs?|seconds?|percent|am|pm)\b)'
      r'\s*(k|thousand|lakh|lakhs|crore|crores)?\b',
    ).firstMatch(t);
    if (match != null) {
      final base = double.tryParse(match.group(1)!) ?? 0.0;
      switch (match.group(2)) {
        case 'k':
        case 'thousand':
          return base * 1000;
        case 'lakh':
        case 'lakhs':
          return base * 100000;
        case 'crore':
        case 'crores':
          return base * 10000000;
        default:
          return base;
      }
    }
    return _wordsToNumber(t);
  }

  static double _wordsToNumber(String t) {
    double best = 0, total = 0, current = 0;
    bool active = false;

    void flush() {
      if (active) {
        final v = total + current;
        if (v > best) best = v;
      }
      total = 0;
      current = 0;
      active = false;
    }

    for (final w in t.split(RegExp(r'[^a-z]+'))) {
      if (_wordNums.containsKey(w)) {
        current += _wordNums[w]!;
        active = true;
      } else if (w == 'hundred') {
        current = (current == 0 ? 1 : current) * 100;
        active = true;
      } else if (w == 'thousand' || (w == 'k' && active)) {
        total += (current == 0 ? 1 : current) * 1000;
        current = 0;
        active = true;
      } else if (w == 'lakh' || w == 'lakhs') {
        total += (current == 0 ? 1 : current) * 100000;
        current = 0;
        active = true;
      } else if (w == 'and' && active) {
        continue;
      } else {
        flush();
      }
    }
    flush();
    return best > 1 ? best : 0.0;
  }

  static String? extractPaymentMethod(String text) {
    final lower = text.toLowerCase();
    for (final entry in paymentAliases.entries) {
      if (RegExp(r'\b' + RegExp.escape(entry.key) + r'\b').hasMatch(lower)) {
        return entry.value;
      }
    }
    return null;
  }

  static String? extractMerchant(String text) {
    final lower = text.toLowerCase();
    for (final brand in knownMerchants) {
      if (RegExp(r'\b' + RegExp.escape(brand.toLowerCase()) + r'\b').hasMatch(lower)) {
        return brand;
      }
    }

    final prepMatch = RegExp(
      r'\b(?:at|to|from)\s+([a-zA-Z][a-zA-Z0-9&\s]{1,24}?)(?=\s+(?:for|on|via|by|using|yesterday|today|rupees|rs|\d)|$)',
      caseSensitive: false,
    ).firstMatch(text);

    if (prepMatch != null) {
      final candidate = prepMatch.group(1)!.trim();
      const stopWords = {
        'lunch', 'dinner', 'breakfast', 'coffee', 'tea', 'food', 'groceries',
        'cab', 'auto', 'bus', 'train', 'petrol', 'medicine', 'medicines',
        'shopping', 'movie', 'home', 'office', 'market', 'store', 'shop'
      };
      if (candidate.length >= 2 && !stopWords.contains(candidate.toLowerCase())) {
        return candidate
            .split(' ')
            .map((w) => w.isEmpty ? '' : '${w[0].toUpperCase()}${w.substring(1)}')
            .join(' ');
      }
    }
    return null;
  }

  static (String, String) extractTemporal(String text) {
    final lower = text.toLowerCase();
    final now = DateTime.now();

    if (lower.contains('day before yesterday')) {
      return (_fmtDate(now.subtract(const Duration(days: 2))), '2 days ago');
    }
    if (lower.contains('yesterday')) {
      return (_fmtDate(now.subtract(const Duration(days: 1))), 'Yesterday');
    }
    final agoMatch = RegExp(r'\b(\d+)\s+days?\s+ago\b').firstMatch(lower);
    if (agoMatch != null) {
      final days = int.tryParse(agoMatch.group(1)!) ?? 1;
      return (_fmtDate(now.subtract(Duration(days: days))), '$days days ago');
    }
    return (_todayStr(), 'Today');
  }

  static DateTime extractReminderDateTime(String text) {
    final lower = text.toLowerCase();
    final now = DateTime.now();

    final inMatch = RegExp(
      r'\bin\s+(\d+)\s+(seconds?|secs?|minutes?|mins?|hours?|hrs?|days?)\b',
    ).firstMatch(lower);
    if (inMatch != null) {
      final n = int.tryParse(inMatch.group(1)!) ?? 1;
      final unit = inMatch.group(2)!;
      if (unit.startsWith('sec')) return now.add(Duration(seconds: n));
      if (unit.startsWith('min')) return now.add(Duration(minutes: n));
      if (unit.startsWith('h')) return now.add(Duration(hours: n));
      return now.add(Duration(days: n));
    }

    DateTime baseDate = now;
    if (lower.contains('day after tomorrow')) {
      baseDate = now.add(const Duration(days: 2));
    } else if (lower.contains('tomorrow')) {
      baseDate = now.add(const Duration(days: 1));
    } else if (lower.contains('next week')) {
      baseDate = now.add(const Duration(days: 7));
    }

    int hour = 9;
    int minute = 0;
    bool hasTime = false;

    final timeMatch = RegExp(
      r'\b(?:at\s+)?(\d{1,2})(?::(\d{2}))?\s*(am|pm|a\.m\.|p\.m\.)\b',
    ).firstMatch(lower);
    if (timeMatch != null) {
      hasTime = true;
      int h = int.tryParse(timeMatch.group(1)!) ?? 9;
      int m = int.tryParse(timeMatch.group(2) ?? '0') ?? 0;
      final meridiem = timeMatch.group(3)!.replaceAll('.', '');
      if (meridiem == 'pm' && h < 12) h += 12;
      if (meridiem == 'am' && h == 12) h = 0;
      hour = h;
      minute = m;
    }

    if (hasTime) {
      var candidate = DateTime(baseDate.year, baseDate.month, baseDate.day, hour, minute);
      if (candidate.isBefore(now)) {
        candidate = candidate.add(const Duration(days: 1));
      }
      return candidate;
    }

    if (lower.contains('tomorrow') || lower.contains('day after tomorrow') || lower.contains('next week')) {
      return DateTime(baseDate.year, baseDate.month, baseDate.day, 9, 0);
    }

    return now.add(const Duration(minutes: 1));
  }

  static ExtractedEntities extractAllEntities(String text) {
    final amount = extractAmount(text);
    final category = mapCategory(text);
    final merchant = extractMerchant(text);
    final payment = extractPaymentMethod(text);
    final (dateStr, dateLabel) = extractTemporal(text);

    return ExtractedEntities(
      amount: amount,
      category: category,
      merchant: merchant,
      paymentMethod: payment,
      date: dateStr,
      dateLabel: dateLabel,
      rawText: text.trim(),
    );
  }

  static List<ExtractedEntities> extractMultipleExpenses(String text) {
    final protectedText = text.replaceAllMapped(
      RegExp('\\b($_numWordPattern)\\s+and\\s+(?=$_numWordPattern\\b)',
          caseSensitive: false),
      (m) => '${m[1]} ',
    );
    final parts = protectedText.split(RegExp(
      r'\s*(?:,\s+|\band also\b|\band\b|\bplus\b|\bthen\b)\s*',
      caseSensitive: false,
    ));

    final (sentDate, sentLabel) = extractTemporal(text);
    final sentPay = extractPaymentMethod(text);
    final multi = parts.length > 1;

    final List<ExtractedEntities> results = [];
    for (final part in parts) {
      final trimmed = part.trim();
      if (trimmed.isEmpty || extractAmount(trimmed) <= 0) continue;
      final e = extractAllEntities(trimmed);
      final inheritDate = multi && e.dateLabel == 'Today' && sentLabel != 'Today';
      results.add(ExtractedEntities(
        amount: e.amount,
        category: e.category,
        merchant: e.merchant,
        paymentMethod: e.paymentMethod ?? (multi ? sentPay : null),
        date: inheritDate ? sentDate : e.date,
        dateLabel: inheritDate ? sentLabel : e.dateLabel,
        rawText: e.rawText,
      ));
    }
    if (results.isEmpty) {
      final single = extractAllEntities(text);
      if (single.amount > 0) results.add(single);
    }
    return results;
  }

  // ------------------------------------------------ CONTEXTUAL CORRECTION
  static bool get hasActiveContext {
    if (lastTxId == null || lastTxSnapshot == null || lastTxTimestamp == null) {
      return false;
    }
    return DateTime.now().difference(lastTxTimestamp!).inSeconds <= 90;
  }

  static bool _isContextualCorrection(String text) {
    final t = text.toLowerCase().trim();
    const strong = [
      'actually', 'sorry', 'make it', 'make that', 'change it', 'change that',
      'change category', 'update it', 'update that', 'instead', 'correction'
    ];
    if (strong.any((s) => t.startsWith(s) || t.contains(' $s'))) return true;
    if (t.startsWith('not ')) return true;
    const weak = ['through ', 'paid via', 'paid by', 'via ', 'by cash', 'by upi'];
    return weak.any((s) => t.startsWith(s)) && extractAmount(t) == 0;
  }

  static Future<JsonMap?> _applyContextualCorrection(String text) async {
    final db = await database;
    JsonMap? target = lastTxSnapshot;
    int? targetId = lastTxId;

    if (target == null || targetId == null) {
      final rows = await db.query('transactions', orderBy: 'id DESC', limit: 1);
      if (rows.isEmpty) return null;
      target = JsonMap.from(rows.first);
      targetId = target['id'] as int;
    }

    final double newAmt = extractAmount(text);
    final String detectedCat = mapCategory(text);
    final String? newMerchant = extractMerchant(text);
    final String? newPayment = extractPaymentMethod(text);
    final (newDate, newDateLabel) = extractTemporal(text);

    final bool hasDateChange = text.toLowerCase().contains('yesterday') ||
        text.toLowerCase().contains('ago') ||
        text.toLowerCase().contains('today');

    final List<String> changes = [];
    final JsonMap updated = JsonMap.from(target);

    if (newAmt > 0 && newAmt != (target['amount'] as num).toDouble()) {
      updated['amount'] = newAmt;
      changes.add('amount to ${inr(newAmt)}');
    }
    if (detectedCat != 'Others' && detectedCat != target['category']) {
      updated['category'] = detectedCat;
      changes.add('category to $detectedCat');
    } else if (text.toLowerCase().contains('others') && target['category'] != 'Others') {
      updated['category'] = 'Others';
      changes.add('category to Others');
    }
    if (newMerchant != null && newMerchant != target['merchant']) {
      updated['merchant'] = newMerchant;
      changes.add('merchant to $newMerchant');
    }
    if (newPayment != null && newPayment != target['payment_method']) {
      updated['payment_method'] = newPayment;
      changes.add('payment to $newPayment');
    }
    if (hasDateChange && newDate != target['date']) {
      updated['date'] = newDate;
      changes.add('date to $newDateLabel');
    }

    if (changes.isEmpty) return null;

    await db.update(
      'transactions',
      {
        'amount': updated['amount'],
        'category': updated['category'],
        'date': updated['date'],
        'merchant': updated['merchant'],
        'payment_method': updated['payment_method'],
      },
      where: 'id = ?',
      whereArgs: [targetId],
    );

    lastTxId = targetId;
    lastTxSnapshot = updated;
    lastTxTimestamp = DateTime.now();

    return {
      'action': 'contextual_corrected',
      'changes': changes.join(', '),
      'updated': updated,
    };
  }

  // ------------------------------------------------ DATE WINDOWS FOR QUERIES
  static _DateWindow _resolveDateWindow(String t, {String? fallbackKey}) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    String key = fallbackKey ?? 'month';
    if (t.contains('yesterday')) {
      key = 'yesterday';
    } else if (t.contains('today')) {
      key = 'today';
    } else if (t.contains('last week')) {
      key = 'last_week';
    } else if (t.contains('this week') || t.contains('weekly')) {
      key = 'this_week';
    } else if (t.contains('last month') || t.contains('previous month')) {
      key = 'last_month';
    } else if (t.contains('this month') || t.contains('monthly')) {
      key = 'month';
    } else if (t.contains('this year') || t.contains('yearly')) {
      key = 'year';
    } else if (t.contains('total spending') || t.contains('all time')) {
      key = 'all';
    }

    if (key == 'today') {
      final d = _fmtDate(today);
      return _DateWindow('today', 'today', d, d);
    } else if (key == 'yesterday') {
      final d = _fmtDate(today.subtract(const Duration(days: 1)));
      return _DateWindow('yesterday', 'yesterday', d, d);
    } else if (key == 'this_week') {
      final start = today.subtract(Duration(days: today.weekday - 1));
      return _DateWindow('this_week', 'this week', _fmtDate(start), _fmtDate(today));
    } else if (key == 'last_week') {
      final thisMon = today.subtract(Duration(days: today.weekday - 1));
      final lastMon = thisMon.subtract(const Duration(days: 7));
      final lastSun = thisMon.subtract(const Duration(days: 1));
      return _DateWindow('last_week', 'last week', _fmtDate(lastMon), _fmtDate(lastSun));
    } else if (key == 'last_month') {
      final firstThisMonth = DateTime(now.year, now.month, 1);
      final lastDayPrev = firstThisMonth.subtract(const Duration(days: 1));
      final firstPrev = DateTime(lastDayPrev.year, lastDayPrev.month, 1);
      return _DateWindow('last_month', 'last month', _fmtDate(firstPrev), _fmtDate(lastDayPrev));
    } else if (key == 'year') {
      return _DateWindow('year', 'this year', '${now.year}-01-01', '${now.year}-12-31');
    } else if (key == 'all') {
      return const _DateWindow('all', 'overall', '1970-01-01', '2999-12-31');
    } else {
      final first = DateTime(now.year, now.month, 1);
      final last = DateTime(now.year, now.month + 1, 0);
      return _DateWindow('month', 'this month', _fmtDate(first), _fmtDate(last));
    }
  }

  static Future<JsonList> _queryWindow(
    _DateWindow w, {
    String? category,
    String? subKeyword,
    double? minAmount,
    double? maxAmount,
    String? payment,
  }) async {
    final db = await database;
    final rows = await db.query(
      'transactions',
      where: 'date >= ? AND date <= ?',
      whereArgs: [w.startDate, w.endDate],
      orderBy: 'id DESC',
    );
    return rows.where((r) {
      if (category != null && r['category'] != category) return false;
      if (subKeyword != null) {
        final raw = (r['raw_text'] ?? '').toString().toLowerCase();
        final merch = (r['merchant'] ?? '').toString().toLowerCase();
        if (!raw.contains(subKeyword) && !merch.contains(subKeyword)) {
          return false;
        }
      }
      final amt = (r['amount'] as num).toDouble();
      if (minAmount != null && amt <= minAmount) return false;
      if (maxAmount != null && amt >= maxAmount) return false;
      if (payment != null) {
        final key = payment.toLowerCase().split(' ').first;
        if (!(r['payment_method'] ?? '').toString().toLowerCase().contains(key)) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  static double _sumRows(JsonList rows) =>
      rows.fold(0.0, (s, r) => s + (r['amount'] as num).toDouble());

  static Map<String, double> _groupByCategory(JsonList rows) {
    final Map<String, double> map = {};
    for (final r in rows) {
      final c = (r['category'] ?? 'Others').toString();
      map[c] = (map[c] ?? 0.0) + (r['amount'] as num).toDouble();
    }
    return map;
  }

  static Future<double> _getBudgetLimit() async {
    final db = await database;
    final rows =
        await db.query('settings', where: 'key = ?', whereArgs: ['budget_limit']);
    return rows.isNotEmpty
        ? (double.tryParse(rows.first['value'].toString()) ?? 10000.0)
        : 10000.0;
  }

  static String _describeTx(JsonMap tx) {
    final amt = inr((tx['amount'] as num).toDouble());
    final cat = tx['category'] ?? 'Others';
    final date = tx['date'] ?? '';
    final merch = (tx['merchant'] ?? '').toString();
    final pay = (tx['payment_method'] ?? '').toString();
    final raw = (tx['raw_text'] ?? '').toString();
    final details = [
      if (merch.isNotEmpty) 'at $merch',
      if (pay.isNotEmpty) 'via $pay',
      if (raw.isNotEmpty && merch.isEmpty) '("$raw")',
    ].join(' ');
    return '$amt on $cat ($date)${details.isEmpty ? '' : ' $details'}';
  }

  // ------------------------------------------------ FILTER & QUERY HELPERS
  static double _extractFilterThreshold(String text) {
    final cleaned = _cleanForAmount(text);
    final match = RegExp(
      r'\b(?:above|over|more than|greater than|exceeding|at least|minimum)\s+(\d+(?:\.\d+)?)\s*(k|thousand|lakh|lakhs)?\b',
    ).firstMatch(cleaned);
    if (match != null) {
      final base = double.tryParse(match.group(1)!) ?? 0.0;
      final mult = match.group(2);
      if (mult == 'k' || mult == 'thousand') return base * 1000;
      if (mult == 'lakh' || mult == 'lakhs') return base * 100000;
      return base;
    }
    return 0.0;
  }

  static double _extractMaxFilterThreshold(String text) {
    final cleaned = _cleanForAmount(text);
    final match = RegExp(
      r'\b(?:below|under|less than|smaller than|maximum)\s+(\d+(?:\.\d+)?)\s*(k|thousand|lakh|lakhs)?\b',
    ).firstMatch(cleaned);
    if (match != null) {
      final base = double.tryParse(match.group(1)!) ?? 0.0;
      final mult = match.group(2);
      if (mult == 'k' || mult == 'thousand') return base * 1000;
      if (mult == 'lakh' || mult == 'lakhs') return base * 100000;
      return base;
    }
    return 0.0;
  }

  static bool _isFilterCommand(String text) {
    final t = text.toLowerCase().trim().replaceAll(RegExp(r'[\u20B9?.!]'), '');
    if (_extractFilterThreshold(t) > 0 || _extractMaxFilterThreshold(t) > 0) {
      return true;
    }
    if (RegExp(r'^(?:show|filter|list|find|display)\b').hasMatch(t)) {
      return true;
    }
    if (t.contains('transactions from') ||
        t.contains('expenses above') ||
        t.contains('expenses over')) {
      return true;
    }
    return false;
  }

  // ------------------------------------------------ ANALYTICS QUERY ROUTER
  static bool _isAnalyticsOrQuestion(String text) {
    final t = text.toLowerCase().trim();
    if (_isFilterCommand(t)) return true;
    if (t.endsWith('?')) return true;
    const triggers = [
      'how much', 'how many', 'what is', 'what was', 'what are', 'what happened',
      'what happens', 'what if', 'what about', 'which ', 'when will', 'where does',
      'where can', 'am i', 'did i', 'can i', 'can you', 'compare', 'predict',
      'suggest', 'give me', 'show my', 'show all', 'show me', 'show ', 'filter ',
      'find my', 'tell me', 'explain', 'report', 'summary', 'analytics', 'balance',
      'remaining', 'left in my budget', 'within my budget', 'percentage', 'average',
      'pattern', 'unusual', 'wasting'
    ];
    return triggers.any((p) => t.startsWith(p) || t.contains(p));
  }

  static Future<JsonMap> _answerAnalyticsQuery(String text) async {
    final t = text.toLowerCase().trim().replaceAll(RegExp(r'[?.!]'), '');
    final db = await database;
    final budget = await _getBudgetLimit();
    final now = DateTime.now();

    final cats = extractAllCategories(t);
    String? cat = cats.isNotEmpty ? cats.first : null;
    String? subKw;
    if (RegExp(r'\b(medicine|medicines|pharmacy|tablet)\b').hasMatch(t)) {
      cat = 'Utilities & Bills';
      subKw = 'medicin';
    }
    final String subjectName = subKw != null ? 'Medicines' : (cat ?? 'overall');

    final bool hasExplicitTime = RegExp(
      r'\b(today|yesterday|this week|last week|this month|last month|this year|total spending|all time)\b',
    ).hasMatch(t);

    if (t.startsWith('what about') && hasExplicitTime) {
      final w = _resolveDateWindow(t);
      lastQueryPeriod = w.key;
      final rows = await _queryWindow(w,
          category: lastQueryCategory, subKeyword: lastQuerySubKeyword);
      final total = _sumRows(rows);
      final label = lastQuerySubKeyword != null
          ? 'medicines'
          : (lastQueryCategory ?? 'spending');
      return {
        'action': 'analytics_answer',
        'title': '${inr(total)} (${w.label})',
        'subtitle': lastQueryCategory ?? 'Total spending',
        'speech': 'Your $label ${w.label} was ${inr(total)} across ${rows.length} transactions.',
        'color': AppColors.seed,
        'icon': Icons.history_rounded,
      };
    }

    if (t.startsWith('what about') && (cat != null || subKw != null)) {
      lastQueryCategory = cat;
      lastQuerySubKeyword = subKw;
      final w = _resolveDateWindow('', fallbackKey: lastQueryPeriod);
      final rows = await _queryWindow(w, category: cat, subKeyword: subKw);
      final total = _sumRows(rows);
      return {
        'action': 'analytics_answer',
        'title': '${inr(total)} on $subjectName',
        'subtitle': 'Spent ${w.label}',
        'speech': 'You spent ${inr(total)} on $subjectName ${w.label}.',
        'color': CategoryStyle.of(cat ?? 'Others').color,
        'icon': CategoryStyle.of(cat ?? 'Others').icon,
      };
    }

    if (t.contains('compare it with last month')) {
      final thisM = _resolveDateWindow('this month');
      final lastM = _resolveDateWindow('last month');
      final r1 = await _queryWindow(thisM,
          category: lastQueryCategory, subKeyword: lastQuerySubKeyword);
      final r2 = await _queryWindow(lastM,
          category: lastQueryCategory, subKeyword: lastQuerySubKeyword);
      final s1 = _sumRows(r1);
      final s2 = _sumRows(r2);
      final diff = s1 - s2;
      final name = lastQuerySubKeyword != null
          ? 'Medicines'
          : (lastQueryCategory ?? 'overall spending');
      final comp = diff >= 0
          ? '${inr(diff)} more than last month'
          : '${inr(-diff)} less than last month';
      return {
        'action': 'analytics_answer',
        'title': '${inr(s1)} vs ${inr(s2)}',
        'subtitle': '$name: This month vs Last month',
        'speech': 'For $name, you spent ${inr(s1)} this month compared to ${inr(s2)} last month — that is $comp.',
        'color': AppColors.seed,
        'icon': Icons.compare_arrows_rounded,
      };
    }

    if (t.contains('that category')) {
      final targetCat = lastQueryCategory ?? 'Food & Dining';
      final w = _resolveDateWindow(t, fallbackKey: 'last_week');
      final rows = await _queryWindow(w, category: targetCat);
      final total = _sumRows(rows);
      return {
        'action': 'analytics_answer',
        'title': '${inr(total)} on $targetCat',
        'subtitle': 'Spent ${w.label}',
        'speech': 'You spent ${inr(total)} on $targetCat ${w.label}.',
        'color': CategoryStyle.of(targetCat).color,
        'icon': CategoryStyle.of(targetCat).icon,
      };
    }

    if (t.contains('tell me more about that expense') || t.contains('that expense')) {
      final tx = lastReferencedTx ?? lastTxSnapshot;
      if (tx == null) {
        return {
          'action': 'analytics_answer',
          'title': 'No Expense Selected',
          'subtitle': 'Ask for a transaction first',
          'speech': 'I do not have a recent expense in context. Ask for your last or biggest transaction first.',
          'color': Colors.blueGrey,
          'icon': Icons.info_outline_rounded,
        };
      }
      return {
        'action': 'analytics_answer',
        'title': inr((tx['amount'] as num).toDouble()),
        'subtitle': '${tx['category']} • ${tx['date']}',
        'speech': 'Here are the details: ${_describeTx(tx)}.',
        'color': CategoryStyle.of(tx['category'].toString()).color,
        'icon': Icons.receipt_long_rounded,
      };
    }

    if (t.contains('previous transaction')) {
      final allRows = await db.query('transactions', orderBy: 'id DESC');
      if (allRows.length < 2) {
        return {
          'action': 'analytics_answer',
          'title': 'Only 1 Transaction',
          'subtitle': 'No earlier transaction found',
          'speech': 'You only have ${allRows.length} transaction recorded so far.',
          'color': Colors.blueGrey,
          'icon': Icons.history_rounded,
        };
      }
      lastReferencedTxOffset = math.min(lastReferencedTxOffset + 1, allRows.length - 1);
      final tx = JsonMap.from(allRows[lastReferencedTxOffset]);
      lastReferencedTx = tx;
      return {
        'action': 'analytics_answer',
        'title': inr((tx['amount'] as num).toDouble()),
        'subtitle': '${tx['category']} • ${tx['date']}',
        'speech': 'The previous transaction was ${_describeTx(tx)}.',
        'color': CategoryStyle.of(tx['category'].toString()).color,
        'icon': Icons.undo_rounded,
      };
    }

    if (t.contains('what if') && t.contains('reduce')) {
      final pctMatch = RegExp(r'(\d+(?:\.\d+)?)\s*(?:%|percent)').firstMatch(t);
      final pct = pctMatch != null ? (double.tryParse(pctMatch.group(1)!) ?? 20.0) : 20.0;
      final w = _resolveDateWindow('this month');
      final rows = await _queryWindow(w, category: cat);
      final currentSpend = _sumRows(rows);
      final saved = currentSpend * (pct / 100.0);
      final newCatSpend = currentSpend - saved;
      final label = cat ?? 'total expenses';
      return {
        'action': 'analytics_answer',
        'title': 'Save ${inr(saved)} / mo',
        'subtitle': '${pct.toStringAsFixed(0)}% cut on $label',
        'speech':
            'If you reduce $label by ${pct.toStringAsFixed(0)} percent, you would save ${inr(saved)} this month, lowering $label from ${inr(currentSpend)} to ${inr(newCatSpend)}.',
        'color': Colors.teal.shade700,
        'icon': Icons.savings_rounded,
      };
    }

    if (t.contains('can i afford') || t.contains('what happens if i spend')) {
      final testAmt = extractAmount(t);
      final monthRows = await _queryWindow(_resolveDateWindow('this month'));
      final spent = _sumRows(monthRows);
      final after = spent + testAmt;
      final remAfter = budget - after;
      if (remAfter >= 0) {
        return {
          'action': 'analytics_answer',
          'title': 'Yes, ${inr(remAfter)} Left',
          'subtitle': 'After spending ${inr(testAmt)}',
          'speech':
              'Yes, you can afford ${inr(testAmt)}. Your monthly spending would rise from ${inr(spent)} to ${inr(after)}, leaving ${inr(remAfter)} in your ${inr(budget)} budget.',
          'color': Colors.green.shade700,
          'icon': Icons.check_circle_rounded,
        };
      } else {
        return {
          'action': 'analytics_answer',
          'title': 'Over by ${inr(-remAfter)}!',
          'subtitle': 'Exceeds ${inr(budget)} budget',
          'speech':
              'Spending ${inr(testAmt)} more will push your total to ${inr(after)}, putting you ${inr(-remAfter)} over your ${inr(budget)} budget and making Nandu faint!',
          'color': Colors.red.shade700,
          'icon': Icons.warning_amber_rounded,
        };
      }
    }

    if (t.contains('when will i run out') || t.contains('run out of my budget')) {
      final monthRows = await _queryWindow(_resolveDateWindow('this month'));
      final spent = _sumRows(monthRows);
      final rem = budget - spent;
      final dailyBurn = now.day > 0 ? spent / now.day : 0.0;
      if (rem <= 0) {
        return {
          'action': 'analytics_answer',
          'title': 'Already Exhausted!',
          'subtitle': 'Over budget by ${inr(-rem)}',
          'speech': 'You have already exceeded your ${inr(budget)} monthly budget by ${inr(-rem)}.',
          'color': Colors.red.shade700,
          'icon': Icons.error_outline_rounded,
        };
      }
      if (dailyBurn <= 0) {
        return {
          'action': 'analytics_answer',
          'title': 'Full Budget Safe',
          'subtitle': '${inr(rem)} remaining',
          'speech': 'You have spent zero rupees so far this month, so your entire ${inr(budget)} budget is intact.',
          'color': Colors.green.shade700,
          'icon': Icons.shield_rounded,
        };
      }
      final daysLeft = (rem / dailyBurn).floor();
      final runOutDate = now.add(Duration(days: daysLeft));
      return {
        'action': 'analytics_answer',
        'title': 'In ~$daysLeft Days',
        'subtitle': 'Around ${_fmtDate(runOutDate)} at ${inr(dailyBurn)}/day',
        'speech':
            'At your current pace of ${inr(dailyBurn)} per day, your remaining ${inr(rem)} will last about $daysLeft days, running out around ${_fmtDate(runOutDate)}.',
        'color': daysLeft < 7 ? Colors.orange.shade800 : AppColors.seed,
        'icon': Icons.hourglass_bottom_rounded,
      };
    }

    if (t.contains('predict') || t.contains('end of this month')) {
      final monthRows = await _queryWindow(_resolveDateWindow('this month'));
      final spent = _sumRows(monthRows);
      final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
      final dailyBurn = now.day > 0 ? spent / now.day : 0.0;
      final projected = dailyBurn * daysInMonth;
      final diff = budget - projected;
      return {
        'action': 'analytics_answer',
        'title': 'Projected: ${inr(projected)}',
        'subtitle': diff >= 0
            ? '${inr(diff)} under ${inr(budget)} limit'
            : '${inr(-diff)} over ${inr(budget)} limit',
        'speech':
            'Based on your daily average of ${inr(dailyBurn)}, you are projected to spend ${inr(projected)} by the end of this month, which is ${diff >= 0 ? "${inr(diff)} within" : "${inr(-diff)} above"} your ${inr(budget)} budget.',
        'color': diff >= 0 ? Colors.teal.shade700 : Colors.red.shade700,
        'icon': Icons.auto_graph_rounded,
      };
    }

    if (t.contains('going to exceed')) {
      final monthRows = await _queryWindow(_resolveDateWindow('this month'));
      final spent = _sumRows(monthRows);
      final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
      final projected = (now.day > 0 ? spent / now.day : 0.0) * daysInMonth;
      final willExceed = projected > budget;
      return {
        'action': 'analytics_answer',
        'title': willExceed ? 'High Risk of Exceeding' : 'On Track to Stay Safe',
        'subtitle': 'Projected ${inr(projected)} vs ${inr(budget)}',
        'speech': willExceed
            ? 'Yes, at your current pace you are projected to spend ${inr(projected)}, exceeding your ${inr(budget)} budget by ${inr(projected - budget)}.'
            : 'No, you are on track to finish around ${inr(projected)}, safely under your ${inr(budget)} budget.',
        'color': willExceed ? Colors.red.shade700 : Colors.green.shade700,
        'icon': willExceed ? Icons.trending_up_rounded : Icons.verified_rounded,
      };
    }

    if (t.contains('how much should i save') || t.contains('stay within my budget')) {
      final monthRows = await _queryWindow(_resolveDateWindow('this month'));
      final spent = _sumRows(monthRows);
      final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
      final daysLeft = math.max(1, daysInMonth - now.day + 1);
      final projected = (now.day > 0 ? spent / now.day : 0.0) * daysInMonth;
      final excess = projected - budget;
      final safeDaily = math.max(0.0, (budget - spent) / daysLeft);
      if (excess <= 0) {
        return {
          'action': 'analytics_answer',
          'title': 'Already Within Budget!',
          'subtitle': 'Keep daily spend under ${inr(safeDaily)}',
          'speech':
              'You are already on track to stay within budget! Just keep your spending below ${inr(safeDaily)} per day for the remaining $daysLeft days.',
          'color': Colors.green.shade700,
          'icon': Icons.savings_rounded,
        };
      }
      return {
        'action': 'analytics_answer',
        'title': 'Cut ${inr(excess)} Overall',
        'subtitle': 'Cap daily spend at ${inr(safeDaily)}/day',
        'speech':
            'To stay within your ${inr(budget)} budget, you need to trim ${inr(excess)} from your projected spending by keeping daily expenses under ${inr(safeDaily)} for the next $daysLeft days.',
        'color': Colors.orange.shade800,
        'icon': Icons.cut_rounded,
      };
    }

    if (t.contains('left in my budget') ||
        t.contains('remaining balance') ||
        t.contains('within my budget') ||
        t.contains('safely spend') ||
        t.contains('spend today') && t.contains('can i') ||
        t.contains('percentage of my budget')) {
      final monthRows = await _queryWindow(_resolveDateWindow('this month'));
      final spent = _sumRows(monthRows);
      final rem = budget - spent;
      final pct = budget > 0 ? (spent / budget * 100) : 0.0;
      final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
      final daysLeft = math.max(1, daysInMonth - now.day + 1);
      final safeDaily = rem > 0 ? rem / daysLeft : 0.0;

      if (t.contains('percentage')) {
        return {
          'action': 'analytics_answer',
          'title': '${pct.toStringAsFixed(1)}% Used',
          'subtitle': '${inr(spent)} of ${inr(budget)}',
          'speech':
              'You have used ${pct.toStringAsFixed(1)} percent of your monthly budget — ${inr(spent)} out of ${inr(budget)}.',
          'color': pct > 85 ? Colors.red.shade700 : AppColors.seed,
          'icon': Icons.donut_large_rounded,
        };
      }
      if (t.contains('safely spend') || (t.contains('can i') && t.contains('today'))) {
        return {
          'action': 'analytics_answer',
          'title': '${inr(safeDaily)} / day',
          'subtitle': 'Safe daily allowance ($daysLeft days left)',
          'speech': rem > 0
              ? 'You can safely spend ${inr(safeDaily)} today and each day for the remaining $daysLeft days of this month.'
              : 'You have no budget remaining for today — you are over budget by ${inr(-rem)}.',
          'color': rem > 0 ? Colors.teal.shade700 : Colors.red.shade700,
          'icon': Icons.today_rounded,
        };
      }
      return {
        'action': 'analytics_answer',
        'title': rem >= 0 ? '${inr(rem)} Left' : 'Over by ${inr(-rem)}',
        'subtitle': '${pct.toStringAsFixed(0)}% of ${inr(budget)} used',
        'speech': rem >= 0
            ? 'Yes, you are within your budget with ${inr(rem)} remaining out of ${inr(budget)} (${pct.toStringAsFixed(0)}% used).'
            : 'No, you have exceeded your ${inr(budget)} budget by ${inr(-rem)}.',
        'color': rem >= 0 ? Colors.green.shade700 : Colors.red.shade700,
        'icon': Icons.account_balance_wallet_rounded,
      };
    }

    if (t.contains('compare') && cats.length >= 2) {
      final w = _resolveDateWindow(t, fallbackKey: 'month');
      final r1 = await _queryWindow(w, category: cats[0]);
      final r2 = await _queryWindow(w, category: cats[1]);
      final s1 = _sumRows(r1);
      final s2 = _sumRows(r2);
      final higher = s1 >= s2 ? cats[0] : cats[1];
      final diff = (s1 - s2).abs();
      return {
        'action': 'analytics_answer',
        'title': '${inr(s1)} vs ${inr(s2)}',
        'subtitle': '${cats[0]} vs ${cats[1]} (${w.label})',
        'speech':
            '${w.label}, you spent ${inr(s1)} on ${cats[0]} and ${inr(s2)} on ${cats[1]}. $higher is higher by ${inr(diff)}.',
        'color': AppColors.seed,
        'icon': Icons.balance_rounded,
      };
    }

    if (t.contains('this week') && t.contains('last week')) {
      final s1 = _sumRows(await _queryWindow(_resolveDateWindow('this week')));
      final s2 = _sumRows(await _queryWindow(_resolveDateWindow('last week')));
      final diff = s1 - s2;
      return {
        'action': 'analytics_answer',
        'title': '${inr(s1)} vs ${inr(s2)}',
        'subtitle': 'This week vs Last week',
        'speech':
            'You spent ${inr(s1)} this week compared to ${inr(s2)} last week — ${diff >= 0 ? "${inr(diff)} more" : "${inr(-diff)} less"}.',
        'color': AppColors.seed,
        'icon': Icons.compare_arrows_rounded,
      };
    }

    if ((t.contains('last month') &&
            (t.contains('compare') ||
                t.contains('more than') ||
                t.contains('less') ||
                t.contains('save') ||
                t.contains('compared'))) ||
        t.contains('did i spend less this month') ||
        t.contains('why my spending increased')) {
      final thisRows = await _queryWindow(_resolveDateWindow('this month'));
      final lastRows = await _queryWindow(_resolveDateWindow('last month'));
      final s1 = _sumRows(thisRows);
      final s2 = _sumRows(lastRows);
      final diff = s1 - s2;

      if (t.contains('why my spending increased')) {
        final g1 = _groupByCategory(thisRows);
        final g2 = _groupByCategory(lastRows);
        String topDriver = 'None';
        double maxJump = 0;
        for (final k in g1.keys) {
          final jump = (g1[k] ?? 0) - (g2[k] ?? 0);
          if (jump > maxJump) {
            maxJump = jump;
            topDriver = k;
          }
        }
        if (diff <= 0 && maxJump <= 0) {
          return {
            'action': 'analytics_answer',
            'title': 'Spending Actually Decreased!',
            'subtitle': '${inr(s1)} this month vs ${inr(s2)} last month',
            'speech':
                'Good news — your total spending actually decreased by ${inr(-diff)} compared to last month.',
            'color': Colors.green.shade700,
            'icon': Icons.trending_down_rounded,
          };
        }
        return {
          'action': 'analytics_answer',
          'title': 'Driven by $topDriver',
          'subtitle': '+${inr(maxJump)} jump vs last month',
          'speech':
              'Your spending increased primarily due to $topDriver, which rose by ${inr(maxJump)} compared to last month.',
          'color': Colors.deepOrange,
          'icon': Icons.insights_rounded,
        };
      }

      if (t.contains('save compared')) {
        final saved = s2 - s1;
        return {
          'action': 'analytics_answer',
          'title': saved >= 0 ? 'Saved ${inr(saved)}' : 'Spent ${inr(-saved)} More',
          'subtitle': '${inr(s1)} this month vs ${inr(s2)} last month',
          'speech': saved >= 0
              ? 'You saved ${inr(saved)} compared to last month (${inr(s1)} vs ${inr(s2)}).'
              : 'You did not save compared to last month — you spent ${inr(-saved)} more (${inr(s1)} vs ${inr(s2)}).',
          'color': saved >= 0 ? Colors.green.shade700 : Colors.red.shade700,
          'icon': Icons.savings_rounded,
        };
      }

      return {
        'action': 'analytics_answer',
        'title': '${inr(s1)} vs ${inr(s2)}',
        'subtitle': diff >= 0
            ? 'Up ${inr(diff)} vs last month'
            : 'Down ${inr(-diff)} vs last month',
        'speech': diff >= 0
            ? 'You spent ${inr(s1)} this month compared to ${inr(s2)} last month — that is ${inr(diff)} more.'
            : 'Yes, you spent less this month: ${inr(s1)} compared to ${inr(s2)} last month, saving ${inr(-diff)}.',
        'color': diff >= 0 ? Colors.orange.shade800 : Colors.green.shade700,
        'icon': Icons.compare_arrows_rounded,
      };
    }

    if (t.contains('increased')) {
      final g1 = _groupByCategory(await _queryWindow(_resolveDateWindow('this month')));
      final g2 = _groupByCategory(await _queryWindow(_resolveDateWindow('last month')));
      if (cat != null) {
        final v1 = g1[cat] ?? 0;
        final v2 = g2[cat] ?? 0;
        final diff = v1 - v2;
        lastQueryCategory = cat;
        return {
          'action': 'analytics_answer',
          'title': diff > 0 ? 'Up by ${inr(diff)}' : 'Down by ${inr(-diff)}',
          'subtitle': '$cat: ${inr(v1)} vs ${inr(v2)} last month',
          'speech': diff > 0
              ? 'Yes, your $cat expenses increased by ${inr(diff)}, from ${inr(v2)} last month to ${inr(v1)} this month.'
              : 'No, your $cat expenses did not increase — you spent ${inr(v1)} this month vs ${inr(v2)} last month.',
          'color': diff > 0 ? Colors.deepOrange : Colors.green.shade700,
          'icon': CategoryStyle.of(cat).icon,
        };
      }
      String bestCat = 'None';
      double bestJump = 0;
      for (final k in g1.keys) {
        final jump = (g1[k] ?? 0) - (g2[k] ?? 0);
        if (jump > bestJump) {
          bestJump = jump;
          bestCat = k;
        }
      }
      if (bestJump <= 0) {
        return {
          'action': 'analytics_answer',
          'title': 'No Category Increased',
          'subtitle': 'All categories are at or below last month',
          'speech': 'None of your categories increased compared to last month.',
          'color': Colors.green.shade700,
          'icon': Icons.check_circle_rounded,
        };
      }
      lastQueryCategory = bestCat;
      return {
        'action': 'analytics_answer',
        'title': '$bestCat (+${inr(bestJump)})',
        'subtitle': 'Biggest jump vs last month',
        'speech': '$bestCat increased the most, rising by ${inr(bestJump)} compared to last month.',
        'color': CategoryStyle.of(bestCat).color,
        'icon': CategoryStyle.of(bestCat).icon,
      };
    }

    if (t.contains('which month did i spend the most')) {
      final allRows = await db.query('transactions');
      if (allRows.isEmpty) {
        return {
          'action': 'analytics_answer',
          'title': 'No Data Yet',
          'subtitle': 'Log some expenses first',
          'speech': 'You do not have any transactions recorded yet.',
          'color': Colors.blueGrey,
          'icon': Icons.calendar_month_rounded,
        };
      }
      final Map<String, double> byMonth = {};
      for (final r in allRows) {
        final ym = r['date'].toString().substring(0, 7);
        byMonth[ym] = (byMonth[ym] ?? 0) + (r['amount'] as num).toDouble();
      }
      final topEntry = byMonth.entries.reduce((a, b) => a.value >= b.value ? a : b);
      return {
        'action': 'analytics_answer',
        'title': '${topEntry.key}: ${inr(topEntry.value)}',
        'subtitle': 'Highest spending month',
        'speech': 'Your highest spending month was ${topEntry.key} with ${inr(topEntry.value)}.',
        'color': AppColors.seed,
        'icon': Icons.calendar_month_rounded,
      };
    }

    if (t.contains('which day do i spend the most')) {
      final allRows = await db.query('transactions');
      if (allRows.isEmpty) {
        return {
          'action': 'analytics_answer',
          'title': 'No Data Yet',
          'subtitle': 'Log some expenses first',
          'speech': 'You do not have enough transactions yet to find your peak spending day.',
          'color': Colors.blueGrey,
          'icon': Icons.today_rounded,
        };
      }
      const dayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
      final Map<int, double> byWeekday = {};
      for (final r in allRows) {
        final dt = DateTime.tryParse(r['date'].toString());
        if (dt != null) {
          byWeekday[dt.weekday] = (byWeekday[dt.weekday] ?? 0) + (r['amount'] as num).toDouble();
        }
      }
      final peak = byWeekday.entries.reduce((a, b) => a.value >= b.value ? a : b);
      final dayName = dayNames[peak.key - 1];
      return {
        'action': 'analytics_answer',
        'title': '$dayName (${inr(peak.value)})',
        'subtitle': 'Peak spending day of the week',
        'speech': 'You spend the most on ${dayName}s, totaling ${inr(peak.value)}.',
        'color': AppColors.pink,
        'icon': Icons.event_available_rounded,
      };
    }

    if (t.contains('highest spending category') ||
        t.contains('where does most of my money go') ||
        t.contains('second highest category') ||
        t.contains('spend the most money on')) {
      final w = _resolveDateWindow(t, fallbackKey: 'month');
      final rows = await _queryWindow(w);
      final grouped = _groupByCategory(rows);
      if (grouped.isEmpty) {
        return {
          'action': 'analytics_answer',
          'title': 'No Expenses ${w.label}',
          'subtitle': 'Nothing logged in this period',
          'speech': 'You have no recorded expenses ${w.label}.',
          'color': Colors.blueGrey,
          'icon': Icons.pie_chart_outline_rounded,
        };
      }
      final sorted = grouped.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final total = _sumRows(rows);

      if (t.contains('second highest')) {
        if (sorted.length < 2) {
          return {
            'action': 'analytics_answer',
            'title': 'Only 1 Category Used',
            'subtitle': '${sorted.first.key} (${inr(sorted.first.value)})',
            'speech': 'You only have spending in one category ${w.label}: ${sorted.first.key}.',
            'color': Colors.blueGrey,
            'icon': Icons.looks_two_rounded,
          };
        }
        final second = sorted[1];
        lastQueryCategory = second.key;
        final pct = (second.value / total * 100).toStringAsFixed(0);
        return {
          'action': 'analytics_answer',
          'title': '#2: ${second.key}',
          'subtitle': '${inr(second.value)} ($pct% of total)',
          'speech':
              'Your second highest category ${w.label} is ${second.key} at ${inr(second.value)}, which is $pct percent of your spending.',
          'color': CategoryStyle.of(second.key).color,
          'icon': CategoryStyle.of(second.key).icon,
        };
      }

      final top = sorted.first;
      lastQueryCategory = top.key;
      final pct = (top.value / total * 100).toStringAsFixed(0);
      return {
        'action': 'analytics_answer',
        'title': '${top.key} (${inr(top.value)})',
        'subtitle': '$pct% of your spending ${w.label}',
        'speech':
            'Most of your money ${w.label} went to ${top.key} — ${inr(top.value)}, making up $pct percent of your total spending.',
        'color': CategoryStyle.of(top.key).color,
        'icon': CategoryStyle.of(top.key).icon,
      };
    }

    if (t.contains('average daily') || t.contains('average monthly')) {
      if (t.contains('average monthly')) {
        final allRows = await db.query('transactions');
        final months = allRows.map((r) => r['date'].toString().substring(0, 7)).toSet();
        final avgM = months.isEmpty ? 0.0 : _sumRows(allRows) / months.length;
        return {
          'action': 'analytics_answer',
          'title': '${inr(avgM)} / month',
          'subtitle': 'Across ${months.length} active month(s)',
          'speech': 'Your average monthly spending is ${inr(avgM)}.',
          'color': AppColors.seed,
          'icon': Icons.calendar_view_month_rounded,
        };
      }
      final monthRows = await _queryWindow(_resolveDateWindow('this month'));
      final avgD = now.day > 0 ? _sumRows(monthRows) / now.day : 0.0;
      return {
        'action': 'analytics_answer',
        'title': '${inr(avgD)} / day',
        'subtitle': 'Average over ${now.day} days this month',
        'speech': 'Your average daily spending this month is ${inr(avgD)}.',
        'color': Colors.teal.shade700,
        'icon': Icons.today_rounded,
      };
    }

    if (t.contains('unusual')) {
      final monthRows = await _queryWindow(_resolveDateWindow('this month'));
      if (monthRows.length < 3) {
        return {
          'action': 'analytics_answer',
          'title': 'No Unusual Spikes',
          'subtitle': 'Need more transactions to detect anomalies',
          'speech': 'I did not find any unusual expenses yet. Log a few more transactions to establish your baseline.',
          'color': Colors.teal.shade700,
          'icon': Icons.verified_user_rounded,
        };
      }
      final avgTx = _sumRows(monthRows) / monthRows.length;
      final outliers = monthRows
          .where((r) => (r['amount'] as num).toDouble() > avgTx * 2.0)
          .toList();
      if (outliers.isEmpty) {
        return {
          'action': 'analytics_answer',
          'title': 'All Expenses Normal',
          'subtitle': 'Average transaction is ${inr(avgTx)}',
          'speech': 'Good news — you have no unusual spikes this month. All transactions are close to your ${inr(avgTx)} average.',
          'color': Colors.green.shade700,
          'icon': Icons.check_circle_rounded,
        };
      }
      lastReferencedTx = JsonMap.from(outliers.first);
      return {
        'action': 'analytics_answer',
        'title': '${outliers.length} Unusual Expense(s)',
        'subtitle': 'Top spike: ${_describeTx(outliers.first)}',
        'speech':
            'I found ${outliers.length} unusually large expense(s) over twice your ${inr(avgTx)} average. The biggest is ${_describeTx(outliers.first)}.',
        'color': Colors.deepOrange,
        'icon': Icons.warning_rounded,
        'filter_rows': outliers,
      };
    }

    if (t.contains('spending pattern') ||
        t.contains('financial health report') ||
        t.contains('where can i reduce') ||
        t.contains('wasting too much money') ||
        t.contains('suggest ways to save')) {
      final monthRows = await _queryWindow(_resolveDateWindow('this month'));
      final spent = _sumRows(monthRows);
      final grouped = _groupByCategory(monthRows);
      final sorted = grouped.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final topCat = sorted.isNotEmpty ? sorted.first.key : 'None';
      final topVal = sorted.isNotEmpty ? sorted.first.value : 0.0;
      final pct = budget > 0 ? (spent / budget * 100) : 0.0;

      if (t.contains('where can i reduce') ||
          t.contains('wasting') ||
          t.contains('suggest ways to save')) {
        if (sorted.isEmpty) {
          return {
            'action': 'analytics_answer',
            'title': 'Nothing to Cut Yet',
            'subtitle': 'No expenses recorded this month',
            'speech': 'You have not spent anything this month yet, so you are already saving 100 percent of your budget!',
            'color': Colors.green.shade700,
            'icon': Icons.savings_rounded,
          };
        }
        final cut20 = topVal * 0.20;
        return {
          'action': 'analytics_answer',
          'title': 'Trim $topCat',
          'subtitle': 'Cutting 20% saves ${inr(cut20)}/mo',
          'speech':
              'Your biggest expense is $topCat at ${inr(topVal)}. Cutting $topCat by 20 percent alone would save you ${inr(cut20)} this month.',
          'color': Colors.teal.shade700,
          'icon': Icons.lightbulb_rounded,
        };
      }

      return {
        'action': 'analytics_answer',
        'title': 'Health: ${pct <= 75 ? "Healthy" : (pct <= 100 ? "Caution" : "Over Budget")}',
        'subtitle': '${inr(spent)} / ${inr(budget)} • Top: $topCat',
        'speech':
            'Financial health report: You have used ${pct.toStringAsFixed(0)} percent of your ${inr(budget)} budget (${inr(spent)} spent) across ${monthRows.length} transactions. Your top category is $topCat at ${inr(topVal)}.',
        'color': pct <= 75 ? Colors.green.shade700 : (pct <= 100 ? Colors.orange.shade800 : Colors.red.shade700),
        'icon': Icons.health_and_safety_rounded,
      };
    }

    if (t.contains('last transaction') ||
        t.contains('biggest expense') ||
        t.contains('biggest transaction') ||
        t.contains('highest transaction') ||
        t.contains('highest food expense') ||
        t.contains('smallest expense') ||
        t.contains('lowest transaction')) {
      final w = hasExplicitTime
          ? _resolveDateWindow(t)
          : (t.contains('this month')
              ? _resolveDateWindow('this month')
              : _resolveDateWindow('all time'));
      final rows = await _queryWindow(w, category: cat, subKeyword: subKw);
      if (rows.isEmpty) {
        return {
          'action': 'analytics_answer',
          'title': 'No Transactions Found',
          'subtitle': 'Nothing matching ${w.label}',
          'speech': 'No matching transactions were found ${w.label}.',
          'color': Colors.blueGrey,
          'icon': Icons.search_off_rounded,
        };
      }

      JsonMap chosen;
      String label;
      if (t.contains('last transaction')) {
        chosen = JsonMap.from(rows.first);
        lastReferencedTxOffset = 0;
        label = 'Last Transaction';
      } else if (t.contains('smallest') || t.contains('lowest')) {
        rows.sort((a, b) => (a['amount'] as num).compareTo(b['amount'] as num));
        chosen = JsonMap.from(rows.first);
        label = 'Smallest Expense';
      } else {
        rows.sort((a, b) => (b['amount'] as num).compareTo(a['amount'] as num));
        chosen = JsonMap.from(rows.first);
        label = 'Biggest Expense';
      }

      lastReferencedTx = chosen;
      lastQueryCategory = chosen['category'].toString();
      return {
        'action': 'analytics_answer',
        'title': '$label: ${inr((chosen['amount'] as num).toDouble())}',
        'subtitle': '${chosen['category']} • ${chosen['date']}',
        'speech': 'Your $label ${w.label} was ${_describeTx(chosen)}.',
        'color': CategoryStyle.of(chosen['category'].toString()).color,
        'icon': Icons.receipt_rounded,
      };
    }

    if (_isFilterCommand(t)) {
      final bool isLastFive = t.contains('last five') || t.contains('last 5');
      final double minAmt = _extractFilterThreshold(t);
      final double maxAmt = _extractMaxFilterThreshold(t);
      final w = hasExplicitTime
          ? _resolveDateWindow(t)
          : _resolveDateWindow('all time');

      JsonList rows = await _queryWindow(
        w,
        category: cat,
        subKeyword: subKw,
        minAmount: minAmt > 0 ? minAmt : null,
        maxAmount: maxAmt > 0 ? maxAmt : null,
      );
      if (isLastFive && rows.length > 5) {
        rows = rows.sublist(0, 5);
      }
      final total = _sumRows(rows);
      if (rows.isNotEmpty) {
        lastReferencedTx = JsonMap.from(rows.first);
      }
      final String filterDesc = minAmt > 0
          ? 'above ${inr(minAmt)}'
          : (maxAmt > 0 ? 'below ${inr(maxAmt)}' : 'matching filter');
      return {
        'action': 'show_filtered_list',
        'title': 'Found ${rows.length} Transaction(s)',
        'subtitle': 'Total: ${inr(total)} ($filterDesc)',
        'speech': rows.isEmpty
            ? 'No matching transactions were found $filterDesc.'
            : 'Showing ${rows.length} transactions $filterDesc totaling ${inr(total)}.',
        'color': AppColors.seed,
        'icon': Icons.filter_alt_rounded,
        'filter_rows': rows,
        'filter_category': cat,
      };
    }

    if (t.contains('how many')) {
      final w = _resolveDateWindow(t, fallbackKey: 'month');
      lastQueryPeriod = w.key;
      if (cat != null) lastQueryCategory = cat;
      final rows = await _queryWindow(w, category: cat, subKeyword: subKw);
      final total = _sumRows(rows);
      final targetLabel = cat != null ? 'on $subjectName' : '';
      return {
        'action': 'analytics_answer',
        'title': '${rows.length} Time(s)',
        'subtitle': 'Totaling ${inr(total)} ${w.label}',
        'speech':
            'You spent $targetLabel ${rows.length} times ${w.label}, totaling ${inr(total)}.',
        'color': CategoryStyle.of(cat ?? 'Others').color,
        'icon': Icons.tag_rounded,
      };
    }

    final w = _resolveDateWindow(t, fallbackKey: 'month');
    lastQueryPeriod = w.key;
    lastQueryCategory = cat;
    lastQuerySubKeyword = subKw;

    final pay = extractPaymentMethod(t);
    final rows = await _queryWindow(w,
        category: cat, subKeyword: subKw, payment: pay);
    final total = _sumRows(rows);

    if (pay != null && cat == null && subKw == null) {
      return {
        'action': 'analytics_answer',
        'title': '${inr(total)} via $pay',
        'subtitle': '${rows.length} payments • ${w.label}',
        'speech':
            'You spent ${inr(total)} via $pay ${w.label} across ${rows.length} transactions.',
        'color': Colors.teal.shade700,
        'icon': Icons.payments_rounded,
      };
    }

    if (cat != null || subKw != null) {
      return {
        'action': 'analytics_answer',
        'title': '${inr(total)} on $subjectName',
        'subtitle': '${rows.length} entries • ${w.label}',
        'speech':
            'You spent ${inr(total)} on $subjectName ${w.label} across ${rows.length} transactions.',
        'color': CategoryStyle.of(cat ?? 'Others').color,
        'icon': CategoryStyle.of(cat ?? 'Others').icon,
      };
    }

    final rem = budget - total;
    final budgetNote = w.key == 'month'
        ? (rem >= 0
            ? ' You have ${inr(rem)} remaining in your ${inr(budget)} budget.'
            : ' You are over your ${inr(budget)} budget by ${inr(-rem)}.')
        : '';

    return {
      'action': 'analytics_answer',
      'title': '${inr(total)} (${w.label})',
      'subtitle': '${rows.length} transactions recorded',
      'speech':
          'Your total spending ${w.label} is ${inr(total)} across ${rows.length} transactions.$budgetNote',
      'color': AppColors.seed,
      'icon': Icons.pie_chart_rounded,
    };
  }

  // ----------------------------------------------------------------- INTENTS
  static String detectIntent(String text) {
    final t = text.toLowerCase().trim();
    if (_isContextualCorrection(t)) {
      return "contextual_correction";
    }
    if (["remind", "reminder", "upcoming", "due", "schedule bill"]
        .any((phrase) => t.contains(phrase))) {
      return "add_reminder";
    }
    if (_isFilterCommand(t) || _isAnalyticsOrQuestion(t)) {
      return "analytics_query";
    }
    if (["delete last", "remove last", "undo last", "cancel last", "last entry"]
        .any((phrase) => t.contains(phrase))) {
      return "delete_last";
    }
    if (["clear", "delete all", "wipe", "reset", "erase"]
        .any((word) => t.contains(word))) {
      return "clear_history";
    }
    final setsBudget =
        ["set", "change", "update", "make"].any((w) => t.contains(w));
    if (setsBudget && ["budget", "limit", "allowance", "ceiling"].any((w) => t.contains(w))) {
      return "set_budget";
    }
    if (["budget", "limit", "allowance", "ceiling"]
        .any((word) => t.contains(word))) {
      return "set_budget";
    }
    return "add_expense";
  }

  // ------------------------------------------------------------------ dates
  static String _fmtDate(DateTime d) =>
      "${d.year.toString().padLeft(4, '0')}-"
      "${d.month.toString().padLeft(2, '0')}-"
      "${d.day.toString().padLeft(2, '0')}";

  static String _todayStr() => _fmtDate(DateTime.now());

  static String _extractReminderTitle(String text) {
    String clean = text
        .replaceAll(
            RegExp(
                r'\b(remind me to pay|remind me to|remind me|remind|reminder for|reminder|of|rupees|rs|for|the|bill|tomorrow|today|day after tomorrow|next week|at|in)\b',
                caseSensitive: false),
            '')
        .replaceAll(RegExp(r'\b\d{1,2}(?::\d{2})?\s*(?:am|pm|a\.m\.|p\.m\.)\b', caseSensitive: false), '')
        .replaceAll(RegExp(r'\b\d+\s*(?:seconds?|secs?|minutes?|mins?|hours?|hrs?|days?)\b', caseSensitive: false), '')
        .replaceAll(RegExp(r'\b\d+(?:\.\d{1,2})?\b'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (clean.isEmpty) return "Scheduled Bill";
    return clean[0].toUpperCase() + clean.substring(1);
  }

  // ------------------------------------------------------------ write helpers
  static Future<int> insertExpenseDirectly(
    double amount,
    String category,
    String rawText, {
    String? date,
    String? merchant,
    String? paymentMethod,
  }) async {
    final db = await database;
    final row = <String, Object?>{
      'amount': amount,
      'category': category,
      'date': date ?? _todayStr(),
      'raw_text': rawText,
      'merchant': merchant,
      'payment_method': paymentMethod,
    };
    final id = await db.insert('transactions', row);
    lastTxId = id;
    lastTxSnapshot = {...row, 'id': id};
    lastReferencedTx = lastTxSnapshot;
    lastTxTimestamp = DateTime.now();
    return id;
  }

  static Future<void> deleteTransaction(int id) async {
    final db = await database;
    await db.delete('transactions', where: 'id = ?', whereArgs: [id]);
    if (lastTxId == id) {
      lastTxId = null;
      lastTxSnapshot = null;
    }
  }

  static Future<void> updateTransaction(
    int id, {
    required double amount,
    required String category,
    String? merchant,
    String? paymentMethod,
  }) async {
    final db = await database;
    await db.update(
      'transactions',
      {
        'amount': amount,
        'category': category,
        'merchant': merchant,
        'payment_method': paymentMethod,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    if (lastTxId == id && lastTxSnapshot != null) {
      lastTxSnapshot = {
        ...lastTxSnapshot!,
        'amount': amount,
        'category': category,
        'merchant': merchant,
        'payment_method': paymentMethod,
      };
    }
  }

  static Future<void> restoreTransaction(JsonMap row) async {
    final db = await database;
    await db.insert('transactions', Map<String, Object?>.from(row),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static Future<int> addReminder(
    String title,
    double amount,
    String category, {
    DateTime? dueDateTime,
  }) async {
    final db = await database;
    final scheduledAt = dueDateTime ?? DateTime.now().add(const Duration(minutes: 1));
    final dueLabel = formatDateTimeFriendly(scheduledAt);

    final id = await db.insert('reminders', {
      'title': title,
      'amount': amount,
      'category': category,
      'due_label': dueLabel,
      'due_at': scheduledAt.toIso8601String(),
    });

    await NotificationService.scheduleBillReminder(
      id: id,
      title: title,
      amount: amount,
      scheduledDateTime: scheduledAt,
    );
    return id;
  }

  static Future<void> deleteReminder(int id) async {
    final db = await database;
    await db.delete('reminders', where: 'id = ?', whereArgs: [id]);
    await NotificationService.cancelReminder(id);
  }

  static Future<void> setBudgetLimit(double limit) async {
    final db = await database;
    await db.insert(
      'settings',
      {'key': 'budget_limit', 'value': limit.toString()},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ------------------------------------------------------ voice command core
  static Future<JsonMap> processVoiceCommand(String text) async {
    final db = await database;
    final intent = detectIntent(text);
    final amount = extractAmount(text);
    final category = mapCategory(text);

    if (intent == "contextual_correction") {
      final corrected = await _applyContextualCorrection(text);
      if (corrected != null) return corrected;
      return {
        'action': 'ignored',
        'message': 'No recent transaction found to update, or no new value detected.'
      };
    } else if (intent == "analytics_query") {
      return await _answerAnalyticsQuery(text);
    } else if (intent == "add_reminder") {
      final title = _extractReminderTitle(text);
      final finalAmt = amount > 0 ? amount : 500.0;
      final dueDt = extractReminderDateTime(text);
      await addReminder(title, finalAmt, category, dueDateTime: dueDt);
      return {
        'action': 'reminder_added',
        'title': title,
        'amount': finalAmt,
        'category': category,
        'due_label': formatDateTimeFriendly(dueDt),
      };
    } else if (intent == "delete_last") {
      final rows = await db.query('transactions', orderBy: 'id DESC', limit: 1);
      if (rows.isEmpty) return {'action': 'nothing_to_delete'};
      final lastRow = rows.first;
      await deleteTransaction(lastRow['id'] as int);
      return {
        'action': 'deleted_last',
        'amount': lastRow['amount'],
        'category': lastRow['category'],
      };
    } else if (intent == "clear_history") {
      await db.delete('transactions');
      lastTxId = null;
      lastTxSnapshot = null;
      lastReferencedTx = null;
      return {'action': 'cleared'};
    } else if (intent == "set_budget") {
      if (amount > 0) {
        await setBudgetLimit(amount);
        return {'action': 'budget_set', 'amount': amount};
      }
      return {'action': 'ignored', 'message': 'No valid budget amount detected.'};
    } else {
      final items = extractMultipleExpenses(text);
      if (items.isNotEmpty) {
        return {
          'action': 'confirm_or_add_batch',
          'entities_list': items,
        };
      }
      return {'action': 'ignored', 'message': 'No numerical amount detected.'};
    }
  }

  // ---------------------------------------------------------------- queries
  static Future<JsonMap> getSummary(String period) async {
    final db = await database;
    final now = DateTime.now();
    final today = _todayStr();
    final monthPrefix =
        "${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}";
    final yearPrefix = now.year.toString().padLeft(4, '0');

    final settingsRows =
        await db.query('settings', where: 'key = ?', whereArgs: ['budget_limit']);
    final budgetLimit = settingsRows.isNotEmpty
        ? (double.tryParse(settingsRows.first['value'].toString()) ?? 10000.0)
        : 10000.0;

    JsonList txRows;
    if (period == 'day') {
      txRows = await db.query('transactions',
          where: 'date = ?', whereArgs: [today], orderBy: 'id DESC');
    } else if (period == 'month') {
      txRows = await db.query('transactions',
          where: 'date LIKE ?', whereArgs: ['$monthPrefix%'], orderBy: 'id DESC');
    } else {
      txRows = await db.query('transactions',
          where: 'date LIKE ?', whereArgs: ['$yearPrefix%'], orderBy: 'id DESC');
    }

    final reminderRows = await db.query('reminders', orderBy: 'id DESC');

    double total = 0.0;
    for (final r in txRows) {
      total += (r['amount'] as num).toDouble();
    }

    return {
      'total': total,
      'budget_limit': budgetLimit,
      'transactions': txRows,
      'reminders': reminderRows,
    };
  }

  static Future<List<double>> getLast7Days() async {
    final db = await database;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final days = List.generate(7, (i) => today.subtract(Duration(days: 6 - i)));
    final rows = await db.query('transactions',
        where: 'date >= ?', whereArgs: [_fmtDate(days.first)]);
    final totals = List<double>.filled(7, 0.0);
    for (final r in rows) {
      final idx = days.indexWhere((d) => _fmtDate(d) == r['date']);
      if (idx >= 0) totals[idx] += (r['amount'] as num).toDouble();
    }
    return totals;
  }
}

// ============================================================================
// 4. REUSABLE WIDGETS
// ============================================================================

class SoftCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final Color? color;
  final Color? borderColor;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const SoftCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin = const EdgeInsets.symmetric(vertical: 6),
    this.color,
    this.borderColor,
    this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: margin,
      child: Material(
        color: color ?? cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          onLongPress: onLongPress,
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: borderColor ?? cs.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// 5. HOME SCREEN (WITH "HEY NANDU" HANDS-FREE WAKE WORD)
// ============================================================================

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late stt.SpeechToText _speech;
  late FlutterTts _tts;

  // Active command recording state
  bool _isListening = false;
  bool _isProcessingVoice = false;

  // Passive "Hey Nandu" wake-word state
  bool _wakeWordEnabled = false;
  bool _isWakeListening = false;
  bool _isSpeakingTts = false;
  bool _appInForeground = true;
  bool _dialogOpen = false;
  Timer? _wakeRestartTimer;
  Timer? _wakeHandoffTimer;
  bool _wakeHandoffBusy = false;
  bool _speechReady = false;
  DateTime _activeListenStartedAt = DateTime.fromMillisecondsSinceEpoch(0);

  static final RegExp _wakePhraseRegex = RegExp(
    r'\b(?:hey|hay|hi|hello|ok|okay|ay|ey|hei|a)[\s,]+nan(?:[dt]h?)?[uoiay]+\b[,:\s]*',
    caseSensitive: false,
  );

  String get _idleText => _wakeWordEnabled
      ? 'Tap the big button below and speak...'
      : 'Tap the big button below and speak...';

  late String _spokenText;
  ExtractedEntities? _lastExtractedEntities;

  late AnimationController _celebrationController;
  bool _showCelebration = false;
  String _celebrationTitle = "";
  String _celebrationSubtitle = "";
  Color _celebrationColor = Colors.green;
  IconData _celebrationIcon = Icons.check_circle;

  JsonList _transactions = [];
  JsonList? _voiceFilteredList;
  JsonList _reminders = [];
  List<double> _weekly = List<double>.filled(7, 0.0);
  double _totalSpend = 0.0;
  double _budgetLimit = 10000.0;
  bool _isLoading = false;
  String _selectedPeriod = 'month';
  int _touchedChartIndex = -1;

  int _tab = 0;
  String? _nanduLine;
  String _search = '';
  String? _filterCategory;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _spokenText = _idleText;
    _speech = stt.SpeechToText();
    _celebrationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    _initTts();
    _fetchSummary();
    _scheduleWakeWordRestart(delayMs: 800);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appInForeground = (state == AppLifecycleState.resumed);
    if (!_appInForeground) {
      _wakeRestartTimer?.cancel();
      _stopWakeListening();
    } else if (_wakeWordEnabled && !_isListening && !_isProcessingVoice) {
      _scheduleWakeWordRestart(delayMs: 600);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _wakeRestartTimer?.cancel();
    _wakeHandoffTimer?.cancel();
    _speech.cancel();
    _tts.stop();
    _celebrationController.dispose();
    super.dispose();
  }

  void _initTts() async {
    _tts = FlutterTts();
    await _tts.setLanguage("en-US");
    await _tts.setSpeechRate(0.42);
    await _tts.setPitch(1.05);

    _tts.setStartHandler(() {
      _isSpeakingTts = true;
      _stopWakeListening();
    });
    _tts.setCompletionHandler(() {
      _isSpeakingTts = false;
      if (!_isListening && !_isProcessingVoice) {
        _scheduleWakeWordRestart(delayMs: 450);
      }
    });
    _tts.setCancelHandler(() {
      _isSpeakingTts = false;
    });
    _tts.setErrorHandler((_) {
      _isSpeakingTts = false;
      if (!_isListening && !_isProcessingVoice) {
        _scheduleWakeWordRestart(delayMs: 600);
      }
    });
  }

  Future<void> _speak(String text) async {
    _wakeRestartTimer?.cancel();
    await _stopWakeListening();
    _isSpeakingTts = true;
    await _tts.stop();
    await _tts.speak(text);
  }

  // =========================================================================
  // PASSIVE "HEY NANDU" WAKE-WORD ENGINE
  // =========================================================================

  void _scheduleWakeWordRestart({int delayMs = 600}) {
    _wakeRestartTimer?.cancel();
    if (!_wakeWordEnabled ||
        !_appInForeground ||
        _isListening ||
        _isProcessingVoice ||
        _isSpeakingTts ||
        _wakeHandoffBusy ||
        _dialogOpen) {
      return;
    }
    _wakeRestartTimer = Timer(Duration(milliseconds: delayMs), () {
      if (mounted) _startWakeWordLoop();
    });
  }

  Future<void> _stopWakeListening() async {
    _wakeHandoffTimer?.cancel();
    if (_isWakeListening) {
      _isWakeListening = false;
      try {
        await _speech.stop();
      } catch (_) {}
      if (mounted) setState(() {});
    }
  }

  // One shared initialisation so the SAME status/error handlers are used by
  // both the passive wake-word session and the active recording session.
  Future<bool> _ensureSpeechReady() async {
    if (_speechReady) return true;
    try {
      _speechReady = await _speech.initialize(
        onStatus: _onSpeechStatus,
        onError: _onSpeechError,
      );
    } catch (_) {
      _speechReady = false;
    }
    return _speechReady;
  }

  void _onSpeechStatus(String status) {
    if (status != 'done' && status != 'notListening') return;

    if (_isListening) {
      // Ignore a late "done" coming from the wake session that was just closed.
      if (DateTime.now().difference(_activeListenStartedAt).inMilliseconds < 700) {
        return;
      }
      _stopAndSubmit();
      return;
    }
    if (_isWakeListening) {
      _isWakeListening = false;
      if (mounted) setState(() {});
      if (_wakeHandoffTimer?.isActive != true && !_wakeHandoffBusy) {
        _scheduleWakeWordRestart(delayMs: 450);
      }
    }
  }

  void _onSpeechError(dynamic val) {
    if (_isListening) {
      if (mounted) {
        setState(() {
          _isListening = false;
          _isProcessingVoice = false;
          _spokenText = _idleText;
          _nanduLine = null;
        });
      }
      _showSnackBar("Speech Error: ${val.errorMsg}", Colors.red);
      _scheduleWakeWordRestart(delayMs: 900);
      return;
    }
    if (_isWakeListening) {
      _isWakeListening = false;
      if (mounted) setState(() {});
      if (_wakeHandoffTimer?.isActive != true && !_wakeHandoffBusy) {
        _scheduleWakeWordRestart(delayMs: 1200);
      }
    }
  }

  // "Hey Nandu" heard -> close the passive session and start recording.
  Future<void> _handoffToActiveListening() async {
    if (_wakeHandoffBusy || _isListening || _isProcessingVoice) return;
    _wakeHandoffBusy = true;
    try {
      _wakeHandoffTimer?.cancel();
      _wakeRestartTimer?.cancel();
      _isWakeListening = false;
      try {
        await _speech.stop();
      } catch (_) {}
      HapticFeedback.mediumImpact();
      if (mounted) {
        setState(() {
          _nanduLine = "Yes? I'm listening...";
        });
      }
      // give the recognizer a moment to release the microphone
      await Future.delayed(const Duration(milliseconds: 400));
      if (mounted && !_isListening && !_isProcessingVoice) {
        await _listen();
      }
    } finally {
      _wakeHandoffBusy = false;
    }
    if (mounted && !_isListening && !_isProcessingVoice) {
      _scheduleWakeWordRestart(delayMs: 900);
    }
  }

  Future<void> _startWakeWordLoop() async {
    if (!_wakeWordEnabled ||
        !_appInForeground ||
        _isListening ||
        _isProcessingVoice ||
        _isSpeakingTts ||
        _dialogOpen ||
        _wakeHandoffBusy ||
        _isWakeListening) {
      return;
    }

    try {
      final available = await _ensureSpeechReady();

      if (!available ||
          !_wakeWordEnabled ||
          _isListening ||
          _isProcessingVoice ||
          _isSpeakingTts ||
          _dialogOpen ||
          _wakeHandoffBusy ||
          _isWakeListening) {
        return;
      }

      if (mounted) {
        setState(() {
          _isWakeListening = true;
          if (!_isListening) _spokenText = _idleText;
        });
      } else {
        _isWakeListening = true;
      }

      await _speech.listen(
        onResult: (val) async {
          if (!_isWakeListening ||
              _isListening ||
              _isProcessingVoice ||
              _wakeHandoffBusy) {
            return;
          }
          final words = val.recognizedWords.trim();
          if (words.isEmpty) return;

          final match = _wakePhraseRegex.firstMatch(words);
          if (match == null) return;

          // Wake word detected!
          final afterWake = words.substring(match.end).trim();
          _wakeHandoffTimer?.cancel();

          if (!val.finalResult) {
            // Wait a moment: if the user keeps talking ("Hey Nandu spent 200 on
            // lunch") the partial text keeps changing and this timer resets.
            // Once they pause, switch to active recording.
            _wakeHandoffTimer = Timer(const Duration(milliseconds: 900), () {
              if (mounted && _isWakeListening && !_isListening) {
                _handoffToActiveListening();
              }
            });
            return;
          }

          // Final result containing the wake phrase.
          _wakeRestartTimer?.cancel();
          _isWakeListening = false;
          try {
            await _speech.stop();
          } catch (_) {}
          HapticFeedback.mediumImpact();

          if (afterWake.length >= 4) {
            // User spoke the full command in one breath: "Hey Nandu spent 200 on lunch"
            if (mounted) {
              setState(() {
                _spokenText = afterWake;
                _isProcessingVoice = true;
              });
            }
            await _processVoiceLocally(afterWake);
            if (mounted) {
              setState(() {
                _isProcessingVoice = false;
                _spokenText = _idleText;
              });
            }
            _scheduleWakeWordRestart(delayMs: 700);
          } else {
            // Only "Hey Nandu" was said -> start recording the command.
            await _handoffToActiveListening();
          }
        },
        listenFor: const Duration(seconds: 25),
        pauseFor: const Duration(seconds: 4),
        cancelOnError: true,
        partialResults: true,
      );
    } catch (_) {
      _isWakeListening = false;
      _scheduleWakeWordRestart(delayMs: 1500);
    }
  }

  void _toggleWakeWord() async {
    HapticFeedback.selectionClick();
    setState(() {
      _wakeWordEnabled = !_wakeWordEnabled;
      if (!_isListening) _spokenText = _idleText;
    });
    if (_wakeWordEnabled) {
      _showSnackBar('Hands-free "Hey Nandu" enabled', AppColors.seed);
      _scheduleWakeWordRestart(delayMs: 300);
    } else {
      _wakeRestartTimer?.cancel();
      await _stopWakeListening();
      _showSnackBar('Hands-free "Hey Nandu" paused', Colors.blueGrey);
    }
  }

  // =========================================================================

  void _showSnackBar(String text, Color color, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          text,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
        ),
        backgroundColor: color,
        duration: const Duration(seconds: 4),
        action: action,
      ),
    );
  }

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  double get _usageRatio => _budgetLimit > 0 ? (_totalSpend / _budgetLimit) : 0.0;

  Map<String, double> _computeCategoryTotals() {
    final Map<String, double> totals = {};
    for (final tx in _transactions) {
      final String cat = tx['category'] ?? 'Others';
      final double amt = (tx['amount'] ?? 0.0).toDouble();
      totals[cat] = (totals[cat] ?? 0.0) + amt;
    }
    return totals;
  }

  JsonList _filteredTransactions() {
    final source = _voiceFilteredList ?? _transactions;
    return source.where((t) {
      if (_filterCategory != null && t['category'] != _filterCategory) {
        return false;
      }
      if (_search.trim().isNotEmpty) {
        final q = _search.trim().toLowerCase();
        final hay =
            '${t['category']} ${t['merchant'] ?? ''} ${t['payment_method'] ?? ''} ${t['raw_text'] ?? ''} ${t['date']}'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();
  }

  Map<String, double> _groupTotals(String field, String emptyLabel,
      {bool skipEmpty = false}) {
    final Map<String, double> m = {};
    for (final tx in _transactions) {
      final raw = (tx[field] ?? '').toString().trim();
      if (raw.isEmpty && skipEmpty) continue;
      final key = raw.isEmpty ? emptyLabel : raw;
      m[key] = (m[key] ?? 0) + (tx['amount'] as num).toDouble();
    }
    return Map.fromEntries(m.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
  }

  Future<void> _fetchSummary() async {
    setState(() => _isLoading = true);
    try {
      final data = await LocalFinanceEngine.getSummary(_selectedPeriod);
      final weekly = await LocalFinanceEngine.getLast7Days();
      if (!mounted) return;
      setState(() {
        _totalSpend = (data['total'] ?? 0.0).toDouble();
        _budgetLimit = (data['budget_limit'] ?? 10000.0).toDouble();
        _transactions = JsonList.from(data['transactions'] ?? []);
        _reminders = JsonList.from(data['reminders'] ?? []);
        _weekly = weekly;
      });
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _updateBudgetLocally(double newLimit) async {
    await LocalFinanceEngine.setBudgetLimit(newLimit);
    await _fetchSummary();
  }

  Future<void> _triggerFullScreenCelebration({
    required String title,
    required String subtitle,
    required String voiceMessage,
    required Color color,
    required IconData icon,
  }) async {
    HapticFeedback.mediumImpact();
    setState(() {
      _celebrationTitle = title;
      _celebrationSubtitle = subtitle;
      _celebrationColor = color;
      _celebrationIcon = icon;
      _showCelebration = true;
      _nanduLine = voiceMessage;
    });

    _speak(voiceMessage);
    await _celebrationController.forward(from: 0.0);

    if (mounted) setState(() => _showCelebration = false);

    Future.delayed(const Duration(seconds: 9), () {
      if (mounted && _nanduLine == voiceMessage) {
        setState(() => _nanduLine = null);
      }
    });
  }

  Future<bool> _handleBatchExpensesWithGuard(List<ExtractedEntities> items) async {
    final double batchSum = items.fold(0.0, (s, e) => s + e.amount);

    if (items.length == 1 &&
        LocalFinanceEngine.hasActiveContext &&
        LocalFinanceEngine.lastTxSnapshot != null) {
      final prev = LocalFinanceEngine.lastTxSnapshot!;
      final prevAmt = (prev['amount'] as num).toDouble();
      if (prevAmt == items.first.amount && prev['category'] == items.first.category) {
        final String dupMsg =
            "You just logged ${inr(batchSum)} for ${items.first.category} a moment ago. Log it again?";
        _speak(dupMsg);
        _dialogOpen = true;
        final bool? logDup = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            title: const Row(
              children: [
                Icon(Icons.content_copy_rounded, color: Colors.amber, size: 28),
                SizedBox(width: 10),
                Expanded(child: Text("Possible Duplicate Entry")),
              ],
            ),
            content: Text(dupMsg, style: const TextStyle(fontSize: 16)),
            actions: [
              OutlinedButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text("Skip Duplicate")),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text("Yes, Add Again")),
            ],
          ),
        );
        _dialogOpen = false;
        if (logDup != true) {
          return false;
        }
      }
    }

    final projectedTotal = _totalSpend + batchSum;
    final projectedRatio = _budgetLimit > 0 ? (projectedTotal / _budgetLimit) : 0.0;

    if (projectedRatio > 0.85 && _budgetLimit > 0) {
      final bool willExceed = projectedTotal > _budgetLimit;
      final String warningTitle = willExceed
          ? "Budget Exceeded Warning!"
          : "Nandu Caution: High Budget Usage";
      final String warningBody = willExceed
          ? "Adding ${inr(batchSum)} will push your spending to ${inr(projectedTotal)}, which is over your ${inr(_budgetLimit)} budget. Do you still want to log it?"
          : "Adding ${inr(batchSum)} will use ${(projectedRatio * 100).toStringAsFixed(0)}% of your budget. Continue?";

      _speak(warningBody);
      HapticFeedback.heavyImpact();

      _dialogOpen = true;
      final bool? confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: Row(
            children: [
              Icon(Icons.warning_amber_rounded,
                  color: willExceed ? Colors.red : Colors.orange, size: 32),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  warningTitle,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 20,
                    color: willExceed ? Colors.red.shade600 : Colors.orange.shade700,
                  ),
                ),
              ),
            ],
          ),
          content: Text(warningBody, style: const TextStyle(fontSize: 16, height: 1.4)),
          actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text("Cancel", style: TextStyle(fontSize: 16)),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(
                backgroundColor: willExceed ? Colors.red.shade700 : AppColors.seed,
              ),
              child: const Text("Yes, Log It", style: TextStyle(fontSize: 16)),
            ),
          ],
        ),
      );
      _dialogOpen = false;

      if (confirmed != true) {
        _speak("Cancelled. Expense was not added.");
        _showSnackBar("Expense cancelled to protect your budget", Colors.blueGrey);
        return false;
      }
    }

    for (final e in items) {
      await LocalFinanceEngine.insertExpenseDirectly(
        e.amount,
        e.category,
        e.rawText,
        date: e.date,
        merchant: e.merchant,
        paymentMethod: e.paymentMethod,
      );
    }
    setState(() {
      _lastExtractedEntities = items.last;
      _voiceFilteredList = null;
    });
    await _fetchSummary();

    if (items.length > 1) {
      _triggerFullScreenCelebration(
        title: "${items.length} Expenses Logged!",
        subtitle: "Total ${inr(batchSum)} added across categories",
        voiceMessage:
            "Logged ${items.length} expenses totaling ${batchSum.toStringAsFixed(0)} rupees.",
        color: Colors.green.shade600,
        icon: Icons.done_all_rounded,
      );
    } else {
      final e = items.first;
      final extra = [
        if (e.merchant != null) "at ${e.merchant}",
        if (e.paymentMethod != null) "via ${e.paymentMethod}",
      ].join(' ');
      _triggerFullScreenCelebration(
        title: "${inr(e.amount)} Logged!",
        subtitle: "${e.category}${extra.isEmpty ? '' : ' • $extra'}",
        voiceMessage:
            "Added ${e.amount.toStringAsFixed(0)} rupees for ${e.category} $extra.",
        color: Colors.green.shade600,
        icon: Icons.check_circle_rounded,
      );
    }
    return true;
  }

  Future<void> _processVoiceLocally(String text) async {
    final cleanedText = text.replaceFirst(_wakePhraseRegex, '').trim();
    if (cleanedText.isEmpty ||
        cleanedText == "Listening..." ||
        cleanedText == _idleText) {
      return;
    }

    setState(() => _isLoading = true);
    try {
      final result = await LocalFinanceEngine.processVoiceCommand(cleanedText);
      final action = result['action'];

      if (action == 'confirm_or_add_batch') {
        setState(() => _isLoading = false);
        final list = (result['entities_list'] as List<ExtractedEntities>);
        await _handleBatchExpensesWithGuard(list);
        return;
      }

      await _fetchSummary();

      if (action == 'contextual_corrected') {
        final changes = result['changes'] as String;
        final updated = result['updated'] as JsonMap;
        setState(() {
          _lastExtractedEntities = ExtractedEntities(
            amount: (updated['amount'] as num).toDouble(),
            category: updated['category'] as String,
            merchant: updated['merchant'] as String?,
            paymentMethod: updated['payment_method'] as String?,
            date: updated['date'] as String,
            dateLabel: updated['date'] == LocalFinanceEngine._todayStr()
                ? 'Today'
                : updated['date'] as String,
            rawText: updated['raw_text']?.toString() ?? cleanedText,
          );
        });
        _triggerFullScreenCelebration(
          title: "Updated Last Entry!",
          subtitle: "Changed $changes",
          voiceMessage: "Got it! Updated $changes on your last entry.",
          color: AppColors.seed,
          icon: Icons.auto_fix_high_rounded,
        );
      } else if (action == 'analytics_answer') {
        if (result['filter_rows'] != null) {
          setState(() => _voiceFilteredList = JsonList.from(result['filter_rows']));
        }
        _triggerFullScreenCelebration(
          title: result['title'] ?? 'Insight',
          subtitle: result['subtitle'] ?? '',
          voiceMessage: result['speech'] ?? '',
          color: (result['color'] as Color?) ?? AppColors.seed,
          icon: (result['icon'] as IconData?) ?? Icons.insights_rounded,
        );
      } else if (action == 'show_filtered_list') {
        final rows = JsonList.from(result['filter_rows'] ?? []);
        setState(() {
          _voiceFilteredList = rows;
          _filterCategory = null;
          _search = '';
          _tab = 1;
        });
        _triggerFullScreenCelebration(
          title: result['title'] ?? 'Filtered History',
          subtitle: result['subtitle'] ?? '',
          voiceMessage: result['speech'] ?? '',
          color: (result['color'] as Color?) ?? AppColors.seed,
          icon: (result['icon'] as IconData?) ?? Icons.filter_alt_rounded,
        );
      } else if (action == 'reminder_added') {
        final String title = result['title'] ?? 'Bill';
        final String amt = (result['amount'] ?? 0).toStringAsFixed(0);
        final String dueLabel = result['due_label'] ?? 'Scheduled';
        _triggerFullScreenCelebration(
          title: "Reminder & Alert Set!",
          subtitle: "$title (\u20B9$amt) • $dueLabel",
          voiceMessage: "Reminder scheduled for $title of $amt rupees on $dueLabel",
          color: Colors.teal.shade600,
          icon: Icons.notifications_active_rounded,
        );
      } else if (action == 'deleted_last') {
        final String amt = (result['amount'] ?? 0).toStringAsFixed(0);
        final String cat = result['category'] ?? 'Others';
        setState(() => _lastExtractedEntities = null);
        _triggerFullScreenCelebration(
          title: "Last Entry Removed",
          subtitle: "Undid \u20B9$amt ($cat)",
          voiceMessage: "Deleted last entry of $amt rupees for $cat",
          color: Colors.deepOrange.shade600,
          icon: Icons.undo_rounded,
        );
      } else if (action == 'nothing_to_delete') {
        const msg = "There are no entries to delete";
        _showSnackBar(msg, Colors.grey.shade700);
        _speak(msg);
      } else if (action == 'cleared') {
        setState(() {
          _lastExtractedEntities = null;
          _voiceFilteredList = null;
        });
        _triggerFullScreenCelebration(
          title: "History Cleared!",
          subtitle: "All records wiped clean",
          voiceMessage: "All transaction history cleared",
          color: Colors.red.shade600,
          icon: Icons.delete_sweep_rounded,
        );
      } else if (action == 'budget_set') {
        final String amt = (result['amount'] ?? 0).toStringAsFixed(0);
        _triggerFullScreenCelebration(
          title: "Budget Updated!",
          subtitle: "New limit: \u20B9$amt",
          voiceMessage: "Budget limit updated to $amt rupees",
          color: Colors.blue.shade700,
          icon: Icons.account_balance_wallet_rounded,
        );
      } else {
        final String msg = result['message'] ?? "Command not recognized";
        _showSnackBar(msg, Colors.amber.shade800);
        _speak(msg);
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _listen() async {
    if (_isProcessingVoice) return;

    if (!_isListening) {
      _wakeRestartTimer?.cancel();
      await _stopWakeListening();
      await _tts.stop();
      _isSpeakingTts = false;

      HapticFeedback.selectionClick();
      bool available = await _ensureSpeechReady();

      if (available) {
        _activeListenStartedAt = DateTime.now();
        setState(() {
          _isListening = true;
          _spokenText = "Listening...";
          _nanduLine = "I'm listening... ask or log anything!";
        });

        await _speech.listen(
          onResult: (val) {
            setState(() {
              final cleaned = val.recognizedWords.replaceFirst(_wakePhraseRegex, '').trim();
              _spokenText = cleaned.isEmpty ? "Listening..." : cleaned;
            });
          },
          listenFor: const Duration(seconds: 12),
          pauseFor: const Duration(seconds: 3),
          cancelOnError: true,
          partialResults: true,
        );
      } else {
        _showSnackBar("Speech recognition unavailable", Colors.red);
      }
    } else {
      _stopAndSubmit();
    }
  }

  void _stopAndSubmit() async {
    if (_isProcessingVoice) return;

    setState(() {
      _isProcessingVoice = true;
      _isListening = false;
      _nanduLine = null;
    });

    await _speech.stop();

    final String textToSend = _spokenText.trim();
    if (textToSend.isNotEmpty &&
        textToSend != "Listening..." &&
        textToSend != _idleText) {
      await _processVoiceLocally(textToSend);
    }

    if (mounted) {
      setState(() {
        _spokenText = _idleText;
        _isProcessingVoice = false;
      });
    }
  }

  Future<void> _payReminder(JsonMap reminder) async {
    final int id = reminder['id'] as int;
    final String title = (reminder['title'] ?? 'Bill').toString();
    final double amt = (reminder['amount'] as num).toDouble();
    final String cat = (reminder['category'] ?? 'Utilities & Bills').toString();

    final bool logged = await _handleBatchExpensesWithGuard([
      ExtractedEntities(
        amount: amt,
        category: cat,
        merchant: title,
        date: LocalFinanceEngine._todayStr(),
        dateLabel: 'Today',
        rawText: 'Paid $title',
      )
    ]);

    if (logged) {
      await LocalFinanceEngine.deleteReminder(id);
      await _fetchSummary();
    }
  }

  Future<void> _copyCsv(JsonList rows) async {
    String esc(Object? v) => '"${(v ?? '').toString().replaceAll('"', '""')}"';
    final b = StringBuffer('date,category,amount,payee,payment,note\n');
    for (final r in rows) {
      b.writeln([
        r['date'], r['category'], r['amount'],
        r['merchant'], r['payment_method'], r['raw_text'],
      ].map(esc).join(','));
    }
    await Clipboard.setData(ClipboardData(text: b.toString()));
    _speak('Copied ${rows.length} transactions. Paste them into Excel or Google Sheets.');
    _showSnackBar('Copied ${rows.length} rows as CSV', Colors.green.shade700);
  }

  // ================================================================= DIALOGS
  void _openBudgetDialog() async {
    _dialogOpen = true;
    await _stopWakeListening();
    if (!mounted) return;
    final controller = TextEditingController(text: _budgetLimit.toStringAsFixed(0));
    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text("Set Monthly Budget"),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: "Budget Limit (\u20B9)",
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text("Cancel")),
          FilledButton(
            onPressed: () {
              final double? val = double.tryParse(controller.text);
              if (val != null && val > 0) _updateBudgetLocally(val);
              Navigator.pop(context);
            },
            child: const Text("Save"),
          ),
        ],
      ),
    );
    _dialogOpen = false;
  }

  void _openManualAddDialog() async {
    _dialogOpen = true;
    await _stopWakeListening();
    if (!mounted) return;
    final amtCtl = TextEditingController();
    final merchantCtl = TextEditingController();
    String cat = CategoryStyle.all.keys.first;
    String payMode = 'UPI';

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: const Text("Add expense manually"),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: amtCtl,
                  keyboardType: TextInputType.number,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: "Amount (\u20B9)",
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: cat,
                  decoration: const InputDecoration(
                    labelText: "Category",
                    border: OutlineInputBorder(),
                  ),
                  items: CategoryStyle.all.keys
                      .map((k) => DropdownMenuItem(value: k, child: Text(k)))
                      .toList(),
                  onChanged: (v) => setD(() => cat = v ?? cat),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: merchantCtl,
                  decoration: const InputDecoration(
                    labelText: "Shop / Payee (optional)",
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: payMode,
                  decoration: const InputDecoration(
                    labelText: "Payment Mode",
                    border: OutlineInputBorder(),
                  ),
                  items: ['UPI', 'Cash', 'Credit Card', 'Debit Card']
                      .map((k) => DropdownMenuItem(value: k, child: Text(k)))
                      .toList(),
                  onChanged: (v) => setD(() => payMode = v ?? payMode),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
            FilledButton(
              onPressed: () {
                final v = double.tryParse(amtCtl.text.trim());
                if (v == null || v <= 0) return;
                Navigator.pop(ctx);
                _handleBatchExpensesWithGuard([
                  ExtractedEntities(
                    amount: v,
                    category: cat,
                    merchant: merchantCtl.text.trim().isEmpty ? null : merchantCtl.text.trim(),
                    paymentMethod: payMode,
                    date: LocalFinanceEngine._todayStr(),
                    dateLabel: 'Today',
                    rawText: 'Added manually',
                  )
                ]);
              },
              child: const Text("Add"),
            ),
          ],
        ),
      ),
    );
    _dialogOpen = false;
  }

  void _openEditDialog(JsonMap tx) async {
    _dialogOpen = true;
    await _stopWakeListening();
    if (!mounted) return;
    final amtCtl = TextEditingController(text: (tx['amount'] as num).toStringAsFixed(0));
    final merchantCtl = TextEditingController(text: (tx['merchant'] ?? '').toString());
    String cat = CategoryStyle.all.containsKey(tx['category'])
        ? tx['category'] as String
        : 'Others';
    String pay = (tx['payment_method'] ?? '').toString();
    final modes = <String>{'', 'UPI', 'Cash', 'Credit Card', 'Debit Card', pay}.toList();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: const Text("Edit transaction"),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: amtCtl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                      labelText: "Amount (\u20B9)", border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: cat,
                  decoration: const InputDecoration(
                      labelText: "Category", border: OutlineInputBorder()),
                  items: CategoryStyle.all.keys
                      .map((k) => DropdownMenuItem(value: k, child: Text(k)))
                      .toList(),
                  onChanged: (v) => setD(() => cat = v ?? cat),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: merchantCtl,
                  decoration: const InputDecoration(
                      labelText: "Shop / Payee", border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: pay,
                  decoration: const InputDecoration(
                      labelText: "Payment Mode", border: OutlineInputBorder()),
                  items: modes
                      .map((m) => DropdownMenuItem(
                          value: m, child: Text(m.isEmpty ? 'Not specified' : m)))
                      .toList(),
                  onChanged: (v) => setD(() => pay = v ?? pay),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
            FilledButton(
              onPressed: () async {
                final v = double.tryParse(amtCtl.text.trim());
                if (v == null || v <= 0) return;
                Navigator.pop(ctx);
                await LocalFinanceEngine.updateTransaction(
                  tx['id'] as int,
                  amount: v,
                  category: cat,
                  merchant: merchantCtl.text.trim().isEmpty ? null : merchantCtl.text.trim(),
                  paymentMethod: pay.isEmpty ? null : pay,
                );
                setState(() => _voiceFilteredList = null);
                await _fetchSummary();
                _showSnackBar("Transaction updated", AppColors.seed);
              },
              child: const Text("Save"),
            ),
          ],
        ),
      ),
    );
    _dialogOpen = false;
  }

  void _openAddReminderDialog() async {
    _dialogOpen = true;
    await _stopWakeListening();
    if (!mounted) return;
    final titleCtl = TextEditingController();
    final amtCtl = TextEditingController();
    String selectedCategory = 'Utilities & Bills';
    DateTime pickedDateTime = DateTime.now().add(const Duration(minutes: 5));

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final dateStr =
              '${pickedDateTime.day.toString().padLeft(2, '0')}/${pickedDateTime.month.toString().padLeft(2, '0')}/${pickedDateTime.year}';
          final hour12 = pickedDateTime.hour % 12 == 0 ? 12 : pickedDateTime.hour % 12;
          final minStr = pickedDateTime.minute.toString().padLeft(2, '0');
          final ampm = pickedDateTime.hour >= 12 ? 'PM' : 'AM';
          final timeStr = '$hour12:$minStr $ampm';

          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            title: const Row(
              children: [
                Icon(Icons.notifications_active_rounded, color: Color(0xFF00897B)),
                SizedBox(width: 8),
                Expanded(child: Text("Schedule Bill Reminder")),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: titleCtl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: "Bill / Medicine Name",
                      hintText: "e.g., Electricity Bill, Medicines",
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: amtCtl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: "Amount (\u20B9)",
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: selectedCategory,
                    decoration: const InputDecoration(
                      labelText: "Category",
                      border: OutlineInputBorder(),
                    ),
                    items: CategoryStyle.all.keys
                        .map((k) => DropdownMenuItem(value: k, child: Text(k)))
                        .toList(),
                    onChanged: (v) => setD(() => selectedCategory = v ?? selectedCategory),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    "Notification Date & Time:",
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.calendar_today_rounded, size: 17),
                          label: Text(dateStr, style: const TextStyle(fontSize: 13)),
                          onPressed: () async {
                            final d = await showDatePicker(
                              context: ctx,
                              initialDate: pickedDateTime,
                              firstDate: DateTime.now().subtract(const Duration(days: 1)),
                              lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
                            );
                            if (d != null) {
                              setD(() {
                                pickedDateTime = DateTime(
                                  d.year,
                                  d.month,
                                  d.day,
                                  pickedDateTime.hour,
                                  pickedDateTime.minute,
                                );
                              });
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.access_time_rounded, size: 17),
                          label: Text(timeStr, style: const TextStyle(fontSize: 13)),
                          onPressed: () async {
                            final t = await showTimePicker(
                              context: ctx,
                              initialTime: TimeOfDay.fromDateTime(pickedDateTime),
                            );
                            if (t != null) {
                              setD(() {
                                pickedDateTime = DateTime(
                                  pickedDateTime.year,
                                  pickedDateTime.month,
                                  pickedDateTime.day,
                                  t.hour,
                                  t.minute,
                                );
                              });
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    children: [
                      ActionChip(
                        avatar: const Icon(Icons.bolt_rounded, size: 16, color: Colors.orange),
                        label: const Text("Test in 10 sec", style: TextStyle(fontSize: 12)),
                        onPressed: () {
                          setD(() {
                            pickedDateTime = DateTime.now().add(const Duration(seconds: 10));
                          });
                        },
                      ),
                      ActionChip(
                        avatar: const Icon(Icons.schedule_rounded, size: 16),
                        label: const Text("Tomorrow 9 AM", style: TextStyle(fontSize: 12)),
                        onPressed: () {
                          final tmr = DateTime.now().add(const Duration(days: 1));
                          setD(() {
                            pickedDateTime = DateTime(tmr.year, tmr.month, tmr.day, 9, 0);
                          });
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
              FilledButton.icon(
                icon: const Icon(Icons.notifications_active_rounded, size: 18),
                label: const Text("Schedule"),
                onPressed: () async {
                  final title = titleCtl.text.trim();
                  final amt = double.tryParse(amtCtl.text.trim());
                  if (title.isEmpty || amt == null || amt <= 0) return;
                  Navigator.pop(ctx);
                  await LocalFinanceEngine.addReminder(
                    title,
                    amt,
                    selectedCategory,
                    dueDateTime: pickedDateTime,
                  );
                  await _fetchSummary();
                  _speak("Scheduled notification for $title on ${formatDateTimeFriendly(pickedDateTime)}");
                  _showSnackBar(
                    "Alert scheduled: ${formatDateTimeFriendly(pickedDateTime)}",
                    Colors.teal.shade700,
                  );
                },
              ),
            ],
          );
        },
      ),
    );
    _dialogOpen = false;
  }

  void _openVoiceHelpSheet() async {
    _dialogOpen = true;
    await _stopWakeListening();
    if (!mounted) return;
    final examples = [
      {
        'phrase': 'Spent 250 on lunch',
        'desc': 'Instant expense logging with category detection',
        'icon': Icons.record_voice_over_rounded,
      },
      {
        'phrase': 'Paid 450 at Apollo Pharmacy via UPI yesterday',
        'desc': 'Full NER: Money, Org, Payment & Date',
        'icon': Icons.psychology_rounded,
      },
      {
        'phrase': 'Spent 2k on shoes and 300 on lunch yesterday',
        'desc': 'Understands "2k", logs several items at once',
        'icon': Icons.shopping_bag_rounded,
      },
      {
        'phrase': 'Actually make it 350',
        'desc': 'Contextual Correction: updates last amount',
        'icon': Icons.auto_fix_high_rounded,
      },
      {
        'phrase': 'Compare my spending this month with last month',
        'desc': 'Period-over-Period Comparison',
        'icon': Icons.compare_arrows_rounded,
      },
      {
        'phrase': 'Predict my spending for this month',
        'desc': 'Forecasts end-of-month total from daily burn',
        'icon': Icons.auto_graph_rounded,
      },
      {
        'phrase': 'When will I run out of my budget?',
        'desc': 'Calculates exact budget runway in days',
        'icon': Icons.hourglass_bottom_rounded,
      },
      {
        'phrase': 'What if I reduce my food expenses by 20 percent?',
        'desc': 'What-If Savings Simulator',
        'icon': Icons.savings_rounded,
      },
      {
        'phrase': 'Can I afford to spend 1000 rupees today?',
        'desc': 'Instant affordability & budget check',
        'icon': Icons.check_circle_rounded,
      },
      {
        'phrase': 'How much did I spend via UPI this month',
        'desc': 'Payment-method analytics',
        'icon': Icons.payments_rounded,
      },
      {
        'phrase': 'Give me my financial health report',
        'desc': 'Full spoken & visual health summary',
        'icon': Icons.health_and_safety_rounded,
      },
      {
        'phrase': 'Show my expenses above 500 rupees',
        'desc': 'Filters History tab by amount threshold',
        'icon': Icons.filter_alt_rounded,
      },
      {
        'phrase': 'Remind me to pay water bill of 600 tomorrow at 9 am',
        'desc': 'Extracts Date & Time and schedules device alert',
        'icon': Icons.alarm_on_rounded,
      },
    ];

    _speak("Tap TAP TO SPEAK below or tap Try on any command.");

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.78,
        maxChildSize: 0.92,
        builder: (_, scrollController) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text("Voice, NER & Analytics",
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                  IconButton(
                    icon: const Icon(Icons.close, size: 28),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const Text(
                'Tap TAP TO SPEAK below or tap Try on any command:',
                style: TextStyle(fontSize: 13.5, color: Colors.grey),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView.builder(
                  controller: scrollController,
                  itemCount: examples.length,
                  itemBuilder: (_, idx) {
                    final item = examples[idx];
                    final phrase = item['phrase'] as String;
                    return SoftCard(
                      margin: const EdgeInsets.symmetric(vertical: 5),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      onTap: () => _speak(phrase),
                      child: Row(
                        children: [
                          CircleAvatar(
                            backgroundColor: AppColors.seed.withValues(alpha: 0.12),
                            child: Icon(item['icon'] as IconData, color: AppColors.seed),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('"$phrase"',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold, fontSize: 14)),
                                const SizedBox(height: 2),
                                Text(item['desc'] as String,
                                    style: const TextStyle(fontSize: 12.5)),
                              ],
                            ),
                          ),
                          FilledButton.tonal(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _processVoiceLocally(phrase);
                            },
                            child: const Text("Try"),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    _dialogOpen = false;
  }

  void _openFamilyReportDialog() async {
    _dialogOpen = true;
    await _stopWakeListening();
    if (!mounted) return;
    final catTotals = _computeCategoryTotals();
    final remaining = _budgetLimit - _totalSpend;
    final buffer = StringBuffer();
    buffer.writeln("📊 Nandu Spends Report (${_selectedPeriod.toUpperCase()})");
    buffer.writeln("----------------------------");
    buffer.writeln("Total Spent: ${inr(_totalSpend)}");
    buffer.writeln("Budget Limit: ${inr(_budgetLimit)}");
    buffer.writeln(remaining >= 0
        ? "Remaining: ${inr(remaining)}"
        : "Over Budget By: ${inr(-remaining)}");
    buffer.writeln("\nCategory Breakdown:");
    if (catTotals.isEmpty) {
      buffer.writeln("- No expenses recorded yet");
    } else {
      catTotals.forEach((cat, amt) => buffer.writeln("• $cat: ${inr(amt)}"));
    }

    final reportText = buffer.toString();
    _speak("Your spending report is ready to copy and share with your family.");

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Row(
          children: [
            Icon(Icons.family_restroom, color: AppColors.seed, size: 28),
            SizedBox(width: 10),
            Expanded(child: Text("Family Expense Summary")),
          ],
        ),
        content: SingleChildScrollView(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(reportText, style: const TextStyle(fontSize: 15, height: 1.4)),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Close")),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: reportText));
              if (ctx.mounted) Navigator.pop(ctx);
              _speak("Report copied! You can paste it into WhatsApp or Messages.");
              _showSnackBar("Copied report! Ready to paste in WhatsApp", Colors.green.shade700);
            },
            icon: const Icon(Icons.copy),
            label: const Text("Copy for WhatsApp"),
          ),
        ],
      ),
    );
    _dialogOpen = false;
  }

  // =============================================================== BUILD
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tabs = [_buildHomeTab(theme), _buildHistoryTab(theme), _buildInsightsTab(theme)];

    return Stack(
      children: [
        Scaffold(
          appBar: AppBar(
            titleSpacing: 16,
            title: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                        colors: [AppColors.seed, AppColors.pink],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight),
                  ),
                  child: const Icon(Icons.mic_rounded, color: Colors.white, size: 19),
                ),
                const SizedBox(width: 8),
                const Flexible(
                  child: Text(
                    'Nandu Spends',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 19),
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: "Voice & Analytics Guide",
                icon: const Icon(Icons.help_outline_rounded, size: 24),
                onPressed: _openVoiceHelpSheet,
              ),
              IconButton(
                tooltip: "Share Report with Family",
                icon: const Icon(Icons.share_rounded, size: 22),
                onPressed: _openFamilyReportDialog,
              ),
              IconButton(
                tooltip: "Refresh",
                icon: const Icon(Icons.refresh_rounded, size: 24),
                onPressed: () {
                  setState(() => _voiceFilteredList = null);
                  _fetchSummary();
                },
              ),
            ],
          ),
          body: tabs[_tab],
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: (i) {
              setState(() {
                _tab = i;
                if (i != 1) _voiceFilteredList = null;
              });
            },
            destinations: const [
              NavigationDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home_rounded),
                  label: 'Home'),
              NavigationDestination(
                  icon: Icon(Icons.receipt_long_outlined),
                  selectedIcon: Icon(Icons.receipt_long_rounded),
                  label: 'History'),
              NavigationDestination(
                  icon: Icon(Icons.insights_outlined),
                  selectedIcon: Icon(Icons.insights_rounded),
                  label: 'Insights'),
            ],
          ),
          floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
          floatingActionButton: SizedBox(
            height: 62,
            child: FloatingActionButton.extended(
              onPressed: _listen,
              elevation: 6,
              backgroundColor: _isListening ? Colors.redAccent : theme.colorScheme.primary,
              icon: Icon(_isListening ? Icons.stop_rounded : Icons.mic_rounded,
                  color: Colors.white, size: 30),
              label: Text(
                _isListening ? 'STOP' : 'TAP TO SPEAK',
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17),
              ),
            ),
          ),
        ),
        if (_showCelebration) _buildCelebrationOverlay(),
      ],
    );
  }

  Widget _scrollTab(List<Widget> children) {
    return RefreshIndicator(
      onRefresh: () async {
        setState(() => _voiceFilteredList = null);
        await _fetchSummary();
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
        children: children,
      ),
    );
  }

  Widget _periodSelector() {
    return SizedBox(
      width: double.infinity,
      child: SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: 'day', label: Text('Daily')),
          ButtonSegment(value: 'month', label: Text('Monthly')),
          ButtonSegment(value: 'year', label: Text('Yearly')),
        ],
        selected: {_selectedPeriod},
        onSelectionChanged: (Set<String> s) {
          setState(() {
            _selectedPeriod = s.first;
            _voiceFilteredList = null;
          });
          _fetchSummary();
        },
      ),
    );
  }

  Widget _sectionHeader(String title, {Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          if (_isLoading && title == 'Recent Transactions')
            const SizedBox(
                width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          else if (trailing != null)
            trailing,
        ],
      ),
    );
  }

  Widget _emptyState(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36),
      child: Column(
        children: [
          Icon(icon, size: 56, color: Colors.grey.shade400),
          const SizedBox(height: 10),
          Text(text,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.grey, fontSize: 15)),
        ],
      ),
    );
  }

  // ================================================================ HOME TAB
  Widget _buildHomeTab(ThemeData theme) {
    return _scrollTab([
      Padding(
        padding: const EdgeInsets.only(bottom: 10, top: 2),
        child: Text('${_greeting()} 👋',
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
      ),
      _periodSelector(),
      const SizedBox(height: 12),

      NanduHero(
        usageRatio: _usageRatio,
        listening: _isListening,
        message: _nanduLine,
        onTap: () => _speak(NanduMood.fromRatio(_usageRatio).speech),
      ),
      const SizedBox(height: 8),

      _buildBudgetCard(theme),
      const SizedBox(height: 6),

      Row(
        children: [
          Expanded(child: _quickAction(Icons.add_circle_rounded, 'Add\nmanually', _openManualAddDialog)),
          const SizedBox(width: 10),
          Expanded(child: _quickAction(Icons.psychology_rounded, 'Ask\nNandu', _openVoiceHelpSheet)),
          const SizedBox(width: 10),
          Expanded(child: _quickAction(Icons.family_restroom_rounded, 'Family\nreport', _openFamilyReportDialog)),
        ],
      ),

      _sectionHeader(
        'Upcoming Bills & Medicines',
        trailing: IconButton(
          tooltip: 'Schedule reminder with Date & Time',
          icon: const Icon(Icons.add_alarm_rounded),
          onPressed: _openAddReminderDialog,
        ),
      ),
      if (_reminders.isEmpty)
        _emptyState(Icons.notifications_none_rounded,
            'No reminders yet.\nTap the alarm + icon or say "Hey Nandu, remind me to pay water bill of 600 tomorrow at 9 am"')
      else
        ..._reminders.map(_buildReminderCard),

      const SizedBox(height: 10),
      _buildSpeechAndNerBox(theme),

      _sectionHeader(
        'Recent Transactions',
        trailing: TextButton(
          onPressed: () => setState(() => _tab = 1),
          child: const Text('See all'),
        ),
      ),
      if (_transactions.isEmpty)
        _emptyState(Icons.mic_none_rounded,
            'No transactions yet.\nTap the big button below and speak!')
      else
        ..._transactions.take(5).map((t) => _txTile(t)),
    ]);
  }

  Widget _quickAction(IconData icon, String label, VoidCallback onTap) {
    return SoftCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
      onTap: onTap,
      child: Column(
        children: [
          Icon(icon, color: AppColors.seed, size: 28),
          const SizedBox(height: 6),
          Text(label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }

  Widget _buildBudgetCard(ThemeData theme) {
    final over = _totalSpend > _budgetLimit;
    final remaining = _budgetLimit - _totalSpend;
    final now = DateTime.now();
    final daysLeft = DateTime(now.year, now.month + 1, 0).day - now.day + 1;
    final safePerDay = (remaining > 0 && daysLeft > 0) ? remaining / daysLeft : 0.0;

    Color barColor = Colors.lightGreenAccent;
    if (_usageRatio > 1.0) {
      barColor = Colors.redAccent;
    } else if (_usageRatio > 0.85) {
      barColor = Colors.orangeAccent;
    } else if (_usageRatio > 0.5) {
      barColor = Colors.amberAccent;
    }

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          colors: [AppColors.seed, AppColors.seedLight],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
              color: AppColors.seed.withValues(alpha: 0.35),
              blurRadius: 18,
              offset: const Offset(0, 8)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Spent (${_selectedPeriod.toUpperCase()})',
                  style: const TextStyle(
                      color: Colors.white70, fontWeight: FontWeight.w700, fontSize: 14)),
              InkWell(
                onTap: _openBudgetDialog,
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.edit_rounded, size: 15, color: Colors.white),
                      SizedBox(width: 5),
                      Text('Budget',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(inr(_totalSpend),
              style: const TextStyle(
                  color: Colors.white, fontSize: 38, fontWeight: FontWeight.w900)),
          Text('of ${inr(_budgetLimit)} budget',
              style: const TextStyle(color: Colors.white70, fontSize: 14)),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: _usageRatio.clamp(0.0, 1.0),
              minHeight: 12,
              backgroundColor: Colors.white.withValues(alpha: 0.25),
              color: barColor,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            over
                ? "Over budget by ${inr(_totalSpend - _budgetLimit)}!"
                : "Remaining: ${inr(remaining)}",
            style: TextStyle(
                color: over ? Colors.redAccent.shade100 : Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 15),
          ),
          if (_selectedPeriod == 'month' && !over) ...[
            const SizedBox(height: 4),
            Text('Safe to spend ≈ ${inr(safePerDay)} per day for $daysLeft more days',
                style: const TextStyle(color: Colors.white70, fontSize: 13)),
          ],
        ],
      ),
    );
  }

  Widget _buildReminderCard(JsonMap rem) {
    final int id = rem['id'] as int;
    final String title = (rem['title'] ?? 'Reminder').toString();
    final double amt = (rem['amount'] as num).toDouble();
    final String due = (rem['due_label'] ?? 'Upcoming').toString();
    const teal = Color(0xFF00897B);

    return Dismissible(
      key: ValueKey('rem_$id'),
      direction: DismissDirection.endToStart,
      background: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
            color: Colors.red.shade400, borderRadius: BorderRadius.circular(20)),
        child: const Icon(Icons.delete_rounded, color: Colors.white),
      ),
      onDismissed: (_) async {
        setState(() => _reminders.removeWhere((r) => r['id'] == id));
        await LocalFinanceEngine.deleteReminder(id);
        _showSnackBar('Reminder & notification cancelled', Colors.blueGrey);
      },
      child: SoftCard(
        color: teal.withValues(alpha: 0.10),
        borderColor: teal.withValues(alpha: 0.45),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        onTap: () => _speak("Reminder: $title of ${amt.toStringAsFixed(0)} rupees. $due."),
        child: Row(
          children: [
            const CircleAvatar(
              backgroundColor: teal,
              child: Icon(Icons.notifications_active_rounded, color: Colors.white),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  Text('$due • ${inr(amt)}', style: const TextStyle(fontSize: 12.5)),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Test notification in 10s',
              icon: const Icon(Icons.alarm_add_rounded, color: teal),
              onPressed: () async {
                final testTime = DateTime.now().add(const Duration(seconds: 10));
                await NotificationService.scheduleBillReminder(
                  id: id,
                  title: title,
                  amount: amt,
                  scheduledDateTime: testTime,
                );
                _showSnackBar(
                  'Test alert for "$title" will ring in 10 seconds!',
                  teal,
                );
              },
            ),
            FilledButton(
              onPressed: () => _payReminder(rem),
              style: FilledButton.styleFrom(
                backgroundColor: teal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              child: const Text("Mark Paid", style: TextStyle(fontSize: 13)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSpeechAndNerBox(ThemeData theme) {
    final ner = _lastExtractedEntities;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: _isListening
              ? Colors.redAccent
              : (_isWakeListening
                  ? AppColors.seed.withValues(alpha: 0.55)
                  : AppColors.seed.withValues(alpha: 0.25)),
          width: 2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _isListening
                    ? Icons.mic_rounded
                    : (_isWakeListening
                        ? Icons.hearing_rounded
                        : Icons.mic_none_rounded),
                size: 28,
                color: _isListening ? Colors.redAccent : AppColors.seed,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  _spokenText,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    fontStyle: FontStyle.italic,
                    color: _isListening ? Colors.redAccent : theme.textTheme.bodyMedium?.color,
                  ),
                ),
              ),
            ],
          ),
          if (_isListening) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: const LinearProgressIndicator(minHeight: 4, color: Colors.redAccent),
            ),
          ],
          if (ner != null && !_isListening) ...[
            const Divider(height: 18),
            const Text(
              "Extracted NER Entities (say 'Actually make it...' to edit):",
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.grey),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _nerPill("MONEY", inr(ner.amount), Colors.green.shade700),
                _nerPill("CATEGORY", ner.category, CategoryStyle.of(ner.category).color),
                if (ner.merchant != null)
                  _nerPill("PAYEE", ner.merchant!, Colors.indigo),
                if (ner.paymentMethod != null)
                  _nerPill("PAYMENT", ner.paymentMethod!, Colors.teal.shade700),
                _nerPill("DATE", ner.dateLabel, Colors.deepOrange),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _nerPill(String tag, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            "$tag: ",
            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: color),
          ),
          Text(
            value,
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  Widget _txTile(JsonMap item, {bool dismissible = false}) {
    final category = (item['category'] ?? 'Others').toString();
    final amount = (item['amount'] ?? 0.0).toDouble();
    final style = CategoryStyle.of(category);
    final merchant = (item['merchant'] ?? '').toString();
    final payMode = (item['payment_method'] ?? '').toString();
    final date = (item['date'] ?? '').toString();

    final subtitleParts = [
      date,
      if (merchant.isNotEmpty) merchant,
      if (payMode.isNotEmpty) payMode,
    ];

    final tile = SoftCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      onTap: () => _speak(
          "$category: ${amount.toStringAsFixed(0)} rupees${merchant.isNotEmpty ? ' at $merchant' : ''}"),
      onLongPress: () => _openEditDialog(item),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: style.color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(style.icon, color: style.color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(category,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                const SizedBox(height: 2),
                Text(
                  subtitleParts.join(' • '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5, color: Colors.grey),
                ),
              ],
            ),
          ),
          Text('-${inr(amount)}',
              style: const TextStyle(
                  fontWeight: FontWeight.w900, fontSize: 17, color: Colors.redAccent)),
        ],
      ),
    );

    if (!dismissible) return tile;

    return Dismissible(
      key: ValueKey('tx_${item['id']}'),
      direction: DismissDirection.endToStart,
      background: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
            color: Colors.red.shade400, borderRadius: BorderRadius.circular(20)),
        child: const Icon(Icons.delete_rounded, color: Colors.white),
      ),
      onDismissed: (_) async {
        final removed = JsonMap.from(item);
        setState(() {
          _transactions.removeWhere((t) => t['id'] == item['id']);
          _voiceFilteredList?.removeWhere((t) => t['id'] == item['id']);
        });
        await LocalFinanceEngine.deleteTransaction(removed['id'] as int);
        await _fetchSummary();
        _showSnackBar(
          'Deleted ${inr(amount)} ($category)',
          Colors.blueGrey.shade700,
          action: SnackBarAction(
            label: 'UNDO',
            textColor: Colors.amberAccent,
            onPressed: () async {
              await LocalFinanceEngine.restoreTransaction(removed);
              await _fetchSummary();
            },
          ),
        );
      },
      child: tile,
    );
  }

  // =============================================================== HISTORY TAB
  Widget _buildHistoryTab(ThemeData theme) {
    final list = _filteredTransactions();
    final filteredTotal = list.fold<double>(
        0.0, (sum, t) => sum + (t['amount'] as num).toDouble());

    return _scrollTab([
      if (_voiceFilteredList != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Chip(
            avatar: const Icon(Icons.filter_alt_rounded, size: 18, color: AppColors.seed),
            label: Text('Voice Filter Active (${list.length} matches)'),
            onDeleted: () => setState(() => _voiceFilteredList = null),
          ),
        )
      else
        _periodSelector(),
      const SizedBox(height: 12),
      TextField(
        onChanged: (v) => setState(() => _search = v),
        decoration: InputDecoration(
          hintText: 'Search category, payee, UPI/cash or date',
          prefixIcon: const Icon(Icons.search_rounded),
          filled: true,
          fillColor: theme.colorScheme.surfaceContainerLowest,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide.none,
          ),
        ),
      ),
      const SizedBox(height: 10),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: const Text('All'),
                selected: _filterCategory == null,
                onSelected: (_) => setState(() => _filterCategory = null),
              ),
            ),
            ...CategoryStyle.all.entries.map(
              (e) => Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  avatar: Icon(e.value.icon, size: 18, color: e.value.color),
                  label: Text(e.key),
                  selected: _filterCategory == e.key,
                  onSelected: (sel) =>
                      setState(() => _filterCategory = sel ? e.key : null),
                ),
              ),
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '${list.length} transactions • ${inr(filteredTotal)}\n(swipe left to delete, long-press to edit)',
                style: const TextStyle(color: Colors.grey, fontSize: 12.5),
              ),
            ),
            TextButton.icon(
              onPressed: list.isEmpty ? null : () => _copyCsv(list),
              icon: const Icon(Icons.table_view_rounded, size: 18),
              label: const Text('CSV'),
            ),
          ],
        ),
      ),
      if (list.isEmpty)
        _emptyState(Icons.search_off_rounded, 'No matching transactions')
      else
        ...list.map((t) => _txTile(t, dismissible: true)),
    ]);
  }

  // ============================================================= INSIGHTS TAB
  Widget _buildInsightsTab(ThemeData theme) {
    final catTotals = _computeCategoryTotals();
    final now = DateTime.now();
    final days = _selectedPeriod == 'day'
        ? 1
        : _selectedPeriod == 'month'
            ? now.day
            : now.difference(DateTime(now.year, 1, 1)).inDays + 1;
    final avg = days > 0 ? _totalSpend / days : 0.0;
    final biggest = _transactions.isEmpty
        ? 0.0
        : _transactions
            .map((t) => (t['amount'] as num).toDouble())
            .reduce(math.max);

    String topCat = '-';
    double topAmt = 0;
    catTotals.forEach((k, v) {
      if (v > topAmt) {
        topAmt = v;
        topCat = k;
      }
    });
    final tileWidth = (MediaQuery.of(context).size.width - 32 - 12) / 2;

    Widget stat(IconData icon, String label, String value, Color color) {
      return SizedBox(
        width: tileWidth,
        child: SoftCard(
          margin: EdgeInsets.zero,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color),
              const SizedBox(height: 8),
              Text(value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
              Text(label, style: const TextStyle(fontSize: 12.5, color: Colors.grey)),
            ],
          ),
        ),
      );
    }

    return _scrollTab([
      _periodSelector(),
      const SizedBox(height: 14),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          stat(Icons.payments_rounded, 'Total spent', inr(_totalSpend), AppColors.seed),
          stat(Icons.calendar_today_rounded, 'Daily average', inr(avg), Colors.teal),
          stat(Icons.trending_up_rounded, 'Biggest expense', inr(biggest), Colors.redAccent),
          stat(Icons.receipt_rounded, 'Transactions', '${_transactions.length}', Colors.orange),
          stat(Icons.spa_rounded, 'No-spend days (7d)',
              '${_weekly.where((v) => v == 0).length}', Colors.green),
          stat(
              Icons.savings_rounded,
              'Budget left',
              _budgetLimit > 0
                  ? '${(((_budgetLimit - _totalSpend) / _budgetLimit) * 100).clamp(-999, 100).toStringAsFixed(0)}%'
                  : '-',
              Colors.pink),
        ],
      ),
      if (topAmt > 0 && _totalSpend > 0)
        SoftCard(
          margin: const EdgeInsets.only(top: 12),
          color: CategoryStyle.of(topCat).color.withValues(alpha: 0.10),
          borderColor: CategoryStyle.of(topCat).color.withValues(alpha: 0.4),
          child: Row(
            children: [
              Icon(CategoryStyle.of(topCat).icon, color: CategoryStyle.of(topCat).color),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Most of your money went to $topCat — '
                  '${(topAmt / _totalSpend * 100).toStringAsFixed(0)}% (${inr(topAmt)}).',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                ),
              ),
            ],
          ),
        ),
      _sectionHeader('Spending by category'),
      if (catTotals.isEmpty || _totalSpend == 0)
        _emptyState(Icons.pie_chart_outline_rounded, 'No expenses in this period yet')
      else
        SoftCard(
          child: SizedBox(
            height: 190,
            child: Row(
              children: [
                Expanded(
                  child: PieChart(
                    PieChartData(
                      pieTouchData: PieTouchData(
                        touchCallback: (FlTouchEvent event, pieTouchResponse) {
                          setState(() {
                            if (!event.isInterestedForInteractions ||
                                pieTouchResponse == null ||
                                pieTouchResponse.touchedSection == null) {
                              _touchedChartIndex = -1;
                              return;
                            }
                            _touchedChartIndex =
                                pieTouchResponse.touchedSection!.touchedSectionIndex;
                            if (_touchedChartIndex >= 0 &&
                                _touchedChartIndex < catTotals.length) {
                              final entry = catTotals.entries.elementAt(_touchedChartIndex);
                              _speak("${entry.key}: ${entry.value.toStringAsFixed(0)} rupees");
                            }
                          });
                        },
                      ),
                      sectionsSpace: 2,
                      centerSpaceRadius: 30,
                      sections: _generatePieSections(catTotals),
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: catTotals.entries.map((entry) {
                      final color = CategoryStyle.of(entry.key).color;
                      return InkWell(
                        onTap: () => _speak(
                            "${entry.key}: ${entry.value.toStringAsFixed(0)} rupees"),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4.0),
                          child: Row(
                            children: [
                              Container(
                                width: 14,
                                height: 14,
                                decoration:
                                    BoxDecoration(shape: BoxShape.circle, color: color),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(entry.key,
                                    style: const TextStyle(
                                        fontSize: 12.5, fontWeight: FontWeight.w600),
                                    overflow: TextOverflow.ellipsis),
                              ),
                              Text(inr(entry.value),
                                  style: const TextStyle(
                                      fontSize: 12.5, fontWeight: FontWeight.bold)),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
        ),
      _sectionHeader('Payment methods'),
      _buildBreakdownCard(_groupTotals('payment_method', 'Not specified')),
      _sectionHeader('Top payees & shops'),
      _buildBreakdownCard(_groupTotals('merchant', 'Not specified', skipEmpty: true),
          maxRows: 4),
      _sectionHeader('Last 7 days'),
      SoftCard(
        padding: const EdgeInsets.fromLTRB(12, 20, 12, 10),
        child: SizedBox(height: 180, child: _buildWeeklyChart()),
      ),
    ]);
  }

  Widget _buildBreakdownCard(Map<String, double> data, {int maxRows = 5}) {
    if (data.isEmpty) {
      return _emptyState(Icons.info_outline_rounded,
          'Nothing to show yet.\nTry: "Hey Nandu, paid 450 at Apollo Pharmacy via UPI"');
    }
    final total = data.values.fold<double>(0, (s, v) => s + v);
    final rows = data.entries.take(maxRows).toList();
    return SoftCard(
      child: Column(
        children: rows.map((e) {
          final pct = total > 0 ? e.value / total : 0.0;
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(e.key,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                    Text('${inr(e.value)}  (${(pct * 100).toStringAsFixed(0)}%)',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: pct,
                    minHeight: 7,
                    backgroundColor: AppColors.seed.withValues(alpha: 0.12),
                    color: AppColors.seed,
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  List<PieChartSectionData> _generatePieSections(Map<String, double> catTotals) {
    if (_totalSpend == 0) return [];
    int i = 0;
    return catTotals.entries.map((entry) {
      final isTouched = i == _touchedChartIndex;
      i++;
      final percentage = (entry.value / _totalSpend) * 100;
      return PieChartSectionData(
        color: CategoryStyle.of(entry.key).color,
        value: entry.value,
        title: '${percentage.toStringAsFixed(0)}%',
        radius: isTouched ? 62.0 : 52.0,
        titleStyle: TextStyle(
          fontSize: isTouched ? 16.0 : 12.0,
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
      );
    }).toList();
  }

  Widget _buildWeeklyChart() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    const letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    final maxVal = _weekly.fold<double>(0.0, math.max);
    final maxY = math.max(100.0, maxVal * 1.25);

    return BarChart(
      BarChartData(
        alignment: BarChartAlignment.spaceAround,
        maxY: maxY,
        gridData: const FlGridData(show: false),
        borderData: FlBorderData(show: false),
        barTouchData: BarTouchData(enabled: true),
        titlesData: FlTitlesData(
          leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              getTitlesWidget: (val, meta) {
                final idx = val.toInt();
                if (idx < 0 || idx > 6) return const SizedBox.shrink();
                final d = today.subtract(Duration(days: 6 - idx));
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(letters[d.weekday - 1],
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                );
              },
            ),
          ),
        ),
        barGroups: List.generate(7, (i) {
          final isToday = i == 6;
          return BarChartGroupData(
            x: i,
            barRods: [
              BarChartRodData(
                toY: _weekly[i],
                width: 18,
                borderRadius: BorderRadius.circular(8),
                gradient: LinearGradient(
                  colors: isToday
                      ? [AppColors.pink, AppColors.seed]
                      : [AppColors.seed.withValues(alpha: 0.45), AppColors.seedLight],
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                ),
              ),
            ],
          );
        }),
      ),
    );
  }

  // ===================================================== CELEBRATION OVERLAY
  Widget _buildCelebrationOverlay() {
    return Positioned.fill(
      child: IgnorePointer(
        child: Material(
          type: MaterialType.transparency,
          child: AnimatedBuilder(
            animation: _celebrationController,
            builder: (context, child) {
              final t = _celebrationController.value;
              final double opacity =
                  t < 0.15 ? (t / 0.15) : (t > 0.8 ? (1.0 - (t - 0.8) / 0.2) : 1.0);
              final double scale = t < 0.2 ? 0.75 + (t / 0.2) * 0.25 : 1.0;

              return Opacity(
                opacity: opacity.clamp(0.0, 1.0),
                child: Container(
                  color: Colors.black.withValues(alpha: 0.45),
                  child: Center(
                    child: Transform.scale(
                      scale: scale,
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 28),
                        padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 24),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(32),
                          border: Border.all(color: _celebrationColor, width: 3),
                          boxShadow: [
                            BoxShadow(
                              color: _celebrationColor.withValues(alpha: 0.45),
                              blurRadius: 30,
                              spreadRadius: 4,
                            )
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: _celebrationColor.withValues(alpha: 0.14),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(_celebrationIcon, color: _celebrationColor, size: 60),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              _celebrationTitle,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 23,
                                fontWeight: FontWeight.w900,
                                color: _celebrationColor,
                                decoration: TextDecoration.none,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _celebrationSubtitle,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF1F1F24),
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// 6. NANDU - ANIMATED BUDGET COMPANION
// ============================================================================

enum NanduState { happy, tired, exhausted, fainted }

class NanduMood {
  final NanduState state;
  final String label;
  final String bubble;
  final String speech;
  final Color accent;
  final double energy;

  const NanduMood({
    required this.state,
    required this.label,
    required this.bubble,
    required this.speech,
    required this.accent,
    required this.energy,
  });

  String get title => 'Nandu is $label';

  String get subtitle {
    switch (state) {
      case NanduState.happy:
        return 'Your spending is safe and healthy.';
      case NanduState.tired:
        return "You've used over half your budget.";
      case NanduState.exhausted:
        return 'Almost out of budget. Slow down!';
      case NanduState.fainted:
        return 'You exceeded your budget limit.';
    }
  }

  factory NanduMood.fromRatio(double r) {
    if (r <= 0.50) {
      return NanduMood(
        state: NanduState.happy,
        label: 'Happy & Energetic!',
        bubble: "Yay! You're doing great. Keep it up! ✨",
        speech: "I'm happy and energetic! Your spending is well within budget.",
        accent: const Color(0xFF1DB954),
        energy: (1 - r).clamp(0.5, 1.0),
      );
    }
    if (r <= 0.85) {
      return NanduMood(
        state: NanduState.tired,
        label: 'Getting Tired',
        bubble: "Phew... we've spent quite a bit. Let's be careful.",
        speech: 'I am getting a bit tired. We have used more than half of your budget.',
        accent: const Color(0xFFFFB300),
        energy: (1 - r).clamp(0.18, 0.5),
      );
    }
    if (r <= 1.0) {
      return NanduMood(
        state: NanduState.exhausted,
        label: 'Exhausted!',
        bubble: 'Almost out of energy... please slow down!',
        speech: 'I am exhausted. Your budget is almost finished.',
        accent: const Color(0xFFFF6D00),
        energy: (1 - r).clamp(0.04, 0.18),
      );
    }
    return const NanduMood(
      state: NanduState.fainted,
      label: 'Fainted!',
      bubble: 'I fainted... we went over budget!',
      speech: 'Oh no, I fainted because your spending went over budget.',
      accent: Color(0xFFE53935),
      energy: 0.0,
    );
  }
}

class NanduHero extends StatefulWidget {
  final double usageRatio;
  final bool listening;
  final String? message;
  final VoidCallback onTap;

  const NanduHero({
    super.key,
    required this.usageRatio,
    required this.listening,
    this.message,
    required this.onTap,
  });

  @override
  State<NanduHero> createState() => _NanduHeroState();
}

class _NanduHeroState extends State<NanduHero> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mood = NanduMood.fromRatio(widget.usageRatio);
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bubbleText = widget.listening
        ? "I'm listening... ask or log anything!"
        : (widget.message ?? mood.bubble);

    return GestureDetector(
      onTap: widget.onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 450),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              mood.accent.withValues(alpha: isDark ? 0.16 : 0.12),
              isDark ? const Color(0xFF141816) : cs.surfaceContainerLowest,
            ],
          ),
          border: Border.all(color: mood.accent.withValues(alpha: 0.45), width: 1.5),
          boxShadow: [
            BoxShadow(
              color: mood.accent.withValues(alpha: 0.12),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                AnimatedBuilder(
                  animation: _ctrl,
                  builder: (_, __) => SizedBox(
                    width: 108,
                    height: 108,
                    child: CustomPaint(
                      painter: _NanduPainter(
                        t: _ctrl.value,
                        mood: mood,
                        listening: widget.listening,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        mood.title,
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                          color: mood.accent,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        mood.subtitle,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: isDark ? Colors.white70 : cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Energy ${(mood.energy * 100).round()}%',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: isDark ? Colors.white70 : cs.onSurface,
                        ),
                      ),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: mood.energy,
                          minHeight: 8,
                          backgroundColor: mood.accent.withValues(alpha: 0.18),
                          color: mood.accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0E1110) : cs.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: mood.accent.withValues(alpha: 0.28),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      bubbleText,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(Icons.volume_up_rounded, size: 19, color: mood.accent),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NanduPainter extends CustomPainter {
  final double t;
  final NanduMood mood;
  final bool listening;

  const _NanduPainter({
    required this.t,
    required this.mood,
    required this.listening,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final phase = t * 2 * math.pi;

    double hop = 0, scaleY = 1, tilt = 0, heave = 0;
    switch (mood.state) {
      case NanduState.happy:
        final b = math.sin(phase).abs();
        hop = -b * s * 0.055;
        scaleY = 1 + (b - 0.5) * 0.05;
        tilt = math.sin(phase) * 0.04;
      case NanduState.tired:
        hop = math.sin(phase) * s * 0.015;
        tilt = -0.04 + math.sin(phase) * 0.02;
      case NanduState.exhausted:
        heave = math.sin(phase * 2) * s * 0.015;
        tilt = -0.06;
      case NanduState.fainted:
        tilt = 1.25;
        hop = s * 0.17;
    }

    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(s * 0.50, s * 0.93),
        width: s * (0.48 + hop / s * 0.4),
        height: s * 0.07,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.18),
    );

    canvas.save();
    canvas.translate(s * 0.50, s * 0.52 + hop);
    canvas.rotate(tilt);
    canvas.scale(2 - scaleY, scaleY);

    final skinPaint = Paint()..color = const Color(0xFFFFD5BA);
    final hairPaint = Paint()..color = const Color(0xFF2B1B17);
    final tiePaint = Paint()..color = const Color(0xFFE95C8A);
    final dressPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF7C4DFF), Color(0xFF5E35B1)],
      ).createShader(Rect.fromCenter(
        center: Offset(0, s * 0.16),
        width: s * 0.36,
        height: s * 0.24,
      ));
    final beltPaint = Paint()..color = const Color(0xFFEC5B88);
    final shoePaint = Paint()..color = const Color(0xFFE95C8A);

    for (final dir in [-1.0, 1.0]) {
      canvas.drawCircle(
        Offset(dir * s * 0.245, -s * 0.14),
        s * 0.065,
        hairPaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(dir * s * 0.205, -s * 0.14),
            width: s * 0.032,
            height: s * 0.068,
          ),
          const Radius.circular(4),
        ),
        tiePaint,
      );
    }

    canvas.drawCircle(Offset(0, -s * 0.14), s * 0.215, hairPaint);

    for (final dir in [-1.0, 1.0]) {
      canvas.save();
      canvas.translate(dir * s * 0.11, s * 0.07);
      double armAngle;
      if (mood.state == NanduState.happy || listening) {
        armAngle = dir == 1.0 ? -0.85 + math.sin(phase) * 0.22 : 0.72;
      } else {
        armAngle = dir * 0.52;
      }
      canvas.rotate(armAngle);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(-s * 0.028, 0, s * 0.056, s * 0.19),
          const Radius.circular(10),
        ),
        skinPaint,
      );
      canvas.restore();
    }

    for (final dir in [-1.0, 1.0]) {
      final legX = dir * s * 0.068;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(legX - s * 0.026, s * 0.25, s * 0.052, s * 0.12),
          const Radius.circular(4),
        ),
        skinPaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(legX + dir * s * 0.012, s * 0.375),
            width: s * 0.088,
            height: s * 0.044,
          ),
          const Radius.circular(8),
        ),
        shoePaint,
      );
    }

    final dressPath = Path()
      ..moveTo(-s * 0.095, s * 0.05)
      ..lineTo(s * 0.095, s * 0.05)
      ..lineTo(s * 0.175, s * 0.265 + heave * 0.3)
      ..lineTo(-s * 0.175, s * 0.265 + heave * 0.3)
      ..close();
    canvas.drawPath(dressPath, dressPaint);

    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(0, s * 0.052),
        width: s * 0.09,
        height: s * 0.045,
      ),
      0,
      math.pi,
      true,
      Paint()..color = Colors.white.withValues(alpha: 0.9),
    );

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(0, s * 0.145),
          width: s * 0.24,
          height: s * 0.032,
        ),
        const Radius.circular(4),
      ),
      beltPaint,
    );

    canvas.drawRect(
      Rect.fromCenter(
        center: Offset(0, s * 0.03),
        width: s * 0.068,
        height: s * 0.055,
      ),
      skinPaint,
    );

    final faceRect = Rect.fromCenter(
      center: Offset(0, -s * 0.115),
      width: s * 0.37,
      height: s * 0.32,
    );
    canvas.drawOval(faceRect, skinPaint);

    final bangsPath = Path()
      ..moveTo(-s * 0.195, -s * 0.13)
      ..arcTo(
        Rect.fromCenter(
          center: Offset(0, -s * 0.14),
          width: s * 0.40,
          height: s * 0.36,
        ),
        math.pi,
        math.pi,
        false,
      )
      ..quadraticBezierTo(s * 0.14, -s * 0.16, s * 0.09, -s * 0.195)
      ..quadraticBezierTo(s * 0.04, -s * 0.16, 0, -s * 0.195)
      ..quadraticBezierTo(-s * 0.04, -s * 0.16, -s * 0.09, -s * 0.195)
      ..quadraticBezierTo(-s * 0.14, -s * 0.16, -s * 0.195, -s * 0.13)
      ..close();
    canvas.drawPath(bangsPath, hairPaint);

    canvas.drawCircle(
      Offset(0, -s * 0.155),
      s * 0.015,
      Paint()..color = const Color(0xFFE53935),
    );

    final blush = Paint()
      ..color = const Color(0xFFFF7AA8).withValues(alpha: 0.48);
    for (final dir in [-1.0, 1.0]) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(dir * s * 0.115, -s * 0.075),
          width: s * 0.072,
          height: s * 0.038,
        ),
        blush,
      );
    }

    _drawEyes(canvas, s);
    _drawMouth(canvas, s);
    canvas.restore();

    _drawAccents(canvas, s, phase);
  }

  void _drawEyes(Canvas canvas, double s) {
    final eyeLine = Paint()
      ..color = const Color(0xFF1F1638)
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final pupil = Paint()..color = const Color(0xFF1F1638);
    final browPaint = Paint()
      ..color = const Color(0xFF2B1B17)
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    for (final dir in [-1.0, 1.0]) {
      final c = Offset(dir * s * 0.078, -s * 0.11);
      if (mood.state == NanduState.fainted) {
        final r = s * 0.026;
        canvas.drawLine(c + Offset(-r, -r), c + Offset(r, r), eyeLine);
        canvas.drawLine(c + Offset(r, -r), c + Offset(-r, r), eyeLine);
      } else if (listening) {
        canvas.drawArc(
          Rect.fromCenter(center: c, width: s * 0.068, height: s * 0.05),
          math.pi + 0.25,
          math.pi - 0.5,
          false,
          eyeLine,
        );
      } else if (mood.state == NanduState.happy) {
        canvas.drawCircle(c, s * 0.026, pupil);
        canvas.drawCircle(
          c + Offset(-s * 0.008, -s * 0.009),
          s * 0.009,
          Paint()..color = Colors.white,
        );
      } else if (mood.state == NanduState.tired) {
        canvas.drawLine(
          c + Offset(-s * 0.036, -s * 0.024),
          c + Offset(s * 0.036, -s * 0.024),
          browPaint,
        );
        canvas.drawArc(
          Rect.fromCenter(center: c, width: s * 0.052, height: s * 0.044),
          0,
          math.pi,
          true,
          pupil,
        );
      } else {
        canvas.drawArc(
          Rect.fromCenter(center: c, width: s * 0.064, height: s * 0.044),
          0.2,
          math.pi - 0.4,
          false,
          eyeLine,
        );
      }
    }
  }

  void _drawMouth(Canvas canvas, double s) {
    final stroke = Paint()
      ..color = const Color(0xFF1F1638)
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    switch (mood.state) {
      case NanduState.happy:
        canvas.drawArc(
          Rect.fromCenter(
            center: Offset(0, -s * 0.055),
            width: s * 0.11,
            height: s * 0.085,
          ),
          0.15,
          math.pi - 0.30,
          false,
          stroke,
        );
      case NanduState.tired:
        canvas.drawLine(
          Offset(-s * 0.038, -s * 0.048),
          Offset(s * 0.038, -s * 0.048),
          stroke,
        );
      case NanduState.exhausted:
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(0, -s * 0.045),
            width: s * 0.055,
            height: s * 0.036,
          ),
          Paint()..color = const Color(0xFFE53935),
        );
      case NanduState.fainted:
        canvas.drawArc(
          Rect.fromCenter(
            center: Offset(0, -s * 0.035),
            width: s * 0.08,
            height: s * 0.05,
          ),
          math.pi + 0.25,
          math.pi - 0.50,
          false,
          stroke,
        );
    }
  }

  void _drawAccents(Canvas canvas, double s, double phase) {
    if (listening) {
      final wavePaint = Paint()
        ..color = const Color(0xFF4CAF50).withValues(alpha: 0.45)
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke;
      for (final dir in [-1.0, 1.0]) {
        for (int i = 1; i <= 2; i++) {
          final r = s * (0.28 + i * 0.065 + math.sin(phase).abs() * 0.02);
          canvas.drawArc(
            Rect.fromCircle(center: Offset(s * 0.50, s * 0.38), radius: r),
            dir == 1.0 ? -0.45 : math.pi - 0.45,
            0.9,
            false,
            wavePaint,
          );
        }
      }
    }

    if (mood.state == NanduState.happy) {
      final p = Paint()..color = const Color(0xFFFFC107);
      for (final o in [
        Offset(s * 0.14, s * 0.25),
        Offset(s * 0.85, s * 0.20),
        Offset(s * 0.87, s * 0.44),
      ]) {
        final r = s * (0.022 + math.sin(phase).abs() * 0.015);
        _drawFourPointStar(canvas, o, r, p);
      }
    } else if (mood.state == NanduState.tired ||
        mood.state == NanduState.exhausted) {
      final dropY = s * (0.26 + (t * 0.12));
      final p = Path()
        ..moveTo(s * 0.80, dropY)
        ..quadraticBezierTo(s * 0.84, dropY + s * 0.06, s * 0.80, dropY + s * 0.085)
        ..quadraticBezierTo(s * 0.76, dropY + s * 0.06, s * 0.80, dropY);
      canvas.drawPath(
        p,
        Paint()..color = const Color(0xFF4FC3F7).withValues(alpha: 1 - t * 0.5),
      );
    } else if (mood.state == NanduState.fainted) {
      final tp = TextPainter(
        text: TextSpan(
          text: 'Zzz',
          style: TextStyle(
            color: const Color(0xFF8E24AA).withValues(alpha: 0.85),
            fontWeight: FontWeight.w900,
            fontSize: s * 0.13,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(s * 0.64, s * (0.26 - math.sin(phase) * 0.04)));
    }
  }

  void _drawFourPointStar(Canvas canvas, Offset c, double r, Paint paint) {
    final path = Path()
      ..moveTo(c.dx, c.dy - r * 1.6)
      ..quadraticBezierTo(c.dx, c.dy, c.dx + r * 1.6, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy + r * 1.6)
      ..quadraticBezierTo(c.dx, c.dy, c.dx - r * 1.6, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy - r * 1.6)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _NanduPainter old) =>
      old.t != t ||
      old.mood.state != mood.state ||
      old.listening != listening;
}