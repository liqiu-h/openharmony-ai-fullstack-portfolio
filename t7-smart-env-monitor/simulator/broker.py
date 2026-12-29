# -*- coding: utf-8 -*-
"""本机 MQTT broker（邮局）——零安装，配合 t7_simulator.py 使用。

运行：uv run --with amqtt python broker.py
监听 0.0.0.0:1883，允许匿名连接；手机与电脑连同一 Wi-Fi 时，
App 地址填 tcp://<电脑局域网IP>:1883。
"""
import asyncio
import logging

from amqtt.broker import Broker

cfg = {
    'listeners': {
        'default': {'bind': '0.0.0.0:1883'},
    },
    'auth': {'allow-anonymous': True},
    'plugins': ['auth_anonymous', 'topic_acl'],
    'timeout-disconnect-delay': 0,
}

async def main():
    broker = Broker(cfg)
    await broker.start()
    print('MQTT broker 已启动：0.0.0.0:1883（Ctrl+C 退出）')
    while True:
        await asyncio.sleep(3600)

if __name__ == '__main__':
    logging.basicConfig(level=logging.INFO)
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        print('broker 已停止')
