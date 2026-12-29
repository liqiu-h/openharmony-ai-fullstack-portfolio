#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
T7 环境监测与智能通风系统 —— PC 模拟器（同时扮演 节点 + 网关）

阶段2使用：App 通过 MQTT 连同一个 broker 即可跑通端到端闭环；
阶段3上板时，板A(节点)+板B(网关) 固件发/收与本脚本完全相同的 JSON（见 protocol.md）。

用法（实验室建议先在本机装 mosquitto，再让模拟器和 App 都连它）：
    uv run --with paho-mqtt python t7_simulator.py --host broker.emqx.io --port 1883 --period 5

交互命令（在终端输入后回车）：
    1 正常   2 高温   3 高湿   4 双超标   5 模拟离线   6 恢复在线
    m 手动模式   a 自动模式   s 打印状态   q 退出
"""

import argparse
import json
import random
import sys
import threading
import time

try:
    import paho.mqtt.client as mqtt
except ImportError:
    print("缺少 paho-mqtt，请使用: uv run --with paho-mqtt python t7_simulator.py")
    sys.exit(1)

BASE = "hongmeng/t7"

# 场景 -> (名称, 目标温度, 目标湿度)；温度/湿度会缓慢逼近目标值，便于演示迟滞防抖
SCENARIOS = {
    "1": ("normal", 26.5, 58.0),
    "2": ("high_temp", 32.5, 60.0),
    "3": ("high_humi", 26.0, 82.0),
    "4": ("both", 33.0, 83.0),
}

# 场景名 -> (目标温度, 目标湿度)
TARGETS = {name: (tt, th) for _, (name, tt, th) in SCENARIOS.items()}


class T7Simulator:
    def __init__(self, host, port, period):
        self.host, self.port, self.period = host, port, period

        # ---- 节点侧 ----
        self.temp, self.humi, self.lux = 26.5, 58.0, 320
        self.occupancy = True
        self.node_online = True
        self.scenario = "normal"

        # ---- 网关侧 ----
        self.mode = "auto"
        self.servo, self.led = 0, "off"
        self.level = "normal"          # normal / watch / alarm（offline 单独判定）
        self.offline_ticks = 0
        self.params = {
            "temp_alarm": 30.0, "humi_alarm": 75.0,
            "temp_warn": 28.0, "humi_warn": 70.0,
            "temp_release": 27.0, "humi_release": 65.0,
        }

        self.client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2,
                                  client_id="t7-simulator-%d" % random.randint(0, 9999))
        self.client.on_connect = self.on_connect
        self.client.on_message = self.on_message

    # ---------- MQTT 回调 ----------
    def on_connect(self, client, userdata, flags, reason_code, properties):
        print("[MQTT] 已连接 %s:%d，订阅 %s/gateway/command" % (self.host, self.port, BASE))
        client.subscribe(BASE + "/gateway/command", qos=0)

    def on_disconnect(self, client, userdata, disconnect_flags, reason_code, properties):
        print("[MQTT] 连接断开，reason=%s" % reason_code)

    def on_message(self, client, userdata, msg):
        try:
            cmd = json.loads(msg.payload.decode("utf-8"))
        except Exception:
            print("[CMD] 无法解析: %r" % msg.payload)
            return
        self.handle_command(cmd)

    def publish(self, suffix, obj):
        topic = "%s/%s" % (BASE, suffix)
        self.client.publish(topic, json.dumps(obj, ensure_ascii=False), qos=0)
        print("[PUB] %s %s" % (topic, json.dumps(obj, ensure_ascii=False)))

    # ---------- 命令处理（App -> 网关） ----------
    def handle_command(self, cmd):
        c = cmd.get("cmd")
        if c == "set_mode":
            self.mode = cmd.get("mode", "auto")
            print("[CMD] 模式 -> %s" % self.mode)
            if self.mode == "auto":
                self.run_gateway(force=True)
        elif c == "set_led":
            if self.mode == "manual":
                self.led = cmd.get("state", "off")
                print("[CMD] LED -> %s（手动）" % self.led)
            else:
                print("[CMD] 忽略 set_led：当前为自动模式")
        elif c == "set_servo":
            if self.mode == "manual":
                self.servo = int(cmd.get("angle", 0))
                print("[CMD] 舵机 -> %d°（手动）" % self.servo)
            else:
                print("[CMD] 忽略 set_servo：当前为自动模式")
        elif c == "resume_auto":
            self.mode = "auto"
            print("[CMD] 恢复自动")
            self.run_gateway(force=True)
        elif c == "set_thresholds":
            for k in self.params:
                if k in cmd:
                    self.params[k] = float(cmd[k])
            print("[CMD] 阈值更新: %s" % self.params)
            if self.mode == "auto" and self.node_online:
                self.run_gateway(force=True)
            elif self.node_online:
                self.evaluate(self.temp, self.humi)
        else:
            print("[CMD] 未知命令: %s" % c)
        self.push_actuator()

    # ---------- 状态机（与 protocol.md 第5节一致，App/固件需同构实现） ----------
    def evaluate(self, t, h):
        p = self.params
        prev = self.level
        if self.level == "alarm":
            if t <= p["temp_release"] and h <= p["humi_release"]:
                self.level = "normal"
        else:
            if t >= p["temp_alarm"] or h >= p["humi_alarm"]:
                self.level = "alarm"
            elif t >= p["temp_warn"] or h >= p["humi_warn"]:
                self.level = "watch"
            else:
                self.level = "normal"
        return prev, self.level

    def run_gateway(self, force=False):
        prev, level = self.evaluate(self.temp, self.humi)
        if level == "alarm":
            self.led, self.servo = "fast", 90
        elif level == "watch":
            self.led, self.servo = "slow", 45
        else:
            self.led, self.servo = "off", 0
        if level == "alarm" and prev != "alarm":
            parts = []
            if self.temp >= self.params["temp_alarm"]:
                parts.append("温度 %.1f℃ ≥ %.0f℃" % (self.temp, self.params["temp_alarm"]))
            if self.humi >= self.params["humi_alarm"]:
                parts.append("湿度 %.1f%% ≥ %.0f%%" % (self.humi, self.params["humi_alarm"]))
            atype = ("both_high" if (self.temp >= self.params["temp_alarm"] and
                                     self.humi >= self.params["humi_alarm"])
                     else "temp_high" if self.temp >= self.params["temp_alarm"] else "humi_high")
            self.publish("gateway/alarm", {
                "type": atype, "value": self.temp if "temp" in atype else self.humi,
                "threshold": self.params["temp_alarm"] if "temp" in atype else self.params["humi_alarm"],
                "action": "LED快闪，舵机打开90°", "ts": int(time.time()),
            })
        elif prev == "alarm" and level != "alarm":
            self.publish("gateway/alarm", {
                "type": "recovered", "value": self.temp, "threshold": self.params["temp_release"],
                "action": "LED熄灭，舵机关闭", "ts": int(time.time()),
            })
        if force or level != prev:
            self.push_actuator()

    def push_actuator(self):
        level = self.level if self.node_online else "offline"
        self.publish("gateway/actuator", {
            "servo": self.servo, "led": self.led, "mode": self.mode,
            "level": level, "ts": int(time.time()),
        })

    # ---------- 主循环 ----------
    @staticmethod
    def step(cur, target, max_step):
        diff = target - cur
        return cur + max(min(diff, max_step), -max_step)

    def tick(self):
        ts = int(time.time())
        if self.node_online:
            self.offline_ticks = 0
            tt, th = TARGETS[self.scenario]
            self.temp = round(self.step(self.temp, tt, 0.4) + random.uniform(-0.1, 0.1), 1)
            self.humi = round(self.step(self.humi, th, 1.5) + random.uniform(-0.5, 0.5), 1)
            self.lux = max(0, self.lux + random.randint(-20, 20))
            self.publish("node01/telemetry", {
                "temp": self.temp, "humi": self.humi, "lux": self.lux,
                "occupancy": self.occupancy, "ts": ts,
            })
            self.publish("node01/status", {"online": True, "rssi": -40 - random.randint(0, 30), "fw": "0.1"})
            if self.mode == "auto":
                self.run_gateway()
            else:
                self.push_actuator()
        else:
            self.offline_ticks += 1
            if self.offline_ticks == 3:
                # 网关判离线：连续 3 个周期无数据
                self.led = "fast"
                self.publish("gateway/alarm", {
                    "type": "offline", "value": 0, "threshold": 0,
                    "action": "LED红灯快闪，舵机保持安全角度", "ts": int(time.time()),
                })
                self.push_actuator()

    def loop(self):
        while True:
            self.tick()
            time.sleep(self.period)

    # ---------- 交互 ----------
    def set_scenario(self, key):
        if key == "5":
            self.node_online = False
            self.offline_ticks = 0
            print("[SIM] 模拟节点离线（停止发送数据）")
        elif key == "6":
            self.node_online = True
            self.offline_ticks = 0
            print("[SIM] 节点恢复在线")
        elif key in SCENARIOS:
            self.scenario, _, _ = SCENARIOS[key]
            print("[SIM] 场景 -> %s（数据缓慢逼近目标，便于观察迟滞）" % self.scenario)

    def interactive(self):
        help_text = ("输入: 1正常 2高温 3高湿 4双超标 5离线 6在线 | "
                     "m手动 a自动 s状态 q退出")
        print(help_text)
        while True:
            try:
                line = input("> ").strip().lower()
            except EOFError:
                return
            if line == "q":
                print("退出")
                return
            elif line == "m":
                self.handle_command({"cmd": "set_mode", "mode": "manual"})
            elif line == "a":
                self.handle_command({"cmd": "resume_auto"})
            elif line == "s":
                print("temp=%.1f humi=%.1f online=%s mode=%s level=%s led=%s servo=%d" % (
                    self.temp, self.humi, self.node_online, self.mode,
                    self.level if self.node_online else "offline", self.led, self.servo))
            else:
                self.set_scenario(line)

    def run(self):
        self.client.connect(self.host, self.port, keepalive=30)
        self.client.loop_start()
        threading.Thread(target=self.loop, daemon=True).start()
        try:
            self.interactive()
        finally:
            self.client.disconnect()
            self.client.loop_stop()


def main():
    ap = argparse.ArgumentParser(description="T7 环境监测系统模拟器（节点+网关）")
    ap.add_argument("--host", default="broker.emqx.io", help="MQTT broker 地址")
    ap.add_argument("--port", type=int, default=1883)
    ap.add_argument("--period", type=int, default=5, help="采样周期（秒）")
    args = ap.parse_args()

    sim = T7Simulator(args.host, args.port, args.period)
    try:
        sim.run()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
