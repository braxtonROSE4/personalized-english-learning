"""Test online translation against a local stand-in service, and the Chinese lookup index."""
import json
import sys
import tempfile
import threading
import time
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT/'app/service'), str(ROOT/'scripts')]
import chinese_data
from translator import Translator

seen = []


class Service(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers['Content-Length'])))
        seen.append((self.path, self.headers['Authorization'], body))
        time.sleep(0.2)
        text = body['text']
        reply = {'empty': dict(kind='text', translation='')}.get(text, dict(kind='text', translation='译：'+text[:20]))
        data = json.dumps(reply).encode()
        self.send_response(503 if text == 'down' else 200)
        self.end_headers()
        self.wfile.write(data)


class TranslationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = ThreadingHTTPServer(('127.0.0.1', 0), Service)
        threading.Thread(target=cls.server.serve_forever, daemon=True).start()

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()

    def setUp(self):
        seen.clear()
        holder = tempfile.TemporaryDirectory()
        self.addCleanup(holder.cleanup)
        self.folder = Path(holder.name)
        self.connect(f'http://127.0.0.1:{self.server.server_port}')

    def connect(self, origin):
        (self.folder/'translator.json').write_text(json.dumps(dict(origin=origin, token='c'*64)))
        self.translator = Translator(self.folder)

    def wait(self, reply):
        for _ in range(200):
            if 'token' not in reply:
                return reply
            time.sleep(0.02)
            reply = self.translator.poll(reply['token'])
        self.fail('No answer')

    def test_answer_is_kept_on_this_mac(self):
        start = time.monotonic()
        first = self.translator.ask('Hello there.', 'passage')
        self.assertLess(time.monotonic()-start, 0.15)
        self.assertIn('token', first)
        self.assertEqual(self.wait(first)['translation'], '译：Hello there.')
        again = Translator(self.folder).ask(' Hello there. ', 'passage')
        self.assertEqual(again['translation'], '译：Hello there.')
        self.assertEqual(len(seen), 1)
        self.assertEqual(seen[0][:2], ('/v1/text', 'Bearer '+'c'*64))

    def test_same_question_twice_is_sent_once(self):
        first, second = (self.translator.ask('Good morning.', 'passage') for _ in range(2))
        self.assertEqual(first, second)
        self.wait(first)
        self.assertEqual(len(seen), 1)

    def test_failures_are_not_kept(self):
        for text in ('down', 'empty'):
            self.assertEqual(self.wait(self.translator.ask(text, 'passage')), dict(failed='error'))
            self.assertIn('token', self.translator.ask(text, 'passage'))

    def test_no_connection(self):
        self.connect('http://127.0.0.1:9')
        self.assertEqual(self.wait(self.translator.ask('Hello.', 'passage')), dict(failed='error'))

    def test_a_mac_without_a_credential_sends_nothing(self):
        (self.folder/'translator.json').unlink()
        self.assertEqual(self.translator.ask('Hello.', 'passage'), dict(failed='off'))
        (self.folder/'translator.json').write_text(json.dumps(dict(origin='http://example.com', token='c'*64)))
        self.assertEqual(self.translator.ask('Hello.', 'passage'), dict(failed='off'))
        self.assertEqual(seen, [])

    def test_limits(self):
        for text, kind in (('', 'passage'), ('a'*5001, 'passage'), ('a'*61, 'entry'), ('a', 'other'), (None, 'entry')):
            with self.assertRaises(ValueError):
                self.translator.ask(text, kind)


class ChineseTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.holder = tempfile.TemporaryDirectory()
        path = Path(cls.holder.name)/'chinese.sqlite'
        chinese_data.restore(ROOT/'data/chinese-index.jsonl.gz', path)
        import sqlite3
        cls.db = sqlite3.connect(path)

    @classmethod
    def tearDownClass(cls):
        cls.db.close()
        cls.holder.cleanup()

    def find(self, word):
        row = self.db.execute('select data from chinese where word=?', (word,)).fetchone()
        return json.loads(row[0]) if row else None

    def test_common_words_give_the_usual_english(self):
        for word, english in (('推迟', 'postpone'), ('桌子', 'table'), ('效率', 'efficiency'), ('犹豫', 'hesitate'),
                              ('解决', 'solve'), ('复习', 'review'), ('银行', 'bank'), ('单词', 'word')):
            self.assertIn(english, self.find(word)[1][:3], word)

    def test_traditional_and_simplified(self):
        self.assertEqual(self.find('靠譜'), self.find('靠谱'))
        self.assertEqual(self.find('靠谱')[0], 'kào pǔ')

    def test_the_reading_with_the_most_meanings_leads(self):
        self.assertEqual([self.find(w)[0] for w in ('看', '好', '行')], ['kàn', 'hǎo', 'xíng'])

    def test_pinyin(self):
        self.assertEqual([chinese_data.accent(s) for s in ('lu:4', 'gui4', 'jiu3', 'si5', 'ou3', 'C')],
                         ['lǜ', 'guì', 'jiǔ', 'si', 'ǒu', 'C'])


if __name__ == '__main__':
    unittest.main()
