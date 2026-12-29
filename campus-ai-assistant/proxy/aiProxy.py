# -*- coding: utf-8 -*-
"""
aiProxy.py —— 实验5「校园AI助手」配套的大模型代理服务（只用 Python 标准库，无需 pip 安装）

作用：
  1. 保管 API 密钥：密钥只存在于电脑的环境变量里，App 和源码中都不出现密钥；
  2. 转发请求：App 把请求发给本代理，代理加上密钥后转发给大模型服务，并把 SSE 流原样转回 App；
  3. 模拟模式（MOCK）：没有密钥也能跑通流程，还能用"暗号"故意制造各种异常，方便做测试。

用法（Windows PowerShell 示例）：
  # 模拟模式（不需要任何密钥）
  $env:MOCK="1"; python aiProxy.py

  # 真实模式（以 OpenAI 兼容接口为例，地址和模型名以所选平台的官方文档为准）
  $env:UPSTREAM_URL="https://api.xxx.com/v1/chat/completions"
  $env:UPSTREAM_KEY="你的API密钥"
  $env:UPSTREAM_MODEL="模型名"
  python aiProxy.py

  # 联网搜索（可选，默认用 Bing，无需额外 key）
  $env:SEARCH_PROVIDER="bing"        # bing(默认) | bocha | tavily | serper | mock
  $env:SEARCH_KEY="搜索服务的key"     # bing/mock 不需要；bocha/tavily/serper 需要
  $env:SEARCH_COUNT="5"              # 每次返回几条网页

  macOS / Linux 把 $env:XXX="..." 换成 export XXX="..." 即可。

App 端访问地址：http://<电脑的局域网IP>:8787/v1/chat/completions
  （电脑IP用 ipconfig / ifconfig 查看；模拟器和真机都要能访问到这台电脑）

模拟模式下的"暗号"（写在问题里即可触发，用于异常测试）：
  #401  鉴权失败        #429  请求太频繁      #500  服务器错误
  #slow 每个字间隔变长   #timeout 长时间不响应  #badsse 中间夹一条坏数据
  #empty 只返回结束标志  #cut  回答到一半连接断开
"""
import http.client
import html
import json
import os
import re
import sys
import threading
import time
import urllib.parse
import xml.etree.ElementTree as ET
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(os.environ.get("PORT", "8787"))
MOCK = os.environ.get("MOCK", "0") == "1"
UPSTREAM_URL = os.environ.get("UPSTREAM_URL", "")
UPSTREAM_KEY = os.environ.get("UPSTREAM_KEY", "")
UPSTREAM_MODEL = os.environ.get("UPSTREAM_MODEL", "")
RATE_LIMIT_PER_MIN = int(os.environ.get("RATE_LIMIT_PER_MIN", "20"))  # 每个IP每分钟最多请求数
MAX_BODY_BYTES = 64 * 1024                                          # 请求体上限，防止误传超大内容
SEARCH_PROVIDER = os.environ.get("SEARCH_PROVIDER", "so360").strip().lower()
SEARCH_KEY = os.environ.get("SEARCH_KEY", "").strip()
SEARCH_COUNT = int(os.environ.get("SEARCH_COUNT", "5"))
SEARCH_TIMEOUT = float(os.environ.get("SEARCH_TIMEOUT", "8"))

_rate_lock = threading.Lock()
_rate_table = {}  # ip -> [时间戳...]

LOG_FILE = os.environ.get("LOG_FILE", "aiProxy.log")
_log_lock = threading.Lock()


def log(msg):
    # 只记录长度、耗时、搜索结果条数等统计信息，不记录对话内容，保护隐私
    line = time.strftime("[%H:%M:%S] ") + msg
    print(line, flush=True)
    try:
        with _log_lock:
            with open(LOG_FILE, "a", encoding="utf-8") as f:
                f.write(time.strftime("%Y-%m-%d ") + line + "\n")
    except Exception:
        pass


def too_many_requests(ip):
    now = time.time()
    with _rate_lock:
        stamps = [t for t in _rate_table.get(ip, []) if now - t < 60]
        if len(stamps) >= RATE_LIMIT_PER_MIN:
            _rate_table[ip] = stamps
            return True
        stamps.append(now)
        _rate_table[ip] = stamps
        return False


def sse_line(obj):
    return ("data: " + json.dumps(obj, ensure_ascii=False) + "\n\n").encode("utf-8")


def mock_chunk(text, model):
    return {"id": "mock", "object": "chat.completion.chunk", "model": model,
            "choices": [{"index": 0, "delta": {"content": text}, "finish_reason": None}]}


# ---------------------------------------------------------------- 联网搜索
def _clean_text(text, limit=200):
    if text is None:
        return ""
    s = re.sub(r"<[^>]+>", "", str(text))
    s = html.unescape(s)
    s = re.sub(r"\s+", " ", s).strip()
    return s[:limit]


def _fetch_json(url, payload, headers):
    u = urllib.parse.urlparse(url)
    conn_cls = http.client.HTTPSConnection if u.scheme == "https" else http.client.HTTPConnection
    conn = conn_cls(u.hostname, u.port, timeout=SEARCH_TIMEOUT)
    path = u.path + ("?" + u.query if u.query else "")
    try:
        conn.request("POST", path, body=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
                     headers=headers)
        resp = conn.getresponse()
        data = resp.read()
        status = resp.status
    finally:
        conn.close()
    if status != 200:
        raise RuntimeError("HTTP %s: %s" % (status, data[:160].decode("utf-8", "ignore")))
    return json.loads(data.decode("utf-8"))


def _fetch_text(url):
    u = urllib.parse.urlparse(url)
    conn_cls = http.client.HTTPSConnection if u.scheme == "https" else http.client.HTTPConnection
    conn = conn_cls(u.hostname, u.port, timeout=SEARCH_TIMEOUT)
    path = u.path + ("?" + u.query if u.query else "")
    try:
        conn.request("GET", path, headers={
            "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
                          "(KHTML, like Gecko) Chrome/122.0 Safari/537.36",
            "Accept-Language": "zh-CN,zh;q=0.9",
        })
        resp = conn.getresponse()
        data = resp.read()
        status = resp.status
    finally:
        conn.close()
    if status != 200:
        raise RuntimeError("HTTP %s" % status)
    return data.decode("utf-8", "ignore")


def _search_so360(query):
    """360 搜索（免 key）。结果质量比 Bing RSS 好很多，适合中文问题。"""
    html_text = _fetch_text("https://www.so.com/s?q=" + urllib.parse.quote(query))
    items = []
    for block in html_text.split('<li class="res-list"')[1:]:
        block = block[:8000]
        a = re.search(r'<h3[^>]*>\s*<a\b([^>]*)>(.*?)</a>', block, re.S)
        if not a:
            continue
        attrs = a.group(1)
        title = _clean_text(a.group(2), 80)
        mdurl = re.search(r'data-mdurl="([^"]+)"', attrs)
        href = re.search(r'href="([^"]+)"', attrs)
        url = mdurl.group(1) if mdurl else (href.group(1) if href else "")
        # 过滤 360 的 AI 聚合页、图片搜索页、以及没解析出真实地址的跳转链接
        if not url or "ai.so.com" in url or "image.so.com" in url or "so.com/link" in url:
            continue
        sm = re.search(r'<span class="res-list-summary"[^>]*>(.*?)</span>', block, re.S)
        snippet = _clean_text(sm.group(1), 200) if sm else ""
        if title and url:
            items.append({"title": title, "url": url, "snippet": snippet})
        if len(items) >= SEARCH_COUNT:
            break
    return items, "360"


def _search_bing(query):
    """Bing 的 RSS 结果，免 key。质量一般，但足够演示；正式使用建议换博查/Tavily。"""
    url = "https://cn.bing.com/search?q=" + urllib.parse.quote(query) + "&format=rss&mkt=zh-CN"
    xml_text = _fetch_text(url)
    try:
        root = ET.fromstring(xml_text)
    except ET.ParseError:
        return [], "Bing"
    items = []
    for item in root.iter("item"):
        title = _clean_text(item.findtext("title"), 80)
        link = (item.findtext("link") or "").strip()
        desc = _clean_text(item.findtext("description"), 200)
        if title and link:
            items.append({"title": title, "url": link, "snippet": desc})
        if len(items) >= SEARCH_COUNT:
            break
    return items, "Bing"


def _search_bocha(query):
    data = _fetch_json("https://api.bocha.cn/v1/web-search",
                       {"query": query, "summary": True, "freshness": "noLimit", "count": SEARCH_COUNT},
                       {"Authorization": "Bearer " + SEARCH_KEY, "Content-Type": "application/json"})
    pages = (((data or {}).get("data") or {}).get("webPages") or {}).get("value") or []
    items = []
    for p in pages[:SEARCH_COUNT]:
        items.append({"title": _clean_text(p.get("name"), 80),
                      "url": p.get("url", ""),
                      "snippet": _clean_text(p.get("summary") or p.get("snippet"), 200)})
    return items, "博查"


def _search_tavily(query):
    data = _fetch_json("https://api.tavily.com/search",
                       {"api_key": SEARCH_KEY, "query": query,
                        "max_results": SEARCH_COUNT, "search_depth": "basic"},
                       {"Authorization": "Bearer " + SEARCH_KEY, "Content-Type": "application/json"})
    items = []
    for r in (data.get("results") or [])[:SEARCH_COUNT]:
        items.append({"title": _clean_text(r.get("title"), 80),
                      "url": r.get("url", ""),
                      "snippet": _clean_text(r.get("content"), 200)})
    return items, "Tavily"


def _search_serper(query):
    data = _fetch_json("https://google.serper.dev/search",
                       {"q": query, "num": SEARCH_COUNT},
                       {"X-API-KEY": SEARCH_KEY, "Content-Type": "application/json"})
    items = []
    for r in (data.get("organic") or [])[:SEARCH_COUNT]:
        items.append({"title": _clean_text(r.get("title"), 80),
                      "url": r.get("link", ""),
                      "snippet": _clean_text(r.get("snippet"), 200)})
    return items, "Serper"


CAMPUS_WORDS = ("开学", "校历", "教务", "图书馆", "借书", "借阅", "选课", "考试", "成绩",
                "宿舍", "食堂", "报到", "注册", "校园卡", "补办", "缴费", "放假", "寒假",
                "暑假", "上课", "课程", "学院", "专业", "奖学金", "助学", "校医院",
                "校园网", "vpn", "深技大", "我校", "学校")


def build_search_query(text):
    """用户问“什么时候开学”时，光搜这几个字没有意义，自动补上学校名。"""
    q = (text or "").strip()
    if not q:
        return q
    if "深圳技术大学" in q or "深技大" in q:
        return q
    low = q.lower()
    for w in CAMPUS_WORDS:
        if w.lower() in low:
            return "深圳技术大学 " + q
    return q


def _search_once(query):
    if SEARCH_PROVIDER == "so360":
        return _search_so360(query)
    if SEARCH_PROVIDER == "bing":
        return _search_bing(query)
    if SEARCH_PROVIDER == "mock":
        return ([{"title": "模拟搜索结果：深圳技术大学官网", "url": "https://www.sztu.edu.cn",
                  "snippet": "这是用于测试搜索链路的模拟结果，不代表真实网页内容。"}], "mock")
    if not SEARCH_KEY:
        raise RuntimeError("未配置 SEARCH_KEY")
    if SEARCH_PROVIDER == "bocha":
        return _search_bocha(query)
    if SEARCH_PROVIDER == "tavily":
        return _search_tavily(query)
    if SEARCH_PROVIDER == "serper":
        return _search_serper(query)
    raise RuntimeError("未知的 SEARCH_PROVIDER: " + SEARCH_PROVIDER)


def search_web(query):
    try:
        items, name = _search_once(query)
        if items:
            return items, name
        raise RuntimeError("没有搜到结果")
    except Exception as e:
        # 主搜索源失败（key 无效、余额不足、没结果）时，依次回退到 360、Bing
        if SEARCH_PROVIDER not in ("so360", "mock"):
            log("搜索失败（%s）：%s；回退到 360" % (SEARCH_PROVIDER, e))
            try:
                return _search_so360(query)
            except Exception as e2:
                log("360 搜索也失败：%s" % e2)
        if SEARCH_PROVIDER != "bing":
            log("回退到 Bing")
            return _search_bing(query)
        raise


def build_search_block(results, provider):
    lines = ["【联网搜索结果】来源：%s；检索时间：%s。以下为网页摘要，可能不完整或已过时。"
             % (provider, time.strftime("%Y-%m-%d %H:%M"))]
    for i, r in enumerate(results, 1):
        lines.append("[%d] %s\n%s\n%s" % (i, r["title"], r["url"], r["snippet"]))
    lines.append("回答要求：优先依据以上资料回答；引用了资料的内容在句末标注 [序号]；"
                 "资料没有覆盖或互相矛盾时，明确说明“未查到/不确定”，并提示以学校官网为准。"
                 "不要编造日期、文件和金额。"
                 "若系统里已有【校园知识库（本机）】资料，涉及校历、借阅规则、办事流程等校园固定信息时，"
                 "以校园知识库为准；本搜索结果仅作补充，注意新闻可能已过时。")
    return "\n".join(lines)


def inject_search(messages, block):
    """把搜索结果作为一条 system 消息插到已有 system 之后，尽量不影响原有提示。"""
    idx = 0
    while idx < len(messages) and messages[idx].get("role") == "system":
        idx += 1
    messages.insert(idx, {"role": "system", "content": block})


def dedupe_results(items):
    """按 URL 去重，避免界面上出现重复的来源。"""
    seen = set()
    out = []
    for it in items:
        url = (it.get("url") or "").strip()
        key = url if url else it.get("title", "")
        if key in seen:
            continue
        seen.add(key)
        out.append(it)
    return out


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.0"  # 响应以关闭连接作为结束，流式转发最简单可靠
    server_version = "aiProxy/1.0"

    # ---------- 工具方法 ----------
    def send_json(self, code, obj):
        data = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def send_error_json(self, code, message):
        self.send_json(code, {"error": {"message": message, "code": code}})

    def start_stream(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream; charset=utf-8")
        self.send_header("Cache-Control", "no-cache")
        self.end_headers()

    def log_message(self, fmt, *args):  # 关闭默认的逐行访问日志
        pass

    # ---------- 路由 ----------
    def do_GET(self):
        if self.path.startswith("/search-test"):
            # 调试用：/search-test?q=什么时候开学 直接返回搜索源与结果
            q = urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query).get("q", [""])[0]
            query = build_search_query(q)
            try:
                items, name = search_web(query)
                items = dedupe_results(items)
                self.send_json(200, {"ok": True, "provider": name, "query": query,
                                     "count": len(items), "results": items})
            except Exception as e:
                self.send_json(500, {"ok": False, "provider": SEARCH_PROVIDER, "error": str(e)})
        elif self.path.startswith("/health"):
            self.send_json(200, {"ok": True, "mode": "mock" if MOCK else "proxy",
                                 "search": SEARCH_PROVIDER, "search_key": bool(SEARCH_KEY)})
        else:
            self.send_error_json(404, "not found")

    def do_POST(self):
        if not self.path.startswith("/v1/chat/completions"):
            self.send_error_json(404, "接口地址错误，应为 /v1/chat/completions")
            return
        ip = self.client_address[0]
        if too_many_requests(ip):
            log(f"{ip} 触发限流")
            self.send_error_json(429, "请求太频繁，请稍后再试")
            return
        length = int(self.headers.get("Content-Length", "0"))
        if length <= 0 or length > MAX_BODY_BYTES:
            self.send_error_json(400, "请求体为空或过大")
            return
        raw = self.rfile.read(length)
        try:
            body = json.loads(raw.decode("utf-8"))
            messages = body["messages"]
            assert isinstance(messages, list) and len(messages) > 0
        except Exception:
            self.send_error_json(400, "请求体不是合法的 JSON，或缺少 messages 数组")
            return
        started = time.time()
        # 联网搜索：只有 App 在请求体里带 "search": true 时才执行
        search_results = []
        if body.get("search") is True:
            last_user = ""
            for m in reversed(messages):
                if m.get("role") == "user":
                    last_user = str(m.get("content", ""))
                    break
            if last_user.strip():
                query = build_search_query(last_user)
                try:
                    search_results, provider_name = search_web(query)
                    search_results = dedupe_results(search_results)
                    log(f"{ip} 联网搜索 {len(search_results)} 条（{provider_name}）")
                except Exception as e:
                    log(f"{ip} 联网搜索失败：{e}")
            if search_results:
                inject_search(messages, build_search_block(search_results, provider_name))
        if MOCK:
            self.handle_mock(body, messages, search_results)
        else:
            self.handle_forward(body, search_results)
        log(f"{ip} 消息数={len(messages)} 请求字节={length} 耗时={time.time() - started:.1f}s")

    def emit_sources(self, results):
        payload = {"sources": [{"title": r["title"], "url": r["url"]} for r in results]}
        try:
            self.wfile.write(sse_line(payload))
            self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError, OSError):
            pass

    # ---------- 模拟模式 ----------
    def handle_mock(self, body, messages, sources=None):
        model = body.get("model") or "mock-model"
        last_user = ""
        for m in reversed(messages):
            if m.get("role") == "user":
                last_user = str(m.get("content", ""))
                break
        if "#401" in last_user:
            self.send_error_json(401, "Authentication Fails: API key 无效（模拟）")
            return
        if "#429" in last_user:
            self.send_error_json(429, "Rate limit reached（模拟）")
            return
        if "#500" in last_user:
            self.send_error_json(500, "Internal server error（模拟）")
            return
        if "#timeout" in last_user:
            time.sleep(90)  # 超过 App 设置的超时时间
            return
        rounds = sum(1 for m in messages if m.get("role") == "user")
        answer = (f"你好！我是校园AI助手（模拟模式）。你刚才问的是：「{last_user[:40]}」。"
                  f"本次请求一共带了 {len(messages)} 条消息，其中用户提问 {rounds} 条，"
                  "这说明上下文已经被正确地带上了。"
                  "温馨提示：涉及校历、办事时间等信息，请以学校官网和相关部门的通知为准。")
        delay = 0.25 if "#slow" in last_user else 0.04
        self.start_stream()
        if sources:
            self.emit_sources(sources)
        try:
            if "#empty" not in last_user:
                for i, ch in enumerate(answer):
                    if "#cut" in last_user and i == len(answer) // 2:
                        self.wfile.flush()
                        self.connection.shutdown(2)  # 模拟连接中途断开
                        return
                    if "#badsse" in last_user and i == 10:
                        self.wfile.write(b"data: {this is not json\n\n")
                    self.wfile.write(sse_line(mock_chunk(ch, model)))
                    self.wfile.flush()
                    time.sleep(delay)
            end = {"id": "mock", "object": "chat.completion.chunk", "model": model,
                   "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
            self.wfile.write(sse_line(end))
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError, OSError):
            log("客户端提前断开（用户点击了停止生成）")

    # ---------- 真实转发 ----------
    def handle_forward(self, body, sources=None):
        if not UPSTREAM_URL or not UPSTREAM_KEY:
            self.send_error_json(500, "代理未配置 UPSTREAM_URL 或 UPSTREAM_KEY 环境变量")
            return
        if UPSTREAM_MODEL:
            body["model"] = UPSTREAM_MODEL  # 以代理端配置的模型为准
        body.pop("search", None)  # 这是本代理的自定义字段，不转发给上游
        body["stream"] = True
        u = urllib.parse.urlparse(UPSTREAM_URL)
        conn_cls = http.client.HTTPSConnection if u.scheme == "https" else http.client.HTTPConnection
        conn = conn_cls(u.hostname, u.port, timeout=60)
        path = u.path + ("?" + u.query if u.query else "")
        try:
            conn.request("POST", path, body=json.dumps(body, ensure_ascii=False).encode("utf-8"),
                         headers={"Content-Type": "application/json",
                                  "Authorization": "Bearer " + UPSTREAM_KEY,
                                  "Accept": "text/event-stream"})
            resp = conn.getresponse()
        except Exception as e:
            self.send_error_json(502, f"代理连接大模型服务失败：{e}")
            return
        if resp.status != 200:
            data = resp.read()
            self.send_response(resp.status)
            self.send_header("Content-Type", resp.getheader("Content-Type", "application/json"))
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
            conn.close()
            return
        self.start_stream()
        if sources:
            self.emit_sources(sources)
        try:
            while True:
                chunk = resp.read1(4096)
                if not chunk:
                    break
                self.wfile.write(chunk)
                self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError, OSError):
            log("客户端提前断开，停止转发")
        finally:
            conn.close()


def main():
    if not MOCK and (not UPSTREAM_URL or not UPSTREAM_KEY):
        print("提示：未设置 UPSTREAM_URL / UPSTREAM_KEY，将无法真实转发。")
        print("      只想先跑通流程？请设置 MOCK=1 以模拟模式启动。")
    server = ThreadingHTTPServer(("0.0.0.0", PORT), Handler)
    mode = "模拟模式 MOCK" if MOCK else f"转发模式 → {UPSTREAM_URL}"
    print(f"aiProxy 已启动：http://0.0.0.0:{PORT}/v1/chat/completions   [{mode}]")
    if SEARCH_PROVIDER == "bing" or SEARCH_PROVIDER == "mock":
        print(f"联网搜索：{SEARCH_PROVIDER}（免 key）")
    elif SEARCH_KEY:
        print(f"联网搜索：{SEARCH_PROVIDER}（已配置 SEARCH_KEY）")
    else:
        print(f"联网搜索：{SEARCH_PROVIDER}（未配置 SEARCH_KEY，收到搜索请求时会失败）")
    print("按 Ctrl+C 停止")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\n已停止")
        sys.exit(0)


if __name__ == "__main__":
    main()
