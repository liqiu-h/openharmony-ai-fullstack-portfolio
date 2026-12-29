import socket
import json
import random
from datetime import datetime
from typing import Dict, Any

from dbUtils import DBUtils

# 6 位病人的姓名（2~4 个中文字符）
NAMES = ['张伟', '李秀英', '王强', '刘敏', '陈建国', '赵丽']


class SimpleServer:
    def __init__(self, host: str, port: int, db_name: str):
        """
        初始化服务器。
        :param host: 服务器地址
        :param port: 服务器端口
        :param db_name: 数据库文件名
        """
        self.host = host
        self.port = port
        self.server_socket = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        # 重启服务器时端口可能还没释放，加这一行避免 "Address already in use"
        self.server_socket.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.db_manager = DBUtils(db_name)

    def start(self):
        """启动服务器，监听客户端请求。"""
        self.server_socket.bind((self.host, self.port))
        self.server_socket.listen(5)
        print(f"服务器已启动，监听 {self.host}:{self.port}...")
        self.db_manager.connect()  # 启动时连接数据库
        self.init_data()           # 建表 + 第一次启动时造数据
        self.print_ip()

        while True:
            client_socket, address = self.server_socket.accept()
            print(f"收到来自 {address} 的连接。")
            try:
                self.handle_client(client_socket)
            finally:
                client_socket.close()

    def init_data(self):
        """
        建表，并且第一次启动时写入测试数据。
        数据就保存在服务器这边的 data.db 里（不是写在 App 里）。
        """
        # users 表：第 0 列 id，第 1 列 account，第 2 列 password，第 3 列 name，第 4 列 role
        self.db_manager.create_table(
            'users',
            'id INTEGER PRIMARY KEY AUTOINCREMENT, account TEXT, password TEXT, '
            'name TEXT, role TEXT')

        # health_data 表：第 0 列 bed，第 1 列 name，第 2 列 gender，第 3 列 age，
        # 第 4 列 sbp（高压），第 5 列 dbp（低压），第 6 列 glu（血糖），
        # 第 7 列 spo2（血氧），第 8 列 time（测量时间）
        self.db_manager.create_table(
            'health_data',
            'bed INTEGER PRIMARY KEY, name TEXT, gender TEXT, age INTEGER, '
            'sbp INTEGER, dbp INTEGER, glu REAL, spo2 INTEGER, time TEXT')

        # 没有账号就写两个测试账号
        if len(self.db_manager.query('SELECT * FROM users')) == 0:
            self.db_manager.insert('users', (1, 'doctor', '123456', '王医生', 'doctor'))
            self.db_manager.insert('users', (2, 'nurse', '123456', '李护士', 'nurse'))
            print('已写入测试账号：doctor / 123456')

        # 没有病人数据就随机造 6 位病人的数据
        if len(self.db_manager.query('SELECT * FROM health_data')) == 0:
            now = datetime.now().strftime('%Y-%m-%d %H:%M:%S')
            for i in range(6):
                bed = i + 1
                name = NAMES[i]
                gender = '男' if i % 2 == 0 else '女'
                age = random.randint(40, 85)

                # 第 1 位和第 4 位病人故意超标，方便看异常弹窗
                if i == 0 or i == 3:
                    sbp = random.randint(145, 170)
                    dbp = random.randint(95, 110)
                    glu = round(random.uniform(7.6, 10.0), 1)
                    spo2 = random.randint(85, 93)
                else:
                    sbp = random.randint(100, 135)
                    dbp = random.randint(62, 85)
                    glu = round(random.uniform(4.5, 6.8), 1)
                    spo2 = random.randint(96, 100)

                self.db_manager.insert('health_data',
                                       (bed, name, gender, age, sbp, dbp, glu, spo2, now))
            print('已写入 6 位病人的健康数据（1 床和 4 床是超标数据）')

    def print_ip(self):
        """打印本机 IP，方便填到 App 里"""
        print('=' * 56)

        # 和手机通信用的那张网卡的 IP（系统会选能上外网的那张）
        my_ip = self.get_local_ip()
        print('手机 / 模拟器要填的 IP：' + my_ip)

        # 把所有网卡的 IP 都列出来，填错了可以对照
        print('本机所有 IP（上面那个连不上就换一个试）：')
        for ip in self.get_all_ips():
            print('    ' + ip)

        print('端口：' + str(self.port))
        print('数据库文件：' + self.db_manager.db_name + '    （数据都在这里）')
        print('=' * 56)

    def get_local_ip(self) -> str:
        """取本机对外的那张网卡的 IP"""
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            # 这里不会真的发包，只是让系统告诉我们出口网卡是哪个
            s.connect(('8.8.8.8', 80))
            return s.getsockname()[0]
        except OSError:
            return '127.0.0.1'
        finally:
            s.close()

    def get_all_ips(self) -> list:
        """列出本机所有 IPv4 地址"""
        try:
            return socket.gethostbyname_ex(socket.gethostname())[2]
        except OSError:
            return ['127.0.0.1']

    def handle_client(self, client_socket: socket.socket):
        """处理客户端请求。"""
        try:
            # 调试用：先看"收到多少字节"，再解码。字节数才是两端口径一致的东西
            raw = client_socket.recv(1024)
            print(f"收到 {len(raw)} 字节")
            data = raw.decode('utf-8', errors='ignore')
            if len(data) == 0:
                return
            print(f"收到数据: {data}")
            request = json.loads(data)
            response = self.process_request(request)
            body = json.dumps(response).encode('utf-8')
            client_socket.sendall(body)
            # 调试用：回包到底发了多少字节
            print(f"回包 {len(body)} 字节")
        except Exception as e:
            # 手机浏览器、端口扫描工具发来的不是 JSON，这里兜住，别让服务器崩掉
            print(f"这条请求看不懂，已忽略：{e}")

    def process_request(self, request: Dict[str, Any]) -> Dict[str, Any]:
        """处理客户端请求并返回响应。"""
        try:
            action = request.get("action")
            if action == "create_table":
                table_name = request["table_name"]
                schema = request["schema"]
                self.db_manager.create_table(table_name, schema)
                return {"status": "success", "message": f"Table {table_name} created."}

            elif action == "insert":
                table_name = request["table_name"]
                values = tuple(request["values"])
                self.db_manager.insert(table_name, values)
                return {"status": "success", "message": "Data inserted successfully."}

            elif action == "query":
                query = request["query"]
                results = self.db_manager.query(query)
                return {"status": "success", "data": results}

            else:
                return {"status": "error", "message": "Unsupported action."}

        except Exception as e:
            return {"status": "error", "message": str(e)}

    def stop(self):
        """停止服务器并关闭数据库连接。"""
        self.db_manager.close()
        self.server_socket.close()
        print("服务器已关闭。")


if __name__ == "__main__":
    # 绑 0.0.0.0 才能让手机 / 模拟器连上，只绑 127.0.0.1 只有本机能连
    server = SimpleServer("0.0.0.0", 4120, 'data.db')
    server.start()
