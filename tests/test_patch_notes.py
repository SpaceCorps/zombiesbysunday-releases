import contextlib
import importlib.util
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).parents[1]
SCRIPT = ROOT / 'scripts/patch_notes.py'
NEWS = ROOT / 'tests/news-example'
WORDS = ROOT / 'tests/forbidden_words.txt'  # beside the example, as the real one stands beside the real lines
WRITTEN = ROOT / 'tests/notes-example/9.9.9'  # what make writes from tests/news-example, to be read and compared
spec = importlib.util.spec_from_file_location('patch_notes', SCRIPT)
p = importlib.util.module_from_spec(spec)
spec.loader.exec_module(p)


class PatchNotes(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.news = self.root / 'next'
        shutil.copytree(NEWS, self.news)
        shutil.copy(WORDS, self.root)

    def tearDown(self):
        self.temp.cleanup()

    def write(self, text, name='extra.txt'):
        (self.news / name).write_text(text, encoding='utf-8')
        return self.news

    def reasons(self, folder=None):
        return [f'{name}:{line}: {reason}' for name, line, reason in p.check(folder or self.news)]

    def refuse(self, text, *reasons, name='extra.txt'):
        """The folder with this text is refused with exactly these reasons."""
        self.assertEqual(self.reasons(self.write(text, name)), list(reasons))

    def run_tool(self, *arguments):
        return subprocess.run([sys.executable, str(SCRIPT), *map(str, arguments)], capture_output=True)

    def test_example_gives_the_expected_bytes_twice(self):
        for _ in range(2):
            self.assertEqual(p.make(self.news, '9.9.9', '2000-02-29', self.root / 'out'), [])
            made = {path.name: path.read_bytes() for path in (self.root / 'out/9.9.9').iterdir()}
            self.assertEqual(made, {path.name: path.read_bytes() for path in WRITTEN.iterdir()})
        self.assertFalse(any(b'\r' in data for data in made.values()))

    def test_windows_line_ends_and_byte_order_mark_change_nothing(self):
        for path in self.news.iterdir():
            path.write_bytes(b'\xef\xbb\xbf' + path.read_bytes().replace(b'\r\n', b'\n').replace(b'\n', b'\r\n'))
        self.assertEqual(p.check_news(self.news), p.check_news(NEWS))

    def test_order_and_nothing_empty(self):
        notes = p.check_news(self.news)[1]['notes.md'].decode('utf-8')
        found = [row.lstrip('# ') for row in notes.split('\n') if row.startswith('##')]
        self.assertEqual(found, ['Highlights', 'New', 'Food', 'Bag', 'Phone', 'Better', 'Speed', 'Fixed', 'Keys',
                                 'Known problems', 'Sound'])

    def test_kind_and_area(self):
        self.refuse('nice | cars | Cars hum. | Bilar nynnar.\n',
                    'extra.txt:1: unknown kind "nice", one of: big, new, better, fixed, known')
        self.assertIn('extra.txt:1: unknown area "boats", one of: guns, fighting,',
                      self.reasons(self.write('new | boats | Boats hum. | Båtar nynnar.\n'))[0])
        self.assertEqual(self.reasons(self.write('New | Cars | Cars hum. | Bilar nynnar.\n')), [])

    def test_missing_texts(self):
        self.refuse('# a remark\n\nnew | cars | Cars hum. |\n', 'extra.txt:3: Swedish: missing')
        self.refuse('new | cars | Cars hum.\n', 'extra.txt:1: Swedish: missing')
        self.refuse('new | cars | | Bilar nynnar.\n', 'extra.txt:1: English: missing')
        self.refuse('new | cars | Cars hum. | Cars hum.\n', 'extra.txt:1: Swedish: still the English sentence')
        self.refuse('new | cars | Cars | hum. | Bilar nynnar.\n',
                    'extra.txt:1: 5 parts instead of 4: no | inside a sentence')

    def test_length_and_end_mark(self):
        self.assertEqual(self.reasons(self.write(f'new | cars | {"A" * 179}. | {"Å" * 179}!\n')), [])
        self.refuse(f'new | cars | {"A" * 180}. | Bilar nynnar\n',
                    'extra.txt:1: English: 181 characters, at most 180', 'extra.txt:1: Swedish: no end mark')
        self.assertEqual(self.reasons(self.write('new | cars | It says "No room." | Det står "Fullt."\n')), [])
        self.refuse('new | cars | Cars hum. | Bilar\u00adna nynnar.\n', 'extra.txt:1: Swedish: an invisible character')

    def test_how_a_sentence_begins(self):
        for text, front in (('- Cars hum.', '-'), ('• Cars hum.', '•'), ('1. Cars hum.', '1.'), ('2) Cars hum.', '2)'),
                            ('cars hum.', 'cars'), ('älgar nynnar.', 'älgar'), ('“cars” hum.', '“cars'), ('…!', '…!')):
            with self.subTest(text=text):
                self.assertEqual(p.wrong(text, 180, True), [f'list mark or small letter in front "{front}"'])
        for text in ('Älgar nynnar.', '24 cars hum.', '1.5 cars hum.', '"Full," says the sign.', '“Fullt” står det.'):
            with self.subTest(text=text):
                self.assertEqual(p.wrong(text, 180, True), [])

    def test_what_belongs_to_the_inside(self):
        for text, *reasons in (
                ('See build 123456', 'number of a commit or a build "123456"'),
                ('See a1b2c3d', 'number of a commit or a build "a1b2c3d"'),
                ('See wish/boats', 'path or branch "wish/boats"'),
                ('See C:/games/cars', 'path or branch "C:/games/cars"'),
                ('See ./cars', 'path or branch "./cars"'),
                ('See cars.toml', 'file, site or missing space "cars.toml"'),
                ('See red-cars.v2.ktx2', 'file, site or missing space "red-cars.v2.ktx2"'),
                ('See cars.example', 'file, site or missing space "cars.example"'),
                ('Cars hum.The moon too', 'file, site or missing space "hum.The"'),
                ('See @everyone', '@name "@everyone"'),
                ('See [cars]', 'markup sign "["', 'markup sign "]"'),
                ('See big_cars', 'markup sign "_"'),
                ('See #12', 'markup sign "#"'),
                ('Salt &amp; pepper', 'markup sign "&amp;"'),
                ('A :car: hums', 'markup sign ":car:"'),
                ('See the new Protocol', 'word from the inside "Protocol"'),
                ('See https://example.com/cars', 'link "https://example.com/cars"'),
                ('See cars.example.org', 'link "cars.example.org"'),
                ('See discord.gg/other', 'link "discord.gg/other"')):
            with self.subTest(text=text):
                self.assertEqual(p.wrong(f'{text}.', 180, True), reasons)

    def test_harmless_sentences(self):
        for text in ('Cars reach 90 km/h, 24/7.', 'Walk with W/A/S/D.', 'Branches break, and 10/10 cars rust.',
                     'The defaced wall is 100 000 years old.', 'Version 1.2.3 had no moon.', 'Press E: it hums.',
                     'Read more at https://zombiesbysunday.com/news, or at zombiesbysunday.com.',
                     'Talk to us at discord.gg/KA3QFE3RSq!', 'The moon hums at dusk, "says who"…',
                     'Salt & pepper, at 10:30:15 or 12.30.', 'Rockar, t.ex. regnrockar, bl.a. gula, m.fl. plagg.',
                     'Wait...then it hums.'):
            with self.subTest(text=text):
                self.assertEqual(p.wrong(text, 180, True), [])

    def test_private_words_stand_beside_the_news(self):
        self.write('new | cars | A wobbletron hums. | En Wobbletron nynnar.\n')
        reasons = ['extra.txt:1: English: forbidden word "wobbletron"',
                   'extra.txt:1: Swedish: forbidden word "Wobbletron"']
        self.assertEqual(self.reasons(), reasons)
        self.assertEqual(len(p.make(self.news, '9.9.9', '2000-02-29', self.root / 'out')), 2)
        self.write('')
        missing = ('../forbidden_words.txt:0: missing, empty or not UTF-8: '
                   'without it nobody knows which words to keep out')
        for data in (b'', b'\n  # a remark\n', b'caf\xe9\n', 'cars\n'.encode('utf-16')):
            (self.root / 'forbidden_words.txt').write_bytes(data)
            self.assertEqual(self.reasons(), [missing])
        (self.root / 'forbidden_words.txt').unlink()
        self.assertEqual(self.reasons(), [missing])
        self.assertEqual(len(p.make(self.news, '9.9.9', '2000-02-29', self.root / 'out')), 1)
        self.assertFalse((self.root / 'out').exists())

    def test_how_a_list_of_words_is_read(self):
        words = tuple(p.forbidden_words(WORDS))
        self.assertEqual(len(words), 3)
        for text, *found in (('A WOBBLE, a wobble-board', 'WOBBLE', 'wobble-board'), ('A Blorp', 'Blorp'),
                             ('We blorp',), ('A Grey  umbrella stand', 'Grey  umbrella stand'),
                             ('A grey umbrella',), ('Unwobbled',)):
            with self.subTest(text=text):
                self.assertEqual(p.wrong(f'{text}.', 180, True, words), [f'forbidden word "{word}"' for word in found])

    def test_same_sentence_twice(self):
        self.write('new | cars | Cars hum. | Bilar nynnar.\n', 'a.txt')
        self.refuse('better | looks | Cars  HUM! | Alla bilar nynnar.\n',
                    'b.txt:1: English: the same sentence as in a.txt:1', name='b.txt')

    def test_big_lines(self):
        self.write('')
        line = 'big | cars | Car {0} hums. | Bil {0} nynnar.\n'
        self.assertEqual(self.reasons(self.write(''.join(line.format(n) for n in range(4)))), [])
        self.refuse(''.join(line.format(n) for n in range(5)), ':0: 7 big lines, 1 to 6 are needed')
        for name in ('extra.txt', 'penguins.txt', 'moon-door.txt'):
            (self.news / name).unlink()
        self.refuse('new | cars | Cars hum. | Bilar nynnar.\n', ':0: no big lines, 1 to 6 are needed')

    def test_title_and_intro(self):
        intro = 'intro | Cars hum. | Bilar nynnar.\n'
        self.refuse(intro, 'about.txt:0: no title', name='about.txt')
        self.refuse('title | Cars | Bilar\n', 'about.txt:0: no intro', name='about.txt')
        self.refuse(f'title | Cars\n{intro}', 'about.txt:1: Swedish: missing', name='about.txt')
        self.refuse(f'title | {"A" * 61} | Bilar\n{intro}', 'about.txt:1: English: 61 characters, at most 60',
                    name='about.txt')
        self.refuse(f'title | Cars | Bilar\ntitle | Hum | Nynna\n{intro}',
                    'about.txt:2: "title": one title and one intro belong here', name='about.txt')
        self.refuse(f'title | Cars | Bilar\nintro | {"A" * 200}. Hum. | Bilar nynnar.\n',
                    'about.txt:2: English: the first sentence is the summary on Steam, at most 180 characters',
                    name='about.txt')
        (self.news / 'about.txt').unlink()
        self.assertEqual(self.reasons(), ['about.txt:0: no title', 'about.txt:0: no intro'])

    def test_no_line_is_skipped_in_silence(self):
        (self.news / '.gitkeep').write_bytes(b'')
        self.assertEqual(self.reasons(), [])
        self.refuse('new | cars | Cars hum. | Bilar nynnar.\n', 'cars.md:0: only NAME.txt files belong here',
                    name='cars.md')
        (self.news / 'cars.md').unlink()
        (self.news / 'cars.txt').write_bytes('new | cars | Cars hum. | Båtar nynnar.\n'.encode('latin-1'))
        self.assertEqual(self.reasons(), ['cars.txt:0: not UTF-8'])
        for end in (b'\n', b'\r\n', b'\r', b'\n\xef\xbb\xbf'):
            (self.news / 'cars.txt').write_bytes(b'# a remark' + end + b'new | cars | Cars hum. |')
            self.assertEqual(self.reasons(), ['cars.txt:2: Swedish: missing'])

    def test_limits_of_steam_and_discord(self):
        def longest(letter, number, size=180):
            return f'{number} {letter * (size - 5)}.'
        first, second = longest('å', 100), longest('ä', 100, 179)
        self.write(f'title | {"T" * 60} | {"T" * 60}\nintro | {first} {second} | {second} {first}\n', 'about.txt')
        for name in ('penguins.txt', 'moon-door.txt'):
            (self.news / name).unlink()
        self.write(''.join(f'big | cars | {longest("b", n)} | {longest("c", n)}\n' for n in range(101, 107)))
        faults, files = p.check_news(self.news)
        self.assertEqual(faults, [])
        self.assertLess(1600, p.length(files['discord.txt'].decode('utf-8')))
        self.assertLessEqual(p.length(files['discord.txt'].decode('utf-8')), 2000)
        title, summary, text = files['steam-en.txt'].decode('utf-8').split('\n\n', 2)
        self.assertEqual(title, f'=== Title ===\n100.100.100: {"T" * 60}')
        self.assertEqual(summary, f'=== Summary ===\n{first}')
        self.write(''.join(f'new | cars | {longest("d", n)} | Bil {n} nynnar.\n' for n in range(200, 380)), 'many.txt')
        self.assertRegex('\n'.join(self.reasons()),
                         r'^steam-en\.txt:0: the text would have 34\d{3} characters, at most 32000$')

    def test_make_writes_nothing_when_refused(self):
        self.write('new | cars | Cars hum. |\n')
        self.assertNotEqual(p.make(self.news, '9.9.9', '2000-02-29', self.root / 'out'), [])
        self.assertFalse((self.root / 'out').exists())
        (self.news / 'extra.txt').unlink()
        moved = self.news.rename(self.root / '9.9.8')
        with contextlib.chdir(moved):
            for folder in (moved, '.'):
                self.assertEqual(p.make(folder, '9.9.9', '2000-02-29', self.root / 'out'),
                                 [('', 0, 'these lines belong to 9.9.8, not to 9.9.9')])
        self.assertEqual(p.make(self.news, '9.9.9', '2000-02-29', self.root / 'out'), [('', 0, 'no such folder')])
        self.assertIn(('notes.json', 0, 'only NAME.txt files belong here'),
                      p.make(WRITTEN, '9.9.9', '2000-03-01', self.root / 'out'))
        self.assertFalse((self.root / 'out').exists())

    def test_written_notes_changed_by_hand(self):
        folder = self.root / '9.9.9'
        shutil.copytree(WRITTEN, folder)
        self.assertEqual(self.reasons(folder), [])
        with contextlib.chdir(folder):
            self.assertEqual(self.reasons('.'), [])
        changed = 'not what make writes: change the lines and make the notes again'
        (folder / 'notes.md').write_bytes((folder / 'notes.md').read_bytes().replace(b'umbrella', b'key'))
        (folder / 'steam-sv.txt').unlink()
        (folder / 'setup.exe').write_bytes(b'fixture')
        self.assertEqual(self.reasons(folder), [f'notes.md:0: {changed}', 'setup.exe:0: does not belong here',
                                                f'steam-sv.txt:0: {changed}'])
        notes = json.loads((WRITTEN / 'notes.json').read_text(encoding='utf-8'))
        notes['sections'][0]['areas'][0]['lines'][0]['en'] = 'Penguins read the protocol.'
        (folder / 'notes.json').write_text(json.dumps(notes, ensure_ascii=False, indent=2), encoding='utf-8')
        self.assertEqual(self.reasons(folder), ['notes.json:28: English: word from the inside "protocol"'])
        (folder / 'notes.json').write_text('{"version": "9.9.9"}', encoding='utf-8')
        self.assertEqual(self.reasons(folder), ['notes.json:0: not as make writes it'])
        self.assertEqual(self.reasons(folder.with_name('8.8.8')), [':0: no such folder'])
        shutil.copytree(WRITTEN, folder.with_name('8.8.8'))
        self.assertEqual(self.reasons(folder.with_name('8.8.8')),
                         ['notes.json:0: version "9.9.9" does not fit the folder'])

    def test_latest_counts_and_does_not_spell(self):
        self.assertIsNone(p.latest(self.root / 'nothing'))
        for name in ('0.9.0', '0.10.0', '0.2.30', 'draft', '01.0.0'):
            (self.root / 'out' / name).mkdir(parents=True)
        (self.root / 'out/1.0.0').write_bytes(b'a file')
        self.assertEqual(p.latest(self.root / 'out'), '0.10.0')

    def test_command_line(self):
        out = self.root / 'out'
        for said in ('written', 'written over the notes that stood there'):
            made = self.run_tool('make', '--news', self.news, '--version', '9.9.9', '--date', '2000-02-29', '--out', out)
            self.assertEqual((made.returncode, made.stderr), (0, b''))
            self.assertEqual(made.stdout.decode('utf-8'), f'{out}/9.9.9 {said}\n')
        self.assertEqual(self.run_tool('latest', '--out', out).stdout, b'9.9.9\n')
        self.assertEqual(self.run_tool('check', out / '9.9.9').returncode, 0)
        self.write('new | cars | Cars hum. |\n')
        refused = self.run_tool('check', self.news)
        self.assertEqual((refused.returncode, refused.stderr.decode('utf-8')),
                         (1, f'{(self.news / "extra.txt").as_posix()}:1: Swedish: missing\n'))
        for wrong in (('--version', 'v9.9.9', '--date', '2000-02-29'), ('--version', '9.9.9', '--date', '2001-02-29')):
            self.assertEqual(self.run_tool('make', '--news', self.news, *wrong, '--out', out).returncode, 2)

    def test_newest_notes_of_this_repository(self):
        newest = p.latest(ROOT / 'patch-notes')
        if newest:
            self.assertEqual(self.reasons(ROOT / 'patch-notes' / newest), [])


if __name__ == '__main__':
    unittest.main()
