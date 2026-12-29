import importlib.util
import json
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
PROXY_PATH = ROOT / "campus-ai-assistant" / "proxy" / "aiProxy.py"

spec = importlib.util.spec_from_file_location("campus_ai_proxy", PROXY_PATH)
ai_proxy = importlib.util.module_from_spec(spec)
assert spec.loader is not None
spec.loader.exec_module(ai_proxy)


class AiProxyUnitTests(unittest.TestCase):
    def setUp(self):
        self._old_rate_limit = ai_proxy.RATE_LIMIT_PER_MIN
        with ai_proxy._rate_lock:
            ai_proxy._rate_table.clear()

    def tearDown(self):
        ai_proxy.RATE_LIMIT_PER_MIN = self._old_rate_limit
        with ai_proxy._rate_lock:
            ai_proxy._rate_table.clear()

    def test_clean_text_removes_html_and_normalizes_whitespace(self):
        self.assertEqual(
            ai_proxy._clean_text("<b>Hello</b> &amp;   world", 100),
            "Hello & world",
        )
        self.assertEqual(ai_proxy._clean_text("Hello world", 5), "Hello")

    def test_sse_line_is_valid_utf8_event(self):
        event = ai_proxy.sse_line({"text": "中文"})
        self.assertTrue(event.startswith(b"data: "))
        self.assertTrue(event.endswith(b"\n\n"))
        payload = json.loads(event[6:-2].decode("utf-8"))
        self.assertEqual(payload, {"text": "中文"})

    def test_mock_chunk_contains_delta_content(self):
        chunk = ai_proxy.mock_chunk("增量文本", "mock-model")
        self.assertEqual(chunk["choices"][0]["delta"]["content"], "增量文本")
        self.assertEqual(chunk["model"], "mock-model")

    def test_build_search_query_adds_school_for_campus_terms(self):
        self.assertEqual(
            ai_proxy.build_search_query("什么时候开学"),
            "深圳技术大学 什么时候开学",
        )
        self.assertEqual(
            ai_proxy.build_search_query("深圳技术大学 校历"),
            "深圳技术大学 校历",
        )

    def test_dedupe_results_by_url(self):
        items = [
            {"title": "A", "url": "https://example.com/a"},
            {"title": "A duplicate", "url": "https://example.com/a"},
            {"title": "B", "url": "https://example.com/b"},
        ]
        deduped = ai_proxy.dedupe_results(items)
        self.assertEqual([item["title"] for item in deduped], ["A", "B"])

    def test_search_block_contains_numbered_source(self):
        block = ai_proxy.build_search_block(
            [{
                "title": "校园通知",
                "url": "https://example.com/notice",
                "snippet": "通知摘要",
            }],
            "mock",
        )
        self.assertIn("[1] 校园通知", block)
        self.assertIn("https://example.com/notice", block)

    def test_rate_limit_rejects_after_threshold(self):
        ai_proxy.RATE_LIMIT_PER_MIN = 2
        client_ip = "203.0.113.10"
        self.assertFalse(ai_proxy.too_many_requests(client_ip))
        self.assertFalse(ai_proxy.too_many_requests(client_ip))
        self.assertTrue(ai_proxy.too_many_requests(client_ip))


if __name__ == "__main__":
    unittest.main()
