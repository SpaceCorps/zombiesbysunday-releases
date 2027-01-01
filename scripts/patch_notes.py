"""Patch notes of Zombies by Sunday: one line for each change goes in, the texts of a release come out.

  make --news FOLDER --version VERSION --date YYYY-MM-DD --out patch-notes    writes patch-notes/VERSION/
  check FOLDER    says by file and line what is wrong with a news folder or with a written patch-notes/VERSION
  latest          prints the newest version in patch-notes/

A news folder holds NAME.txt files, one for each piece of work, with lines like
  KIND | AREA | English sentence. | Swedish sentence.
and about.txt with the lines "title | English | Swedish" and "intro | English | Swedish".
Beside the news folder stands forbidden_words.txt, the words that no note may contain, one on each line: small letters
find any spelling, a capital letter only the word as written, * the rest of a word. It is private and stays there.
Empty lines and lines that begin with # are skipped. The same lines give the same bytes on every system.
"""
import argparse
import datetime
import json
import re
import sys
from pathlib import Path

GAME = 'Zombies by Sunday'
RELEASE_PAGE = 'https://github.com/SpaceCorps/zombiesbysunday-releases/releases/tag/v'
VERSION = re.compile(r'(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)', re.ASCII)
LANGUAGES = {'en': 'English', 'sv': 'Swedish'}


def both(en, sv):
    return {'en': en, 'sv': sv}


# Kinds and areas in the order of the notes, with their headings.
KINDS = {
    'big': both('Highlights', 'Det viktigaste'),
    'new': both('New', 'Nytt'),
    'better': both('Better', 'Bättre'),
    'fixed': both('Fixed', 'Fixat'),
    'known': both('Known problems', 'Kända problem'),
}
AREAS = {
    'guns': both('Guns', 'Skjutvapen'),
    'fighting': both('Fighting', 'Strid'),
    'zombies': both('Zombies', 'Zombier'),
    'people': both('People', 'Människor'),
    'companions': both('Companions', 'Följeslagare'),
    'healing': both('Healing', 'Sjukvård'),
    'food': both('Food', 'Mat'),
    'bag': both('Bag', 'Väskan'),
    'houses': both('Houses', 'Hus'),
    'building': both('Building', 'Bygga'),
    'cars': both('Cars', 'Bilar'),
    'phone': both('Phone', 'Telefonen'),
    'world': both('World', 'Världen'),
    'sound': both('Sound', 'Ljud'),
    'looks': both('Looks', 'Utseende'),
    'speed': both('Speed', 'Prestanda'),
    'worlds': both('Own worlds and saving', 'Egna världar och sparning'),
    'online': both('Online', 'Online'),
    'keys': both('Keys', 'Tangenter'),
    'start': both('Start', 'Start'),
}
MONTHS = both('January February March April May June July August September October November December'.split(),
              'januari februari mars april maj juni juli augusti september oktober november december'.split())

SENTENCE, TITLE, INTRO, BIG_LINES = 180, 60, 360, 6
# What Steam takes, seen on 1 January 2027. Lengths: the fields of its event editor, title 80 and summary 180 (both
# plain text), description 32,000 characters. The editor's code is public: eventeditor.js and main_english.json in
# github.com/SteamDatabase/SteamTracking, steamcommunity.com/public/javascript/applications/community.
# Tags: h2, h3, list and * stand in the help of that editor, steamcommunity.com/comment/PartnerEvents/formattinghelp, and
# partner.steamgames.com/doc/marketing/event_tools recommends headers and lists. No other tag is used here.
# The editor opens with "Use visual editor" ticked, and there a pasted tag stays text that players see.
STEAM_TITLE, STEAM_SUMMARY, STEAM_TEXT = 80, 180, 32000
STEAM_TEXT_HEADING = '=== Text (first take the tick out of "Use visual editor", or players see the tags) ==='
# One message on Discord: docs.discord.com/developers/resources/message, "content".
DISCORD_TEXT = 2000
MARKDOWN = {'kind': '## {}\n', 'area': '### {}\n', 'open': None, 'line': '- {}', 'close': ''}
STEAM = {'kind': '[h2]{}[/h2]', 'area': '[h3]{}[/h3]', 'open': '[list]', 'line': '[*]{}', 'close': '[/list]\n'}

END = re.compile(r'[.!?…]["”’\')]*$')
SITE = 'com|net|org|io|gg|dev|app|se|nu|tv|eu|me|info'
LINK = re.compile(rf'https?://\S+|www\.\S+|(?<![\w@.-])(?:[\w-]+\.)+(?:{SITE})\b(?:/\S*)?', re.I)
OUR_LINK = re.compile(r'(?:https://)?(?:(?i:zombiesbysunday\.com)(?:/[\w./-]*)?|discord\.gg/KA3QFE3RSq)')
NAME = r'\w[\w.-]*\w'
SHAPES = {  # what belongs to the inside, what one of the pages would read as markup, and how no sentence begins
    'markup sign': re.compile(r'[\[\]<>*_`~\\|#]+|&\w+;|(?<!\w):[\w+-]+:(?!\w)'),  # &amp; and :car: too
    'list mark or small letter in front': re.compile(
        r'^(?:\d+[.)](?=\s)|[^\w\s"“”‘’\'(]+|["“”‘’\'(]*[a-zåäö]\w*)'),
    '@name': re.compile(r'\w*@\w+'),
    'path or branch': re.compile(
        rf'(?:\b[A-Za-z]:/|(?<!\w)\.{{0,2}}/(?=\w))(?:[\w./-]*\w)?'  # not km/h, 24/7, 10/10 or W/A/S/D
        rf'|(?<![\w/.-])(?!\d+/\d+(?!\w)){NAME}/(?:[\w.-]+/)*{NAME}'),
    'file, site or missing space': re.compile(  # not t.ex., m.fl., 1.2.3 or 12.30
        r'(?<![\w.-])[\w-]{2,}(?:\.[\w-]+)*\.[^\W\d_]{2}[\w-]*'),
    'number of a commit or a build': re.compile(r'\b(?:\d{6,}|(?=[a-f]*\d)(?=\d*[a-f])[0-9a-f]{7,40})\b'),
    'word from the inside': re.compile(r'\b(?:commits?|proto[ck]ol\w*|pull requests?|repository|refactor\w*)\b', re.I),
}


def forbidden_words(path):
    """The lines of such a list as patterns."""
    for line in path.read_text(encoding='utf-8-sig').splitlines():
        if line.strip() and not line.lstrip().startswith('#'):
            word = r'\s+'.join(map(re.escape, line.split())).replace(r'\*', r'[\w-]*')
            yield re.compile(rf'(?<!\w){word}(?!\w)', re.I if line == line.lower() else 0)


def length(text):
    """As Steam's editor counts: in UTF-16, where an emoji is two."""
    return len(text.encode('utf-16-le')) // 2


def wrong(text, most, end, words=()):
    """What is wrong with one text, as a list of reasons."""
    if not text:
        return ['missing']
    found = []
    if length(text) > most:
        found.append(f'{length(text)} characters, at most {most}')
    if end and not END.search(text):
        found.append('no end mark')
    if not text.isprintable():
        found.append('an invisible character')
    rest = text
    for link in LINK.findall(text):
        link = link.rstrip('.,;:!?…)"”’\'')
        rest = rest.replace(link, ' ')
        if not OUR_LINK.fullmatch(link):
            found.append(f'link "{link}"')
    found += [f'{name} "{hit.group()}"' for name, shape in SHAPES.items() for hit in shape.finditer(rest)]
    return found + [f'forbidden word "{hit.group()}"' for word in words for hit in word.finditer(text)]


def read_news(folder):
    """The lines of a news folder, its title and intro, and what cannot be read."""
    lines, about, faults = [], {}, []
    for path in sorted(folder.iterdir(), key=lambda path: path.name):
        if path.name.startswith('.'):
            continue
        if path.suffix != '.txt' or not path.is_file():
            faults.append((path.name, 0, 'only NAME.txt files belong here'))
            continue
        try:
            rows = path.read_bytes().decode('utf-8').replace('\ufeff', '').splitlines()
        except UnicodeDecodeError:
            faults.append((path.name, 0, 'not UTF-8'))
            continue
        fields = 3 if path.name == 'about.txt' else 4
        for number, row in enumerate(rows, 1):
            if not row.strip() or row.lstrip().startswith('#'):
                continue
            parts = [' '.join(part.split()) for part in row.split('|')]
            if len(parts) > fields:
                faults.append((path.name, number, f'{len(parts)} parts instead of {fields}: no | inside a sentence'))
                continue
            *names, en, sv = parts + [''] * (fields - len(parts))
            names = [name.lower() for name in names]
            entry = {'place': (path.name, number), **both(en, sv)}
            if fields == 4:
                lines.append({'kind': names[0], 'area': names[1], **entry})
            elif names[0] in ('title', 'intro') and names[0] not in about:
                about[names[0]] = entry
            else:
                faults.append((path.name, number, f'"{names[0]}": one title and one intro belong here'))
    return lines, about, faults


def read_written(folder):
    """The same lines out of the notes.json that make wrote, with its version and date."""
    text = (folder / 'notes.json').read_bytes().decode('utf-8')
    rows, notes = text.split('\n'), json.loads(text)

    def entry(texts):
        quoted = json.dumps(texts['en'], ensure_ascii=False)
        number = next((number for number, row in enumerate(rows, 1) if quoted in row), 0)
        return {'place': ('notes.json', number), **both(str(texts['en']), str(texts['sv']))}
    lines = [{'kind': str(kind['kind']), 'area': str(area['area']), **entry(line)}
             for kind in notes['sections'] for area in kind['areas'] for line in area['lines']]
    datetime.date.fromisoformat(notes['date'])
    return lines, {name: entry(notes[name]) for name in ('title', 'intro')}, notes['version'], notes['date']


def faults_in(lines, about, forbidden=()):
    """Everything that keeps these lines from being published, as (file, line, reason)."""
    faults = [('about.txt', 0, f'no {name}') for name in ('title', 'intro') if name not in about]
    big = sum(line['kind'] == 'big' for line in lines)
    if not 1 <= big <= BIG_LINES:
        faults.append(('', 0, f'{big or "no"} big lines, 1 to {BIG_LINES} are needed'))
    for line in lines:
        for name, known in (('kind', KINDS), ('area', AREAS)):
            if line[name] not in known:
                faults.append((*line['place'], f'unknown {name} "{line[name]}", one of: {", ".join(known)}'))
    rules = {'title': (TITLE, False), 'intro': (INTRO, True)}
    texts = [(entry, *rules[name]) for name, entry in about.items()] + [(line, SENTENCE, True) for line in lines]
    seen = {}
    for entry, most, end in texts:
        for language, name in LANGUAGES.items():
            text = entry[language]
            reasons = wrong(text, most, end, forbidden)
            words = language, ' '.join(re.findall(r'\w+', text)).casefold()
            if words in seen:
                reasons.append(f'the same sentence as in {seen[words][0]}:{seen[words][1]}')
            elif text:
                seen[words] = entry['place']
            if end and text and language != 'en' and text == entry['en']:
                reasons.append('still the English sentence')
            if entry is about.get('intro') and text and not summary(text):
                reasons.append(f'the first sentence is the summary on Steam, at most {STEAM_SUMMARY} characters')
            faults += [(*entry['place'], f'{name}: {reason}') for reason in reasons]
    return faults


def summary(intro):
    """As many whole sentences of the intro as the summary on Steam takes."""
    taken = ''
    for sentence in re.split(r'(?<=[.!?…])\s+', intro):
        longer = f'{taken} {sentence}'.strip()
        if length(longer) > STEAM_SUMMARY:
            break
        taken = longer
    return taken


def sections(lines):
    """[(kind, [(area, its lines)])] in the order of the notes, without what is empty."""
    for kind in KINDS:
        areas = [(area, [line for line in lines if (line['kind'], line['area']) == (kind, area)]) for area in AREAS]
        areas = [(area, found) for area, found in areas if found]
        if areas:
            yield kind, areas


def body(lines, language, marks):
    """All sections in one language. The big lines are few: they stand together, without their areas."""
    rows = []
    for kind, areas in sections(lines):
        rows.append(marks['kind'].format(KINDS[kind][language]))
        if kind == 'big':
            areas = [(None, [line for _, found in areas for line in found])]
        for area, found in areas:
            if area:
                rows.append(marks['area'].format(AREAS[area][language]))
            rows += [marks['open'], *(marks['line'].format(line[language]) for line in found), marks['close']]
    return '\n'.join(row for row in rows if row is not None).rstrip('\n') + '\n'


def render(lines, about, version, date):
    """The files of patch-notes/VERSION as {name: bytes}, and what is too long for its page."""
    day, title, intro = datetime.date.fromisoformat(date), about['title'], about['intro']
    files, faults = {}, []

    def hold(name, part, text, most):
        if length(text) > most:
            faults.append((name, 0, f'the {part} would have {length(text)} characters, at most {most}'))
        return text
    for language, notes, steam in (('en', 'notes.md', 'steam-en.txt'), ('sv', 'notes.sv.md', 'steam-sv.txt')):
        files[notes] = '\n'.join((
            f'# {title[language]}', '',
            f'{GAME} {version}, {day.day} {MONTHS[language][day.month - 1]} {day.year}', '',
            intro[language], '',
            body(lines, language, MARKDOWN)))
        files[steam] = '\n'.join((
            '=== Title ===', hold(steam, 'title', f'{version}: {title[language]}', STEAM_TITLE), '',
            '=== Summary ===', hold(steam, 'summary', summary(intro[language]), STEAM_SUMMARY), '',
            STEAM_TEXT_HEADING, hold(steam, 'text', f'{intro[language]}\n\n{body(lines, language, STEAM)}', STEAM_TEXT)))
    files['discord.txt'] = hold('discord.txt', 'message', '\n'.join((
        f'**{GAME} {version}: {title["en"]}**', intro['en'], '',
        *(f'- {line["en"]}' for _, found in dict(sections(lines))['big'] for line in found), '',
        f'Everything that changed: <{RELEASE_PAGE}{version}>', '')), DISCORD_TEXT)
    files['notes.json'] = json.dumps({
        'version': version,
        'date': date,
        'title': both(title['en'], title['sv']),
        'intro': both(intro['en'], intro['sv']),
        'sections': [{'kind': kind, 'heading': KINDS[kind], 'areas': [
            {'area': area, 'heading': AREAS[area], 'lines': [both(line['en'], line['sv']) for line in found]}
            for area, found in areas]} for kind, areas in sections(lines)],
    }, ensure_ascii=False, indent=2) + '\n'
    return {name: text.encode('utf-8') for name, text in files.items()}, faults


def check_news(folder, version='100.100.100', date='2000-01-01'):
    """What is wrong with a news folder, and the files that make writes from it if nothing is."""
    lines, about, faults = read_news(folder)
    try:
        words = tuple(forbidden_words(folder.resolve().with_name('forbidden_words.txt')))
    except (OSError, UnicodeDecodeError):
        words = ()
    if not words:
        faults.append(('../forbidden_words.txt', 0,
                       'missing, empty or not UTF-8: without it nobody knows which words to keep out'))
    faults += faults_in(lines, about, words)
    if faults:
        return sorted(faults, key=lambda fault: fault[:2]), {}
    files, faults = render(lines, about, version, date)
    return faults, files


def check_written(folder):
    """What is wrong with patch-notes/VERSION: the same rules but for the private words, and every file as make
    writes it."""
    try:
        lines, about, version, date = read_written(folder)
    except (ValueError, TypeError, KeyError):
        return [('notes.json', 0, 'not as make writes it')]
    if version != folder.name:
        return [('notes.json', 0, f'version "{version}" does not fit the folder')]
    faults = faults_in(lines, about)
    if faults:
        return sorted(faults, key=lambda fault: fault[:2])
    files, faults = render(lines, about, version, date)
    for name in sorted(files.keys() | {path.name for path in folder.iterdir()}):
        if name not in files:
            faults.append((name, 0, 'does not belong here'))
        elif not (folder / name).is_file() or (folder / name).read_bytes() != files[name]:
            faults.append((name, 0, 'not what make writes: change the lines and make the notes again'))
    return faults


def check(folder):
    """What is wrong with either of the two, as (file, line, reason)."""
    folder = Path(folder).resolve()
    if not folder.is_dir():
        return [('', 0, 'no such folder')]
    return check_written(folder) if (folder / 'notes.json').is_file() else check_news(folder)[0]


def make(news, version, date, out):
    """Writes the folder out/version, or writes nothing and says why."""
    news = Path(news).resolve()
    if not news.is_dir():
        return [('', 0, 'no such folder')]
    if VERSION.fullmatch(news.name) and news.name != version:
        return [('', 0, f'these lines belong to {news.name}, not to {version}')]
    faults, files = check_news(news, version, date)
    if not faults:
        folder = Path(out) / version
        folder.mkdir(parents=True, exist_ok=True)
        for name, data in files.items():
            (folder / name).write_bytes(data)
    return faults


def latest(out):
    """The newest version in a patch-notes folder: 0.10.0 is newer than 0.9.0."""
    versions = [path.name for path in Path(out).glob('*') if path.is_dir() and VERSION.fullmatch(path.name)]
    return max(versions, key=lambda version: [int(part) for part in version.split('.')], default=None)


def main():
    for stream in (sys.stdout, sys.stderr):
        stream.reconfigure(encoding='utf-8', newline='\n')
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest='command', required=True)
    making, checking, asking = (commands.add_parser(name) for name in ('make', 'check', 'latest'))
    for option in ('--news', '--version', '--date'):
        making.add_argument(option, required=True)
    checking.add_argument('folder')
    for command in (making, asking):
        command.add_argument('--out', default='patch-notes')
    asked = parser.parse_args()
    if asked.command == 'latest':
        newest = latest(asked.out)
        if not newest:
            sys.exit(f'{asked.out}: no version here')
        print(newest)
        return
    if asked.command == 'make':
        if not VERSION.fullmatch(asked.version):
            parser.error('--version is MAJOR.MINOR.PATCH')
        try:
            asked.date = datetime.datetime.strptime(asked.date, '%Y-%m-%d').date().isoformat()
        except ValueError:
            parser.error('--date is YYYY-MM-DD')
        before = ' over the notes that stood there' if Path(asked.out, asked.version).exists() else ''
        folder, faults = asked.news, make(asked.news, asked.version, asked.date, asked.out)
    else:
        folder, faults = asked.folder, check(asked.folder)
    for name, line, reason in faults:
        print(f'{Path(folder, name).as_posix()}{f":{line}" if line else ""}: {reason}', file=sys.stderr)
    if faults:
        sys.exit(1)
    print(f'{asked.out}/{asked.version} written{before}' if asked.command == 'make' else 'nothing wrong')


if __name__ == '__main__':
    main()
