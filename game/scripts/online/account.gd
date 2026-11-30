extends Node
## Autoload "Account": conta Strike Soccer (usuário + senha) com progresso salvo na nuvem.
## Fala com server/strike_server.py por HTTP(S). O endereço vem de Game.settings["server_url"]
## (campo no menu Online) ou de data/config/online.json ("master_url", preenchido no build).
## Sem servidor configurado o jogo continua 100% offline/convidado.

signal finished(ok: bool, text: String)

const SYNC_DELAY_S: float = 4.0

var _sync_t: float = -1.0
var _busy: bool = false
var _sync_http: HTTPRequest = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(delta: float) -> void:
	if _sync_t >= 0.0:
		_sync_t -= delta
		if _sync_t < 0.0:
			_sync_t = -1.0
			_push_now()


func base_url() -> String:
	var u: String = String(Game.settings.get("server_url", "")).strip_edges()
	if u == "":
		u = String(Net.master_url)
	return u.rstrip("/")


func has_server() -> bool:
	return base_url() != ""


func logged_in() -> bool:
	return not Game.account.is_empty() and String(Game.account.get("token", "")) != ""


func account_name() -> String:
	return String(Game.account.get("name", Game.account.get("user", "")))


# ------------------------------------------------------------ login/cadastro
func register(user: String, pw: String, nick: String) -> void:
	_auth("/register", {"user": user.strip_edges(), "pass": pw, "name": nick.strip_edges() if nick.strip_edges() != "" else user.strip_edges()})


func login(user: String, pw: String) -> void:
	_auth("/login", {"user": user.strip_edges(), "pass": pw})


func logout() -> void:
	Game.account = {}
	Game.save_game()
	finished.emit(true, Game.t("Você saiu da conta.", "Signed out."))


func _auth(path: String, body: Dictionary) -> void:
	if _busy:
		return
	if not has_server():
		finished.emit(false, Game.t("Nenhum servidor configurado. Cole o endereço do servidor abaixo.", "No server configured. Paste the server address below."))
		return
	if not _url_is_safe(base_url()):
		finished.emit(false, Game.t("Use um endereço https:// (a senha não deve viajar sem criptografia).", "Use an https:// address (the password must not travel unencrypted)."))
		return
	_busy = true
	var h: HTTPRequest = HTTPRequest.new()
	h.timeout = 10.0
	add_child(h)
	h.request_completed.connect(_on_auth_done.bind(h, path))
	var err: int = h.request(base_url() + path, ["Content-Type: application/json"], HTTPClient.METHOD_POST, JSON.stringify(body))
	if err != OK:
		_busy = false
		h.queue_free()
		finished.emit(false, Game.t("Endereço do servidor inválido.", "Invalid server address."))


## https sempre; http só para teste local (localhost / rede privada).
func _url_is_safe(u: String) -> bool:
	if u.begins_with("https://"):
		return true
	if not u.begins_with("http://"):
		return false
	var host: String = u.substr(7).split("/")[0].split(":")[0]
	return host == "localhost" or host.begins_with("127.") or host.begins_with("192.168.") or host.begins_with("10.") or host.begins_with("172.")


func _on_auth_done(result: int, code: int, _hd: PackedStringArray, body: PackedByteArray, h: HTTPRequest, path: String) -> void:
	_busy = false
	h.queue_free()
	if result != HTTPRequest.RESULT_SUCCESS:
		finished.emit(false, Game.t("Não consegui falar com o servidor.", "Could not reach the server."))
		return
	var d: Variant = JSON.parse_string(body.get_string_from_utf8())
	var dd: Dictionary = d if d is Dictionary else {}
	if code != 200:
		finished.emit(false, _error_text(String(dd.get("error", "")), code))
		return
	Game.account = {"user": String(dd.get("user", "")), "name": String(dd.get("name", "")), "token": String(dd.get("token", ""))}
	Game.player_name = String(dd.get("name", Game.player_name))
	var cloud: Dictionary = dd.get("save", {}) if dd.get("save") is Dictionary else {}
	if not cloud.is_empty():
		Game.import_cloud(cloud)   # conta existente: o progresso da nuvem vale
	Game.save_game()   # grava local e (no cadastro / conta vazia) já agenda o envio do progresso atual
	if cloud.is_empty():
		_push_now()
	finished.emit(true, (Game.t("Conta criada: ", "Account created: ") if path == "/register" else Game.t("Bem-vindo de volta, ", "Welcome back, ")) + account_name())


func _error_text(err: String, code: int) -> String:
	match err:
		"bad_user": return Game.t("Usuário: 3 a 16 letras minúsculas, números ou _.", "Username: 3-16 lowercase letters, digits or _.")
		"bad_pass": return Game.t("Senha: de 6 a 64 caracteres.", "Password: 6-64 characters.")
		"taken": return Game.t("Esse usuário já existe.", "That username is taken.")
		"invalid": return Game.t("Usuário ou senha incorretos.", "Wrong username or password.")
		"too_many": return Game.t("Muitas tentativas. Espere alguns minutos.", "Too many attempts. Wait a few minutes.")
	return Game.t("Erro do servidor (%d).", "Server error (%d).") % code


# ------------------------------------------------------------ nuvem
## Agenda o envio do progresso (junta várias gravações seguidas numa só).
func queue_sync() -> void:
	if logged_in() and has_server():
		_sync_t = SYNC_DELAY_S


func _push_now() -> void:
	if not logged_in() or not has_server():
		return
	if _sync_http == null:
		_sync_http = HTTPRequest.new()
		_sync_http.timeout = 10.0
		add_child(_sync_http)
	if _sync_http.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		_sync_t = SYNC_DELAY_S   # ainda enviando: tenta de novo depois
		return
	if not _sync_http.request_completed.is_connected(_on_sync_done):
		_sync_http.request_completed.connect(_on_sync_done)
	var headers: Array = ["Content-Type: application/json", "Authorization: Bearer " + String(Game.account["token"])]
	_sync_http.request(base_url() + "/save", headers, HTTPClient.METHOD_POST, JSON.stringify({"save": Game.cloud_dict(), "name": Game.player_name}))


func _on_sync_done(result: int, code: int, _hd: PackedStringArray, _body: PackedByteArray) -> void:
	if result == HTTPRequest.RESULT_SUCCESS and code == 401:
		Game.account = {}   # sessão expirou: volta a convidado (o progresso local continua salvo)
		Game.save_game()
		finished.emit(false, Game.t("Sessão expirada. Entre na conta de novo.", "Session expired. Sign in again."))
