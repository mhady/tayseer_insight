"""Builds assets/data/quran_voweled.json (voweled ayat + sura names).

Why: screen readers pronounce plain Arabic text by guessing the vowels, which
is often wrong. The voweled copy is used where text is shown and read aloud
(the tashabohat screen).

Source: a Uthmani-script Quran JSON (quran_ayat.json: [{id, name, verses:[{id,
text}]}]). Its Quranic annotation marks are normalised so Arabic TTS engines
and the app font handle them:
  ٱ -> ا      ۡ -> ْ      ٗ -> ً      ٞ -> ٌ      ٖ -> ٍ
  waqf signs and the small high / low recitation marks are removed.

Usage:  python tool/build_voweled_quran.py <quran_ayat.json> [sura_data.json]
"""
import json
import re
import sys

MAP = {
    '\u0671': '\u0627',  # alef wasla -> alef
    '\u06E1': '\u0652',  # small high dotless head of khah -> sukun
    '\u0657': '\u064B',  # inverted damma -> fathatan
    '\u065E': '\u064C',  # fatha with two dots -> dammatan
    '\u0656': '\u064D',  # subscript alef -> kasratan
    '\u2009': ' ',
}
DROP = re.compile('[\u06D6-\u06E0\u06E2-\u06ED]')

# Sura names with vowels (as pronounced after the word "سورة", no case endings).
NAMES = """الفَاتِحَة البَقَرَة آلُ_عِمْرَان النِّسَاء المَائِدَة الأَنْعَام الأَعْرَاف الأَنْفَال التَّوْبَة يُونُس
هُود يُوسُف الرَّعْد إِبْرَاهِيم الحِجْر النَّحْل الإِسْرَاء الكَهْف مَرْيَم طه
الأَنْبِيَاء الحَجّ المُؤْمِنُون النُّور الفُرْقَان الشُّعَرَاء النَّمْل القَصَص العَنْكَبُوت الرُّوم
لُقْمَان السَّجْدَة الأَحْزَاب سَبَأ فَاطِر يس الصَّافَّات ص الزُّمَر غَافِر
فُصِّلَتْ الشُّورَى الزُّخْرُف الدُّخَان الجَاثِيَة الأَحْقَاف مُحَمَّد الفَتْح الحُجُرَات ق
الذَّارِيَات الطُّور النَّجْم القَمَر الرَّحْمَن الوَاقِعَة الحَدِيد المُجَادِلَة الحَشْر المُمْتَحَنَة
الصَّفّ الجُمُعَة المُنَافِقُون التَّغَابُن الطَّلَاق التَّحْرِيم المُلْك القَلَم الحَاقَّة المَعَارِج
نُوح الجِنّ المُزَّمِّل المُدَّثِّر القِيَامَة الإِنْسَان المُرْسَلَات النَّبَأ النَّازِعَات عَبَسَ
التَّكْوِير الانْفِطَار المُطَفِّفِين الانْشِقَاق البُرُوج الطَّارِق الأَعْلَى الغَاشِيَة الفَجْر البَلَد
الشَّمْس اللَّيْل الضُّحَى الشَّرْح التِّين العَلَق القَدْر البَيِّنَة الزَّلْزَلَة العَادِيَات
القَارِعَة التَّكَاثُر العَصْر الهُمَزَة الفِيل قُرَيْش المَاعُون الكَوْثَر الكَافِرُون النَّصْر
المَسَد الإِخْلَاص الفَلَق النَّاس"""
NAMES = [n.replace('_', ' ') for n in NAMES.split()]  # '_' = a space inside a name


def clean(text):
    text = ''.join(MAP.get(c, c) for c in text)
    return re.sub(r'\s+', ' ', DROP.sub('', text)).strip()


def strip_marks(s):
    s = re.sub('[\u064B-\u065F\u0670]', '', s)
    return re.sub('[أإآٱ]', 'ا', s).replace('ى', 'ي').replace('ة', 'ه').replace(' ', '')


def main(src, sura_data=None):
    quran = json.load(open(src, encoding='utf-8-sig'))
    assert len(quran) == 114 and sum(len(s['verses']) for s in quran) == 6236
    names = NAMES
    assert len(names) == 114, len(names)
    if sura_data:
        for row in json.load(open(sura_data, encoding='utf-8')):
            plain = row['sura_name']
            got = names[row['sura_order'] - 1]
            assert strip_marks(plain) == strip_marks(got), (row['sura_order'], plain, got)
    out = {
        'suras': names,
        'ayat': {str(s['id']): [clean(v['text']) for v in s['verses']] for s in quran},
    }
    with open('assets/data/quran_voweled.json', 'w', encoding='utf-8') as f:
        json.dump(out, f, ensure_ascii=False, separators=(',', ':'))
    print('ok', len(names), sum(len(v) for v in out['ayat'].values()))


if __name__ == '__main__':
    main(*sys.argv[1:3])
