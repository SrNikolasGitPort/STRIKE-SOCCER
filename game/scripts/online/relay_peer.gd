class_name RelayPeer
extends MultiplayerPeerExtension
## Transporte multiplayer por WEBSOCKET através do servidor (relay): o host e os clientes só
## precisam de internet — nada de abrir porta/UPnP. Protocolo em server/relay.py.
## Funciona como um ENetMultiplayerPeer para o SceneMultiplayer: host = id 1, clientes 2, 3, ...
## O WebSocket é TCP (confiável/ordenado), então todos os modos de transferência viram "reliable".

signal room_ready(code: String)       # servidor atribuiu o código (host) / entrada aceita (cliente)
signal failed(reason: String)         # no_room | full | started | busy | rate | host_left | kicked | no_connection

const T_WELCOME: int = 1
const T_DATA: int = 2
const T_JOIN: int = 3
const T_LEAVE: int = 4
const T_PONG: int = 5
const T_ERROR: int = 6
const C_DATA: int = 2
const C_PING: int = 5
const C_INFO: int = 8
const C_KICK: int = 9
const C_RESULT: int = 10
const HEADER: int = 5

var code: String = ""
var relay_ms: float = 0.0             # latência até o servidor (PING/PONG)

var _ws: WebSocketPeer = WebSocketPeer.new()
var _status: int = MultiplayerPeer.CONNECTION_DISCONNECTED
var _id: int = 0
var _server: bool = false
var _target: int = 0
var _queue: Array = []                # [de: int, dados: PackedByteArray]
var _refuse: bool = false
var _next_ping_ms: int = 0
var _failed_sent: bool = false
var _mode: int = MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _channel: int = 0


## "https://x" -> "wss://x"; "http://x" -> "ws://x".
static func ws_base(server_url: String) -> String:
	var u: String = server_url.strip_edges().rstrip("/")
	if u.begins_with("https://"):
		return "wss://" + u.substr(8)
	if u.begins_with("http://"):
		return "ws://" + u.substr(7)
	if u.begins_with("ws://") or u.begins_with("wss://"):
		return u
	return "wss://" + u


func create_host(server_url: String, room_name: String, is_public: bool, size: int, host_name: String, token: String = "") -> int:
	_server = true
	_id = 1
	var url: String = "%s/ws?role=host&name=%s&size=%d&public=%d&host=%s&token=%s" % [ws_base(server_url), room_name.uri_encode(), size, 1 if is_public else 0, host_name.uri_encode(), token.uri_encode()]
	return _open(url)


func create_client(server_url: String, room_code: String, token: String = "") -> int:
	_server = false
	_id = 0
	return _open("%s/ws?role=client&code=%s&token=%s" % [ws_base(server_url), room_code.uri_encode(), token.uri_encode()])


func _open(url: String) -> int:
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 262144
	_ws.outbound_buffer_size = 262144
	var err: int = _ws.connect_to_url(url)
	if err != OK:
		return err
	_status = MultiplayerPeer.CONNECTION_CONNECTING
	_failed_sent = false
	return OK


## Host: marca a sala como trancada (partida em andamento) para o servidor recusar entradas.
func set_locked(locked: bool) -> void:
	if _status == MultiplayerPeer.CONNECTION_CONNECTED and _server:
		_raw(C_INFO, JSON.stringify({"locked": locked}).to_utf8_buffer())


## Host: informa o placar final ao servidor (ranking). O servidor valida e só conta se fizer sentido.
func send_result(d: Dictionary) -> void:
	if _status == MultiplayerPeer.CONNECTION_CONNECTED and _server:
		_raw(C_RESULT, JSON.stringify(d).to_utf8_buffer())


func kick(peer_id: int) -> void:
	if _status == MultiplayerPeer.CONNECTION_CONNECTED and _server:
		var b: PackedByteArray = PackedByteArray()
		b.resize(4)
		b.encode_s32(0, peer_id)
		_raw(C_KICK, b)


func _raw(kind: int, body: PackedByteArray) -> void:
	var msg: PackedByteArray = PackedByteArray([kind])
	msg.append_array(body)
	_ws.send(msg, WebSocketPeer.WRITE_MODE_BINARY)


# ---------------------------------------------------------------- MultiplayerPeerExtension
func _poll() -> void:
	_ws.poll()
	var st: int = _ws.get_ready_state()
	# lê o que chegou mesmo se o servidor já fechou (ex.: ERROR seguido de close)
	if st == WebSocketPeer.STATE_OPEN or st == WebSocketPeer.STATE_CLOSING or st == WebSocketPeer.STATE_CLOSED:
		while _ws.get_available_packet_count() > 0:
			_on_msg(_ws.get_packet())
		st = _ws.get_ready_state()
	if st == WebSocketPeer.STATE_OPEN:
		if Time.get_ticks_msec() >= _next_ping_ms:
			_next_ping_ms = Time.get_ticks_msec() + 2000
			var b: PackedByteArray = PackedByteArray()
			b.resize(8)
			b.encode_s64(0, Time.get_ticks_msec())
			_raw(C_PING, b)
	elif st == WebSocketPeer.STATE_CLOSED:
		if _status != MultiplayerPeer.CONNECTION_DISCONNECTED:
			var was_connected: bool = _status == MultiplayerPeer.CONNECTION_CONNECTED
			_status = MultiplayerPeer.CONNECTION_DISCONNECTED
			if was_connected and not _server:
				peer_disconnected.emit(1)
			if not _failed_sent:
				_failed_sent = true
				failed.emit("no_connection" if not was_connected else "")


func _on_msg(pkt: PackedByteArray) -> void:
	if pkt.is_empty():
		return
	match int(pkt[0]):
		T_WELCOME:
			if pkt.size() < HEADER:
				return
			_id = pkt.decode_s32(1)
			code = pkt.slice(HEADER).get_string_from_utf8()
			_status = MultiplayerPeer.CONNECTION_CONNECTED
			if not _server:
				peer_connected.emit(1)
			room_ready.emit(code)
		T_JOIN:
			if pkt.size() >= HEADER:
				peer_connected.emit(pkt.decode_s32(1))
		T_LEAVE:
			if pkt.size() >= HEADER:
				peer_disconnected.emit(pkt.decode_s32(1))
		T_DATA:
			if pkt.size() > HEADER:
				_queue.append([pkt.decode_s32(1), pkt.slice(HEADER)])
		T_PONG:
			if pkt.size() >= 9:
				relay_ms = float(Time.get_ticks_msec() - pkt.decode_s64(1))
		T_ERROR:
			var reason: String = pkt.slice(1).get_string_from_utf8()
			if not _failed_sent:
				_failed_sent = true
				failed.emit(reason)
			_status = MultiplayerPeer.CONNECTION_DISCONNECTED
			_ws.close()


func _get_packet_script() -> PackedByteArray:
	if _queue.is_empty():
		return PackedByteArray()
	var item: Array = _queue.pop_front()
	return item[1]


func _put_packet_script(p_buffer: PackedByteArray) -> Error:
	if _status != MultiplayerPeer.CONNECTION_CONNECTED or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return ERR_UNCONFIGURED
	var msg: PackedByteArray = PackedByteArray()
	msg.resize(HEADER)
	msg[0] = C_DATA
	msg.encode_s32(1, _target if _server else 1)
	msg.append_array(p_buffer)
	return _ws.send(msg, WebSocketPeer.WRITE_MODE_BINARY)


func _get_available_packet_count() -> int:
	return _queue.size()


func _get_max_packet_size() -> int:
	return 60000


## Remetente do PRÓXIMO pacote (o SceneMultiplayer pergunta antes de ler).
func _get_packet_peer() -> int:
	if _queue.is_empty():
		return 0
	return int((_queue[0] as Array)[0])


func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	return MultiplayerPeer.TRANSFER_MODE_RELIABLE


func _get_packet_channel() -> int:
	return 0


func _set_transfer_channel(p_channel: int) -> void:
	_channel = p_channel


func _get_transfer_channel() -> int:
	return _channel


func _set_transfer_mode(p_mode: MultiplayerPeer.TransferMode) -> void:
	_mode = p_mode


func _get_transfer_mode() -> MultiplayerPeer.TransferMode:
	return _mode as MultiplayerPeer.TransferMode


func _set_target_peer(p_peer: int) -> void:
	_target = p_peer


func _is_server() -> bool:
	return _server


func _close() -> void:
	if _ws.get_ready_state() != WebSocketPeer.STATE_CLOSED:
		_ws.close()
	_status = MultiplayerPeer.CONNECTION_DISCONNECTED
	_queue.clear()


func _disconnect_peer(p_peer: int, _p_force: bool) -> void:
	if _server:
		kick(p_peer)
	else:
		_close()


func _get_unique_id() -> int:
	return _id


func _set_refuse_new_connections(p_enable: bool) -> void:
	_refuse = p_enable


func _is_refusing_new_connections() -> bool:
	return _refuse


func _is_server_relay_supported() -> bool:
	return false


func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	return _status as MultiplayerPeer.ConnectionStatus
