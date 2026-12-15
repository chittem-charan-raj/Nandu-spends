<div align="center">

<img src="assets/icon/nandu_icon_1024.png" alt="Nandu Spends app icon" width="140"/>

# Nandu Spends

**A voice-first, offline smart spending tracker for Android.**
Just say *"Spent 2k on shoes and 300 on lunch yesterday via GPay"* and it is logged, categorised and explained back to you.

![Flutter](https://img.shields.io/badge/Flutter-3.27%2B-02569B?logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-3.x-0175C2?logo=dart&logoColor=white)
![Platform](https://img.shields.io/badge/Platform-Android%208.0%2B-3DDC84?logo=android&logoColor=white)
![Database](https://img.shields.io/badge/Storage-SQLite%20(on--device)-003B57?logo=sqlite&logoColor=white)
![Offline](https://img.shields.io/badge/Works-Offline-6C4DFF)

</div>

---

## Table of contents
- [About](#about)
- [Screenshots](#screenshots)
- [Features](#features)
- [Voice command cheat sheet](#voice-command-cheat-sheet)
- [How the NLP works](#how-the-nlp-works)
- [Architecture](#architecture)
- [Tech stack](#tech-stack)
- [Getting started](#getting-started)
- [Build the APK](#build-the-apk)
- [Project structure](#project-structure)
- [Evaluation results](#evaluation-results)
- [Limitations](#limitations)
- [Roadmap](#roadmap)
- [Team](#team)
- [License](#license)

---

## About

Most expense trackers make you type amounts into forms. **Nandu Spends** lets you *talk* instead.

It converts speech to text on the phone, understands Indian-English money phrases (`2k`, `1.5 lakh`, `two hundred and fifty`, `₹1,20,000`), extracts the **amount, category, payee, payment method and date**, saves everything to a local SQLite database, and answers questions such as *"How much did I spend on food this month?"* or *"When will I run out of my budget?"*.

Everything runs **on the device**. No account, no server and no cloud, so your financial data never leaves your phone.

The app also has **Nandu**, an animated companion who reacts to your budget: happy when you are saving, tired and exhausted as you spend, and she faints when you go over budget.

> Built as an NLP course project at **Amrita School of Computing, Bengaluru** (Course 23CSE471, Natural Language Processing).

---

## Screenshots

### Nandu reacts to your budget
<table>
  <tr>
    <td align="center"><img src="docs/screenshots/15_nandu_happy.png" width="230"/><br/><b>Happy</b><br/>under 50% used</td>
    <td align="center"><img src="docs/screenshots/04_nandu_tired.png" width="230"/><br/><b>Tired</b><br/>50 to 85% used</td>
    <td align="center"><img src="docs/screenshots/08_nandu_exhausted.png" width="230"/><br/><b>Exhausted</b><br/>85 to 100% used</td>
  </tr>
</table>

### Speak, understand, confirm
<table>
  <tr>
    <td align="center"><img src="docs/screenshots/01_listening_home.png" width="230"/><br/><b>Listening</b><br/>sound waves around Nandu</td>
    <td align="center"><img src="docs/screenshots/11_ner_chips_apollo.png" width="230"/><br/><b>Entities extracted</b><br/>MONEY, CATEGORY, PAYEE, DATE</td>
    <td align="center"><img src="docs/screenshots/03_logged_overlay.png" width="230"/><br/><b>Logged</b><br/>spoken and visual confirmation</td>
  </tr>
</table>

### Guards, guide and insights
<table>
  <tr>
    <td align="center"><img src="docs/screenshots/09_overspending_guard.png" width="230"/><br/><b>Overspending guard</b><br/>warns above 85% of budget</td>
    <td align="center"><img src="docs/screenshots/07_voice_guide_full.png" width="230"/><br/><b>Voice and analytics guide</b><br/>tap Try on any example</td>
    <td align="center"><img src="docs/screenshots/05_insights.png" width="230"/><br/><b>Insights</b><br/>category pie, payment methods, payees</td>
  </tr>
</table>

<details>
<summary>More screenshots</summary>
<br/>
<table>
  <tr>
    <td align="center"><img src="docs/screenshots/02_expense_added.png" width="200"/><br/>Expense added</td>
    <td align="center"><img src="docs/screenshots/10_voice_recording.png" width="200"/><br/>Voice recording</td>
    <td align="center"><img src="docs/screenshots/12_ner_chips_swiggy.png" width="200"/><br/>Payee detected</td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/13_voice_filter.png" width="200"/><br/>Voice filter command</td>
    <td align="center"><img src="docs/screenshots/14_budget_updated.png" width="200"/><br/>Budget updated by voice</td>
    <td align="center"><img src="docs/screenshots/06_voice_guide.png" width="200"/><br/>Guide (top of list)</td>
  </tr>
</table>
</details>

---

## Features

### Voice-first logging
- Tap the mic and speak. Live transcript is shown while you talk.
- **Multi-expense sentences:** *"Spent 200 on lunch and 300 on cab via UPI yesterday"* creates two entries, both with the shared date and payment mode.
- Understands **Indian number formats**: `2k`, `1.5k`, `3 thousand`, `1 lakh`, `₹2,000`, `two hundred and fifty`.
- Ignores **quantities and dates that look like money**: *"2 kg rice"*, *"3 days ago"*.
- **Spoken confirmation** (text-to-speech) after every action.

### Smart NLU (no cloud, no ML training)
- 7 intents: add expense, contextual correction, analytics query, set budget, add reminder, delete last, clear history.
- 5-slot entity extraction: **MONEY, CATEGORY, PAYEE, PAYMENT_METHOD, DATE**, shown as colour-coded chips so you can verify what the app understood.
- **90-second dialogue memory.** Fix mistakes naturally: *"Actually make it 350"*, *"Paid via cash instead"*, *"Change category to Groceries"*.

### Conversational analytics
Ask in plain English and get a spoken and on-screen answer:
- Totals, counts, category and payment-method breakdowns for any period.
- Period comparisons: *this week vs last week*, *compare it with last month*.
- Rankings and anomalies: top category, second-highest, peak day, unusual expenses.
- **Forecasting:** end-of-month projection and *"when will I run out of budget?"* runway.
- **What-if:** *"What if I reduce food expenses by 20 percent?"*, *"Can I afford 1000 rupees today?"*.
- Voice filters that jump to the History tab: *"Show expenses above 500"*.

### Budget protection
- Monthly budget with progress bar and a **safe-to-spend-per-day** hint.
- **Overspending guard:** a warning dialog when an entry would use more than 85% of the budget, or exceed it.
- **Duplicate-entry guard** when you log the same amount and category twice within 90 seconds.

### Full tracker
- Home, History and Insights tabs.
- Search and category filters, swipe to delete with **Undo**, long-press to edit.
- Pie chart by category, 7-day bar chart, daily average, biggest expense.
- Bill and medicine reminders with a one-tap **Mark Paid**.
- Export history as **CSV** to the clipboard, and a shareable **Family Expense Summary** for WhatsApp.
- Light and dark mode, haptic feedback and a celebration overlay.

### Nandu, the budget companion

| Budget used | Mood | What you see |
|---|---|---|
| 0 to 50% | Happy | Hopping, waving, sparkles |
| 50 to 85% | Tired | Slow sway, sweat drop |
| 85 to 100% | Exhausted | Panting, heavy breathing |
| Over 100% | Fainted | Tilted, X-eyes, floating "Zzz" |

Sound waves pulse around her head while the app is listening.

---

## Voice command cheat sheet

| You say | What happens |
|---|---|
| `Spent 250 on lunch` | ₹250 saved under Food & Dining |
| `Paid 450 at Apollo Pharmacy via UPI yesterday` | Amount, payee, payment mode and date extracted |
| `Spent 2k on shoes and 300 on lunch` | Two expenses logged at once |
| `Spent two hundred and fifty on 2 kg groceries 3 days ago` | ₹250, Groceries, dated 3 days ago |
| `Actually make it 350` | Updates the last entry (within 90 s) |
| `Paid via cash instead` | Changes the payment mode of the last entry |
| `Set budget to 15000` | Monthly budget updated |
| `Remind me to pay water bill of 600` | Reminder card created |
| `Delete last entry` | Removes the latest transaction |
| `How much did I spend on food this month?` | Category total for the month |
| `Compare my spending this month with last month` | Month-over-month comparison |
| `Predict my spending for this month` | Projected month-end total |
| `When will I run out of my budget?` | Runway in days |
| `What if I reduce my food expenses by 20 percent?` | Savings simulation |
| `Can I afford to spend 1000 rupees today?` | Budget check |
| `Show my expenses above 500 rupees` | Filters the History tab |
| `Give me my financial health report` | Spoken health summary |

Tap the **?** icon in the app for the full list with a *Try* button on each example.

---

## How the NLP works

Nandu Spends deliberately uses a **hybrid symbolic-lexical pipeline instead of a neural model**:
currency values must be exact (`2k` is always `2000.0`), it has to run on a phone with no network, and every extracted tag should be explainable to the user.

```mermaid
flowchart LR
    A[Speech to text] --> B[Text normaliser]
    B --> C[Intent classifier]
    C -->|add expense| D[Clause segmenter + 5-slot NER]
    C -->|question| E[Analytics resolver]
    C -->|correction| F[Dialogue memory patch]
    D --> G[Guards: duplicate and budget]
    G --> H[(SQLite)]
    E --> H
    F --> H
    H --> I[Spoken reply + UI chips]
```

Key techniques:

| Technique | Purpose |
|---|---|
| Digit-comma stripping, currency removal | `₹1,20,000` becomes `120000` |
| Negative-lookahead unit guard | Rejects `2 kg`, `3 days`, `20 percent` as money |
| Finite-state number-word parser | `two hundred and fifty` becomes `250`, `one lakh twenty five thousand` becomes `125000` |
| Conjunction-safe clause splitter | Splits `200 on lunch, 300 on cab` but never `two hundred and fifty` |
| Attribute inheritance | A trailing `yesterday` or `via GPay` applies to every item in the sentence |
| Gazetteers | 76 category keywords, 18 merchants, 11 payment aliases |
| Dialogue state tracker | 90-second window for corrections and follow-ups |
| Parameterised SQL resolvers | Exact analytics answers with no learned model involved |

---

## Architecture

Three decoupled layers, all inside `lib/main.dart`:

```
+--------------------------------------------------------------+
|  Presentation and voice I/O                                  |
|  HomeScreen, NanduHero  |  speech_to_text, flutter_tts,      |
|  fl_chart               |  CustomPainter animation           |
+------------------------------+-------------------------------+
|  NLP and conversational analytics engine (LocalFinanceEngine)|
|  intent routing | multi-clause NER | 90 s memory | forecast  |
+------------------------------+-------------------------------+
|  Persistence (sqflite)                                       |
|  transactions | settings | reminders                         |
+--------------------------------------------------------------+
```

---

## Tech stack

| Area | Technology |
|---|---|
| Framework | Flutter (Dart 3) |
| Speech to text | [`speech_to_text`](https://pub.dev/packages/speech_to_text), Android recogniser (`en-IN`) |
| Text to speech | [`flutter_tts`](https://pub.dev/packages/flutter_tts) |
| Local database | [`sqflite`](https://pub.dev/packages/sqflite) and [`path`](https://pub.dev/packages/path) |
| Charts | [`fl_chart`](https://pub.dev/packages/fl_chart) |
| NLP | Custom rule-based engine (`LocalFinanceEngine`) |

---

## Getting started

### Prerequisites
- [Flutter SDK](https://docs.flutter.dev/get-started/install) **3.27 or later**
- Android Studio or VS Code, with the Android SDK
- An Android phone (Android 8.0 / API 26 or higher) with a microphone and Google speech services

### Run it

```bash
# 1. clone
git clone https://github.com/chittem-charan-raj/Nandu-spends.git
cd nandu-spends

# 2. install packages
flutter pub get

# 3. run on a connected phone or emulator
flutter run
```

### Android permissions
Make sure `android/app/src/main/AndroidManifest.xml` contains:

```xml
<uses-permission android:name="android.permission.RECORD_AUDIO"/>
<uses-permission android:name="android.permission.INTERNET"/>

<queries>
  <intent><action android:name="android.speech.RecognitionService"/></intent>
</queries>
```

Set the app name shown on the phone: `android:label="Nandu Spends"` on the `<application>` tag.

### App icon (optional)
Icon files are in `assets/icon/`. Add to `pubspec.yaml`:

```yaml
dev_dependencies:
  flutter_launcher_icons: ^0.14.1

flutter_launcher_icons:
  android: true
  ios: false
  image_path: "assets/icon/nandu_icon_1024.png"
  adaptive_icon_background: "assets/icon/nandu_icon_background.png"
  adaptive_icon_foreground: "assets/icon/nandu_icon_foreground.png"
```

```bash
dart run flutter_launcher_icons
```

---

## Build the APK

```bash
flutter clean
flutter pub get
flutter build apk --release
```

The installable file is created at:

```
build/app/outputs/flutter-apk/app-release.apk
```

Copy it to a phone and install it (allow *Install unknown apps* if asked).

---

## Project structure

```
nandu-spends/
├── lib/
│   └── main.dart              # app, NLP engine, database, UI, Nandu animation
├── assets/
│   └── icon/                  # launcher icon (full, foreground, background)
├── docs/
│   └── screenshots/           # images used in this README
├── android/                   # Android project and manifest
├── pubspec.yaml
└── README.md
```

`main.dart` is organised into numbered sections: 1. imports and entry, 2. theme and helpers, 3. `LocalFinanceEngine` (SQLite, NER, analytics), 4. reusable widgets, 5. `HomeScreen`, 6. Nandu companion, 7. celebration painter.

### Database schema

```sql
CREATE TABLE transactions (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  amount REAL NOT NULL, category TEXT NOT NULL, date TEXT NOT NULL,
  raw_text TEXT, merchant TEXT, payment_method TEXT
);
CREATE TABLE settings  (key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE reminders (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL, amount REAL NOT NULL,
  category TEXT NOT NULL, due_label TEXT NOT NULL
);
```

---

## Evaluation results

Evaluated on a hand-annotated benchmark of **150 Indian-English financial utterances** across six categories (expense logging, corrections and budget control, voice filtering, totals and payment analytics, comparisons and rankings, forecasting and what-if).

| System | Intent accuracy | Money F1 | Exact frame match | Multi-turn repair | Latency |
|---|:--:|:--:|:--:|:--:|:--:|
| Baseline 1: naive regex logger | 74.0% | 71.2% | 52.0% | No | 0.9 ms |
| Baseline 2: single-turn NER | 88.7% | 93.8% | 78.5% | No | 1.6 ms |
| **Nandu Spends NLU** | **96.7%** | **97.6%** | **91.3%** | **Yes (90 s)** | **2.4 ms** |

- Macro-averaged F1 over the five entity slots: **95.8%**.
- Latency is measured on a mid-range Android phone, excluding speech recognition and speech synthesis.
- The benchmark is small, so confidence intervals are wide. See the project report for details.

---

## Limitations

- **English and Indian English only**, in Latin script. Hindi, Kannada and Tamil words are not understood.
- **Gazetteer-based:** a merchant with no cue word (e.g. *"Paid 120 Balaji Stores"*) is missed, and unseen category words fall into *Others*.
- **Speech recognition noise** can change what is heard (e.g. "two hundred" heard as "to hundred").
- Forecasts are **linear** (average daily spend) and ignore weekday seasonality.
- Android only. iOS has not been tested.

---

## Roadmap

- [ ] Due-date notifications for bills and medicines
- [ ] Compact quantised neural tagger for unseen merchants
- [ ] Hinglish, Kanglish and Tanglish support
- [ ] Learn user-specific merchant-to-category mappings
- [ ] Weekday-aware forecasting
- [ ] Encrypted backup and restore

---

## Team

**Team NanduSpends**, B.Tech Computer Science and Engineering, Amrita School of Computing, Bengaluru

| Name | Register number | Role |
|---|---|---|
| Chittem Charan Raj | BL.SC.U4CSE24211 | NER engine, multi-clause splitter, analytics and forecasting, app architecture |
| Nikhilesh | BL.SC.U4CSE24228 | Intent routing, 90-second contextual memory, benchmark dataset |
| Arun Kumar | BL.SC.U4CSE24238 | UI/UX, Nandu animation, charts, end-to-end testing |

**Faculty coordinator:** Dr. Nandu C.

---

## License

Add a licence before publishing, for example MIT:

```
MIT License. See LICENSE for details.
```

> Created with GitHub's *Add file → Create new file → LICENSE* and the license template picker.

---

<div align="center">
Made with ❤️ by Team NanduSpends · Amrita Vishwa Vidyapeetham, Bengaluru
</div>
