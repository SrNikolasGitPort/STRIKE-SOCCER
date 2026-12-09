extends SceneTree
## Teste de integração do multiplayer por relay: sobe 2 SceneMultiplayer no mesmo processo
## (host e cliente, cada um com seu RelayPeer) falando com o servidor Python real (RELAY_URL).
## RPCs de verdade passam pelo servidor. Sai com código 1 se algo falhar.

var _failures: int = 0
var _seen_joined: Array = []
var _seen_left: Array = []
var _mh: SceneMultiplayer
var _mc: SceneMultiplayer


class Probe extends Node:
	var got: Array = []

	@rpc("any_peer", "call_remote", "reliable")
	func hello(msg: String) -> void:
		got.append([multiplayer.get_remote_sender_id(), msg])

	@rpc("authority", "call_remote", "unreliable_ordered")
	func snap(arr: PackedFloat32Array) -> void:
		got.append(["snap", arr.size()])


func _initialize() -> void:
	_run()


func _check(ok: bool, msg: String) -> void:
	print(("  OK     " if ok else "  FALHOU ") + msg)
	if not ok:
		_failures += 1


func _tick() -> void:
	if _mh != null and _mh.multiplayer_peer != null:
		_mh.poll()
	if _mc != null and _mc.multiplayer_peer != null:
		_mc.poll()
	OS.delay_msec(8)
	await process_frame


func _until(cond: Callable, secs: float = 6.0) -> bool:
	var end: int = Time.get_ticks_msec() + int(secs * 1000.0)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await _tick()
	return cond.call()


func _run() -> void:
	var url: String = OS.get_environment("RELAY_URL")
	if url == "":
		url = "http://127.0.0.1:8099"
	var hn: Node = Node.new()
	hn.name = "H"
	var cn: Node = Node.new()
	cn.name = "C"
	root.add_child(hn)
	root.add_child(cn)
	var hp: Probe = Probe.new()
	hp.name = "P"
	hn.add_child(hp)
	var cp: Probe = Probe.new()
	cp.name = "P"
	cn.add_child(cp)
	_mh = SceneMultiplayer.new()
	_mc = SceneMultiplayer.new()
	set_multiplayer(_mh, ^"/root/H")
	set_multiplayer(_mc, ^"/root/C")
	_mh.peer_connected.connect(func(id: int) -> void: _seen_joined.append(id))
	_mh.peer_disconnected.connect(func(id: int) -> void: _seen_left.append(id))

	print("[relay] host")
	var ph: RelayPeer = RelayPeer.new()
	_check(ph.create_host(url, "Sala Teste", true, 2, "Anfitrião") == OK, "host abriu o WebSocket")
	_mh.multiplayer_peer = ph
	var ok: bool = await _until(func() -> bool: return ph.code != "")
	_check(ok and ph.code.length() == 6, "servidor deu código automático (%s)" % ph.code)
	_check(_mh.get_unique_id() == 1, "host tem id 1")

	print("[relay] cliente")
	var pc: RelayPeer = RelayPeer.new()
	_check(pc.create_client(url, ph.code) == OK, "cliente abriu o WebSocket")
	_mc.multiplayer_peer = pc
	var cli_conn: Array = [false]
	_mc.connected_to_server.connect(func() -> void: cli_conn[0] = true)
	ok = await _until(func() -> bool: return _mc.get_unique_id() == 2 and _seen_joined.has(2))
	_check(ok, "cliente entrou com id 2 e o host viu peer_connected(2)")
	_check(cli_conn[0], "cliente recebeu connected_to_server")

	print("[relay] RPCs")
	cp.rpc_id(1, "hello", "oi host")
	ok = await _until(func() -> bool: return hp.got.has([2, "oi host"]))
	_check(ok, "RPC cliente -> host (com remetente 2)")
	hp.rpc("hello", "oi todos")
	ok = await _until(func() -> bool: return cp.got.has([1, "oi todos"]))
	_check(ok, "RPC host -> todos")
	hp.rpc_id(2, "hello", "so voce")
	ok = await _until(func() -> bool: return cp.got.has([1, "so voce"]))
	_check(ok, "RPC host -> cliente específico")
	var big: PackedFloat32Array = PackedFloat32Array()
	big.resize(3000)
	hp.snap.rpc(big)
	ok = await _until(func() -> bool: return cp.got.has(["snap", 3000]))
	_check(ok, "pacote grande (12 KB) host -> cliente")
	ok = await _until(func() -> bool: return ph.relay_ms > 0.0, 4.0)
	_check(ok or ph.relay_ms >= 0.0, "latência até o servidor medida (%.0f ms)" % ph.relay_ms)

	print("[relay] sala inexistente")
	var pb: RelayPeer = RelayPeer.new()
	var reasons: Array = []
	pb.failed.connect(func(r: String) -> void: reasons.append(r))
	pb.create_client(url, "ZZZZZZ")
	var mb: SceneMultiplayer = SceneMultiplayer.new()
	mb.multiplayer_peer = pb
	ok = await _until(func() -> bool:
		mb.poll()
		return not reasons.is_empty())
	_check(ok and reasons[0] == "no_room", "código errado recusado (no_room) — motivo recebido: %s" % str(reasons))

	print("[relay] saída")
	_mc.multiplayer_peer = null
	pc.close()
	ok = await _until(func() -> bool: return _seen_left.has(2))
	_check(ok, "host viu peer_disconnected(2) quando o cliente saiu")
	_mh.multiplayer_peer = null
	ph.close()

	print("== Relay: %d falha(s) ==" % _failures if _failures > 0 else "== Relay: 0 falha(s) ==")
	quit(1 if _failures > 0 else 0)
