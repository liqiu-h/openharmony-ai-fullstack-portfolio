"""
测试客户端（可选工具）
====================================================================
数据是由 simpleServer.py 第一次启动时自动建表、写入的，
这个脚本只是方便你在电脑上检查数据库里到底有什么。

用法：先启动服务器，再运行
    python simpleClient.py
====================================================================
"""

import json
import socket

HOST = '127.0.0.1'
PORT = 4121


def send(request):
    """给服务器发一条请求，返回服务器回的内容"""
    client = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    client.connect((HOST, PORT))
    client.sendall(json.dumps(request).encode('utf-8'))

    # 一直收到服务器关闭连接为止
    text = b''
    while True:
        part = client.recv(4096)
        if len(part) == 0:
            break
        text = text + part
    client.close()

    return json.loads(text.decode('utf-8'))


if __name__ == '__main__':
    print('--- users 表（登录用）---')
    result = send({'action': 'query', 'query': 'SELECT * FROM users'})
    for row in result['data']:
        print(row)

    print('\n--- health_data 表（病人健康数据）---')
    result = send({'action': 'query', 'query': 'SELECT * FROM health_data ORDER BY bed'})
    for row in result['data']:
        print(row)
