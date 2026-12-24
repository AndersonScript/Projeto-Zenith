extends Node
# ============================================================
#  ZENITH — Sistema Unificado de Sons e Animações de Interface (zenith_ux.gd)
#  - Sons procedurais leves (0 KB de peso extra) + suporte a áudio personalizado (.mp3 / .wav / .ogg)
#  - Animações suaves estilo IAs modernas (deslize + fade em menus, pulso em microfone, toque elástico)
# ============================================================

const CFG_PATH := "user://sons_ux.json"
const MIX_RATE := 22050

var sons_ativos: bool = true
var volume_db: float = -8.0
var custom_paths: Dictionary = {
	"click": "",
	"mic_on": "",
	"msg_in": ""
}

var _streams_padrao: Dictionary = {}
var _streams_custom: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _player_idx: int = 0

func _ready() -> void:
	_carregar_cfg()
	for i in range(4):
		var p := AudioStreamPlayer.new()
		p.volume_db = volume_db
		add_child(p)
		_players.append(p)
	_gerar_sons_padrao()
	_recarregar_customizados()
	var tree := get_tree()
	if tree != null:
		if not tree.node_added.is_connected(_ao_entrar_no):
			tree.node_added.connect(_ao_entrar_no)
		_vincular_arvore_defer.call_deferred(tree.root)

func _ao_entrar_no(no: Node) -> void:
	if no is Button and not (no is OptionButton) and not (no is CheckBox) and not (no is CheckButton):
		vincular_botao(no as Button)

func _vincular_arvore_defer(no: Node) -> void:
	if no == null or not is_instance_valid(no):
		return
	_ao_entrar_no(no)
	for filho in no.get_children():
		_vincular_arvore_defer(filho)

func _carregar_cfg() -> void:
	if not FileAccess.file_exists(CFG_PATH):
		return
	var f := FileAccess.open(CFG_PATH, FileAccess.READ)
	if f == null:
		return
	var d = JSON.parse_string(f.get_as_text())
	if d is Dictionary:
		sons_ativos = bool(d.get("ativos", true))
		volume_db = float(d.get("volume_db", -8.0))
		var cp = d.get("custom_paths", {})
		if cp is Dictionary:
			for k in custom_paths.keys():
				if cp.has(k):
					custom_paths[k] = str(cp[k])

func salvar_cfg() -> void:
	var f := FileAccess.open(CFG_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({
			"ativos": sons_ativos,
			"volume_db": volume_db,
			"custom_paths": custom_paths
		}))

func definir_ativos(ativo: bool) -> void:
	sons_ativos = ativo
	salvar_cfg()

func definir_som_custom(tipo: String, caminho: String) -> bool:
	custom_paths[tipo] = caminho.strip_edges()
	_streams_custom.erase(tipo)
	var ok := true
	if custom_paths[tipo] != "":
		var st := _carregar_audio_externo(custom_paths[tipo])
		if st != null:
			_streams_custom[tipo] = st
		else:
			ok = false
	salvar_cfg()
	return ok

func _recarregar_customizados() -> void:
	_streams_custom.clear()
	for k in custom_paths.keys():
		var p := str(custom_paths[k]).strip_edges()
		if p != "":
			var st := _carregar_audio_externo(p)
			if st != null:
				_streams_custom[k] = st

func _carregar_audio_externo(caminho: String) -> AudioStream:
	if not FileAccess.file_exists(caminho):
		return null
	var bytes := FileAccess.get_file_as_bytes(caminho)
	if bytes.is_empty():
		return null
	var ext := caminho.get_extension().to_lower()
	if ext == "mp3":
		var s := AudioStreamMP3.new()
		s.data = bytes
		return s
	elif ext == "ogg":
		return AudioStreamOggVorbis.load_from_buffer(bytes)
	elif ext == "wav":
		return AudioStreamWAV.load_from_buffer(bytes)
	return null

func tocar(nome: String) -> void:
	if not sons_ativos or _players.is_empty():
		return
	var st: AudioStream = _streams_custom.get(nome, _streams_padrao.get(nome, null))
	if st == null:
		return
	var p := _players[_player_idx]
	_player_idx = (_player_idx + 1) % _players.size()
	p.volume_db = volume_db
	p.stream = st
	p.play()

func _gerar_sons_padrao() -> void:
	_streams_padrao["click"] = _sintetizar_varredura(660.0, 390.0, 0.032, 0.24)
	_streams_padrao["menu_open"] = _sintetizar_duplo(480.0, 720.0, 0.048, 0.055, 0.22)
	_streams_padrao["menu_close"] = _sintetizar_varredura(600.0, 410.0, 0.070, 0.20)
	_streams_padrao["mic_on"] = _sintetizar_duplo(587.33, 880.0, 0.062, 0.085, 0.32)
	_streams_padrao["mic_off"] = _sintetizar_duplo(783.99, 523.25, 0.058, 0.075, 0.28)
	_streams_padrao["msg_send"] = _sintetizar_varredura(460.0, 740.0, 0.052, 0.22)
	_streams_padrao["msg_in"] = _sintetizar_duplo(659.25, 987.77, 0.050, 0.080, 0.24)

func _sintetizar_varredura(f0: float, f1: float, dur: float, amp: float) -> AudioStreamWAV:
	var n := maxi(64, int(dur * float(MIX_RATE)))
	var buf := PackedByteArray()
	buf.resize(n * 2)
	var fase := 0.0
	for i in range(n):
		var t := float(i) / float(n)
		var freq := lerpf(f0, f1, t)
		fase += TAU * freq / float(MIX_RATE)
		var env := sin(minf(1.0, t / 0.12) * PI * 0.5) * pow(1.0 - t, 1.8)
		var val := sin(fase) * amp * env
		var s16 := clampi(int(val * 32767.0), -32768, 32767)
		buf.encode_s16(i * 2, s16)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = buf
	return wav

func _sintetizar_duplo(fa: float, fb: float, dura: float, durb: float, amp: float) -> AudioStreamWAV:
	var na := maxi(64, int(dura * float(MIX_RATE)))
	var nb := maxi(64, int(durb * float(MIX_RATE)))
	var n := na + nb
	var buf := PackedByteArray()
	buf.resize(n * 2)
	var fase := 0.0
	for i in range(n):
		var em_b := i >= na
		var tl := float(i - na) / float(nb) if em_b else float(i) / float(na)
		var freq := fb if em_b else fa
		fase += TAU * freq / float(MIX_RATE)
		var env := sin(minf(1.0, tl / 0.14) * PI * 0.5) * pow(1.0 - tl, 1.55)
		var val := (sin(fase) + 0.22 * sin(fase * 2.0)) * amp * env
		var s16 := clampi(int(val * 32767.0), -32768, 32767)
		buf.encode_s16(i * 2, s16)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = buf
	return wav

func _matar_tween_botao(b: Button) -> void:
	if b.has_meta("_tw_press"):
		var antigo = b.get_meta("_tw_press")
		if antigo is Tween and antigo.is_valid():
			antigo.kill()

func vincular_botao(b: Button) -> void:
	if b == null or not is_instance_valid(b) or b.has_meta("ux_ligado"):
		return
	if b is OptionButton or b is CheckBox or b is CheckButton:
		return
	b.set_meta("ux_ligado", true)
	b.pivot_offset = b.size * 0.5
	b.resized.connect(func():
		if is_instance_valid(b):
			b.pivot_offset = b.size * 0.5)
	b.button_down.connect(func():
		if not is_instance_valid(b) or b.disabled:
			return
		tocar("click")
		b.pivot_offset = b.size * 0.5
		_matar_tween_botao(b)
		var tw := b.create_tween().set_parallel(true)
		tw.tween_property(b, "scale", Vector2(0.96, 0.96), 0.055).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(b, "self_modulate", Color(0.92, 0.96, 1.0, 1.0), 0.055)
		b.set_meta("_tw_press", tw))
	var restaurar := func():
		if not is_instance_valid(b):
			return
		b.pivot_offset = b.size * 0.5
		_matar_tween_botao(b)
		var tw := b.create_tween().set_parallel(true)
		tw.tween_property(b, "scale", Vector2.ONE, 0.11).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(b, "self_modulate", Color.WHITE, 0.11)
		b.set_meta("_tw_press", tw)
	b.button_up.connect(restaurar)
	b.mouse_exited.connect(func():
		if is_instance_valid(b) and b.scale != Vector2.ONE:
			restaurar.call())
