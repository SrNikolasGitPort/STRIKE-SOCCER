"""Teste do servidor: python3 server/test_server.py (sem dependências)."""
import json
import os
import sys
import tempfile
import threading
import urllib.error
import urllib.request

sys.path.insert(0, os.path.dirname(__file__))
os.environ["STRIKE_QUIET"] = "1"
import strike_server as S  # noqa: E402

S.PBKDF2_ITERS = 2000   # rápido no teste
srv = S.make_server(0, tempfile.mkdtemp())
port = srv.server_address[1]
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{port}"
fails = 0
A = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"


def enc(ip, port):
    v = 0
    for p in ip.split("."):
        v = (v << 8) | int(p)
    v = (v << 16) | port
    out = ""
    for _ in range(10):
        out = A[v & 31] + out
        v >>= 5
    return out[:5] + "-" + out[5:]


ROOM = enc("127.0.0.1", 24565)


def call(method, path, body=None, token=None):
    req = urllib.request.Request(BASE + path, method=method, data=json.dumps(body).encode() if body is not None else None)
    req.add_header("Content-Type", "application/json")
    if token:
        req.add_header("Authorization", "Bearer " + token)
    try:
        with urllib.request.urlopen(req, timeout=5) as r:
            return r.status, json.loads(r.read())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")


def check(cond, msg):
    global fails
    print(("  ok   " if cond else "  FALHA ") + msg)
    if not cond:
        fails += 1


c, r = call("GET", "/health")
check(c == 200 and r["ok"], "health")
c, r = call("POST", "/register", {"user": "ab", "pass": "123456"})
check(c == 400, "usuário curto recusado")
c, r = call("POST", "/register", {"user": "nikolas_t", "pass": "123"})
check(c == 400, "senha curta recusada")
c, r = call("POST", "/register", {"user": "Teste_01", "pass": "segredo1", "name": "Teste"})
check(c == 200 and r["token"] and r["user"] == "teste_01", "registro ok (usuário em minúsculas)")
tok = r["token"]
c, r = call("POST", "/register", {"user": "teste_01", "pass": "outra123"})
check(c == 409, "usuário repetido recusado")
c, r = call("POST", "/login", {"user": "teste_01", "pass": "errada"})
check(c == 401, "senha errada recusada")
c, r = call("POST", "/login", {"user": "teste_01", "pass": "segredo1"})
check(c == 200 and r["token"] != tok, "login ok gera novo token")
tok2 = r["token"]
save = {"coins": 999, "xp": 400, "unlocked": {"isagi": True}, "custom": {"kit": "#FF0000", "skin": "#8B5A2B"},
        "profile": {"title": "striker", "bio": "oi"}, "career": {"matches": 3, "wins": 2}, "evil": {"x": 1}, "selected": "bachira"}
c, r = call("POST", "/save", {"save": save, "name": "Teste"}, tok2)
check(c == 200 and r["updated"] > 0, "salvar progresso")
c, r = call("POST", "/save", {"save": save})
check(c == 401, "salvar sem token recusado")
c, r = call("GET", "/me", None, tok)
check(c == 200 and r["save"]["coins"] == 999 and "evil" not in r["save"], "progresso volta no /me (chaves desconhecidas descartadas)")
c, r = call("GET", "/profile/teste_01")
check(c == 200 and r["custom"]["kit"] == "#FF0000" and r["name"] == "Teste", "perfil público com personalização")
c, r = call("POST", "/save", {"save": {"coins": 10**12}}, tok)
c, r = call("GET", "/me", None, tok)
check(r["save"]["coins"] == 10_000_000, "moedas limitadas")
c, r = call("GET", "/profile/naoexiste")
check(c == 404, "perfil inexistente 404")
c, r = call("POST", "/rooms", {"name": "Sala X", "code": ROOM, "size": 2, "players": 1, "host": "Teste", "friends": []})
check(c == 200, "registrar sala")
c, r = call("POST", "/rooms", {"name": "Falsa", "code": enc("8.8.8.8", 24565), "size": 2})
check(c == 403, "sala apontando para IP de outra pessoa recusada")
c, r = call("POST", "/rooms", {"name": "x", "code": ROOM, "size": "abc"})
check(c == 400, "tamanho inválido não derruba o servidor")
c, r = call("POST", "/save", {"save": {"coins": float("nan")}}, tok)
check(c == 200, "NaN em moedas não derruba o servidor")
c, r = call("POST", "/rooms", {"code": "invalido"})
check(c == 400, "código de sala inválido recusado")
c, r = call("GET", "/rooms")
check(c == 200 and len(r) == 1 and r[0]["code"] == ROOM and "seen" not in r[0], "listar salas")
c, r = call("DELETE", "/rooms/" + ROOM)
c, r = call("GET", "/rooms")
check(r == [], "remover sala")
S._fails.clear()
for _ in range(S.FAIL_LIMIT + 1):
    c, r = call("POST", "/login", {"user": "teste_01", "pass": "x"})
check(c == 429, "bloqueio após muitas tentativas")
srv.shutdown()
print("Servidor: %s" % ("OK" if fails == 0 else "%d falha(s)" % fails))
sys.exit(1 if fails else 0)
