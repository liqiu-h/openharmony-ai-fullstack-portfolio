# -*- coding: utf-8 -*-
"""
故障注入服务器 —— 配合《网络调试实验手册.md》做实验用。

在 simpleServer 目录下运行（和 simpleServer.py 同目录，共用 data.db）：

    py expServer.py normal       # 基线：正常回包（先跑这个，确认 App 没问题）
    py expServer.py split        # 回包切成两段，中间停 1 秒
    py expServer.py splitcn      # 从"汉字中间"切开
    py expServer.py twojson      # 两个 JSON 粘在一起发
    py expServer.py hang         # 收到请求不回复，挂 60 秒
    py expServer.py closenow     # 收到请求立刻断开
    py expServer.py bogus        # 回一个合法但字段不对的 JSON
    py expServer.py big          # 回 1000 行假数据（真实分片）

如果 4120 已经被 simpleServer.py 占了，加参数换端口：

    py expServer.py split --port 4121

然后把 App 登录页的端口也改成 4121。

注意：这个服务器只读 data.db，不会修改你的数据。
"""

import socket
import json
import sys
import time
from typing import List, Tuple

from simpleServer import SimpleServer

# 每个实验的一句话说明（启动时打印，也用于参数校验）
EXPS = {
    'normal': '基线：正常回包，用来确认"没坏的时候是什么样"',
    'split': '把回包切成两段，中间停 1 秒',
    'splitcn': '从汉字中间切开，中间停 1.5 秒',
    'twojson': '把两个 JSON 粘在一起，让客户端一次收到两条消息',
    'hang': '收到请求后不回复，挂 60 秒',
    'closenow': '收到请求后立刻断开，一个字节都不回',
    'bogus': '回一个合法 JSON，但字段不是约定的 status/data',
    'big': '回 1000 行假数据，触发真实的分片',
}

# 单次 recv 最多读多少字节（和 simpleServer.py 一样，故意不循环，为了复现"请求被截断"）
RECV_SIZE = 1024

# big 实验返回多少行
BIG_ROWS = 1000


class ExpServer(SimpleServer):
    """继承原服务器，只改 handle_client：把"发回包"这一步换成各种坏情况。"""

    def __init__(self, host: str, port: int, db_name: str, exp: str):
        super().__init__(host, port, db_name)
        self.exp = exp

    # ---------- 纯函数：把要发的数据切成若干段 ----------
    # 写成 staticmethod 是为了不连数据库也能单独测试（见手册"进阶"一节）

    @staticmethod
    def find_mid_char_cut(payload: bytes) -> int:
        """
        找一个"切在汉字中间"的位置。

        UTF-8 里，一个中文字符是 3 个字节：1110xxxx 10xxxxxx 10xxxxxx
        第一个字节叫"首字节"（0xC0 以上），后面两个叫"续字节"（0x80~0xBF）。
        这里找一个续字节的下标 i，那么 payload[:i] 正好停在汉字中间。
        """
        for i in range(1, len(payload)):
            if 0x80 <= payload[i] <= 0xBF and payload[i - 1] >= 0xC0:
                return i
        return max(1, len(payload) // 2)  # 全是 ASCII 时退化成一刀切两半

    @staticmethod
    def build_chunks(exp: str, payload: bytes) -> List[Tuple[bytes, float]]:
        """
        返回 [(这一段字节, 发之前先等几秒), ...]。
        把"怎么坏"集中在这里，handle_client 只负责照着发。
        """
        if exp == 'split':
            cut = max(1, len(payload) // 2)
            return [(payload[:cut], 0), (payload[cut:], 1.0)]

        if exp == 'splitcn':
            cut = ExpServer.find_mid_char_cut(payload)
            return [(payload[:cut], 0), (payload[cut:], 1.5)]

        if exp == 'twojson':
            # 第二条消息：合法 JSON，但客户端没有"边界"概念，两条会被拼成一坨
            second = json.dumps(
                {'status': 'success', 'message': '第二个包'},
                ensure_ascii=False).encode('utf-8')
            return [(payload + second, 0)]

        if exp == 'closenow':
            return []

        # normal / bogus / big 都是一次发完
        return [(payload, 0)]

    # ---------- 真的处理一条连接 ----------

    @staticmethod
    def fake_big_response(rows: int) -> dict:
        """造一批假数据，用来逼出真实的分片（真数据只有 6 行，一个包就发完了）。"""
        data = []
        for i in range(rows):
            data.append([
                i + 1, '测试病人%04d' % i, '男', 60 + i % 20,
                120, 80, 5.6, 98, '2026-11-01 12:00:00'
            ])
        return {'status': 'success', 'data': data}

    def handle_client(self, client_socket: socket.socket):
        print('')
        print('=' * 60)
        print('实验 [%s]  %s' % (self.exp, EXPS[self.exp]))
        print('=' * 60)

        # 1. 读请求（故意只 recv 一次，和原服务器一致）
        try:
            raw = client_socket.recv(RECV_SIZE)
            if len(raw) == 0:
                print('客户端连上来了，但一个字节都没发就断了。')
                return
            print('收到 %d 字节' % len(raw))
            request = json.loads(raw.decode('utf-8', errors='ignore'))
            print('请求解析成功: %s' % (request,))
        except Exception as e:
            print('请求解析失败，这条连接不回包：%s' % e)
            print('（如果 App 那边卡住/报"无法连接"，原因就在这里）')
            return

        # 2. 造回包
        if self.exp == 'hang':
            print('故意不回复，挂 60 秒……（现在去看 App，它应该一直等，且没有任何报错）')
            print('想看连接堆了几个，另开一个窗口执行：netstat -ano | findstr 412')
            time.sleep(60)
            print('60 秒到了，断开连接。')
            return

        if self.exp == 'closenow':
            print('故意立刻断开，一个字节都不回。')
            return

        if self.exp == 'bogus':
            payload = json.dumps({'ok': True}).encode('utf-8')
        elif self.exp == 'big':
            print('忽略请求内容，直接返回 %d 行假数据。' % BIG_ROWS)
            payload = json.dumps(
                self.fake_big_response(BIG_ROWS), ensure_ascii=False).encode('utf-8')
        else:
            payload = json.dumps(
                self.process_request(request), ensure_ascii=False).encode('utf-8')

        # 3. 按实验方案分段发出去
        chunks = self.build_chunks(self.exp, payload)
        print('回包总长 %d 字节，分 %d 段发。' % (len(payload), len(chunks)))
        for index, (chunk, delay) in enumerate(chunks):
            if delay > 0:
                print('  等 %.1f 秒再发下一段……' % delay)
                time.sleep(delay)
            client_socket.sendall(chunk)
            print('  第 %d 段：%5d 字节' % (index + 1, len(chunk)))

        print('发完了。断开连接。')


def print_usage():
    print('用法: py expServer.py <实验名> [--port 端口]')
    print('')
    for name, desc in EXPS.items():
        print('  %-9s %s' % (name, desc))


def main():
    exp = 'normal'
    port = 4120

    args = sys.argv[1:]
    if not args:
        print_usage()
        return

    i = 0
    while i < len(args):
        arg = args[i]
        if arg in ('-h', '--help'):
            print_usage()
            return
        if arg == '--port':
            if i + 1 >= len(args):
                print('--port 后面要跟一个端口号')
                return
            try:
                port = int(args[i + 1])
            except ValueError:
                print('端口号要是数字，你给的是：%s' % args[i + 1])
                return
            i += 2
            continue
        exp = arg
        i += 1

    if exp not in EXPS:
        print('没有这个实验：%s' % exp)
        print('')
        print_usage()
        return

    print('=' * 60)
    print('当前实验：%s' % exp)
    print('%s' % EXPS[exp])
    print('=' * 60)

    server = ExpServer('0.0.0.0', port, 'data.db', exp)
    try:
        server.start()
    except KeyboardInterrupt:
        print('')
        print('已手动停止实验服务器。')


if __name__ == '__main__':
    main()
