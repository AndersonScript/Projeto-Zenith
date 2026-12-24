extends Node
# ==============================================================================
#  zenith_voz_ao_vivo.gd — Ditado por Voz em Tempo Real (estilo Google Voice)
#
#  Captura o microfone nativo do Android / PC via AudioStreamMicrophone +
#  AudioEffectCapture, detecta atividade de fala (VAD) em tempo real e envia
#  trechos parciais de 16kHz WAV para transcrição rápida (Groq Whisper Turbo,
#  OpenAI Whisper ou Google Gemini Multimodal Audio), preenchendo a caixa de
#  texto automaticamente enquanto a pessoa fala e enviando ao pausar!
# ==============================================================================

var brain: Node = null
var _mic_player: AudioStreamPlayer = null
var _capture: AudioEffectCapture = null
var _http_stt: HTTPRequest = null

var _escutando: bool = false
var _falou: bool = false
var _http_ocupado: bool = false
var _pendente_final: bool = false
var _envio_atual_eh_final: bool = false

var _pcm_16k_bytes: PackedByteArray = PackedByteArray()
var _passo_acum: float = 0.0
var _soma_down: float = 0.0
var _n_down: int = 0
var _tempo_total: float = 0.0
var _tempo_silencio: float = 0.0
var _tempo_desde_parcial: float = 0.0
var _ruido_base_acum: float = 0.0
var _ruido_base_n: int = 0
var _limiar_adaptativo: float = 0.013
var _houve_voz_desde_ultimo_envio: bool = false
var _ultimo_texto_parcial: String = ""
var _gemini_stt_idx: int = 0

const TAXA_ALVO := 16000.0
const LIMIAR_VOZ_RMS := 0.013
const SILENCIO_PARA_ENVIAR := 1.25
const INTERVALO_PARCIAL_GROQ := 1.20
const INTERVALO_PARCIAL_GEMINI := 3.00
const JANELA_PARCIAL_GEMINI_BYTES := 256000 # últimos 8s em 16kHz 16-bit mono (economiza banda e evita 429)
const TEMPO_MAX_SEGUNDOS := 28.0

func configurar(brain_ref: Node) -> void:
	brain = brain_ref
	_preparar_barramento_audio()
	_http_stt = HTTPRequest.new()
	_http_stt.name = "HttpVozAoVivo"
	_http_stt.timeout = 14.0
	add_child(_http_stt)
	_http_stt.request_completed.connect(_ao_http_stt_completou)

func _preparar_barramento_audio() -> void:
	var idx := AudioServer.get_bus_index("ZenithMicCapture")
	if idx < 0:
		AudioServer.add_bus()
		idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, "ZenithMicCapture")
		AudioServer.set_bus_mute(idx, true)
		var eff := AudioEffectCapture.new()
		eff.buffer_length = 4.0
		AudioServer.add_bus_effect(idx, eff)
	if AudioServer.get_bus_effect_count(idx) > 0:
		_capture = AudioServer.get_bus_effect(idx, 0) as AudioEffectCapture
	if _mic_player == null:
		_mic_player = AudioStreamPlayer.new()
		_mic_player.name = "MicStreamPlayer"
		_mic_player.bus = "ZenithMicCapture"
		_mic_player.stream = AudioStreamMicrophone.new()
		add_child(_mic_player)

func _tem_chave_disponivel() -> bool:
	if brain == null or not brain.has_method("obter_chaves_locais_para_voz"):
		return false
	var chs: Dictionary = brain.obter_chaves_locais_para_voz()
	for p in ["groq", "gemini", "openai"]:
		if chs.has(p) and chs[p] is Array and not chs[p].is_empty() and str(chs[p][0]).strip_edges() != "":
			return true
	return false

func iniciar() -> void:
	if _escutando:
		parar(true)
		return
	if not _tem_chave_disponivel():
		if brain:
			brain.emit_signal("mic_fase", "nada", "Adicione sua chave grátis do Gemini em ⚙ > Chaves & IAs para falar por voz.")
			brain.emit_signal("mic_state_changed", false)
		return
	if OS.get_name() == "Android":
		var perms := OS.get_granted_permissions()
		if not ("android.permission.RECORD_AUDIO" in perms):
			OS.request_permission("android.permission.RECORD_AUDIO")
			if brain:
				brain.emit_signal("mic_fase", "ouvindo", "Permita o acesso ao microfone e toque em 🎙 novamente...")
				brain.emit_signal("mic_state_changed", false)
			return
	_preparar_barramento_audio()
	if _capture != null:
		_capture.clear_buffer()
	_pcm_16k_bytes.clear()
	_passo_acum = 0.0
	_soma_down = 0.0
	_n_down = 0
	_tempo_total = 0.0
	_tempo_silencio = 0.0
	_tempo_desde_parcial = 0.0
	_ruido_base_acum = 0.0
	_ruido_base_n = 0
	_limiar_adaptativo = LIMIAR_VOZ_RMS
	_houve_voz_desde_ultimo_envio = false
	_ultimo_texto_parcial = ""
	_falou = false
	_pendente_final = false
	_escutando = true
	if _mic_player != null and not _mic_player.playing:
		_mic_player.play()
	if brain:
		brain.emit_signal("mic_state_changed", true)
		brain.emit_signal("mic_fase", "ouvindo", "Ouvindo ao vivo... fale agora!")

func parar(transcrever_restante: bool = true) -> void:
	var estava := _escutando
	_escutando = false
	if _mic_player != null and _mic_player.playing:
		_mic_player.stop()
	if brain:
		brain.emit_signal("mic_state_changed", false)
	if not estava:
		return
	if transcrever_restante and _falou and _pcm_16k_bytes.size() > 4800:
		if brain:
			brain.emit_signal("mic_fase", "transcrevendo", "Finalizando transcrição...")
		if _http_ocupado:
			_pendente_final = true
		else:
			_disparar_transcricao(true)
	else:
		if not _ultimo_texto_parcial.is_empty() and brain:
			brain.emit_signal("mic_transcript_received", _ultimo_texto_parcial, true)
			brain.emit_signal("mic_fase", "enviado", "Enviado por voz!")
		elif brain:
			brain.emit_signal("mic_fase", "nada", "Nenhuma fala detectada.")

func _process(delta: float) -> void:
	if not _escutando or _capture == null:
		return
	_tempo_total += delta
	_tempo_desde_parcial += delta

	var disp := _capture.get_frames_available()
	if disp > 0:
		var quadros: PackedVector2Array = _capture.get_buffer(disp)
		var taxa_mix := maxf(8000.0, AudioServer.get_mix_rate())
		var razao := taxa_mix / TAXA_ALVO
		var soma_sq := 0.0
		var qtd := quadros.size()
		for i in range(qtd):
			var v: Vector2 = quadros[i]
			var mono := clampf((v.x + v.y) * 0.5, -1.0, 1.0)
			soma_sq += mono * mono
			# Box-filter averaging (suaviza altas frequências antes do downsample 48kHz -> 16kHz, evitando aliasing)
			_soma_down += mono
			_n_down += 1
			_passo_acum += 1.0
			if _passo_acum >= razao:
				_passo_acum -= razao
				var media := _soma_down / float(maxi(1, _n_down))
				_soma_down = 0.0
				_n_down = 0
				var s16 := int(round(clampf(media, -1.0, 1.0) * 32767.0))
				if s16 < 0:
					s16 += 65536
				_pcm_16k_bytes.append(s16 & 0xFF)
				_pcm_16k_bytes.append((s16 >> 8) & 0xFF)
		var rms := sqrt(soma_sq / float(maxi(1, qtd)))
		# Calibração adaptativa do ruído ambiente nos primeiros 0.25s
		if _tempo_total <= 0.25 and not _falou:
			_ruido_base_acum += rms
			_ruido_base_n += 1
			var ruido_medio := _ruido_base_acum / float(maxi(1, _ruido_base_n))
			_limiar_adaptativo = clampf(maxf(LIMIAR_VOZ_RMS, ruido_medio * 2.2), LIMIAR_VOZ_RMS, 0.09)
		if rms >= _limiar_adaptativo:
			if not _falou and brain:
				brain.emit_signal("mic_fase", "captando", "Captando sua voz... escrevendo ao vivo")
			_falou = true
			_houve_voz_desde_ultimo_envio = true
			_tempo_silencio = 0.0
		elif _falou:
			_tempo_silencio += delta
	elif _falou:
		_tempo_silencio += delta

	# Escrita automática em tempo real anti-429: só envia parcial se houve fala nova!
	var interv_parcial := _obter_intervalo_parcial()
	if _falou and _houve_voz_desde_ultimo_envio and not _http_ocupado and _tempo_desde_parcial >= interv_parcial and _pcm_16k_bytes.size() > 9600:
		_tempo_desde_parcial = 0.0
		_houve_voz_desde_ultimo_envio = false
		_disparar_transcricao(false)

	# Encerra automaticamente quando a pessoa termina de falar (pausa natural)
	if (_falou and _tempo_silencio >= SILENCIO_PARA_ENVIAR) or _tempo_total >= TEMPO_MAX_SEGUNDOS:
		if get_node_or_null("/root/ZenithUX") != null:
			get_node("/root/ZenithUX").tocar("mic_off")
		parar(true)

func _montar_wav_16k(pcm: PackedByteArray) -> PackedByteArray:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	var tam_dados := pcm.size()
	sp.put_data("RIFF".to_ascii_buffer())
	sp.put_u32(36 + tam_dados)
	sp.put_data("WAVE".to_ascii_buffer())
	sp.put_data("fmt ".to_ascii_buffer())
	sp.put_u32(16)          # Subchunk1Size (PCM)
	sp.put_u16(1)           # AudioFormat = 1 (PCM)
	sp.put_u16(1)           # NumChannels = 1 (Mono)
	sp.put_u32(16000)       # SampleRate = 16000 Hz
	sp.put_u32(32000)       # ByteRate = 16000 * 1 * 2
	sp.put_u16(2)           # BlockAlign = 2
	sp.put_u16(16)          # BitsPerSample = 16
	sp.put_data("data".to_ascii_buffer())
	sp.put_u32(tam_dados)
	sp.put_data(pcm)
	return sp.data_array

func _tem_groq_ou_openai() -> bool:
	if brain == null or not brain.has_method("obter_chaves_locais_para_voz"):
		return false
	var chs: Dictionary = brain.obter_chaves_locais_para_voz()
	for p in ["groq", "openai"]:
		if chs.has(p) and chs[p] is Array and not chs[p].is_empty() and str(chs[p][0]).strip_edges() != "":
			return true
	return false

func _obter_intervalo_parcial() -> float:
	return INTERVALO_PARCIAL_GROQ if _tem_groq_ou_openai() else INTERVALO_PARCIAL_GEMINI

func _disparar_transcricao(eh_final: bool) -> void:
	if _http_ocupado or _pcm_16k_bytes.size() < 3200 or brain == null:
		return
	var chs: Dictionary = brain.obter_chaves_locais_para_voz()
	var wav_bytes := _montar_wav_16k(_pcm_16k_bytes)
	_envio_atual_eh_final = eh_final

	# 1. Groq Whisper Turbo (ultra-rápido ~180ms se o usuário tiver chave Groq)
	if chs.has("groq") and chs["groq"] is Array and not chs["groq"].is_empty():
		var k_groq := str(chs["groq"][0]).strip_edges()
		if k_groq != "":
			if _enviar_whisper_multipart("https://api.groq.com/openai/v1/audio/transcriptions", k_groq, "whisper-large-v3-turbo", wav_bytes):
				return

	# 2. OpenAI Whisper (se tiver chave OpenAI e não tiver Gemini/Groq)
	if chs.has("openai") and chs["openai"] is Array and not chs["openai"].is_empty() and not chs.has("gemini"):
		var k_oai := str(chs["openai"][0]).strip_edges()
		if k_oai != "":
			if _enviar_whisper_multipart("https://api.openai.com/v1/audio/transcriptions", k_oai, "whisper-1", wav_bytes):
				return

	# 3. Google Gemini Flash Multimodal Audio (parciais usam só últimos 8s p/ economizar cota e evitar 429)
	if chs.has("gemini") and chs["gemini"] is Array and not chs["gemini"].is_empty():
		var k_gem := str(chs["gemini"][0]).strip_edges()
		if k_gem != "":
			var wav_gem := wav_bytes
			if not eh_final and _pcm_16k_bytes.size() > JANELA_PARCIAL_GEMINI_BYTES:
				var inicio_j := _pcm_16k_bytes.size() - JANELA_PARCIAL_GEMINI_BYTES
				inicio_j -= inicio_j % 2
				wav_gem = _montar_wav_16k(_pcm_16k_bytes.slice(inicio_j))
			_enviar_gemini_audio(k_gem, wav_gem)

func _enviar_whisper_multipart(url: String, chave: String, modelo: String, wav_bytes: PackedByteArray) -> bool:
	var boundary := "----ZenithVoiceBoundary" + str(Time.get_ticks_msec())
	var corpo := PackedByteArray()
	var p1 := "--" + boundary + "\r\nContent-Disposition: form-data; name=\"model\"\r\n\r\n" + modelo + "\r\n"
	p1 += "--" + boundary + "\r\nContent-Disposition: form-data; name=\"language\"\r\n\r\npt\r\n"
	p1 += "--" + boundary + "\r\nContent-Disposition: form-data; name=\"file\"; filename=\"fala.wav\"\r\nContent-Type: audio/wav\r\n\r\n"
	corpo.append_array(p1.to_utf8_buffer())
	corpo.append_array(wav_bytes)
	corpo.append_array(("\r\n--" + boundary + "--\r\n").to_utf8_buffer())
	var headers := PackedStringArray([
		"Authorization: Bearer " + chave,
		"Content-Type: multipart/form-data; boundary=" + boundary
	])
	if _http_stt.request_raw(url, headers, HTTPClient.METHOD_POST, corpo) == OK:
		_http_ocupado = true
		return true
	return false

func _enviar_gemini_audio(chave: String, wav_bytes: PackedByteArray) -> bool:
	var lista_mod: Array = ["gemini-2.5-flash", "gemini-3.5-flash-lite", "gemini-2.5-flash-lite", "gemini-2.0-flash"]
	if brain != null and brain.get("_modelos_gemini") is Array and not brain.get("_modelos_gemini").is_empty():
		lista_mod = brain.get("_modelos_gemini")
	_gemini_stt_idx = clampi(_gemini_stt_idx, 0, lista_mod.size() - 1)
	var mod := str(lista_mod[_gemini_stt_idx])
	var url := "https://generativelanguage.googleapis.com/v1beta/models/" + mod + ":generateContent"
	var headers := PackedStringArray([
		"Content-Type: application/json",
		"x-goog-api-key: " + chave
	])
	var payload := {
		"contents": [{
			"role": "user",
			"parts": [
				{"text": "Transcreva exatamente em português brasileiro apenas o que foi falado neste áudio, sem comentários, sem aspas e sem explicações. Se houver só silêncio ou ruído, responda apenas VAZIO."},
				{
					"inline_data": {
						"mime_type": "audio/wav",
						"data": Marshalls.raw_to_base64(wav_bytes)
					}
				}
			]
		}],
		"generationConfig": {
			"temperature": 0.0,
			"maxOutputTokens": 256
		}
	}
	if _http_stt.request(url, headers, HTTPClient.METHOD_POST, JSON.stringify(payload)) == OK:
		_http_ocupado = true
		return true
	return false

func _ao_http_stt_completou(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_http_ocupado = false
	var era_final := _envio_atual_eh_final

	if result == HTTPRequest.RESULT_SUCCESS and response_code >= 200 and response_code < 300:
		var txt_resp := body.get_string_from_utf8()
		var parsed = JSON.parse_string(txt_resp)
		var transcrito := ""
		if parsed is Dictionary:
			if parsed.has("text"): # Groq / OpenAI Whisper
				transcrito = str(parsed.get("text", "")).strip_edges()
			elif parsed.has("candidates"): # Gemini Audio
				var cands: Array = parsed.get("candidates", [])
				if cands.size() > 0:
					var parts: Array = cands[0].get("content", {}).get("parts", [])
					for pt in parts:
						if pt is Dictionary and pt.has("text"):
							transcrito += str(pt["text"])
				transcrito = transcrito.strip_edges()
		if transcrito.to_upper() == "VAZIO" or transcrito == "." or transcrito == "...":
			transcrito = ""
		if not transcrito.is_empty():
			_ultimo_texto_parcial = transcrito
			if brain:
				var enviar_agora := era_final and not _pendente_final and not _escutando
				brain.emit_signal("mic_transcript_received", transcrito, enviar_agora)
				if enviar_agora:
					brain.emit_signal("mic_fase", "enviado", "Enviado: " + transcrito.left(34))
				elif _escutando:
					brain.emit_signal("mic_fase", "captando", "✍ " + transcrito.left(38))
		elif era_final and not _pendente_final and brain:
			if not _ultimo_texto_parcial.is_empty():
				brain.emit_signal("mic_transcript_received", _ultimo_texto_parcial, true)
				brain.emit_signal("mic_fase", "enviado", "Enviado: " + _ultimo_texto_parcial.left(34))
			else:
				brain.emit_signal("mic_fase", "nada", "Não consegui ouvir palavras claras.")
	elif response_code == 404 or response_code == 400:
		# Troca automaticamente para o próximo modelo Gemini caso algum não aceite áudio
		_gemini_stt_idx += 1
		if era_final:
			_pendente_final = true

	if _pendente_final and not _escutando:
		_pendente_final = false
		_disparar_transcricao(true)
