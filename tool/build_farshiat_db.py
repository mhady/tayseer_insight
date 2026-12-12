"""Builds assets/data/farshiat.db: the farshiat (الفرشيات) the app searches.

Source: quraat.info.farshiat.db (SQLite), the farshiat database of the
reference project (tyseer-quratt/assets/common/quraat.info.farshiat.db).

Only what the app reads is copied. The source also holds users (names, e-mails,
password hashes), quarters, ratings... none of which belongs in a phone app.

  farshiat(f_id, f_text, shatbia, dora)           active farshiat; the dalil
                                                  texts are cleaned (see clean_dalil)
  wagh(w_id, f_id, w_text, w_comment, has_sound)  the readings of a farsh
  positions(p_id, f_id, sura_name, aya, aya_text, parent_id)
                                                  where it occurs. sura_name '*'
                                                  is the rule for the whole
                                                  Quran; a position whose
                                                  parent_id is not 0 is an
                                                  exception to that rule
  positions_rwah(p_id, w_id, r_id)                which reader recites which
                                                  reading at a position
  readers(r_id, name, parent_id, ord)             narrators, in recitation order
  parents(parent_id, name)                        the imams

Decorative tatweel (ـ) inside words is removed. The letter codes in front of reader names ("ب -قالون") are removed, so a screen
reader says the names properly.

Usage:  python tool/build_farshiat_db.py <quraat.info.farshiat.db> [out.db]
"""
import os
import re
import sqlite3
import sys


def clean(value):
    if value is None:
        return ''
    if isinstance(value, bytes):
        value = value.decode('utf-8', 'replace')
    return re.sub(r'\s+', ' ', str(value)).strip()


def tidy(value):
    """Text shown to the user: no tatweel, no quote marks, a run of dots (which a
    screen reader would spell out) becomes a pause."""
    s = clean(value).replace('ـ', '').replace('"', '')
    s = re.sub(r'\s*\.{2,}\s*', ' ، ', s)
    return re.sub(r'\s+', ' ', s).strip(' ،')


def name_only(value):
    """'ب -قالون' -> 'قالون' (drops the letter code before the dash)."""
    value = clean(value)
    return clean(value.split('-', 1)[1]) if '-' in value else value


def clean_dalil(value):
    """The line of poetry that is the proof, readable aloud.

    '548 - وَرِضْوَانٌ ... كَسْـ .... ـرَهُ صَحَّ'
      -> 'البيت 548: وَرِضْوَانٌ ... كَسْرَهُ صَحَّ'
    A word broken over two lines ('كَسْـ .... ـرَهُ') is joined, the dotted gaps
    that stand for the other half-line become a pause (،), and the verse number
    in front is spelled out.
    """
    s = clean(value)
    if not s:
        return ''
    s = re.sub(r'\s*ـ\s*\.{2,}\s*ـ\s*', '', s)  # a word broken over two lines
    s = re.sub(r'ـ\s+|\s+ـ', '', s)  # tatweel next to a space joins the words
    s = s.replace('ـ', '')  # the rest is decoration
    s = re.sub(r'(^|\s)\.{2,}\s*', r'\1', s)  # leading dots (the missing first half)
    s = re.sub(r'\s*\.{2,}\s*', ' ، ', s)  # gap between half-lines
    s = re.sub(r'\s+', ' ', s).strip(' ،')
    # Verse numbers ("548 - ...") are spelled out: "البيت 548: ...".
    s = re.sub(r'(?<!\w)(\d{1,4})\s*[-–]\s*', lambda m: f'البيت {m.group(1)}: ', s)
    return s.strip()


def main(src_path, out_path):
    src = sqlite3.connect(src_path)
    if os.path.exists(out_path):
        os.remove(out_path)
    out = sqlite3.connect(out_path)
    out.executescript("""
        CREATE TABLE farshiat(f_id INTEGER PRIMARY KEY, f_text TEXT NOT NULL,
                              shatbia TEXT NOT NULL, dora TEXT NOT NULL);
        CREATE TABLE wagh(w_id INTEGER PRIMARY KEY, f_id INTEGER NOT NULL,
                          w_text TEXT NOT NULL, w_comment TEXT NOT NULL,
                          has_sound INTEGER NOT NULL);
        CREATE TABLE positions(p_id INTEGER PRIMARY KEY, f_id INTEGER NOT NULL,
                               sura_name TEXT NOT NULL, aya INTEGER NOT NULL,
                               aya_text TEXT NOT NULL, parent_id INTEGER NOT NULL);
        CREATE TABLE positions_rwah(p_id INTEGER NOT NULL, w_id INTEGER NOT NULL,
                                    r_id INTEGER NOT NULL);
        CREATE TABLE readers(r_id INTEGER PRIMARY KEY, name TEXT NOT NULL,
                             parent_id INTEGER NOT NULL, ord INTEGER NOT NULL);
        CREATE TABLE parents(parent_id INTEGER PRIMARY KEY, name TEXT NOT NULL);
        CREATE INDEX wagh_f ON wagh(f_id);
        CREATE INDEX positions_f ON positions(f_id);
        CREATE INDEX rwah_p ON positions_rwah(p_id);
    """)

    active = set()
    for f_id, text, sha, dora in src.execute(
            "select f_id, f_text, shatbia_daleel, dora_daleel from farshiat where status = 'active'"):
        active.add(int(f_id))
        out.execute('insert into farshiat values (?,?,?,?)',
                    (f_id, tidy(re.sub(r'\s+ـ+\s+', '، ', clean(text))), clean_dalil(sha), clean_dalil(dora)))

    waghs = set()
    for w_id, f_id, text, comment, sound in src.execute(
            'select w_id, f_id, w_text, w_comment, w_soundfilename from wagh'):
        if f_id in active:
            waghs.add(int(w_id))
            out.execute('insert into wagh values (?,?,?,?,?)',
                        (w_id, f_id, tidy(text), tidy(comment),
                         1 if clean(sound) == 'yes' else 0))

    positions = set()
    for p_id, f_id, sura, aya, aya_text, parent in src.execute(
            'select p_id, f_id, sura_name, aya_number, aya_text, exception_parent_id from positions'):
        if f_id in active:
            positions.add(int(p_id))
            out.execute('insert into positions values (?,?,?,?,?,?)',
                        (p_id, f_id, clean(sura), aya, tidy(aya_text), parent))

    for p_id, w_id, r_id in src.execute('select p_id, w_id, r_id from positions_rwah order by mr_id'):
        if p_id in positions and w_id in waghs:
            out.execute('insert into positions_rwah values (?,?,?)', (p_id, w_id, r_id))

    for r_id, name, parent, order in src.execute(
            'select r_id, r_name, parent_reader_id, t_order from readers_names'):
        out.execute('insert into readers values (?,?,?,?)', (r_id, name_only(name), parent, order))
    for parent_id, name in src.execute('select parent_id, parent_name from readers_parents_names'):
        out.execute('insert into parents values (?,?)', (parent_id, name_only(name)))

    out.commit()
    out.execute('vacuum')
    for table in ('farshiat', 'wagh', 'positions', 'positions_rwah', 'readers', 'parents'):
        print(table, out.execute(f'select count(*) from {table}').fetchone()[0])
    out.close()
    print(f'-> {out_path} ({os.path.getsize(out_path) // 1024} KB)')


if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else 'assets/data/farshiat.db')
