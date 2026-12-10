"""Teste do servidor: python3 server/test_server.py (sem dependências)."""
import json
import os
import time
import sys
import tempfile
import threading
import urllib.error
import urllib.request

sys.path.insert(0, os.path.dirname(__file__))
os.environ["STRIKE_QUIET"] = "1"
os.environ["MAIL_TEST"] = "1"
import strike_server as S  # noqa: E402

S.PBKDF2_ITERS = 2000   # rápido no teste
FAKE_ADMIN = "dono.teste+x@gmail.com"   # e-mail fictício só do teste
os.environ["STRIKE_ADMIN_HASH"] = S.admin_hash(S.canon_email(FAKE_ADMIN))
S.relay.LB_MIN_SECS = 0.0
S.relay.LB_MIN_IPS = 1
srv = S.make_server(0, tempfile.mkdtemp())
port = srv.server_address[1]
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{port}"
fails = 0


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

# ------------------------------------------------------------------ relay (WebSocket)
import base64, socket, struct  # noqa: E402,E401


class WS:
    def __init__(self, query):
        self.s = socket.create_connection(("127.0.0.1", port), timeout=5)
        key = base64.b64encode(os.urandom(16)).decode()
        self.s.sendall(("GET /ws?%s HTTP/1.1\r\nHost: x\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                        "Sec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\n\r\n" % (query, key)).encode())
        self.f = self.s.makefile("rb")
        line = self.f.readline()
        self.ok = b"101" in line
        while self.f.readline() not in (b"\r\n", b""):
            pass

    def send(self, payload):
        n = len(payload)
        mask = os.urandom(4)
        head = bytes([0x82]) + (bytes([0x80 | n]) if n < 126 else bytes([0x80 | 126]) + struct.pack("!H", n)) + mask
        self.s.sendall(head + bytes(b ^ mask[i % 4] for i, b in enumerate(payload)))

    def recv(self):
        try:
            op, data = S.relay.read_frame(self.f)
        except (EOFError, OSError):
            return None
        return None if op == 8 else data

    def close(self):
        try:
            self.s.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass
        self.s.close()


h = WS("role=host&name=Sala%20X&size=2&public=1&host=Teste")
w = h.recv()
check(h.ok and w[0] == 1 and struct.unpack("<i", w[1:5])[0] == 1, "host conectou e recebeu WELCOME (id 1)")
code = w[5:].decode()
check(len(code) == 6, "código de sala automático de 6 letras (%s)" % code)
c, r = call("GET", "/rooms")
check(c == 200 and len(r) == 1 and r[0]["code"] == code and r[0]["players"] == 1, "sala pública aparece na lista")
g = WS("role=client&code=" + code.lower())
w = g.recv()
cid = struct.unpack("<i", w[1:5])[0]
check(w[0] == 1 and cid == 2, "cliente entrou (id 2) com código em minúsculas")
j = h.recv()
check(j[0] == 3 and struct.unpack("<i", j[1:5])[0] == 2, "host foi avisado da entrada")
g.send(bytes([2]) + struct.pack("<i", 1) + b"oi host")
d = h.recv()
check(d[0] == 2 and struct.unpack("<i", d[1:5])[0] == 2 and d[5:] == b"oi host", "pacote cliente -> host chega com o id do remetente")
h.send(bytes([2]) + struct.pack("<i", 0) + b"para todos")
d = g.recv()
check(d[0] == 2 and struct.unpack("<i", d[1:5])[0] == 1 and d[5:] == b"para todos", "broadcast host -> clientes")
g2 = WS("role=client&code=" + code)
w2 = g2.recv()
h.recv()
h.send(bytes([2]) + struct.pack("<i", -2) + b"menos o 2")
d3 = g2.recv()
check(d3 is not None and d3[5:] == b"menos o 2", "alvo negativo = todos menos um (recebeu o 3)")
h.send(bytes([2]) + struct.pack("<i", 2) + b"so o 2")
check(g.recv()[5:] == b"so o 2", "alvo positivo = só aquele cliente (o 2 não recebeu o 'menos o 2')")
g.send(bytes([5]) + b"abc")
check(g.recv() == bytes([5]) + b"abc", "PING é ecoado (PONG)")
g3 = WS("role=client&code=" + code)
check(g3.recv()[0] == 1, "4º jogador (2v2) entra")
h.recv()
g6 = WS("role=client&code=" + code)
e = g6.recv()
check(e is not None and e[0] == 6 and e[1:] == b"full", "sala cheia recusa o 5º")
g6.close()
g3.close()
h.recv()   # LEAVE do 4
g4 = WS("role=client&code=ZZZZZZ")
e = g4.recv()
check(e is not None and e[0] == 6 and e[1:] == b"no_room", "sala inexistente recusada")
g4.close()
h.send(bytes([8]) + b'{"locked": true}')
time.sleep(0.2)
c, r = call("GET", "/rooms")
check(r == [], "sala trancada (partida) some da lista")
g5 = WS("role=client&code=" + code)
e = g5.recv()
check(e is not None and e[0] == 6 and e[1:] == b"started", "entrada em partida em andamento recusada")
g5.close()
g2.close()
g.close()
j = h.recv()
while j is not None and j[0] != 4:
    j = h.recv()
check(j is not None and j[0] == 4, "host é avisado quando um cliente sai")
h.close()
time.sleep(0.3)
check(S.relay.rooms == {}, "sala removida quando o host sai")

# ------------------------------------------------------------------ e-mail, admin, redefinir senha
S._fails.clear()
S._mail_hist.clear()
check(S.canon_email("A.B+c@Gmail.com") == "ab@gmail.com" and S.canon_email("lixo") is None, "e-mail normalizado (Gmail ignora pontos e +tag)")
c, r = call("POST", "/register", {"user": "dono", "pass": "senha123", "name": "Dono"})
dtok = r["token"]
check(r["admin"] is False and r["verified"] is False, "conta nova não é admin nem verificada")
c, r = call("POST", "/email/send", {"email": "isso nao e email"}, dtok)
check(c == 400, "e-mail inválido recusado")
c, r = call("POST", "/email/send", {"email": FAKE_ADMIN})
check(c == 401, "enviar código exige login")
c, r = call("POST", "/email/send", {"email": FAKE_ADMIN}, dtok)
check(c == 200 and len(S.mailer.OUTBOX) == 1 and S.mailer.OUTBOX[-1][0] == FAKE_ADMIN, "código enviado por e-mail")
code = S.mailer.OUTBOX[-1][2].split(": ")[1][:6]
c, r = call("POST", "/email/verify", {"code": "000000" if code != "000000" else "111111"}, dtok)
check(c == 400, "código errado recusado")
c, r = call("POST", "/email/verify", {"code": code}, dtok)
check(c == 200 and r["verified"] and r["admin"], "e-mail verificado: conta vira admin")
c, r = call("GET", "/me", None, dtok)
check(r["admin"] is True and "email" not in json.dumps(r).lower().replace("verified", ""), "/me mostra admin e não devolve o e-mail")
c, r = call("POST", "/login", {"user": "dono", "pass": "senha123"})
check(r["admin"] is True, "login devolve admin")
c, r = call("POST", "/register", {"user": "copia", "pass": "senha123"})
ctok = r["token"]
c, r = call("POST", "/email/send", {"email": "Dono.Teste@gmail.com"}, ctok)
check(c == 409, "mesmo e-mail (variação) não vale em outra conta")
c, r = call("POST", "/register", {"user": "comum", "pass": "senha123", "name": "Comum"})
mtok = r["token"]
c, r = call("POST", "/email/send", {"email": "comum@example.com"}, mtok)
code = S.mailer.OUTBOX[-1][2].split(": ")[1][:6]
c, r = call("POST", "/email/verify", {"code": code}, mtok)
check(c == 200 and r["verified"] and not r["admin"], "e-mail comum verifica, mas não é admin")
for _ in range(S.MAIL_PER_HOUR):
    c, r = call("POST", "/email/send", {"email": "comum@example.com"}, mtok)
check(c == 429, "limite de envios de código por hora")
c, r = call("POST", "/email/send", {"email": "comum@example.com"}, ctok)
S._fails.clear()
c, r = call("POST", "/reset/request", {"user": "comum", "email": "outro@example.com"})
n = len(S.mailer.OUTBOX)
check(c == 200, "pedido de redefinição sempre responde igual")
S._mail_hist.clear()
c, r = call("POST", "/reset/request", {"user": "comum", "email": "comum@example.com"})
check(len(S.mailer.OUTBOX) == n + 1, "só o e-mail certo recebe o código (e-mail errado não gera envio)")
rc = S.mailer.OUTBOX[-1][2].split(": ")[1][:6]
c, r = call("POST", "/reset/confirm", {"user": "comum", "code": "x", "pass": "novasenha"})
check(c == 400, "redefinição com código errado recusada")
c, r = call("POST", "/reset/confirm", {"user": "comum", "code": rc, "pass": "novasenha"})
check(c == 200, "senha redefinida com o código")
c, r = call("POST", "/login", {"user": "comum", "pass": "senha123"})
check(c == 401, "senha antiga não funciona mais")
c, r = call("POST", "/login", {"user": "comum", "pass": "novasenha"})
check(c == 200, "senha nova funciona")
c, r = call("GET", "/me", None, mtok)
check(c == 401, "sessões antigas derrubadas após redefinir")

# ------------------------------------------------------------------ busca e ranking
c, r = call("GET", "/search?q=do")
check(c == 200 and any(x["user"] == "dono" for x in r), "busca de jogadores por nome de usuário")
c, r = call("GET", "/search?q=%25")
check(c == 200 and r == [], "busca com curinga não lista todo mundo")
S._fails.clear()
toks = {}
for u in ("jog1", "jog2"):
    c, r = call("POST", "/register", {"user": u, "pass": "senha123", "name": u.upper()})
    toks[u] = r["token"]
a = WS("role=host&name=R&size=1&public=0&host=A&token=" + toks["jog1"])
a.recv()
w = a.recv  # noqa: F841
code = None
b_ = None
S.relay.rooms and None
code = list(S.relay.rooms.keys())[0]
b_ = WS("role=client&code=" + code + "&token=" + toks["jog2"])
b_.recv()
time.sleep(0.2)
a.send(bytes([8]) + b'{"locked": true}')
time.sleep(0.2)
a.send(bytes([10]) + json.dumps({"score": [3, 1], "teams": {"1": 0, "2": 1}}).encode())
time.sleep(0.3)
c, r = call("GET", "/lb")
byu = {x["user"]: x for x in r}
check(byu.get("jog1", {}).get("wins") == 1 and byu.get("jog1", {}).get("points") == 3 and byu.get("jog2", {}).get("points") == 0, "ranking creditou vitória e derrota")
check(r[0]["user"] == "jog1", "ranking ordenado por pontos")
a.send(bytes([10]) + json.dumps({"score": [9, 0], "teams": {"1": 0, "2": 1}}).encode())
time.sleep(0.3)
c, r = call("GET", "/lb")
check({x["user"]: x for x in r}["jog1"]["matches"] == 1, "resultado repetido na mesma partida é ignorado")
b_.close()
a.close()
time.sleep(0.3)
# sem login não conta
a = WS("role=host&name=R&size=1&public=0&host=A")
a.recv()
code = list(S.relay.rooms.keys())[0]
b_ = WS("role=client&code=" + code)
b_.recv()
time.sleep(0.2)
a.send(bytes([8]) + b'{"locked": true}')
time.sleep(0.2)
a.send(bytes([10]) + json.dumps({"score": [3, 1], "teams": {"1": 0, "2": 1}}).encode())
time.sleep(0.3)
c, r = call("GET", "/lb")
check(len(r) == 2, "partida sem contas logadas não entra no ranking")
b_.close()
a.close()
time.sleep(0.3)

S._fails.clear()
for _ in range(S.FAIL_LIMIT + 1):
    c, r = call("POST", "/login", {"user": "teste_01", "pass": "x"})
check(c == 429, "bloqueio após muitas tentativas")
srv.shutdown()
print("Servidor: %s" % ("OK" if fails == 0 else "%d falha(s)" % fails))
sys.exit(1 if fails else 0)
