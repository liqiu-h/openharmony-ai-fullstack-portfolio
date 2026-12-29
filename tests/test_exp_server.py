import sys
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SERVER_DIR = ROOT / "smart-ward-system" / "server"
if str(SERVER_DIR) not in sys.path:
    sys.path.insert(0, str(SERVER_DIR))

import expServer  # noqa: E402


class ExpServerUnitTests(unittest.TestCase):
    def test_find_mid_char_cut_splits_a_multibyte_character(self):
        payload = "你好".encode("utf-8")
        cut = expServer.ExpServer.find_mid_char_cut(payload)
        self.assertEqual(cut, 1)
        with self.assertRaises(UnicodeDecodeError):
            payload[:cut].decode("utf-8")

    def test_split_chunks_returns_two_delayed_parts(self):
        chunks = expServer.ExpServer.build_chunks("split", b"abcdef")
        self.assertEqual(chunks, [(b"abc", 0), (b"def", 1.0)])

    def test_splitcn_chunks_cut_inside_chinese_character(self):
        payload = "智慧病房".encode("utf-8")
        chunks = expServer.ExpServer.build_chunks("splitcn", payload)
        self.assertEqual(len(chunks), 2)
        with self.assertRaises(UnicodeDecodeError):
            chunks[0][0].decode("utf-8")
        self.assertEqual(b"".join(chunk for chunk, _ in chunks), payload)


if __name__ == "__main__":
    unittest.main()
