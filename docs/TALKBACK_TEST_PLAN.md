# Manual accessibility test plan (TalkBack)

The automated tests (`flutter test`) check structure: labels, tap-target size, contrast,
overflow at 1x/2x/3x text, state logic. They **cannot** judge how the app *sounds* or whether a
flow is understandable by ear. This plan covers that. Ideally at least one session is run
**with a blind or low-vision user**, not only by a sighted tester with the screen on.

## Setup

| Item | Value |
|---|---|
| Build | `build/app/outputs/flutter-apk/app-release.apk` |
| Phone language | Arabic (run once more with English to check the Arabic voice is still used) |
| Screen reader | TalkBack ON (Settings → Accessibility). Learn: swipe right/left = next/previous item, double-tap = activate, two-finger swipe = scroll |
| Devices | 1 low-end + 1 recent phone; at least one Android 11 or older and one Android 13+ |
| Mark each row | ✅ pass · ⚠️ works but confusing (say why) · ❌ broken (say what you heard) |

Tip: turn on *TalkBack → Settings → Developer → Display speech output* to see what was spoken.

## A. First launch and Home

| # | Do | Expected |
|---|---|---|
| A1 | Open the app | Loading says "جاري التحميل" (no silence); Home then shows "تيسير القراءات" |
| A2 | Swipe through Home | Reading order starts at the **right** (Arabic): first group, then the next. Each group is spoken as "من سورة الفاتحة إلى سورة الأنفال" |
| A3 | Reach the bottom bar | المفضلات · الإعدادات · الختمات · الخدمات, each spoken as a **button** |
| A4 | Turn airplane mode on, restart the app | App still opens (data is bundled); no crash |

## B. Choosing an ayah

| # | Do | Expected |
|---|---|---|
| B1 | Open a group, then a sura | Screen title announced; sura names are buttons |
| B2 | In the ayah dialog, leave it empty and press ذهاب | Error is **spoken** ("من فضلك أدخل رقم الآية"); dialog stays open |
| B3 | Type a number larger than the sura (e.g. 999 in Al-Fatiha) | Spoken: "رقم الآية يجب أن يكون بين 1 و 7" |
| B4 | Type digits with the Arabic keyboard (٣) | Accepted |
| B5 | Enter a valid ayah | Ayah screen opens; subtitle reads "سورة …، الآية N من M" |

## C. The ayah screen (most important)

| # | Do | Expected |
|---|---|---|
| C1 | Swipe from the top | تشغيل · إيقاف تام · (slider) · التالي · السابق · extras · text/i'rab/tafseer · favorites · share |
| C2 | Press تشغيل | Recitation starts; button now says "إيقاف مؤقت". Press again: pauses; label returns to "تشغيل" |
| C3 | Focus the slider | Spoken as "موضع التشغيل … الموضع X ثانية من Y ثانية" (a time, **not** "50%"). Swipe up/down changes it |
| C4 | Press التالي | New ayah announced (live region: "الآية N من M"); then, if it has extras, "متاح لهذه الآية: الشواهد، …" |
| C5 | On the **last** ayah press التالي; on the **first** press السابق | "هذه آخر آية في السورة" / "هذه أول آية في السورة" — no silence, no crash |
| C6 | Tap التالي 5 times quickly | Lands on the 5th next ayah, once; nothing garbled |
| C7 | Press استماع متواصل | "تم تفعيل الاستماع المتواصل"; plays; moves to the next ayah by itself **without** TalkBack talking over the recitation. At the end of the sura: "انتهت السورة" and the button resets |
| C8 | Press the button again (now "إيقاف الاستماع المتواصل") | "تم إيقاف الاستماع المتواصل" |
| C9 | Open نص الآية / الإعراب / التفسير / الشواهد | Dialog is named; text is readable by swipe; مشاركة · نسخ · خروج are buttons. نسخ → "تم النسخ" (no second dialog) |
| C10 | Press the extras (تقدمة, التيسير المعلم, كيفية الجمع) after moving to a different ayah | Plays the recording of the **current** ayah |
| C11 | إضافة إلى المفضلات → pick a slot that is already used | Asks "استبدال المفضلة؟"; إلغاء keeps the old one. Empty slot saves with "تمت الإضافة إلى المفضلات" |

## D. Audio outside the app (Phase 3)

Start an ayah (or a khatma) playing, then:

| # | Do | Expected |
|---|---|---|
| D1 | Press the phone's power button / lock the screen | Audio **keeps playing** |
| D2 | Pull down the notification shade / lock screen | A media notification: title "سورة …، الآية …", reader name; play/pause works; the app screen shows the same state when you return |
| D3 | Pause with a headset / Bluetooth button | Pauses; the app shows "تشغيل" when reopened |
| D4 | Receive (or simulate) a phone call | Audio pauses; resume is possible afterwards |
| D5 | Unplug wired headphones while playing | Audio pauses (does not blast from the speaker) |
| D6 | Switch to another app and back | Still playing; screen state correct |
| D7 | Leave the ayah screen (back) | Audio stops; notification disappears |
| D8 | Turn data off, press تشغيل on an online ayah | "تعذر تشغيل الصوت. تأكد من الاتصال بالإنترنت." is **spoken**, not silence |
| D9 | If you have downloaded audio in `Tayseer/Sound/<reader>/…` | Plays from the file; if the phone blocks that folder it silently uses the online copy; the reader picker marks it "محلي" only when it exists |

## E. Khadamat / Khatamat / Settings / Favorites

| # | Do | Expected |
|---|---|---|
| E1 | الخدمات with data off | "تعذر التحميل…" and a **إعادة المحاولة** button; works after reconnecting |
| E2 | Open a recording; press التالي past the last one | "هذا آخر تسجيل" |
| E3 | Back (button and system gesture) | One level at a time: player → recordings → list → previous screen; audio stops on leaving |
| E4 | الختمات with reader data | Reader and reviewer are read on the list and on the player |
| E5 | الإعدادات → change reader / tafseer | "تم اختيار القارئ …" / "تم اختيار التفسير …"; **restart the app**: the choice is still there |
| E6 | ضبط الشواهد: untick one, restart | Still unticked |
| E7 | المفضلات: tap an empty slot | "هذه المفضلة فارغة…" |
| E8 | "الرئيسية" from deep screens, then Back | Back does not walk through every screen you visited |

## F. Low vision and other input

| # | Do | Expected |
|---|---|---|
| F1 | Android Settings → Font size **largest** + Display size **largest**, TalkBack off | Nothing is cut off; buttons grow; every screen scrolls; the bottom bar stays usable |
| F2 | Bold text / high-contrast text on | Still readable |
| F3 | Rotate to landscape on Home and the ayah screen | Usable; no overlap |
| F4 | External keyboard: Tab / Shift-Tab / Enter / Space | Visible focus on every control; Enter activates; Esc closes dialogs |
| F5 | Switch Access (or Voice Access: "tap تشغيل") | Controls can be reached and activated |
| F6 | Look at every screen in sunlight/low brightness | Text readable against the background |

## Report template

```
Device / Android version:        TalkBack version:        Tester (sighted / blind / low vision):
Build:
Row   Result   What was spoken / seen        Expected
```

Anything marked ⚠️ or ❌ should say what the screen reader **said**, because "it was confusing"
cannot be fixed but "it read 'button button' twice" can.
