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
import mailer
import relay
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

PBKDF2_ITERS = 200_000
TOKEN_TTL = 30 * 24 * 3600
MAX_BODY = 96 * 1024
USER_RE = re.compile(r"^[a-z0-9_]{3,16}$")
FAIL_LIMIT = 8
FAIL_WINDOW = 300
EMAIL_RE = re.compile(r"^[^@\s]{1,64}@[^@\s]{1,255}\.[^@\s.]{2,24}$")
CODE_TTL = 600
CODE_TRIES = 5
MAIL_PER_HOUR = 3

# Conta Admin: só um hash caro e salgado do e-mail fica aqui (o e-mail em si nunca é gravado).
# Vira admin quem VERIFICAR (receber o código) esse e-mail. Pode ser trocado por STRIKE_ADMIN_HASH.
ADMIN_SALT = b"swawa:adminmail:v1"
ADMIN_EMAIL_HASH = "c9aaece31c35bf7986fe9f950ca334bf5a1b94f2d6f305124efaf4073b536241"

_lock = threading.Lock()
_fails = {}   # ip -> [timestamps]
_mail_hist = {}   # chave (user ou ip) -> [timestamps] de envios de código


def canon_email(e):
    """Minúsculas; no Gmail ignora pontos e +tag (mesma caixa de entrada)."""
    e = str(e).strip().lower()
    if not EMAIL_RE.match(e):
        return None
    local, dom = e.rsplit("@", 1)
    if dom in ("gmail.com", "googlemail.com"):
        dom = "gmail.com"
        local = local.split("+")[0].replace(".", "")
    return local + "@" + dom


def admin_hash(canon):
    return hashlib.pbkdf2_hmac("sha256", canon.encode(), ADMIN_SALT, 300_000).hex()


def is_admin_email(canon):
    want = os.environ.get("STRIKE_ADMIN_HASH", ADMIN_EMAIL_HASH)
    return hmac.compare_digest(admin_hash(canon), want)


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
        CREATE TABLE IF NOT EXISTS codes(
            user TEXT, kind TEXT, hash TEXT, email_hash TEXT, expires INTEGER, tries INTEGER DEFAULT 0,
            PRIMARY KEY(user, kind));
        CREATE TABLE IF NOT EXISTS stats(
            user TEXT PRIMARY KEY, matches INTEGER DEFAULT 0, wins INTEGER DEFAULT 0,
            draws INTEGER DEFAULT 0, points INTEGER DEFAULT 0);
        """)
        for col in ("email_hash TEXT", "role TEXT DEFAULT ''"):
            try:
                self.db.execute("ALTER TABLE users ADD COLUMN " + col)
            except sqlite3.OperationalError:
                pass
        self.db.commit()
        pep = os.path.join(os.path.dirname(path) or ".", "pepper")
        if not os.path.exists(pep):
            fd = os.open(pep, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
            with os.fdopen(fd, "wb") as f:
                f.write(secrets.token_bytes(32))
        with open(pep, "rb") as f:
            self.pepper = f.read()

    # ---- e-mail / códigos
    def email_key(self, canon):
        return hmac.new(self.pepper, canon.encode(), hashlib.sha256).hexdigest()

    def _code_hash(self, user, kind, code):
        return hmac.new(self.pepper, ("%s|%s|%s" % (user, kind, code)).encode(), hashlib.sha256).hexdigest()

    def email_owner(self, ekey):
        with _lock:
            r = self.db.execute("SELECT user FROM users WHERE email_hash=?", (ekey,)).fetchone()
        return r[0] if r else None

    def make_code(self, user, kind, ekey=""):
        code = "%06d" % secrets.randbelow(1_000_000)
        with _lock:
            self.db.execute("INSERT OR REPLACE INTO codes(user,kind,hash,email_hash,expires,tries) VALUES(?,?,?,?,?,0)",
                            (user, kind, self._code_hash(user, kind, code), ekey, int(time.time()) + CODE_TTL))
            self.db.commit()
        return code

    def use_code(self, user, kind, code):
        """Devolve (ok, email_hash). Cada código aceita no máximo CODE_TRIES tentativas e expira."""
        with _lock:
            r = self.db.execute("SELECT hash,email_hash,expires,tries FROM codes WHERE user=? AND kind=?", (user, kind)).fetchone()
            if r is None or r[2] < time.time() or r[3] >= CODE_TRIES:
                return False, ""
            if not hmac.compare_digest(r[0], self._code_hash(user, kind, str(code).strip())):
                self.db.execute("UPDATE codes SET tries=tries+1 WHERE user=? AND kind=?", (user, kind))
                self.db.commit()
                return False, ""
            self.db.execute("DELETE FROM codes WHERE user=? AND kind=?", (user, kind))
            self.db.commit()
            return True, r[1]

    def set_email(self, user, ekey, admin):
        with _lock:
            self.db.execute("UPDATE users SET email_hash=?, role=? WHERE user=?", (ekey, "admin" if admin else "", user))
            self.db.commit()

    def flags(self, user):
        with _lock:
            r = self.db.execute("SELECT email_hash,role FROM users WHERE user=?", (user,)).fetchone()
        return {"verified": bool(r and r[0]), "admin": bool(r and r[1] == "admin")}

    def set_password(self, user, pw):
        salt = secrets.token_bytes(16)
        digest = self._hash(pw, salt)
        with _lock:
            self.db.execute("UPDATE users SET salt=?, hash=? WHERE user=?", (salt, digest, user))
            self.db.execute("DELETE FROM tokens WHERE user=?", (user,))   # derruba todas as sessões
            self.db.commit()

    def email_of_user(self, user):
        with _lock:
            r = self.db.execute("SELECT email_hash FROM users WHERE user=?", (user,)).fetchone()
        return r[0] if r else None

    # ---- ranking
    def credit(self, results):
        """results: lista de (user, 'win'|'draw'|'loss')."""
        with _lock:
            for user, out in results:
                self.db.execute("INSERT OR IGNORE INTO stats(user) VALUES(?)", (user,))
                self.db.execute("UPDATE stats SET matches=matches+1, wins=wins+?, draws=draws+?, points=points+? WHERE user=?",
                                (1 if out == "win" else 0, 1 if out == "draw" else 0,
                                 3 if out == "win" else (1 if out == "draw" else 0), user))
            self.db.commit()

    def leaderboard(self, limit=50):
        with _lock:
            rows = self.db.execute(
                "SELECT s.user,u.name,s.matches,s.wins,s.draws,s.points,u.role FROM stats s JOIN users u ON u.user=s.user "
                "ORDER BY s.points DESC, s.wins DESC, s.matches ASC LIMIT ?", (limit,)).fetchall()
        return [{"user": r[0], "name": r[1], "matches": r[2], "wins": r[3], "draws": r[4], "points": r[5], "admin": r[6] == "admin"} for r in rows]

    def search(self, q, limit=8):
        q = re.sub(r"[^a-z0-9_]", "", q.lower())[:16]
        if len(q) < 2:
            return []
        with _lock:
            rows = self.db.execute("SELECT user,name,save FROM users WHERE user LIKE ? OR lower(name) LIKE ? ORDER BY user LIMIT ?",
                                   (q + "%", q + "%", limit)).fetchall()
        out = []
        for r in rows:
            try:
                xp = json.loads(r[2]).get("xp", 0)
            except ValueError:
                xp = 0
            out.append({"user": r[0], "name": r[1], "level": 1 + int((xp / 100.0) ** 0.5)})
        return out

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

    def _mail_limited(self, user):
        now = time.time()
        with _lock:
            for key in ("u:" + user, "i:" + self._ip()):
                lst = [t for t in _mail_hist.get(key, []) if now - t < 3600]
                _mail_hist[key] = lst
                if len(lst) >= MAIL_PER_HOUR * (2 if key.startswith("i:") else 1):
                    return True
            if len(_mail_hist) > 5000:
                for k in [k for k, v in _mail_hist.items() if not v or now - v[-1] > 3600]:
                    del _mail_hist[k]
            return False

    def _mail_mark(self, user):
        with _lock:
            for key in ("u:" + user, "i:" + self._ip()):
                _mail_hist.setdefault(key, []).append(time.time())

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
            return self._send(200, dict({"user": row[0], "name": row[1], "save": json.loads(row[2]), "updated": row[3]}, **STORE.flags(u)))
        if path == "/lb":
            return self._send(200, STORE.leaderboard())
        if path == "/search":
            q = parse_qs(urlparse(self.path).query).get("q", [""])[0]
            return self._send(200, STORE.search(q))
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
            return self._send(200, {"token": STORE.new_token(user), "user": user, "name": name, "save": {}, "updated": 0,
                                    "verified": False, "admin": False})
        if path == "/login":
            if self._limited():
                return self._send(429, {"error": "too_many"})
            user = str(d.get("user", "")).strip().lower()
            name = STORE.check(user, str(d.get("pass", ""))[:64]) if USER_RE.match(user) else None
            if name is None:
                self._fail()
                return self._send(401, {"error": "invalid"})
            row = STORE.get(user)
            return self._send(200, dict({"token": STORE.new_token(user), "user": user, "name": name,
                                         "save": json.loads(row[2]), "updated": row[3]}, **STORE.flags(user)))
        if path == "/email/send":
            u = self._auth()
            if not u:
                return self._send(401, {"error": "unauthorized"})
            canon = canon_email(d.get("email", ""))
            if canon is None:
                return self._send(400, {"error": "bad_email"})
            if not mailer.configured():
                return self._send(503, {"error": "mail_off"})
            if self._mail_limited(u):
                return self._send(429, {"error": "too_many"})
            ekey = STORE.email_key(canon)
            owner = STORE.email_owner(ekey)
            if owner is not None and owner != u:
                return self._send(409, {"error": "email_used"})
            code = STORE.make_code(u, "verify", ekey + (":A" if is_admin_email(canon) else ""))
            self._mail_mark(u)
            mailer.send(str(d.get("email", "")).strip(), "Strike Soccer - seu código",
                        "Seu código de verificação do Strike Soccer: %s\n\nVale por 10 minutos. "
                        "Se não foi você, ignore este e-mail." % code)
            return self._send(200, {"ok": True})
        if path == "/email/verify":
            u = self._auth()
            if not u:
                return self._send(401, {"error": "unauthorized"})
            if self._limited():
                return self._send(429, {"error": "too_many"})
            ok, ekey = STORE.use_code(u, "verify", d.get("code", ""))
            if not ok:
                self._fail()
                return self._send(400, {"error": "bad_code"})
            ekey, _, tag = ekey.partition(":")
            STORE.set_email(u, ekey, tag == "A")
            return self._send(200, dict({"ok": True}, **STORE.flags(u)))
        if path == "/reset/request":
            user = str(d.get("user", "")).strip().lower()
            canon = canon_email(d.get("email", ""))
            if not mailer.configured():
                return self._send(503, {"error": "mail_off"})
            if self._limited():
                return self._send(429, {"error": "too_many"})
            self._fail()   # conta no limite por IP (impede varredura)
            if USER_RE.match(user) and canon is not None and not self._mail_limited(user):
                have = STORE.email_of_user(user)
                if have and hmac.compare_digest(have, STORE.email_key(canon)):
                    code = STORE.make_code(user, "reset")
                    self._mail_mark(user)
                    mailer.send(str(d.get("email", "")).strip(), "Strike Soccer - redefinir senha",
                                "Código para redefinir sua senha do Strike Soccer: %s\n\nVale por 10 minutos. "
                                "Se não foi você, ignore este e-mail." % code)
            return self._send(200, {"ok": True})   # resposta igual com ou sem conta (não revela quem existe)
        if path == "/reset/confirm":
            user = str(d.get("user", "")).strip().lower()
            pw = str(d.get("pass", ""))
            if self._limited():
                return self._send(429, {"error": "too_many"})
            if len(pw) < 6 or len(pw) > 64:
                return self._send(400, {"error": "bad_pass"})
            ok, _ = STORE.use_code(user, "reset", d.get("code", "")) if USER_RE.match(user) else (False, "")
            if not ok:
                self._fail()
                return self._send(400, {"error": "bad_code"})
            STORE.set_password(user, pw)
            return self._send(200, {"ok": True})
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
    relay.AUTH = STORE.user_for
    relay.CREDIT = STORE.credit
    return ThreadingHTTPServer(("0.0.0.0", port), Handler)


if __name__ == "__main__":
    srv = make_server(int(os.environ.get("PORT", "8080")), os.environ.get("DATA_DIR", "./data"))
    print("Strike Soccer server ouvindo na porta", srv.server_address[1])
    srv.serve_forever()
