#!/usr/bin/env python3
"""Servidor de contas, progresso na nuvem e lista de salas públicas do Strike Soccer.

Só biblioteca padrão do Python (sem dependências). Dados em SQLite (DATA_DIR/strike.db).
  python3 strike_server.py            # porta 8080 (ou $PORT)
Use HTTPS na frente (Fly.io/Render/Railway/Caddy já fazem isso) — senhas viajam no corpo do POST.

Endpoints (JSON):
  GET  /health
  POST /register {user, pass, name}        -> {token, user, name, save}
  POST /login    {user, pass}              -> {token, user, name, save, updated}
  POST /save     (Bearer) {save:{...}}     -> {updated}
  GET  /me       (Bearer)                  -> {user, name, save, updated}
  GET  /profile/<user>                     -> perfil público (nome, título, bio, personalização, carreira)
  GET  /rooms                              lista de salas públicas (as que estão abertas no relay)
  GET  /ws?role=host|client&...            relay de partida por WebSocket (veja relay.py)
"""
import hashlib
import hmac
import json
import math
import os
import re
import secrets
import sqlite3
import threading
import time
import relay
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PBKDF2_ITERS = 200_000
TOKEN_TTL = 30 * 24 * 3600
MAX_BODY = 96 * 1024
USER_RE = re.compile(r"^[a-z0-9_]{3,16}$")
FAIL_LIMIT = 8
FAIL_WINDOW = 300

_lock = threading.Lock()
_fails = {}   # ip -> [timestamps]


class Store:
    def __init__(self, path):
        self.db = sqlite3.connect(path, check_same_thread=False)
        self.db.execute("PRAGMA journal_mode=WAL")
        self.db.executescript("""
        CREATE TABLE IF NOT EXISTS users(
            user TEXT PRIMARY KEY, name TEXT, salt BLOB, hash BLOB, created INTEGER,
            save TEXT DEFAULT '{}', updated INTEGER DEFAULT 0);
        CREATE TABLE IF NOT EXISTS tokens(
            th TEXT PRIMARY KEY, user TEXT, expires INTEGER);
        """)
        self.db.commit()

    @staticmethod
    def _hash(pw, salt):
        return hashlib.pbkdf2_hmac("sha256", pw.encode("utf-8"), salt, PBKDF2_ITERS)

    def register(self, user, pw, name):
        salt = secrets.token_bytes(16)
        digest = self._hash(pw, salt)   # PBKDF2 fora do lock (é lento)
        try:
            with _lock:
                self.db.execute("INSERT INTO users(user,name,salt,hash,created) VALUES(?,?,?,?,?)",
                                (user, name, salt, digest, int(time.time())))
                self.db.commit()
            return True
        except sqlite3.IntegrityError:
            return False

    def check(self, user, pw):
        with _lock:
            row = self.db.execute("SELECT salt,hash,name FROM users WHERE user=?", (user,)).fetchone()
        if row is None:
            self._hash(pw, b"0" * 16)   # tempo constante contra enumeração de usuários
            return None
        return row[2] if hmac.compare_digest(self._hash(pw, row[0]), row[1]) else None

    def new_token(self, user):
        tok = secrets.token_hex(32)
        with _lock:
            self.db.execute("DELETE FROM tokens WHERE expires<?", (int(time.time()),))
            self.db.execute("INSERT INTO tokens(th,user,expires) VALUES(?,?,?)",
                            (hashlib.sha256(tok.encode()).hexdigest(), user, int(time.time()) + TOKEN_TTL))
            # no máximo 5 sessões por usuário (apaga as mais antigas)
            self.db.execute("DELETE FROM tokens WHERE user=? AND th NOT IN "
                            "(SELECT th FROM tokens WHERE user=? ORDER BY expires DESC LIMIT 5)", (user, user))
            self.db.commit()
        return tok

    def user_for(self, tok):
        if not tok:
            return None
        with _lock:
            row = self.db.execute("SELECT user,expires FROM tokens WHERE th=?",
                                  (hashlib.sha256(tok.encode()).hexdigest(),)).fetchone()
        if row is None or row[1] < time.time():
            return None
        return row[0]

    def get(self, user):
        with _lock:
            return self.db.execute("SELECT user,name,save,updated FROM users WHERE user=?", (user,)).fetchone()

    def put_save(self, user, save_json, name):
        now = int(time.time())
        with _lock:
            self.db.execute("UPDATE users SET save=?, updated=?, name=? WHERE user=?", (save_json, now, name, user))
            self.db.commit()
        return now


STORE = None


def sanitize_save(d):
    """Aceita só chaves conhecidas, tipos simples e tamanho limitado (o cliente é não confiável)."""
    if not isinstance(d, dict):
        return None
    out = {}
    for k in ("coins", "xp"):
        v = d.get(k)
        if isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v):
            out[k] = max(0, min(int(v), 10_000_000))
    for k in ("unlocked", "qp", "qd", "career", "custom", "profile"):
        v = d.get(k)
        if isinstance(v, dict) and len(json.dumps(v)) < 24_000:
            out[k] = v
    for k in ("history", "friends"):
        v = d.get(k)
        if isinstance(v, list) and len(json.dumps(v)) < 24_000:
            out[k] = v
    sel = d.get("selected")
    if isinstance(sel, str) and len(sel) < 40:
        out["selected"] = sel
    return out


class Handler(BaseHTTPRequestHandler):
    server_version = "StrikeSoccer/1.0"
    timeout = 10   # corta conexões lentas (slow-loris)

    def log_message(self, fmt, *args):
        if os.environ.get("STRIKE_QUIET") != "1":
            super().log_message(fmt, *args)

    # ---- util
    def _ip(self):
        # Atrás de proxy (Fly/Render/Caddy) defina TRUST_PROXY=1; senão o cabeçalho é ignorado
        # (qualquer cliente poderia forjá-lo e burlar o limite de tentativas).
        if os.environ.get("TRUST_PROXY") == "1":
            fly = self.headers.get("Fly-Client-IP", "")
            if fly:
                return fly.strip()
            fwd = self.headers.get("X-Forwarded-For", "")
            if fwd:
                return fwd.split(",")[0].strip()
        return self.client_address[0]

    def _send(self, code, obj):
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Headers", "Content-Type, Authorization")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, DELETE, OPTIONS")
        self.end_headers()
        self.wfile.write(body)

    def _body(self):
        try:
            n = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            return None
        if n <= 0 or n > MAX_BODY:
            return None
        try:
            d = json.loads(self.rfile.read(n).decode("utf-8"))
        except (ValueError, UnicodeDecodeError, RecursionError):
            return None
        return d if isinstance(d, dict) else None

    def _auth(self):
        h = self.headers.get("Authorization", "")
        return STORE.user_for(h[7:] if h.startswith("Bearer ") else "")

    def _limited(self):
        now = time.time()
        with _lock:
            ip = self._ip()
            lst = [t for t in _fails.get(ip, []) if now - t < FAIL_WINDOW]
            if lst:
                _fails[ip] = lst
            else:
                _fails.pop(ip, None)
            if len(_fails) > 5000:   # nunca cresce sem limite
                for k in [k for k, v in _fails.items() if not v or now - v[-1] > FAIL_WINDOW]:
                    del _fails[k]
            return len(lst) >= FAIL_LIMIT

    def _fail(self):
        with _lock:
            _fails.setdefault(self._ip(), []).append(time.time())

    # ---- rotas
    def do_OPTIONS(self):
        self._send(204, {})

    def do_GET(self):
        path = self.path.split("?")[0]
        if path == "/health":
            return self._send(200, {"ok": True, "time": int(time.time())})
        if path == "/ws":
            return relay.handle(self)
        if path == "/rooms":
            return self._send(200, relay.public_rooms())
        if path == "/me":
            u = self._auth()
            if not u:
                return self._send(401, {"error": "unauthorized"})
            row = STORE.get(u)
            return self._send(200, {"user": row[0], "name": row[1], "save": json.loads(row[2]), "updated": row[3]})
        if path.startswith("/profile/"):
            row = STORE.get(path[9:].lower())
            if row is None:
                return self._send(404, {"error": "not_found"})
            sv = json.loads(row[2])
            prof = sv.get("profile", {})
            car = sv.get("career", {})
            return self._send(200, {"user": row[0], "name": row[1], "title": prof.get("title", "rookie"),
                                    "bio": str(prof.get("bio", ""))[:140], "custom": sv.get("custom", {}),
                                    "career": {k: car.get(k, 0) for k in ("matches", "wins", "draws", "losses", "goals", "assists")},
                                    "level": 1 + int((sv.get("xp", 0) / 100.0) ** 0.5)})
        self._send(404, {"error": "not_found"})

    def do_POST(self):
        path = self.path.split("?")[0]
        d = self._body()
        if d is None:
            return self._send(400, {"error": "bad_request"})
        if path == "/register":
            if self._limited():
                return self._send(429, {"error": "too_many"})
            user = str(d.get("user", "")).strip().lower()
            pw = str(d.get("pass", ""))
            name = str(d.get("name", user)).strip()[:16] or user
            if not USER_RE.match(user):
                return self._send(400, {"error": "bad_user"})
            if len(pw) < 6 or len(pw) > 64:
                return self._send(400, {"error": "bad_pass"})
            if not STORE.register(user, pw, name):
                self._fail()
                return self._send(409, {"error": "taken"})
            self._fail()   # cada cadastro conta no limite por IP (impede criar contas em massa)
            return self._send(200, {"token": STORE.new_token(user), "user": user, "name": name, "save": {}, "updated": 0})
        if path == "/login":
            if self._limited():
                return self._send(429, {"error": "too_many"})
            user = str(d.get("user", "")).strip().lower()
            name = STORE.check(user, str(d.get("pass", ""))[:64]) if USER_RE.match(user) else None
            if name is None:
                self._fail()
                return self._send(401, {"error": "invalid"})
            row = STORE.get(user)
            return self._send(200, {"token": STORE.new_token(user), "user": user, "name": name,
                                    "save": json.loads(row[2]), "updated": row[3]})
        if path == "/save":
            u = self._auth()
            if not u:
                return self._send(401, {"error": "unauthorized"})
            sv = sanitize_save(d.get("save"))
            if sv is None:
                return self._send(400, {"error": "bad_save"})
            name = str(d.get("name", "")).strip()[:16] or STORE.get(u)[1]
            return self._send(200, {"updated": STORE.put_save(u, json.dumps(sv, ensure_ascii=False), name)})
        self._send(404, {"error": "not_found"})

def make_server(port, data_dir):
    global STORE
    os.makedirs(data_dir, exist_ok=True)
    STORE = Store(os.path.join(data_dir, "strike.db"))
    return ThreadingHTTPServer(("0.0.0.0", port), Handler)


if __name__ == "__main__":
    srv = make_server(int(os.environ.get("PORT", "8080")), os.environ.get("DATA_DIR", "./data"))
    print("Strike Soccer server ouvindo na porta", srv.server_address[1])
    srv.serve_forever()
