"""Relay de partidas por WebSocket (RFC 6455 mínimo, só biblioteca padrão).

O jogo é host-cliente: o HOST simula tudo e os clientes mandam entradas. Aqui o servidor só
retransmite os pacotes entre o host e os clientes de UMA sala, então ninguém precisa abrir porta —
funciona de celular para celular, em dados móveis, atrás de CGNAT. Tudo passa por wss:// (mesma porta
HTTPS do servidor).

Conexão:  wss://HOST/ws?role=host&name=Sala&size=2&public=1&host=Apelido&token=SESSAO
          wss://HOST/ws?role=client&code=ABC234&token=SESSAO   (token opcional: liga a partida à conta, p/ ranking)
Mensagens (binárias), primeiro byte = tipo:
  servidor -> cliente
    1 WELCOME  [i32le seu_id][código utf8]        (host é sempre id 1; clientes 2, 3, ...)
    2 DATA     [i32le de][bytes]                  pacote de jogo vindo de outro peer
    3 JOIN     [i32le id]                         (só para o host) alguém entrou
    4 LEAVE    [i32le id]                         (só para o host) alguém saiu
    5 PONG     [bytes]                          eco do PING (medir latência até o servidor)
    6 ERROR    [motivo utf8]                    no_room | full | started | busy | rate | host_left
  (inteiros i32le = little-endian, como o Godot grava)
  cliente -> servidor
    2 DATA     [i32le alvo][bytes]                cliente: sempre vai para o host
                                                host: alvo 0 = todos, >0 = esse cliente, <0 = todos menos |alvo|
    5 PING     [bytes]
    8 INFO     {"locked": true|false}           (host) sala trancada = partida em andamento
    9 KICK     [i32le id]                       (host) expulsa um cliente
   10 RESULT   {"score":[a,b],"teams":{"id":0|1}}  (host) placar final; vale ranking só se o servidor aceitar
"""
import socket
import base64
import hashlib
import json
import secrets
import struct
import threading
import time
from urllib.parse import parse_qs, urlparse

GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
MAX_FRAME = 65535
MAX_ROOMS = 300
MAX_ROOMS_PER_IP = 3
MAX_CONNS_PER_IP = 12
IDLE_TIMEOUT = 40
MSG_RATE = 400   # mensagens por segundo por conexão

S_WELCOME, S_DATA, S_JOIN, S_LEAVE, S_PONG, S_ERROR = 1, 2, 3, 4, 5, 6
C_DATA, C_PING, C_INFO, C_KICK, C_RESULT = 2, 5, 8, 9, 10

# Ligados pelo strike_server: AUTH(token)->usuário ou None; CREDIT([(usuário, win|draw|loss)]).
AUTH = lambda tok: None
CREDIT = lambda results: None
LB_MIN_SECS = float(__import__("os").environ.get("LB_MIN_SECS", "60"))   # partida mais curta que isso não vale ranking
LB_MIN_IPS = int(__import__("os").environ.get("LB_MIN_IPS", "2"))       # jogadores de pelo menos N IPs diferentes

_lock = threading.Lock()
rooms = {}
_conns_per_ip = {}


class Conn:
    def __init__(self, sock, rfile, ip):
        self.sock = sock
        self.rfile = rfile
        self.ip = ip
        self.lock = threading.Lock()
        self.alive = True
        self.id = 0
        self.user = None
        self.tokens = float(MSG_RATE)
        self.t = time.time()

    def frame(self, opcode, payload):
        n = len(payload)
        if n < 126:
            head = struct.pack("!BB", 0x80 | opcode, n)
        elif n < 65536:
            head = struct.pack("!BBH", 0x80 | opcode, 126, n)
        else:
            head = struct.pack("!BBQ", 0x80 | opcode, 127, n)
        return head + payload

    def send(self, payload, opcode=0x2):
        if not self.alive:
            return False
        try:
            with self.lock:
                self.sock.sendall(self.frame(opcode, payload))
            return True
        except OSError:
            self.alive = False
            return False

    def close(self):
        if self.alive:
            try:
                with self.lock:
                    self.sock.sendall(self.frame(0x8, b""))
            except OSError:
                pass
        self.alive = False
        try:
            self.sock.shutdown(2)
        except OSError:
            pass


class Room:
    def __init__(self, code, name, public, size, host_name, host, ip, fc=""):
        self.code = code
        self.name = name
        self.public = public
        self.size = size
        self.host_name = host_name
        self.fc = fc
        self.host = host
        self.ip = ip
        self.clients = {}
        self.next_id = 2
        self.locked = False
        self.locked_at = 0.0
        self.result_done = False
        self.created = time.time()


def _read_exact(rfile, n):
    buf = b""
    while len(buf) < n:
        chunk = rfile.read(n - len(buf))
        if not chunk:
            raise EOFError
        buf += chunk
    return buf


def read_frame(rfile):
    """Lê uma mensagem completa (junta fragmentos). Devolve (opcode, bytes)."""
    data = b""
    first_op = None
    while True:
        b1, b2 = _read_exact(rfile, 2)
        fin = b1 & 0x80
        op = b1 & 0x0F
        ln = b2 & 0x7F
        if ln == 126:
            ln = struct.unpack("!H", _read_exact(rfile, 2))[0]
        elif ln == 127:
            ln = struct.unpack("!Q", _read_exact(rfile, 8))[0]
        if ln > MAX_FRAME:
            raise ValueError("frame grande demais")
        mask = _read_exact(rfile, 4) if b2 & 0x80 else None
        payload = _read_exact(rfile, ln) if ln else b""
        if mask and ln:
            m = (mask * (ln // 4 + 1))[:ln]
            payload = (int.from_bytes(payload, "big") ^ int.from_bytes(m, "big")).to_bytes(ln, "big")
        if op >= 0x8:   # controle: nunca fragmentado
            return op, payload
        if first_op is None:
            first_op = op
        data += payload
        if len(data) > MAX_FRAME:
            raise ValueError("mensagem grande demais")
        if fin:
            return first_op, data


def public_rooms():
    with _lock:
        return [{"name": r.name, "code": r.code, "size": r.size, "players": 1 + len(r.clients),
                 "host": r.host_name, "hostuser": r.host.user or "", "locked": r.locked}
                for r in rooms.values() if r.public and not r.locked and r.host.alive]


def _new_code():
    while True:
        c = "".join(secrets.choice(ALPHABET) for _ in range(6))
        if c not in rooms:
            return c


def handle(h):
    try:
        h.connection.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)   # sem atraso de Nagle: pacotes pequenos saem na hora
    except OSError:
        pass
    """Chamado pelo Handler.do_GET para /ws. Roda na thread da conexão até ela fechar."""
    key = h.headers.get("Sec-WebSocket-Key", "")
    if "websocket" not in h.headers.get("Upgrade", "").lower() or not key:
        return h._send(426, {"error": "upgrade_required"})
    ip = h._ip()
    with _lock:
        if _conns_per_ip.get(ip, 0) >= MAX_CONNS_PER_IP:
            busy = True
        else:
            busy = False
            _conns_per_ip[ip] = _conns_per_ip.get(ip, 0) + 1
    if busy:
        return h._send(429, {"error": "too_many"})
    accept = base64.b64encode(hashlib.sha1((key + GUID).encode()).digest()).decode()
    h.wfile.write(("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                   "Sec-WebSocket-Accept: %s\r\n\r\n" % accept).encode())
    h.wfile.flush()
    h.close_connection = True
    h.connection.settimeout(IDLE_TIMEOUT)
    conn = Conn(h.connection, h.rfile, ip)
    q = {k: v[0] for k, v in parse_qs(urlparse(h.path).query).items()}
    conn.user = AUTH(q.get("token", ""))
    room = None
    try:
        room = _join_or_create(conn, q)
        if room is None:
            return
        _loop(conn, room)
    except (EOFError, OSError, ValueError, struct.error):
        pass
    finally:
        _leave(conn, room)
        with _lock:
            _conns_per_ip[ip] = max(0, _conns_per_ip.get(ip, 1) - 1)
        conn.close()


def _error(conn, reason):
    conn.send(bytes([S_ERROR]) + reason.encode())
    time.sleep(0.5)   # dá tempo do cliente ler o motivo antes do fechamento
    conn.close()
    return None


def _join_or_create(conn, q):
    role = q.get("role", "")
    if role == "host":
        try:
            size = max(1, min(int(q.get("size", "2")), 4))
        except ValueError:
            size = 2
        name = (q.get("name", "Sala") or "Sala")[:24]
        host_name = (q.get("host", "?") or "?")[:16]
        with _lock:
            mine = sum(1 for r in rooms.values() if r.ip == conn.ip)
            if len(rooms) >= MAX_ROOMS or mine >= MAX_ROOMS_PER_IP:
                return _error(conn, "busy")
            conn.id = 1
            room = Room(_new_code(), name, q.get("public", "0") == "1", size, host_name, conn, conn.ip,
                        "")
            rooms[room.code] = room
        conn.send(bytes([S_WELCOME]) + struct.pack("<i", 1) + room.code.encode())
        return room
    if role == "client":
        code = q.get("code", "").upper().replace("-", "").strip()
        with _lock:
            room = rooms.get(code)
            if room is None or not room.host.alive:
                return _error(conn, "no_room")
            if room.locked:
                return _error(conn, "started")
            if 1 + len(room.clients) >= room.size * 2:
                return _error(conn, "full")
            conn.id = room.next_id
            room.next_id += 1
            room.clients[conn.id] = conn
        conn.send(bytes([S_WELCOME]) + struct.pack("<i", conn.id) + code.encode())
        room.host.send(bytes([S_JOIN]) + struct.pack("<i", conn.id))
        return room
    return _error(conn, "bad_request")


def _loop(conn, room):
    while conn.alive:
        op, payload = read_frame(conn.rfile)
        if op == 0x8:
            return
        if op == 0x9:
            conn.send(payload, 0xA)
            continue
        if op not in (0x1, 0x2) or not payload:
            continue
        now = time.time()
        conn.tokens = min(float(MSG_RATE), conn.tokens + (now - conn.t) * MSG_RATE) - 1.0
        conn.t = now
        if conn.tokens < 0:
            _error(conn, "rate")
            return
        kind = payload[0]
        body = payload[1:]
        if kind == C_PING:
            conn.send(bytes([S_PONG]) + body)
        elif kind == C_DATA and len(body) >= 4:
            target = struct.unpack("<i", body[:4])[0]
            data = body[4:]
            if conn.id == 1:
                msg = bytes([S_DATA]) + struct.pack("<i", 1) + data
                with _lock:
                    clients = dict(room.clients)
                for cid, c in clients.items():
                    if target == 0 or target == cid or (target < 0 and cid != -target):
                        c.send(msg)
            else:
                room.host.send(bytes([S_DATA]) + struct.pack("<i", conn.id) + data)
        elif kind == C_KICK and conn.id == 1 and len(body) >= 4:
            with _lock:
                victim = room.clients.get(struct.unpack("<i", body[:4])[0])
            if victim is not None:
                _error(victim, "kicked")
        elif kind == C_INFO and conn.id == 1:
            try:
                lock = bool(json.loads(body.decode()).get("locked", False))
            except (ValueError, UnicodeDecodeError, AttributeError):
                continue
            if lock and not room.locked:
                room.locked_at = time.time()
                room.result_done = False
            room.locked = lock
        elif kind == C_RESULT and conn.id == 1:
            _result(room, body)


def _result(room, body):
    """O host informa o placar no fim da partida; o servidor só credita o ranking se fizer sentido
    (uma vez por partida, tempo mínimo, pelo menos 2 contas de IPs diferentes presentes na sala)."""
    try:
        d = json.loads(body.decode())
        sc = [max(0, min(int(d["score"][0]), 30)), max(0, min(int(d["score"][1]), 30))]
        teams = {int(k): int(v) for k, v in dict(d["teams"]).items()}
    except (ValueError, KeyError, TypeError, IndexError, UnicodeDecodeError):
        return
    with _lock:
        if not room.locked or room.result_done or time.time() - room.locked_at < LB_MIN_SECS:
            return
        present = {1: room.host}
        present.update(room.clients)
        users = {}
        ips = set()
        for pid, c in present.items():
            if pid in teams and teams[pid] in (0, 1) and c.user and c.user not in users:
                users[c.user] = teams[pid]
                ips.add(c.ip)
        if len(users) < 2 or len(ips) < LB_MIN_IPS or len(set(users.values())) < 2:
            return   # precisa haver os dois times com contas logadas
        room.result_done = True
    results = []
    for user, team in users.items():
        mine, other = sc[team], sc[1 - team]
        results.append((user, "win" if mine > other else ("draw" if mine == other else "loss")))
    CREDIT(results)


def _leave(conn, room):
    if room is None:
        return
    if conn.id == 1:
        with _lock:
            rooms.pop(room.code, None)
            clients = list(room.clients.values())
            room.clients.clear()
        for c in clients:
            c.send(bytes([S_ERROR]) + b"host_left")
            c.close()
    elif conn.id:
        with _lock:
            gone = room.clients.pop(conn.id, None)
        if gone is not None:
            room.host.send(bytes([S_LEAVE]) + struct.pack("<i", conn.id))
