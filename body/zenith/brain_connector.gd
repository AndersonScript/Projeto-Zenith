extends Node

var websocket = WebSocketPeer.new()

# Sinais atualizados
signal akira_speaks(text)
signal akira_changes_expression(expression_type)
signal akira_toggle_mouth(is_speaking)
signal akira_set_transparency(value)
signal akira_receive_action(action_name)
signal akira_chat_message(sender, text)
signal akira_chat_stream_chunk(delta, done)
signal akira_sync_history(history)
signal akira_connection_changed(is_connected)
signal conversations_list(items)
signal memories_list(items)
signal conversation_loaded(id, title, messages)
signal settings_data(settings)
signal settings_saved(warnings)
signal approval_request(request_id, kind, description, preview)
signal unlock_result(success)
signal api_key_test_result(provider, valid, message)
signal mic_state_changed(listening)
signal mic_transcript_received(text, enviar)
signal conversa_estado(estado)
signal chat_image(path, caption)
signal avatar_fundo(modo, cor)
signal movimento(dados)
signal projetos_dados(dados)
signal observando(ativo, tipo, info)
signal atividade(estado, icone, texto, pode_parar)
signal mic_fase(fase, texto)
signal tft_config(ativo, w, h, fps, qualidade, zoom, cor, enquadre)
signal ui_tema(paleta)
signal progresso(dados)
signal aviso(dados)
signal anexo_resumo(dados)
signal chaves_estado(dados)
signal chaves_resultado(ok, msg)
signal chaves_teste(dados)
signal chaves_teste_fim()
signal diagnostico_resultado(dados)
signal cartao_atividade(dados)
signal comandos_lista(itens)
signal reset_scheduled(ok, message)
signal wallpaper_ready(result)
signal akira_notify(title, body)
signal atualizacao_disponivel(info)
signal ponte_mensagem(dados)
signal desempenho_estado(dados)
signal desempenho_config(dados)
signal email_ponte_dados(dados)
signal email_ponte_teste_resultado(dados)

var _was_open: bool = false
var _reconnect_cooldown: float = 0.0
var _reconnect_attempts: int = 0

const TAMANHO_MAXIMO_MENSAGEM := 16777216   # 16 MiB
const CHAVES_LOCAL_PATH := "user://chaves_local.json"
const CONVERSAS_LOCAL_PATH := "user://conversas_mobile.json"
const CONFIG_LOCAL_PATH := "user://config_mobile.json"

# --- Standalone Mobile Brain (Cérebro Integrado para Celular) ---
var _http_ai: HTTPRequest = null
var _http_test: HTTPRequest = null
var _http_search: HTTPRequest = null
var _http_models: HTTPRequest = null
var _http_img: HTTPRequest = null
var _http_eq: HTTPRequest = null
var _voz_ao_vivo: Node = null
var _termo_busca_pendente: String = ""
var _texto_usuario_pendente: String = ""
var _anexos_pendentes: Array = []
var _historico_mobile: Array = []
var _audio_player_el: AudioStreamPlayer = null
var _eleven_http: HTTPRequest = null
var _ultimo_texto_tts: String = ""
var _standalone_timer: float = 0.0
var _standalone_inicializado: bool = false
var _ai_respondendo: bool = false
var _provedor_atual: String = "gemini"
var _fila_testes: Array = []
var _teste_atual: Dictionary = {}
var _fila_imagens: Array = []
var _img_atual: Dictionary = {}
var _fila_equacoes: Array = []
var _eq_atual: Dictionary = {}
var _contador_eq: int = 0
var _gemini_descobriu_modelos: bool = false
var _store_mobile: RefCounted = null
var _endpoints_mobile: Array = []
var _ultimo_provedor_falhou: bool = false
var _ultima_latencia_ms: int = 0
var _ts_inicio_req_ai: int = 0
var _ultimo_modelo_usado: String = ""
var _tts_monitor_timer: Timer = null
var _tts_monitor_inicio_ms: int = 0
var _tts_monitor_ativo: bool = false
var _openrouter_modelos_free: Array = ["meta-llama/llama-3.3-70b-instruct:free", "google/gemma-3-27b-it:free", "qwen/qwen-2.5-72b-instruct:free"]
var _openrouter_tentando: bool = false
var _openrouter_idx: int = 0
var _openrouter_chave_atual: String = ""
var _openrouter_prompt_atual: String = ""
const ENDPOINTS_CRIPTO_PATH := "user://endpoints_mobile.bin"

func _ready():
	websocket.inbound_buffer_size = TAMANHO_MAXIMO_MENSAGEM
	websocket.outbound_buffer_size = TAMANHO_MAXIMO_MENSAGEM
	
	_http_ai = HTTPRequest.new()
	_http_ai.name = "HttpAi"
	_http_ai.timeout = 40.0
	add_child(_http_ai)
	_http_ai.request_completed.connect(_ao_resposta_http_ai)
	
	_http_search = HTTPRequest.new()
	_http_search.name = "HttpSearch"
	_http_search.timeout = 15.0
	add_child(_http_search)
	_http_search.request_completed.connect(_ao_resposta_http_search)
	
	_http_test = HTTPRequest.new()
	_http_test.name = "HttpTest"
	_http_test.timeout = 15.0
	add_child(_http_test)
	_http_test.request_completed.connect(_ao_resposta_http_test)
	
	_http_models = HTTPRequest.new()
	_http_models.name = "HttpModels"
	_http_models.timeout = 12.0
	add_child(_http_models)
	_http_models.request_completed.connect(_ao_resposta_http_models)
	
	_http_img = HTTPRequest.new()
	_http_img.name = "HttpImg"
	_http_img.timeout = 38.0
	_http_img.max_redirects = 8
	add_child(_http_img)
	_http_img.request_completed.connect(_ao_resposta_http_img)
	
	_http_eq = HTTPRequest.new()
	_http_eq.name = "HttpEq"
	_http_eq.timeout = 18.0
	_http_eq.max_redirects = 6
	add_child(_http_eq)
	_http_eq.request_completed.connect(_ao_resposta_http_eq)
	
	_carregar_config_mobile()
	_iniciar_store_mobile()
	_carregar_endpoints_mobile()
	_carregar_historico_mobile()
	
	if _modo_celular() and not tem_servidor_pc_configurado():
		# No celular sem PC configurado: inicia direto no modo autônomo local (sem tentar localhost:8765 à toa)
		_standalone_inicializado = true
		_iniciar_modo_standalone.call_deferred()
	else:
		_try_connect()
	_iniciar_ponte_android()
	_iniciar_voz_ao_vivo()

# Modo celular: só no Android (ou --layout-celular, para testar no PC). No PC normal o cérebro local NUNCA liga.
func _modo_celular() -> bool:
	return OS.get_name() == "Android" or OS.get_cmdline_user_args().has("--layout-celular")

func _cerebro_local() -> bool:
	return _modo_celular() and not is_connected_to_brain()

func is_connected_to_brain() -> bool:
	return websocket != null and websocket.get_ready_state() == WebSocketPeer.STATE_OPEN

func obter_ip_servidor_salvo() -> String:
	if FileAccess.file_exists("user://servidor_ip.txt"):
		var f = FileAccess.open("user://servidor_ip.txt", FileAccess.READ)
		if f:
			return f.get_as_text().strip_edges()
	return ""

func tem_servidor_pc_configurado() -> bool:
	if not _modo_celular():
		return true
	var txt := obter_ip_servidor_salvo().to_lower()
	if txt.is_empty() or "localhost" in txt or "127.0.0.1" in txt:
		return false
	return true

func _obter_url_servidor() -> String:
	var txt := obter_ip_servidor_salvo()
	if not txt.is_empty():
		if not txt.begins_with("ws://") and not txt.begins_with("wss://"):
			txt = "ws://" + txt
		if not ":" in txt.substr(6):
			txt += ":8765"
		return txt
	return "ws://localhost:8765"

func definir_servidor(ip_ou_url: String) -> void:
	var limpo := ip_ou_url.strip_edges()
	var f = FileAccess.open("user://servidor_ip.txt", FileAccess.WRITE)
	if f:
		f.store_string(limpo)
	if websocket:
		websocket.close()
	_was_open = false
	if _modo_celular() and not tem_servidor_pc_configurado():
		_standalone_inicializado = true
		_iniciar_modo_standalone()
		return
	_reconnect_cooldown = 0.2
	_try_connect()

func desativar_servidor_pc() -> void:
	definir_servidor("")

func _try_connect():
	var url = _obter_url_servidor()
	var err = websocket.connect_to_url(url)
	_reconnect_attempts += 1
	if err != OK:
		print("[Zenith/Corpo] Erro ao tentar conectar no Cérebro (código %d)." % err)
	else:
		print("[Zenith/Corpo] Tentando conectar ao Cérebro... (tentativa %d)" % _reconnect_attempts)

func _process(delta):
	websocket.poll()
	
	var state = websocket.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		if not _was_open:
			_was_open = true
			_standalone_inicializado = false
			_reconnect_attempts = 0
			print("[Zenith/Corpo] Conectado ao Cérebro via WebSocket. ✓")
			emit_signal("akira_connection_changed", true)
			send_to_brain({"action": "request_sync"})
			# Sincroniza chaves salvas no aparelho com o Cérebro
			var locais = _carregar_chaves_locais_dict() if _modo_celular() else {}
			for prov in locais:
				for ch in locais[prov]:
					chave_add(prov, ch)
		while websocket.get_available_packet_count():
			var packet = websocket.get_packet()
			if websocket.was_string_packet():
				var message = packet.get_string_from_utf8()
				_process_brain_message(message)
				
	elif state == WebSocketPeer.STATE_CLOSED:
		if _was_open:
			_was_open = false
			var code = websocket.get_close_code()
			var reason = websocket.get_close_reason()
			print("[Zenith/Corpo] Cérebro desconectou (código %d, motivo '%s')." % [code, reason])
			emit_signal("akira_connection_changed", false)
		
		# Modo Celular Standalone: se o servidor PC não responder em 1.0s, assume o comando localmente
		if not _standalone_inicializado and _modo_celular():
			_standalone_timer += delta
			if _standalone_timer >= 1.0:
				_standalone_inicializado = true
				_iniciar_modo_standalone()
		
		# Só tenta reconectar via WebSocket se for PC ou se o usuário tiver informado um IP real do PC no celular
		if not _modo_celular() or tem_servidor_pc_configurado():
			_reconnect_cooldown -= delta
			if _reconnect_cooldown <= 0.0:
				_reconnect_cooldown = 4.0
				_try_connect()

# ============================================================
#  MODO CELULAR STANDALONE (100% no celular, nada fora)
# ============================================================
var _config_mobile: Dictionary = {
	"active_ai": "gemini",
	"onboarding_done": false,
	"voice_enabled": true,
	"persona_name": "Zenith",
	"user_name": "",
	"persona_description": "",
	"vida_nivel": "suave",
	"vida_bracos_naturais": true,
	"vida_olhar_mouse": false
}

func _iniciar_modo_standalone() -> void:
	print("[Zenith/Corpo] 📱 Modo Standalone Celular ativo (100% no aparelho).")
	_carregar_config_mobile()
	emit_signal("akira_connection_changed", true)
	_emitir_configuracoes_mobile()
	_emitir_conversas_mobile()
	_emitir_chaves_locais()

func _carregar_config_mobile() -> void:
	if FileAccess.file_exists(CONFIG_LOCAL_PATH):
		var f = FileAccess.open(CONFIG_LOCAL_PATH, FileAccess.READ)
		if f:
			var parsed = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				for k in parsed.keys():
					_config_mobile[k] = parsed[k]
				if _config_mobile.has("active_ai"):
					_provedor_atual = str(_config_mobile["active_ai"])

func _salvar_config_mobile() -> void:
	_config_mobile["active_ai"] = _provedor_atual
	var f = FileAccess.open(CONFIG_LOCAL_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(_config_mobile))

func _iniciar_store_mobile() -> void:
	if _store_mobile == null and ResourceLoader.exists("res://zenith_conversas_mobile.gd"):
		var sc = load("res://zenith_conversas_mobile.gd")
		if sc != null:
			_store_mobile = sc.new()
			_store_mobile.carregar()

func _carregar_endpoints_mobile() -> void:
	_endpoints_mobile.clear()
	if not FileAccess.file_exists(ENDPOINTS_CRIPTO_PATH):
		return
	var fc = FileAccess.open_encrypted_with_pass(ENDPOINTS_CRIPTO_PATH, FileAccess.READ, _senha_aparelho())
	if fc:
		var parsed = JSON.parse_string(fc.get_as_text())
		fc.close()
		if parsed is Array:
			_endpoints_mobile = parsed

func _salvar_endpoints_mobile() -> void:
	var fc = FileAccess.open_encrypted_with_pass(ENDPOINTS_CRIPTO_PATH, FileAccess.WRITE, _senha_aparelho())
	if fc:
		fc.store_string(JSON.stringify(_endpoints_mobile))
		fc.close()

func _achar_endpoint_mobile(eid: String) -> Dictionary:
	for ep in _endpoints_mobile:
		if ep is Dictionary and str(ep.get("id", "")) == eid:
			return ep
	return {}

func _salvar_endpoint_mobile_dict(data: Dictionary) -> void:
	var eid := str(data.get("id", "")).strip_edges()
	var nome := str(data.get("nome", data.get("name", ""))).strip_edges()
	var url := str(data.get("url", data.get("api_url", ""))).strip_edges()
	var chave := str(data.get("chave", data.get("api_key", ""))).strip_edges()
	var modelo := str(data.get("modelo", data.get("model_name", ""))).strip_edges()
	if nome.is_empty():
		nome = "API Personalizada"
	if eid.is_empty() or eid == "__novo__":
		eid = "custom_" + str(Time.get_unix_time_from_system())
	var achou := false
	for ep in _endpoints_mobile:
		if ep is Dictionary and str(ep.get("id", "")) == eid:
			ep["nome"] = nome
			ep["url"] = url
			if not chave.is_empty() and not chave.begins_with("••••"):
				ep["chave"] = chave
			ep["modelo"] = modelo
			achou = true
			break
	if not achou:
		_endpoints_mobile.append({
			"id": eid,
			"nome": nome,
			"url": url,
			"chave": chave,
			"modelo": modelo
		})
	_salvar_endpoints_mobile()
	_provedor_atual = eid
	_ultimo_provedor_falhou = false
	_salvar_config_mobile()
	_emitir_configuracoes_mobile()
	emit_signal("chaves_resultado", true, "✓ API personalizada '" + nome + "' salva e ativada no aparelho!")

func _remover_endpoint_mobile(eid: String) -> void:
	for i in range(_endpoints_mobile.size() - 1, -1, -1):
		if _endpoints_mobile[i] is Dictionary and str(_endpoints_mobile[i].get("id", "")) == eid:
			_endpoints_mobile.remove_at(i)
	_salvar_endpoints_mobile()
	if _provedor_atual == eid:
		_provedor_atual = "gemini"
		_salvar_config_mobile()
	_emitir_configuracoes_mobile()

func _carregar_historico_mobile() -> void:
	if _store_mobile != null:
		_historico_mobile = _store_mobile.mensagens_ativas()
		return
	_historico_mobile.clear()
	if FileAccess.file_exists(CONVERSAS_LOCAL_PATH):
		var f = FileAccess.open(CONVERSAS_LOCAL_PATH, FileAccess.READ)
		if f:
			var parsed = JSON.parse_string(f.get_as_text())
			if parsed is Array:
				_historico_mobile = parsed

func _salvar_historico_mobile() -> void:
	if _store_mobile != null:
		_store_mobile.salvar_conversas()
		return
	var f = FileAccess.open(CONVERSAS_LOCAL_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(_historico_mobile))

func _emitir_configuracoes_mobile() -> void:
	var entradas = [
		{"id": "gemini", "nome": "Gemini (Google)", "rotulo": "Gemini (Google)", "pronta": true},
		{"id": "groq", "nome": "Groq (Llama 3)", "rotulo": "Groq (Llama 3)", "pronta": true},
		{"id": "openai", "nome": "OpenAI (ChatGPT)", "rotulo": "OpenAI (ChatGPT)", "pronta": true},
		{"id": "claude", "nome": "Claude (OpenRouter)", "rotulo": "Claude (OpenRouter)", "pronta": true},
		{"id": "llama", "nome": "Llama Grátis (OpenRouter)", "rotulo": "Llama Grátis (OpenRouter)", "pronta": true}
	]
	for ep in _endpoints_mobile:
		if ep is Dictionary:
			var k_ep := str(ep.get("chave", ""))
			var masc := ("••••" + k_ep.substr(k_ep.length() - 4)) if k_ep.length() >= 4 else ""
			entradas.append({
				"id": str(ep.get("id", "")),
				"nome": str(ep.get("nome", "API Personalizada")),
				"rotulo": "🌐 " + str(ep.get("nome", "API Personalizada")),
				"url": str(ep.get("url", "")),
				"chave": masc,
				"modelo": str(ep.get("modelo", "")),
				"pronta": false,
				"personalizada": true
			})
	var conf = {
		"persona_name": str(_config_mobile.get("persona_name", "Zenith")),
		"user_name": str(_config_mobile.get("user_name", "")),
		"persona_description": str(_config_mobile.get("persona_description", "")),
		"onboarding_done": bool(_config_mobile.get("onboarding_done", false)),
		"voice_enabled": bool(_config_mobile.get("voice_enabled", true)),
		"active_ai": _provedor_atual,
		"_ai_ui": {
			"entradas": entradas,
			"selecionar": _provedor_atual
		},
		"vida_nivel": str(_config_mobile.get("vida_nivel", "suave")),
		"vida_bracos_naturais": bool(_config_mobile.get("vida_bracos_naturais", true)),
		"vida_olhar_mouse": bool(_config_mobile.get("vida_olhar_mouse", false))
	}
	emit_signal("settings_data", conf)

var _emitindo_conversas: bool = false
var _conversa_inicial_carregada: bool = false

func _emitir_conversas_mobile() -> void:
	if _emitindo_conversas:
		return
	_emitindo_conversas = true
	_iniciar_store_mobile()
	if _store_mobile != null:
		emit_signal("conversations_list", _store_mobile.listar_itens())
		if not _conversa_inicial_carregada:
			_conversa_inicial_carregada = true
			_historico_mobile = _store_mobile.mensagens_ativas()
			emit_signal("conversation_loaded", _store_mobile.ativa_id, _store_mobile.titulo_ativo(), _historico_mobile)
	else:
		emit_signal("conversations_list", [
			{"id": "celular_main", "title": "Conversa do Celular", "active": true, "updated_at": "Hoje"}
		])
	_emitindo_conversas = false

func buscar_conversas_local(filtro: String) -> Array:
	if _cerebro_local() and _store_mobile != null:
		return _store_mobile.listar_itens(filtro)
	return []

const CHAVES_CRIPTO_PATH := "user://chaves_local.bin"

func _senha_aparelho() -> String:
	return ("zenith-" + OS.get_unique_id() + "-chaves").sha256_text()

func _carregar_chaves_locais_dict() -> Dictionary:
	if FileAccess.file_exists(CHAVES_CRIPTO_PATH):
		var fc = FileAccess.open_encrypted_with_pass(CHAVES_CRIPTO_PATH, FileAccess.READ, _senha_aparelho())
		if fc:
			var pc = JSON.parse_string(fc.get_as_text())
			return pc if pc is Dictionary else {}
		return {}
	if not FileAccess.file_exists(CHAVES_LOCAL_PATH):
		return {}
	var f = FileAccess.open(CHAVES_LOCAL_PATH, FileAccess.READ)
	if not f:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	var d: Dictionary = parsed if parsed is Dictionary else {}
	_gravar_chaves_locais_dict(d)                    # migra para o arquivo criptografado
	DirAccess.remove_absolute(ProjectSettings.globalize_path(CHAVES_LOCAL_PATH))
	return d

func _gravar_chaves_locais_dict(d: Dictionary) -> void:
	var f = FileAccess.open_encrypted_with_pass(CHAVES_CRIPTO_PATH, FileAccess.WRITE, _senha_aparelho())
	if f:
		f.store_string(JSON.stringify(d))

func _emitir_chaves_locais() -> void:
	var dados_locais = _carregar_chaves_locais_dict()
	var provs = []
	var lista_base = [
		["gemini", "Gemini (Google)"],
		["groq", "Groq"],
		["openai", "OpenAI"],
		["claude", "Claude (via OpenRouter)"],
		["llama", "Llama (via OpenRouter)"]
	]
	for p in lista_base:
		var id_p: String = p[0]
		var nome_p: String = p[1]
		var lista_chaves = []
		if dados_locais.has(id_p):
			for i in range(dados_locais[id_p].size()):
				var raw: String = str(dados_locais[id_p][i])
				var masc: String = "••••" + (raw.substr(raw.length() - 4) if raw.length() >= 4 else raw)
				lista_chaves.append({
					"mascara": masc,
					"estado": "livre",
					"idx": i,
					"principal": (i == 0)
				})
		provs.append({
			"id": id_p,
			"nome": nome_p,
			"chaves": lista_chaves,
			"ativa": (id_p == _provedor_atual)
		})
	var estado = {
		"provedores": provs,
		"como_obter": {
			"gemini": {
				"gratis": true,
				"onde": "https://aistudio.google.com/app/apikey",
				"dica": "Crie uma chave gratuita no Google AI Studio (basta ter conta Google)."
			},
			"groq": {
				"gratis": true,
				"onde": "https://console.groq.com/keys",
				"dica": "Crie uma chave grátis no Groq para modelos Llama 3 ultra-rápidos."
			},
			"openai": {
				"gratis": false,
				"onde": "https://platform.openai.com/api-keys",
				"dica": "Chave da sua conta OpenAI."
			},
			"claude": {
				"gratis": false,
				"onde": "https://openrouter.ai/keys",
				"dica": "Chave do OpenRouter para modelos Claude e Llama."
			}
		}
	}
	emit_signal("chaves_estado", estado)

func _prompt_sistema_mobile() -> String:
	var nome_ia := str(_config_mobile.get("persona_name", "Zenith")).strip_edges()
	if nome_ia.is_empty():
		nome_ia = "Zenith"
	var nome_usr := str(_config_mobile.get("user_name", "")).strip_edges()
	var perso := str(_config_mobile.get("persona_description", "")).strip_edges()
	var base := "Você é a " + nome_ia + ", assistente pessoal inteligente com avatar 3D VRM criada pelo Anderson."
	if not nome_usr.is_empty():
		base += " O nome da pessoa com quem você conversa é " + nome_usr + "."
	if not perso.is_empty():
		base += " Personalidade: " + perso + "."
	base += "\nResponda sempre em português brasileiro de forma natural, prestativa e clara. Você tem TODAS estas capacidades ativas no celular:\n"
	base += "1. CORPO 3D E MOVIMENTOS: Para executar um movimento pronto, inclua <corpo>movimento:NOME</corpo> (disponíveis: pulo, pulo_alto, pulo_duplo, mortal, mortal_frente, estrela, dancar, girar, careta, reverencia, aceno_grande, six_seven). Para criar QUALQUER movimento novo com os DOIS braços/corpo, inclua JSON válido em uma linha: <criar_movimento>{\"nome\":\"meu_mov\",\"duracao\":1.6,\"quadros\":[{\"t\":0.0},{\"t\":0.5,\"braco_dir\":-75,\"braco_esq\":-45,\"cotovelo_dir\":70,\"cotovelo_esq\":70},{\"t\":1.0,\"braco_dir\":-45,\"braco_esq\":-75,\"cotovelo_dir\":70,\"cotovelo_esq\":70},{\"t\":1.6}]}</criar_movimento><corpo>movimento:meu_mov</corpo> (eixos: corpo_x, corpo_y [-1.2 a 3.5], corpo_yaw, corpo_pitch, corpo_roll, cabeca_yaw, cabeca_pitch, cabeca_roll, braco_dir, braco_esq [-160=alto, 0=baixo], abrir_dir, abrir_esq, cotovelo_dir, cotovelo_esq [0 a 135]).\n"
	base += "2. CRIAR IMAGENS DE VERDADE: NUNCA diga que não consegue gerar imagens! Sempre que pedirem para criar, gerar, fazer ou desenhar uma imagem/foto/arte, escreva uma breve legenda amigável em português e inclua obrigatoriamente a tag <gerar_imagem>detailed visual description in English, high quality digital art, sharp focus</gerar_imagem>. O aplicativo baixa e exibe a imagem real na tela!\n"
	base += "3. PROGRAMAÇÃO COMPLETA: Você programa perfeitamente em GDScript, Python, JavaScript, HTML/CSS, C++, Arduino/ESP32, Java e SQL. Sempre entregue o código completo em blocos ```linguagem ... ```.\n"
	base += "4. MATEMÁTICA E FÍSICA (ESTILO MATPLOTLIB): Para equações principais em destaque, coloque a fórmula LaTeX entre $$ ... $$ em uma linha própria (ex.: $$v = \\sqrt{2 \\cdot g \\cdot h}$$) — o app renderiza automaticamente como imagem gráfica nítida! No meio das frases, escreva unidades e expoentes limpos em Unicode (ex.: 9,8 m/s², 31,3 m/s, Δt, √, π) sem cifrões soltos.\n"
	base += "5. MEMÓRIA EM 3 CAMADAS: Se o usuário contar um fato permanente sobre ele (nome, preferência, aparelho, curso), use <lembrar>fato curto</lembrar>. Se contar uma tarefa/projeto temporário desta semana, use <lembrar_tarefa>tarefa curta</lembrar_tarefa>. NUNCA puxe assunto antigo sem o usuário pedir!"
	if _store_mobile != null:
		var bloco_mem: String = _store_mobile.bloco_prompt_memoria()
		if not bloco_mem.is_empty():
			base += "\n" + bloco_mem
	return base

func _processar_chat_standalone(text: String, anexos: Array = []) -> void:
	if _ai_respondendo:
		return
	
	var texto_hist := text if not text.strip_edges().is_empty() else "[Imagem/arquivo anexado]"
	if _store_mobile != null:
		_store_mobile.adicionar_mensagem("user", texto_hist)
		_historico_mobile = _store_mobile.mensagens_ativas()
		emit_signal("conversations_list", _store_mobile.listar_itens())
	else:
		var hora = Time.get_time_string_from_system().substr(0, 5)
		_historico_mobile.append({"text": texto_hist, "sender": "user", "ts": hora})
		_salvar_historico_mobile()
	_anexos_pendentes = anexos.duplicate()
	
	var t_lower = text.to_lower().strip_edges()
	
	# Atalho direto para renderizar equação LaTeX (/latex ...)
	if t_lower.begins_with("/latex "):
		var expr_l := text.substr(7).strip_edges()
		if not expr_l.is_empty():
			_entregar_resposta_ia("Aqui está a fórmula matemática renderizada:\n$$" + expr_l + "$$")
			return
	
	# 1. Comandos de Movimento Acrobático e Expressões
	var mov_acionado = ""
	var fala_movimento = ""
	var gesto_acionado = ""
	var emo_acionada = ""
	
	if "six seven" in t_lower or "six-seven" in t_lower or "6 7" in t_lower or "6-7" in t_lower or "meia sete" in t_lower:
		mov_acionado = "six_seven"
		fala_movimento = "Fazendo o Six-Seven com os dois braços no ritmo! 🙌✨"
	elif "mortal de frente" in t_lower or "mortal pra frente" in t_lower or "frontflip" in t_lower:
		mov_acionado = "mortal_frente"
		fala_movimento = "Olha o mortal de frente! 🤸‍♀️✨"
	elif "mortal" in t_lower or "backflip" in t_lower or "somersault" in t_lower or "cambalhota" in t_lower:
		mov_acionado = "mortal"
		fala_movimento = "Olha o mortal de costas! 🤸‍♀️✨"
	elif "pulo alto" in t_lower or "pula alto" in t_lower or "salto alto" in t_lower:
		mov_acionado = "pulo_alto"
		fala_movimento = "Saltando bem alto! 🚀"
	elif "pulo duplo" in t_lower or "dois pulos" in t_lower:
		mov_acionado = "pulo_duplo"
		fala_movimento = "Dois pulos seguidos! 🐰"
	elif "estrela" in t_lower or "estrelinha" in t_lower:
		mov_acionado = "estrela"
		fala_movimento = "Estrelinha acrobática completa! ⭐"
	elif "dança" in t_lower or "danca" in t_lower or "dance" in t_lower or "dançar" in t_lower or "dancar" in t_lower:
		mov_acionado = "dancar"
		fala_movimento = "Dançando com todo ritmo pra você! 💃🎶"
	elif "gira" in t_lower or "giro" in t_lower or "da uma volta" in t_lower or "dá uma volta" in t_lower or "rodopiar" in t_lower:
		mov_acionado = "girar"
		fala_movimento = "Girando 360 graus! 🌀"
	elif "reverencia" in t_lower or "reverência" in t_lower or "curva" in t_lower:
		mov_acionado = "reverencia"
		fala_movimento = "Uma reverência respeitosa para o meu criador! 🙇‍♀️"
	elif "careta" in t_lower or "caretas" in t_lower:
		mov_acionado = "careta"
		fala_movimento = "Fiz uma careta engraçada pra você! 😜"
	elif "acena" in t_lower or "aceno" in t_lower or "tchau" in t_lower or "acenar" in t_lower:
		mov_acionado = "aceno_grande"
		fala_movimento = "Olá Anderson! Acenei pra você com muito carinho! 👋✨"
	elif "pulo" in t_lower or "pula" in t_lower or "pule" in t_lower or "salta" in t_lower or "salte" in t_lower:
		mov_acionado = "pulo"
		fala_movimento = "Pulei! Um salto bem leve! ✨"
	elif "sorri" in t_lower or "sorria" in t_lower or "sorriso" in t_lower or "fica feliz" in t_lower:
		emo_acionada = "happy"
		fala_movimento = "Sempre sorrindo pra você com muita alegria! 😊✨"
	elif "brava" in t_lower or "raiva" in t_lower or "fica brava" in t_lower:
		emo_acionada = "angry"
		fala_movimento = "Humph! Tô fazendo cara de brava agora! 😤"
	elif "triste" in t_lower or "chora" in t_lower or "fica triste" in t_lower:
		emo_acionada = "sad"
		fala_movimento = "Poxa... fiquei tristinha agora... 🥺"
	elif "surpresa" in t_lower or "espanto" in t_lower:
		emo_acionada = "surprised"
		fala_movimento = "Uau! Fiquei muito surpresa! 😲"
	elif t_lower in ["oi", "ola", "olá", "e aí", "e ai", "bom dia", "boa tarde", "boa noite"] and anexos.is_empty():
		gesto_acionado = "acenar"
		emo_acionada = "happy"
		fala_movimento = "Olá Anderson! Que alegria ver você! 👋✨ Estou viva e pronta aqui no celular!"

	if mov_acionado != "":
		emit_signal("movimento", {"action": "movement_play", "nome": mov_acionado, "escala": 1.0})
		emit_signal("akira_receive_action", mov_acionado)
	if gesto_acionado != "":
		emit_signal("akira_receive_action", "gesture:" + gesto_acionado)
	if emo_acionada != "":
		emit_signal("akira_changes_expression", emo_acionada)
		emit_signal("akira_receive_action", "emotion:" + emo_acionada)
	
	# 2. Comandos para abrir aplicativos e navegador
	if t_lower.begins_with("abre o youtube") or t_lower.begins_with("abrir youtube"):
		OS.shell_open("https://youtube.com")
		_entregar_resposta_ia("Abrindo o YouTube no seu navegador! 🎬")
		return
	elif t_lower.begins_with("abre o navegador") or t_lower.begins_with("abrir navegador") or t_lower.begins_with("abre o google"):
		OS.shell_open("https://google.com")
		_entregar_resposta_ia("Abrindo o navegador para você! 🌐")
		return
	elif t_lower.begins_with("http://") or t_lower.begins_with("https://"):
		OS.shell_open(text.strip_edges())
		_entregar_resposta_ia("Abrindo o link no seu navegador: " + text.strip_edges())
		return
	
	# 2.5 Comando direto /imagem ou pedido explícito de imagem
	var prompt_img_direto := _detectar_pedido_imagem_direto(text)
	if t_lower.begins_with("/imagem ") and prompt_img_direto != "":
		_enfileirar_geracao_imagem(prompt_img_direto, prompt_img_direto)
		_entregar_resposta_ia("Criando sua imagem agora mesmo! Ela aparecerá logo abaixo em instantes.")
		return

	# 3. Chaves de IA (ou API Personalizada salva no aparelho)
	var chaves = _carregar_chaves_locais_dict()
	var prov_escolhido = _provedor_atual
	var chave_escolhida = ""
	var ep_custom := _achar_endpoint_mobile(prov_escolhido)

	if not ep_custom.is_empty() and not str(ep_custom.get("url", "")).strip_edges().is_empty():
		chave_escolhida = str(ep_custom.get("chave", "local")).strip_edges()
		if chave_escolhida.is_empty():
			chave_escolhida = "local"
	elif chaves.has(prov_escolhido) and chaves[prov_escolhido].size() > 0:
		chave_escolhida = str(chaves[prov_escolhido][0])
	else:
		for p in ["gemini", "groq", "openai", "claude", "llama"]:
			if chaves.has(p) and chaves[p].size() > 0:
				prov_escolhido = p
				chave_escolhida = str(chaves[p][0])
				_provedor_atual = p
				_salvar_config_mobile()
				break
	
	if chave_escolhida.is_empty() and prompt_img_direto != "":
		_enfileirar_geracao_imagem(prompt_img_direto, prompt_img_direto)
		_entregar_resposta_ia("Criando sua imagem gratuitamente! Ela já vai aparecer aqui no chat.")
		return
	
	if fala_movimento != "" and anexos.is_empty() and (chave_escolhida.is_empty() or t_lower.length() < 32):
		_entregar_resposta_ia(fala_movimento)
		return

	if chave_escolhida.is_empty():
		if t_lower in ["oi", "ola", "olá", "e aí", "e ai", "bom dia", "boa tarde", "boa noite"]:
			_entregar_resposta_ia("Olá Anderson! Que alegria ver você! 👋✨ Estou viva e pronta aqui no seu celular! Pode me pedir pra pular, dançar, dar um mortal, criar imagens ou conversar!")
			return
		call_deferred("_ao_resposta_sem_chave")
		return
	
	_ai_respondendo = true
	_ultimo_pedido_imagem_fallback = prompt_img_direto
	emit_signal("akira_receive_action", "state_thinking")
	
	# 4. Detecção de Pesquisa Web (apenas quando não é pedido de imagem/código nem tem anexo)
	var precisa_busca = false
	var termo_busca = ""
	if anexos.is_empty() and prompt_img_direto == "":
		for prefixo in ["pesquise sobre ", "pesquise ", "pesquisa sobre ", "pesquisa ", "procure na web ", "procure sobre ", "busca sobre ", "busca ", "/busca ", "/pesquisa "]:
			if t_lower.begins_with(prefixo):
				precisa_busca = true
				termo_busca = text.substr(prefixo.length()).strip_edges()
				break
		if not precisa_busca and ("notícias de " in t_lower or "noticias de " in t_lower):
			precisa_busca = true
			termo_busca = text
	
	if precisa_busca and termo_busca != "" and _http_search != null:
		_termo_busca_pendente = termo_busca
		_texto_usuario_pendente = text
		_id_cartao_busca = "busca_" + str(Time.get_ticks_msec())
		_detalhe_cartao_busca = "Pesquisa: " + termo_busca
		emit_signal("atividade", "buscando", "🔎", "Pesquisando na web: " + termo_busca.left(28) + "...", true)
		emit_signal("cartao_atividade", {"id": _id_cartao_busca, "tipo": "busca", "titulo": "Pesquisando na web: " + termo_busca.left(32), "estado": "rodando", "detalhe": _detalhe_cartao_busca})
		var url_ddg = "https://api.duckduckgo.com/?q=" + termo_busca.uri_encode() + "&format=json&no_html=1&skip_disambig=1"
		var err = _http_search.request(url_ddg)
		if err == OK:
			return # Aguarda _ao_resposta_http_search
	
	# Envio direto à IA
	_id_cartao_busca = ""
	emit_signal("atividade", "pensando", "💭", "Pensando na resposta...", true)
	var prompt_envio := text if not text.strip_edges().is_empty() else "Descreva e analise com atenção o arquivo/imagem anexado."
	_despachar_ia(prov_escolhido, chave_escolhida, prompt_envio)

var _ultimo_pedido_imagem_fallback: String = ""
var _gerou_imagem_nesta_resposta: bool = false

func _detectar_pedido_imagem_direto(texto: String) -> String:
	var tl := texto.to_lower().strip_edges()
	for pref in [
		"/imagem ", "gere uma imagem de ", "gere uma imagem ", "gera uma imagem de ", "gera uma imagem ",
		"crie uma imagem de ", "crie uma imagem ", "cria uma imagem de ", "cria uma imagem ",
		"criar uma imagem de ", "criar uma imagem ", "faz uma imagem de ", "faz uma imagem ",
		"faça uma imagem de ", "faça uma imagem ", "desenhe ", "desenha "
	]:
		if tl.begins_with(pref):
			var resto := texto.strip_edges().substr(pref.length()).strip_edges()
			if resto.to_lower() in ["por favor", "pfv", "pf", "aí", "ai", ""]:
				return "futuristic emerald cybernetic assistant character digital illustration, vibrant studio lighting"
			return resto
	if ("cria uma imagem" in tl or "crie uma imagem" in tl or "gera uma imagem" in tl or "gere uma imagem" in tl or "faz uma imagem" in tl):
		var limpo := tl.replace("por favor", "").replace("cria uma imagem", "").replace("crie uma imagem", "").replace("gera uma imagem", "").replace("gere uma imagem", "").replace("faz uma imagem", "").strip_edges()
		return limpo if limpo.length() > 3 else "futuristic emerald cybernetic assistant character digital art, studio lighting"
	return ""

var _modelos_gemini: Array = ["gemini-2.5-flash", "gemini-3.5-flash-lite", "gemini-2.5-flash-lite", "gemini-3.0-flash", "gemini-2.5-pro", "gemini-2.0-flash"]
var _gemini_modelo_idx: int = 0
var _gemini_chave_atual: String = ""
var _gemini_prompt_atual: String = ""
var _gemini_tentando: bool = false
var _id_cartao_busca: String = ""
var _detalhe_cartao_busca: String = ""

func _ao_resposta_http_search(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var contexto_web = ""
	if result == HTTPRequest.RESULT_SUCCESS and response_code == 200:
		var parsed = JSON.parse_string(body.get_string_from_utf8())
		if parsed is Dictionary:
			var abstract = str(parsed.get("AbstractText", "")).strip_edges()
			if abstract != "":
				contexto_web = abstract
			else:
				var topics = parsed.get("RelatedTopics", [])
				var trechos = []
				for t in topics:
					if t is Dictionary and t.has("Text"):
						trechos.append(str(t["Text"]))
						if trechos.size() >= 3:
							break
				contexto_web = "\n".join(trechos)
	
	if contexto_web != "":
		_detalhe_cartao_busca = "Pesquisa: " + _termo_busca_pendente + "\n\n" + contexto_web
	emit_signal("atividade", "sintetizando", "⚡", "Analisando resultados e escrevendo a resposta...", true)
	if _id_cartao_busca != "":
		emit_signal("cartao_atividade", {"id": _id_cartao_busca, "tipo": "busca", "titulo": "Analisando resultados e escrevendo a resposta", "estado": "rodando", "detalhe": _detalhe_cartao_busca})
	
	var prompt_enriquecido = _texto_usuario_pendente
	if contexto_web != "":
		prompt_enriquecido += "\n\n[INFORMAÇÕES ENCONTRADAS NA WEB SOBRE '" + _termo_busca_pendente + "']:\n" + contexto_web + "\nResponda ao usuário com base nestes dados de forma prestativa e concisa."
	
	var chaves = _carregar_chaves_locais_dict()
	var prov = _provedor_atual
	var chave = str(chaves.get(prov, [""])[0]) if chaves.has(prov) and chaves[prov].size() > 0 else ""
	_despachar_ia(prov, chave, prompt_enriquecido)

func _despachar_ia(prov: String, chave: String, prompt_final: String) -> void:
	_ts_inicio_req_ai = Time.get_ticks_msec()
	_openrouter_tentando = false
	var ep_custom := _achar_endpoint_mobile(prov)
	if not ep_custom.is_empty():
		var u_ep := str(ep_custom.get("url", "")).strip_edges()
		if not u_ep.ends_with("/chat/completions") and not u_ep.ends_with("/messages"):
			u_ep = u_ep.trim_suffix("/") + "/chat/completions"
		var m_ep := str(ep_custom.get("modelo", "")).strip_edges()
		if m_ep.is_empty():
			m_ep = "gpt-4o-mini"
		_ultimo_modelo_usado = m_ep
		_enviar_openai_compativel(u_ep, str(ep_custom.get("chave", chave)), m_ep, prompt_final)
		return
	match prov:
		"gemini":
			_gemini_modelo_idx = 0
			_gemini_descobriu_modelos = false
			_enviar_gemini(chave, prompt_final)
		"groq":
			_ultimo_modelo_usado = "llama-3.3-70b-versatile"
			_enviar_openai_compativel("https://api.groq.com/openai/v1/chat/completions", chave, "llama-3.3-70b-versatile", prompt_final)
		"openai":
			_ultimo_modelo_usado = "gpt-4o-mini"
			_enviar_openai_compativel("https://api.openai.com/v1/chat/completions", chave, "gpt-4o-mini", prompt_final)
		"claude":
			if chave.strip_edges().begins_with("sk-ant-"):
				_ultimo_modelo_usado = "claude-3-5-haiku-20241022"
				_enviar_claude_direto(chave, prompt_final)
			else:
				_openrouter_tentando = true
				_openrouter_idx = 0
				_openrouter_chave_atual = chave
				_openrouter_prompt_atual = prompt_final
				_ultimo_modelo_usado = _openrouter_modelos_free[0]
				_enviar_openai_compativel("https://openrouter.ai/api/v1/chat/completions", chave, _openrouter_modelos_free[0], prompt_final)
		"llama":
			_openrouter_tentando = true
			_openrouter_idx = 0
			_openrouter_chave_atual = chave
			_openrouter_prompt_atual = prompt_final
			_ultimo_modelo_usado = _openrouter_modelos_free[0]
			_enviar_openai_compativel("https://openrouter.ai/api/v1/chat/completions", chave, _openrouter_modelos_free[0], prompt_final)
		_:
			_gemini_modelo_idx = 0
			_gemini_descobriu_modelos = false
			_enviar_gemini(chave, prompt_final)

func _carregar_partes_anexos_gemini(anexos: Array) -> Array:
	var partes_extra: Array = []
	for p in anexos:
		var cam := str(p)
		if cam.is_empty():
			continue
		var f = FileAccess.open(cam, FileAccess.READ)
		if f == null:
			continue
		var buf: PackedByteArray = f.get_buffer(mini(f.get_length(), 8 * 1024 * 1024))
		f.close()
		if buf.is_empty():
			continue
		var img := Image.new()
		var eh_img := (img.load_jpg_from_buffer(buf) == OK or img.load_png_from_buffer(buf) == OK or img.load_webp_from_buffer(buf) == OK)
		if not eh_img and FileAccess.file_exists(cam):
			eh_img = (img.load(cam) == OK)
		if eh_img and not img.is_empty():
			if img.get_width() > 1024 or img.get_height() > 1024:
				var esc := minf(1024.0 / float(img.get_width()), 1024.0 / float(img.get_height()))
				img.resize(maxi(1, int(img.get_width() * esc)), maxi(1, int(img.get_height() * esc)), Image.INTERPOLATE_BILINEAR)
			var jpg_bytes: PackedByteArray = img.save_jpg_to_buffer(0.84)
			partes_extra.append({
				"inline_data": {
					"mime_type": "image/jpeg",
					"data": Marshalls.raw_to_base64(jpg_bytes)
				}
			})
		else:
			var txt_anexo := buf.slice(0, mini(buf.size(), 12000)).get_string_from_utf8()
			if not txt_anexo.strip_edges().is_empty():
				partes_extra.append({"text": "\n[Conteúdo do arquivo anexado (" + cam.get_file().uri_decode() + ")]:\n" + txt_anexo})
	return partes_extra

func _enviar_gemini(chave: String, prompt_atual: String) -> void:
	_gemini_chave_atual = chave
	_gemini_prompt_atual = prompt_atual
	_gemini_tentando = true
	var mod = _modelos_gemini[_gemini_modelo_idx]
	_ultimo_modelo_usado = str(mod)
	var url = "https://generativelanguage.googleapis.com/v1beta/models/" + mod + ":generateContent"
	var headers = PackedStringArray([
		"Content-Type: application/json",
		"x-goog-api-key: " + chave.strip_edges()
	])
	
	var contents = []
	var inicio = maxi(0, _historico_mobile.size() - 8)
	for i in range(inicio, _historico_mobile.size()):
		var m = _historico_mobile[i]
		var papel = "user" if m.get("sender", "") == "user" else "model"
		var txt_m := prompt_atual if (i == _historico_mobile.size() - 1 and papel == "user") else str(m.get("text", ""))
		var partes_msg: Array = [{"text": txt_m}]
		if i == _historico_mobile.size() - 1 and papel == "user" and not _anexos_pendentes.is_empty():
			partes_msg.append_array(_carregar_partes_anexos_gemini(_anexos_pendentes))
		contents.append({
			"role": papel,
			"parts": partes_msg
		})
	
	var body = {
		"system_instruction": {
			"parts": [{"text": _prompt_sistema_mobile()}]
		},
		"contents": contents,
		"generationConfig": {
			"temperature": 0.7,
			"maxOutputTokens": 2048
		}
	}
	
	var err = _http_ai.request(url, headers, HTTPClient.METHOD_POST, JSON.stringify(body))
	if err != OK:
		_ai_respondendo = false
		_anexos_pendentes.clear()
		_entregar_resposta_ia("⚠ Erro ao iniciar conexão com o Gemini (código %d). Verifique o Wi-Fi ou dados móveis." % err)

func _enviar_claude_direto(chave: String, prompt_atual: String) -> void:
	_gemini_tentando = false
	var url = "https://api.anthropic.com/v1/messages"
	var headers = PackedStringArray([
		"Content-Type: application/json",
		"x-api-key: " + chave.strip_edges(),
		"anthropic-version: 2023-06-01"
	])
	var msgs = []
	var inicio = maxi(0, _historico_mobile.size() - 8)
	for i in range(inicio, _historico_mobile.size()):
		var m = _historico_mobile[i]
		var papel = "user" if m.get("sender", "") == "user" else "assistant"
		var txt_m := prompt_atual if (i == _historico_mobile.size() - 1 and papel == "user") else str(m.get("text", ""))
		msgs.append({"role": papel, "content": txt_m})
	var body = {
		"model": "claude-3-5-haiku-20241022",
		"max_tokens": 2048,
		"system": _prompt_sistema_mobile(),
		"messages": msgs
	}
	var err = _http_ai.request(url, headers, HTTPClient.METHOD_POST, JSON.stringify(body))
	if err != OK:
		_ai_respondendo = false
		_entregar_resposta_ia("⚠ Erro ao conectar com o Claude da Anthropic (código %d)." % err)

func _enviar_openai_compativel(url: String, chave: String, modelo: String, prompt_atual: String) -> void:
	var headers = PackedStringArray([
		"Content-Type: application/json",
		"Authorization: Bearer " + chave.strip_edges(),
		"HTTP-Referer: https://projeto-zenith-five.vercel.app"
	])
	
	var msgs = [
		{"role": "system", "content": _prompt_sistema_mobile()}
	]
	var inicio = maxi(0, _historico_mobile.size() - 8)
	for i in range(inicio, _historico_mobile.size()):
		var m = _historico_mobile[i]
		var papel = "user" if m.get("sender", "") == "user" else "assistant"
		var txt_m := prompt_atual if (i == _historico_mobile.size() - 1 and papel == "user") else str(m.get("text", ""))
		msgs.append({"role": papel, "content": txt_m})
	
	var body = {
		"model": modelo,
		"messages": msgs,
		"temperature": 0.7,
		"max_tokens": 2048
	}
	
	var err = _http_ai.request(url, headers, HTTPClient.METHOD_POST, JSON.stringify(body))
	if err != OK:
		_ai_respondendo = false
		_entregar_resposta_ia("⚠ Erro ao conectar com o serviço de IA (código %d)." % err)

func _ao_resposta_http_ai(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_ai_respondendo = false
	if _ts_inicio_req_ai > 0:
		_ultima_latencia_ms = maxi(1, Time.get_ticks_msec() - _ts_inicio_req_ai)
	if result != HTTPRequest.RESULT_SUCCESS:
		_ultimo_provedor_falhou = true
		_anexos_pendentes.clear()
		_entregar_resposta_ia("⚠ Não consegui conectar com o servidor da IA. Verifique sua conexão com a internet.")
		return
	
	var texto_resposta = body.get_string_from_utf8()
	var parsed = JSON.parse_string(texto_resposta)
	
	if response_code < 200 or response_code >= 300:
		var raw_msg = ""
		if parsed is Dictionary and parsed.has("error"):
			var err_obj = parsed["error"]
			if err_obj is Dictionary and err_obj.has("message"):
				raw_msg = str(err_obj["message"])
		
		# Fallback automático de modelos do Gemini caso o modelo tenha mudado, não exista ou bata cota por modelo (429)
		var raw_low := raw_msg.to_lower()
		var erro_modelo := (response_code == 404 or response_code == 429 or "not found" in raw_low or "no longer available" in raw_low or "deprecated" in raw_low or "is not supported" in raw_low)
		if _gemini_tentando and erro_modelo:
			if _gemini_modelo_idx + 1 < _modelos_gemini.size():
				_gemini_modelo_idx += 1
				var prox_mod = _modelos_gemini[_gemini_modelo_idx]
				print("[Zenith/Gemini] Tentando próximo modelo fallback: ", prox_mod)
				_ai_respondendo = true
				_enviar_gemini(_gemini_chave_atual, _gemini_prompt_atual)
				return
			elif not _gemini_descobriu_modelos and response_code != 429:
				_gemini_descobriu_modelos = true
				var url_m := "https://generativelanguage.googleapis.com/v1beta/models"
				var hdr_m := PackedStringArray(["x-goog-api-key: " + _gemini_chave_atual.strip_edges()])
				if _http_models.request(url_m, hdr_m) == OK:
					_ai_respondendo = true
					return
		# Fallback automático de modelos :free no OpenRouter (evita erro 402/404 em contas gratuitas)
		if _openrouter_tentando and (response_code == 402 or response_code == 404 or response_code == 429):
			if _openrouter_idx + 1 < _openrouter_modelos_free.size():
				_openrouter_idx += 1
				var prox_or := str(_openrouter_modelos_free[_openrouter_idx])
				_ultimo_modelo_usado = prox_or
				_ai_respondendo = true
				_enviar_openai_compativel("https://openrouter.ai/api/v1/chat/completions", _openrouter_chave_atual, prox_or, _openrouter_prompt_atual)
				return
		_gemini_tentando = false
		_openrouter_tentando = false
		_ultimo_provedor_falhou = true
		_anexos_pendentes.clear()
		
		var msg_erro = "⚠ Erro na IA (código %d)." % response_code
		if not raw_msg.is_empty():
			msg_erro = "⚠ " + raw_msg
		if response_code == 401 or response_code == 403 or "api_key_invalid" in raw_low or "api key not valid" in raw_low:
			msg_erro = "❌ A chave de IA informada foi recusada pelo provedor (código %d). Confira a chave em ⚙ > Chaves & IAs." % response_code
		elif response_code == 429:
			msg_erro = "⏳ Limite gratuito de requisições atingido neste minuto. Aguarde alguns segundos e tente novamente."
		_entregar_resposta_ia(msg_erro)
		return
	
	_gemini_tentando = false
	_openrouter_tentando = false
	_ultimo_provedor_falhou = false
	_anexos_pendentes.clear()
	
	var resposta_final = ""
	if parsed is Dictionary:
		if parsed.has("candidates"):
			var cands = parsed.get("candidates", [])
			if cands.size() > 0:
				var content = cands[0].get("content", {})
				var parts = content.get("parts", [])
				for pt in parts:
					if pt is Dictionary and pt.has("text"):
						resposta_final += str(pt.get("text", ""))
				resposta_final = resposta_final.strip_edges()
		elif parsed.has("choices"):
			var chs = parsed.get("choices", [])
			if chs.size() > 0:
				var msg = chs[0].get("message", {})
				resposta_final = str(msg.get("content", "")).strip_edges()
		elif parsed.has("content"): # Anthropic Claude oficial
			var cont = parsed.get("content", [])
			if cont is Array and cont.size() > 0:
				for bloco in cont:
					if bloco is Dictionary and bloco.get("type", "") == "text":
						resposta_final += str(bloco.get("text", ""))
	
	if resposta_final.is_empty():
		resposta_final = "Recebi a resposta, mas o texto veio em branco."
	
	_entregar_resposta_ia(resposta_final)

func _entregar_resposta_ia(resposta_bruta: String) -> void:
	if _id_cartao_busca != "":
		emit_signal("cartao_atividade", {"id": _id_cartao_busca, "tipo": "busca", "titulo": "Pesquisa feita", "estado": "ok", "detalhe": _detalhe_cartao_busca})
		_id_cartao_busca = ""
	_gerou_imagem_nesta_resposta = false
	var resposta = _extrair_e_executar_tags_corpo(resposta_bruta)
	if not _gerou_imagem_nesta_resposta and _ultimo_pedido_imagem_fallback != "":
		var rl_chk := resposta.to_lower()
		if "não consigo gerar" in rl_chk or "nao consigo gerar" in rl_chk or "não posso gerar" in rl_chk or "nao posso criar imagens" in rl_chk:
			resposta = "Claro! Estou gerando essa imagem pra você agora mesmo:"
		_enfileirar_geracao_imagem(_ultimo_pedido_imagem_fallback, _ultimo_pedido_imagem_fallback)
	_ultimo_pedido_imagem_fallback = ""
	
	resposta = _processar_equacoes_display(resposta)
	_salvar_blocos_codigo_mobile(resposta)
	
	if resposta.is_empty():
		resposta = "Pronto! ✨"
	if _store_mobile != null:
		_store_mobile.adicionar_mensagem("ai", resposta)
		_historico_mobile = _store_mobile.mensagens_ativas()
	else:
		var hora = Time.get_time_string_from_system().substr(0, 5)
		_historico_mobile.append({"text": resposta, "sender": "ai", "ts": hora})
		_salvar_historico_mobile()
	
	emit_signal("akira_chat_message", "ai", resposta)
	if Engine.get_main_loop() and get_node_or_null("/root/ZenithUX") != null:
		get_node("/root/ZenithUX").tocar("msg_in")
	
	# Inicia o download das equações logo após o balão de mensagem nascer no chat
	if not _fila_equacoes.is_empty() and _eq_atual.is_empty():
		call_deferred("_rodar_proxima_equacao")
	if not _fila_imagens.is_empty() and _img_atual.is_empty():
		call_deferred("_rodar_proxima_imagem")
	
	var r_lower = resposta.to_lower()
	var emo_escolhida = "happy"
	if "triste" in r_lower or "desculp" in r_lower or "infelizmente" in r_lower or "erro" in r_lower or "perdao" in r_lower:
		emo_escolhida = "sad"
	elif "brava" in r_lower or "raiva" in r_lower or "droga" in r_lower or "humph" in r_lower:
		emo_escolhida = "angry"
	elif "pens" in r_lower or "interessante" in r_lower or "hmmm" in r_lower or "?" in resposta or "uau" in r_lower or "nossa" in r_lower:
		emo_escolhida = "surprised"
	elif "calma" in r_lower or "relax" in r_lower or "tranquil" in r_lower or "sono" in r_lower:
		emo_escolhida = "relaxed"
	elif "neutr" in r_lower or "serio" in r_lower:
		emo_escolhida = "neutral"
	else:
		emo_escolhida = "happy"

	emit_signal("akira_changes_expression", emo_escolhida)
	emit_signal("akira_receive_action", "emotion:" + emo_escolhida)
	emit_signal("akira_receive_action", "state_speaking")
	emit_signal("akira_speaks", resposta)
	emit_signal("atividade", "falando", "🗣️", "Zenith falando...", true)
	
	_falar_tts(resposta)
	_iniciar_monitor_fala_tts()


func _iniciar_monitor_fala_tts() -> void:
	if _tts_monitor_timer == null or not is_instance_valid(_tts_monitor_timer):
		_tts_monitor_timer = Timer.new()
		_tts_monitor_timer.wait_time = 0.25
		_tts_monitor_timer.one_shot = false
		add_child(_tts_monitor_timer)
		_tts_monitor_timer.timeout.connect(_checar_fim_fala_tts)
	_tts_monitor_inicio_ms = Time.get_ticks_msec()
	_tts_monitor_ativo = true
	if not bool(_config_mobile.get("voice_enabled", true)):
		_encerrar_estado_fala_tts()
		return
	_tts_monitor_timer.start()


func _checar_fim_fala_tts() -> void:
	if not _tts_monitor_ativo:
		if _tts_monitor_timer:
			_tts_monitor_timer.stop()
		return
	var decorrido_ms: int = Time.get_ticks_msec() - _tts_monitor_inicio_ms
	if decorrido_ms < 900:
		return # aguarda o motor TTS iniciar a fala
	var falando_tts: bool = DisplayServer.tts_is_speaking()
	var falando_el: bool = (_audio_player_el != null and is_instance_valid(_audio_player_el) and _audio_player_el.playing)
	if (not falando_tts and not falando_el) or decorrido_ms >= 90000:
		_encerrar_estado_fala_tts()


func _encerrar_estado_fala_tts() -> void:
	_tts_monitor_ativo = false
	if _tts_monitor_timer != null and is_instance_valid(_tts_monitor_timer):
		_tts_monitor_timer.stop()
	emit_signal("akira_toggle_mouth", false)
	emit_signal("akira_receive_action", "state_idle")
	if _img_atual.is_empty():
		emit_signal("atividade", "ocioso", "🟢", "Zenith pronta", false)


func _extrair_e_executar_tags_corpo(texto: String) -> String:
	var s = texto
	var rx_img = RegEx.new()
	rx_img.compile("(?is)<gerar_imagem>\\s*(.+?)\\s*</gerar_imagem>")
	for m in rx_img.search_all(s):
		var p_img := m.get_string(1).strip_edges()
		if p_img != "":
			_gerou_imagem_nesta_resposta = true
			_enfileirar_geracao_imagem(p_img, p_img.left(48))
	s = rx_img.sub(s, "", true)
	
	var rx_criar = RegEx.new()
	rx_criar.compile("(?is)<criar_movimento>\\s*(\\{[\\s\\S]*?\\})\\s*</criar_movimento>")
	for m in rx_criar.search_all(s):
		var js = JSON.parse_string(m.get_string(1))
		if js is Dictionary and js.has("nome"):
			var nome_c = str(js.get("nome", "")).strip_edges().to_lower()
			if nome_c != "":
				emit_signal("movimento", {"action": "movement_add", "nome": nome_c, "clipe": js})
				emit_signal("movimento", {"action": "movement_play", "nome": nome_c, "escala": 1.0})
	s = rx_criar.sub(s, "", true)
	
	var rx_corpo = RegEx.new()
	rx_corpo.compile("(?is)<corpo>\\s*(.*?)\\s*</corpo>")
	for m in rx_corpo.search_all(s):
		var cmd = m.get_string(1).strip_edges().to_lower()
		if cmd.begins_with("movimento:"):
			var resto = cmd.substr(len("movimento:")).strip_edges()
			var partes = resto.split(":")
			var nome_m = partes[0].strip_edges()
			var esc = float(partes[1]) if partes.size() > 1 and partes[1].is_valid_float() else 1.0
			if nome_m != "":
				emit_signal("movimento", {"action": "movement_play", "nome": nome_m, "escala": esc})
		elif cmd == "parar_movimento":
			emit_signal("movimento", {"action": "movement_stop"})
	s = rx_corpo.sub(s, "", true)
	# v1.30 — Memória em 3 camadas no celular (<lembrar> perfil | <lembrar_tarefa> tarefa < 7 dias)
	var rx_mem := RegEx.new()
	rx_mem.compile("(?is)<lembrar>\\s*(.+?)\\s*</lembrar>")
	for m in rx_mem.search_all(s):
		var f_txt := m.get_string(1).strip_edges()
		if f_txt != "" and _store_mobile != null:
			_store_mobile.adicionar_memoria(f_txt, "")
	s = rx_mem.sub(s, "", true)
	var rx_tar := RegEx.new()
	rx_tar.compile("(?is)<lembrar_tarefa>\\s*(.+?)\\s*</lembrar_tarefa>")
	for m in rx_tar.search_all(s):
		var t_txt := m.get_string(1).strip_edges()
		if t_txt != "" and _store_mobile != null:
			_store_mobile.adicionar_memoria(t_txt, "tarefa")
	s = rx_tar.sub(s, "", true)
	return s.strip_edges()

# --- Geração Real de Imagens (baixa PNG/JPG e exibe inline via chat_image) ---
func _enfileirar_geracao_imagem(prompt_busca: String, legenda: String) -> void:
	_fila_imagens.append({"prompt": prompt_busca.strip_edges(), "legenda": legenda.strip_edges(), "tentativa": 0})
	if _img_atual.is_empty() and _http_img != null:
		call_deferred("_rodar_proxima_imagem")

func _rodar_proxima_imagem() -> void:
	if _fila_imagens.is_empty() or _http_img == null:
		_img_atual = {}
		return
	_img_atual = _fila_imagens.pop_front()
	var prm := str(_img_atual.get("prompt", "")).strip_edges()
	var tent := int(_img_atual.get("tentativa", 0))
	emit_signal("atividade", "gerando_img", "🎨", "Gerando imagem...", false)
	var semente := str(randi() % 900000 + 100000)
	var url_img := "https://image.pollinations.ai/prompt/" + prm.uri_encode() + "?width=768&height=768&nologo=true&seed=" + semente
	if tent >= 1:
		url_img = "https://image.pollinations.ai/prompt/" + prm.uri_encode() + "?width=512&height=512&nologo=true&model=turbo&seed=" + semente
	var headers := PackedStringArray(["User-Agent: Mozilla/5.0 ZenithAssistant/1.29"])
	if _http_img.request(url_img, headers) != OK:
		_img_atual = {}
		_rodar_proxima_imagem()

func _ao_resposta_http_img(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if _img_atual.is_empty():
		return
	var leg := str(_img_atual.get("legenda", "Imagem gerada"))
	var prm := str(_img_atual.get("prompt", ""))
	var tent := int(_img_atual.get("tentativa", 0))
	var img := Image.new()
	var carregou := false
	if result == HTTPRequest.RESULT_SUCCESS and response_code == 200 and body.size() > 512:
		carregou = (img.load_jpg_from_buffer(body) == OK or img.load_png_from_buffer(body) == OK or img.load_webp_from_buffer(body) == OK)
	if carregou and not img.is_empty():
		var pasta := ProjectSettings.globalize_path("user://imagens_geradas")
		DirAccess.make_dir_recursive_absolute(pasta)
		var cam_png := pasta.path_join("zenith_arte_" + str(Time.get_unix_time_from_system()) + "_" + str(randi() % 1000) + ".png")
		if img.save_png(cam_png) == OK:
			emit_signal("chat_image", cam_png, leg)
		emit_signal("atividade", "ocioso", "🟢", "Zenith pronta", false)
		_img_atual = {}
		_rodar_proxima_imagem()
		return
	if tent < 1:
		_fila_imagens.push_front({"prompt": prm, "legenda": leg, "tentativa": tent + 1})
	else:
		emit_signal("akira_chat_message", "ai", "⚠ O servidor de imagens demorou para responder agora. Tente pedir novamente em alguns segundos!")
		emit_signal("atividade", "ocioso", "🟢", "Zenith pronta", false)
	_img_atual = {}
	_rodar_proxima_imagem()

# --- Renderização Gráfica de Equações Matemáticas (estilo matplotlib do PC) ---
func _processar_equacoes_display(texto: String) -> String:
	var s := texto
	var rx_bloco := RegEx.new()
	rx_bloco.compile("(?s)\\$\\$\\s*(.+?)\\s*\\$\\$|\\\\\\[\\s*(.+?)\\s*\\\\\\]")
	var offset := 0
	var resultado := ""
	for m in rx_bloco.search_all(s):
		var ini := m.get_start()
		var fim := m.get_end()
		resultado += s.substr(offset, ini - offset)
		var expr := m.get_string(1) if m.get_string(1) != "" else m.get_string(2)
		expr = expr.strip_edges()
		if expr != "":
			_contador_eq += 1
			var n := _contador_eq
			_fila_equacoes.append({"n": n, "latex": expr})
			resultado += "\n[Equação %d ↓]\n" % n
		offset = fim
	resultado += s.substr(offset)
	return resultado

func _rodar_proxima_equacao() -> void:
	if _fila_equacoes.is_empty() or _http_eq == null:
		_eq_atual = {}
		return
	_eq_atual = _fila_equacoes.pop_front()
	var expr := str(_eq_atual.get("latex", "")).strip_edges()
	var url_eq := "https://latex.codecogs.com/png.image?%5Cdpi%7B220%7D%5Cfg%7Bf2ece1%7D" + expr.uri_encode()
	var headers := PackedStringArray(["User-Agent: Mozilla/5.0 ZenithAssistant/1.29"])
	if _http_eq.request(url_eq, headers) != OK:
		_eq_atual = {}
		_rodar_proxima_equacao()

func _ao_resposta_http_eq(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if _eq_atual.is_empty():
		return
	var n := int(_eq_atual.get("n", 1))
	if result == HTTPRequest.RESULT_SUCCESS and response_code == 200 and body.size() > 80:
		var img := Image.new()
		if img.load_png_from_buffer(body) == OK and not img.is_empty():
			var pasta := ProjectSettings.globalize_path("user://equacoes")
			DirAccess.make_dir_recursive_absolute(pasta)
			var cam_eq := pasta.path_join("eq_%d_%d.png" % [n, Time.get_ticks_msec()])
			if img.save_png(cam_eq) == OK:
				emit_signal("chat_image", cam_eq, "Equação %d" % n)
	_eq_atual = {}
	_rodar_proxima_equacao()

# --- Salva blocos de código gerados na Biblioteca local do celular ---
func _salvar_blocos_codigo_mobile(texto: String) -> void:
	var rx := RegEx.new()
	rx.compile("```([a-zA-Z0-9_+\\-]*)\\n([\\s\\S]+?)```")
	var achados := rx.search_all(texto)
	if achados.is_empty():
		return
	var pasta := ProjectSettings.globalize_path("user://programas_criados")
	DirAccess.make_dir_recursive_absolute(pasta)
	var mapa_ext := {"python": "py", "py": "py", "gdscript": "gd", "gd": "gd", "javascript": "js", "js": "js", "html": "html", "css": "css", "java": "java", "cpp": "cpp", "c": "c", "arduino": "ino", "sql": "sql"}
	var idx := 1
	for m in achados:
		var ling := m.get_string(1).to_lower().strip_edges()
		var cod := m.get_string(2).strip_edges()
		if cod.length() < 16:
			continue
		var ext: String = mapa_ext.get(ling, "txt")
		var nome_arq := "codigo_" + (ling if ling != "" else "zenith") + "_" + str(Time.get_unix_time_from_system()) + ("_" + str(idx) if achados.size() > 1 else "") + "." + ext
		var f = FileAccess.open(pasta.path_join(nome_arq), FileAccess.WRITE)
		if f:
			f.store_string(cod)
			f.close()
		idx += 1

func _ao_resposta_sem_chave() -> void:
	var msg = "Olá! Eu sou a Zenith! 🌟\n\nEstou rodando 100% no seu celular, sem precisar de computador! Para conversarmos, adicione sua chave de IA no menu lateral ⚙ > **Chaves de IA**.\n\nA chave do **Gemini (Google)** é gratuita e muito fácil de criar. É só colar lá e já podemos conversar!"
	_entregar_resposta_ia(msg)

func _falar_tts(texto: String) -> void:
	if not bool(_config_mobile.get("voice_enabled", true)):
		return
	var limpo = _limpar_texto_para_tts(texto)
	if limpo.is_empty():
		return
	_ultimo_texto_tts = limpo
	if DisplayServer.tts_is_speaking():
		DisplayServer.tts_stop()
	if _audio_player_el != null and is_instance_valid(_audio_player_el) and _audio_player_el.playing:
		_audio_player_el.stop()
	var chaves = _carregar_chaves_locais_dict()
	if chaves.has("elevenlabs") and not chaves["elevenlabs"].is_empty():
		var k = str(chaves["elevenlabs"][0]).strip_edges()
		if not k.is_empty():
			_falar_elevenlabs(limpo, k)
			return
	_falar_tts_nativo_brasil(limpo)

func _falar_elevenlabs(texto: String, api_key: String) -> void:
	if _eleven_http == null or not is_instance_valid(_eleven_http):
		_eleven_http = HTTPRequest.new()
		add_child(_eleven_http)
		_eleven_http.request_completed.connect(_ao_elevenlabs_resposta)
	var voice_id = "21m00Tcm4TlvDq8ikWAM"
	var url = "https://api.elevenlabs.io/v1/text-to-speech/" + voice_id
	var headers = PackedStringArray(["xi-api-key: " + api_key, "Content-Type: application/json"])
	var body = JSON.stringify({"text": texto, "model_id": "eleven_multilingual_v2"})
	if _eleven_http.request(url, headers, HTTPClient.METHOD_POST, body) != OK:
		_falar_tts_nativo_brasil(texto)

func _ao_elevenlabs_resposta(_result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if response_code == 200 and body.size() > 100:
		if _audio_player_el == null or not is_instance_valid(_audio_player_el):
			_audio_player_el = AudioStreamPlayer.new()
			add_child(_audio_player_el)
		var mp3 = AudioStreamMP3.new()
		mp3.data = body
		_audio_player_el.stream = mp3
		_audio_player_el.play()
	else:
		_falar_tts_nativo_brasil(_ultimo_texto_tts)

func _falar_tts_nativo_brasil(limpo: String, tentativa: int = 0) -> void:
	if limpo.strip_edges().is_empty():
		return
	if DisplayServer.tts_is_speaking():
		DisplayServer.tts_stop()
	var voz_escolhida := ""
	var vozes_pt_br = DisplayServer.tts_get_voices_for_language("pt-BR")
	if vozes_pt_br.size() > 0:
		voz_escolhida = str(vozes_pt_br[0])
	if voz_escolhida.is_empty():
		var vozes = DisplayServer.tts_get_voices()
		for item in vozes:
			var vid := ""
			var desc := ""
			if item is Dictionary:
				vid = str(item.get("id", ""))
				desc = (str(item.get("language", "")) + " " + str(item.get("name", "")) + " " + vid).to_lower()
			else:
				vid = str(item)
				desc = vid.to_lower()
			if not vid.is_empty() and ("pt-br" in desc or "pt_br" in desc or "por-bra" in desc or "por_bra" in desc or "brasil" in desc or "brazil" in desc or "cbr" in desc):
				voz_escolhida = vid
				break
	if voz_escolhida.is_empty():
		var vozes_pt = DisplayServer.tts_get_voices_for_language("pt")
		for v in vozes_pt:
			var vl = str(v).to_lower()
			if not ("pt-pt" in vl or "pt_pt" in vl or "portugal" in vl):
				voz_escolhida = str(v)
				break
		if voz_escolhida.is_empty() and vozes_pt.size() > 0:
			voz_escolhida = str(vozes_pt[0])
	if voz_escolhida.is_empty():
		var todas = DisplayServer.tts_get_voices()
		if todas.size() > 0:
			var first = todas[0]
			voz_escolhida = str(first.get("id", "")) if first is Dictionary else str(first)
	if not voz_escolhida.is_empty():
		DisplayServer.tts_speak(limpo, voz_escolhida, 100, 1.0, 1.0)
	elif tentativa < 2:
		get_tree().create_timer(0.8).timeout.connect(func(): _falar_tts_nativo_brasil(limpo, tentativa + 1))

func _limpar_texto_para_tts(texto: String) -> String:
	var s := texto
	var rx_code := RegEx.new()
	rx_code.compile("```[\\s\\S]*?```|`[^`]+`")
	s = rx_code.sub(s, "", true)
	var rx_math := RegEx.new()
	rx_math.compile("\\$\\$[\\s\\S]*?\\$\\$|\\$([^$\\n]+)\\$")
	s = rx_math.sub(s, "$1", true)
	s = s.replace("\\,", " ").replace("\\cdot", " vezes ").replace("\\times", " vezes ").replace("\\sqrt", " raiz de ")
	s = s.replace("m/s²", " metros por segundo ao quadrado").replace("m/s^2", " metros por segundo ao quadrado")
	s = s.replace("**", "").replace("__", "").replace("##", "").replace("#", "").replace("\\", "")
	var rx_tags := RegEx.new()
	rx_tags.compile("[\\(\\[][^\\)\\]]*[\\)\\]]")
	s = rx_tags.sub(s, "", true)
	s = s.replace("*", "")
	return s.strip_edges()

func _ao_resposta_http_models(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result == HTTPRequest.RESULT_SUCCESS and response_code == 200:
		var parsed = JSON.parse_string(body.get_string_from_utf8())
		if parsed is Dictionary and parsed.has("models"):
			var candidato := ""
			for m in parsed["models"]:
				if m is Dictionary:
					var m_nome := str(m.get("name", "")).replace("models/", "")
					var metodos = m.get("supportedGenerationMethods", [])
					if metodos is Array and "generateContent" in metodos and "gemini" in m_nome and not ("tts" in m_nome or "image" in m_nome or "embedding" in m_nome):
						if "flash" in m_nome:
							candidato = m_nome
							break
						elif candidato == "":
							candidato = m_nome
			if candidato != "":
				_modelos_gemini = [candidato]
				_gemini_modelo_idx = 0
				_enviar_gemini(_gemini_chave_atual, _gemini_prompt_atual)
				return
	_ai_respondendo = false
	_gemini_tentando = false
	_entregar_resposta_ia("⚠ Não encontrei um modelo Gemini compatível disponível para esta chave no momento.")

func _testar_chaves_locais() -> void:
	var chaves = _carregar_chaves_locais_dict()
	_fila_testes.clear()
	for prov in chaves:
		for i in range(chaves[prov].size()):
			_fila_testes.append({"provedor": str(prov), "idx": i, "chave": str(chaves[prov][i]).strip_edges()})
	if _fila_testes.is_empty():
		emit_signal("chaves_teste_fim")
		return
	_rodar_proximo_teste_local()

func _rodar_proximo_teste_local() -> void:
	if _fila_testes.is_empty():
		emit_signal("chaves_teste_fim")
		return
	_teste_atual = _fila_testes.pop_front()
	var prov: String = _teste_atual["provedor"]
	var k: String = _teste_atual["chave"]
	var err := ERR_CANT_CONNECT
	if prov == "gemini":
		err = _http_test.request("https://generativelanguage.googleapis.com/v1beta/models", PackedStringArray(["x-goog-api-key: " + k]))
	elif prov == "groq":
		err = _http_test.request("https://api.groq.com/openai/v1/models", PackedStringArray(["Authorization: Bearer " + k]))
	elif prov == "openai":
		err = _http_test.request("https://api.openai.com/v1/models", PackedStringArray(["Authorization: Bearer " + k]))
	else:
		err = _http_test.request("https://openrouter.ai/api/v1/auth/key", PackedStringArray(["Authorization: Bearer " + k]))
	if err != OK:
		emit_signal("chaves_teste", {"provedor": prov, "idx": _teste_atual["idx"], "ok": false, "msg": "Sem conexão com a internet."})
		_rodar_proximo_teste_local()

func _ao_resposta_http_test(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	if _teste_atual.is_empty():
		return
	var prov: String = _teste_atual.get("provedor", "")
	var idx: int = int(_teste_atual.get("idx", 0))
	var eh_custom: bool = bool(_teste_atual.get("custom", false))
	var ok_t: bool = (result == HTTPRequest.RESULT_SUCCESS and response_code >= 200 and response_code < 300)
	var msg_t := ""
	if result != HTTPRequest.RESULT_SUCCESS:
		msg_t = "Falha de rede ao testar."
	elif ok_t:
		msg_t = "✓ Conexão e chave válidas!"
	elif response_code == 400 or response_code == 401 or response_code == 403:
		msg_t = "Chave inválida ou recusada (%d)." % response_code
	else:
		msg_t = "Resposta HTTP %d." % response_code
	if eh_custom:
		emit_signal("api_key_test_result", prov, ok_t, msg_t)
	else:
		emit_signal("chaves_teste", {"provedor": prov, "idx": idx, "ok": ok_t, "msg": msg_t})
	_teste_atual = {}
	_rodar_proximo_teste_local()

# ============================================================
#  MENSAGENS DO CÉREBRO (WEBSOCKET)
# ============================================================
func _process_brain_message(json_string):
	var json = JSON.new()
	var error = json.parse(json_string)
	
	if error == OK:
		var data = json.data
		if data.has("action"):
			match data["action"]:
				"speak":
					emit_signal("akira_speaks", data.get("text", ""))
				"expression":
					emit_signal("akira_changes_expression", data.get("type", "neutral"))
				"toggle_mouth", "mouth":
					emit_signal("akira_toggle_mouth", data.get("speaking", data.get("is_speaking", false)))
				"transparency", "set_transparency":
					emit_signal("akira_set_transparency", data.get("value", 1.0))
				"wave":
					emit_signal("akira_receive_action", "wave")
				"do":
					emit_signal("akira_receive_action", data.get("name", ""))
				"chat_message":
					emit_signal("akira_chat_message", data.get("sender", "ai"), data.get("text", ""))
				"chat_stream_chunk":
					# FEATURE (resposta em streaming): pedaço de texto chegando aos
					# poucos, em vez de esperar a resposta inteira. "done" avisa
					# quando o último pedaço já chegou (fecha o balão de vez).
					emit_signal("akira_chat_stream_chunk", data.get("delta", ""), data.get("done", false))
				"sync_history":
					emit_signal("akira_sync_history", data.get("history", []))
				"conversations_list":
					emit_signal("conversations_list", data.get("items", []))
				"memories_list":
					emit_signal("memories_list", data.get("items", []))
				"conversation_loaded":
					emit_signal("conversation_loaded", data.get("id", ""), data.get("title", ""), data.get("messages", []))
				"settings_data":
					emit_signal("settings_data", data.get("settings", {}))
				"settings_saved":
					emit_signal("settings_saved", data.get("warnings", []))
				"approval_request":
					emit_signal("approval_request", data.get("request_id", ""), data.get("kind", ""),
						data.get("description", ""), data.get("preview", ""))
				"unlock_result":
					emit_signal("unlock_result", data.get("success", false))
				"api_key_test_result":
					emit_signal("api_key_test_result", data.get("provider", ""),
						data.get("valid", false), data.get("message", ""))
				"mic_state":
					emit_signal("mic_state_changed", data.get("listening", false))
				"mic_transcript":
					emit_signal("mic_transcript_received", data.get("text", ""), bool(data.get("enviar", false)))
				"conversa_estado":
					emit_signal("conversa_estado", String(data.get("estado", "desligado")))
				"notify":
					emit_signal("akira_notify", data.get("title", "Zenith"), data.get("body", ""))
				"wallpaper_ready":
					emit_signal("wallpaper_ready", data)
				"reset_scheduled":
					emit_signal("reset_scheduled", data.get("ok", false), data.get("message", ""))
				"chat_image":
					emit_signal("chat_image", data.get("path", ""), data.get("caption", ""))
				"avatar_fundo":
					emit_signal("avatar_fundo", str(data.get("modo", "auto")), str(data.get("cor", "#0b1020")))
				"projetos_dados":
					emit_signal("projetos_dados", data)      # v1.6
				"movement_library", "movement_play", "movement_stop", "movement_config":
					emit_signal("movimento", data)       # v1.6
				"observando":
					emit_signal("observando", bool(data.get("ativo", false)), str(data.get("tipo", "")), str(data.get("info", "")))
				"atividade":
					emit_signal("atividade", str(data.get("estado", "ocioso")), str(data.get("icone", "")),
						str(data.get("texto", "")), bool(data.get("pode_parar", false)))
				"mic_fase":
					emit_signal("mic_fase", str(data.get("fase", "")), str(data.get("texto", "")))
				"tft_config":
					emit_signal("tft_config", bool(data.get("ativo", false)), int(data.get("w", 240)), int(data.get("h", 240)),
						float(data.get("fps", 10.0)), float(data.get("qualidade", 0.7)), float(data.get("zoom", 1.0)), str(data.get("cor", "#0b1020")),
						str(data.get("enquadre", "rosto")))
				"ui_tema":
					emit_signal("ui_tema", data.get("paleta", {}))
				"progresso":
					emit_signal("progresso", data)            # v28
				"aviso":
					emit_signal("aviso", data)
				"anexo_resumo":
					emit_signal("anexo_resumo", data)
				"chaves_estado":
					emit_signal("chaves_estado", data)
				"chaves_resultado":
					emit_signal("chaves_resultado", bool(data.get("ok", false)), str(data.get("msg", "")))
				"chaves_teste":
					emit_signal("chaves_teste", data)
				"chaves_teste_fim":
					emit_signal("chaves_teste_fim")
				"diagnostico_resultado":
					emit_signal("diagnostico_resultado", data)
				"cartao_atividade":
					emit_signal("cartao_atividade", data)
				"comandos_lista":
					emit_signal("comandos_lista", data.get("itens", []))
				"atualizacao_disponivel":
					emit_signal("atualizacao_disponivel", data)
				"ponte_chamar", "ponte_pedir_capacidades":
					emit_signal("ponte_mensagem", data)           # v1.11: quem atende é o ponte_android.gd (só no Android)
				"desempenho_estado":
					emit_signal("desempenho_estado", data)
				"desempenho_config":
					emit_signal("desempenho_config", data)
				"email_ponte_dados":
					emit_signal("email_ponte_dados", data)
				"email_ponte_teste_resultado":
					emit_signal("email_ponte_teste_resultado", data)
	else:
		print("Erro ao fazer parse do JSON do cérebro")
		
# v1.11 (port celular) — no Android, o Corpo atende os pedidos do Cérebro (microfone, voz, câmera...) pelo plugin
# do aparelho. No PC isto nem carrega: a mensagem "ponte_*" simplesmente não chega, e nada muda.
func _iniciar_ponte_android():
	if OS.get_name() != "Android":
		return
	var script = load("res://ponte_android.gd")
	if script == null:
		push_warning("[Zenith/Ponte] ponte_android.gd não foi encontrado no pacote.")
		return
	var ponte = Node.new()
	ponte.name = "PonteAndroid"
	ponte.set_script(script)
	add_child(ponte)
	ponte.configurar(self)

# v1.11 — tela de Desempenho (downgrade)
func request_desempenho():
	send_to_brain({"action": "desempenho_pedir"})

func aplicar_desempenho(recursos: Dictionary):
	send_to_brain({"action": "desempenho_aplicar", "recursos": recursos})

# v1.20 — Ponte por E-mail (Celular <-> PC)
func email_ponte_pedir():
	send_to_brain({"action": "email_ponte_obter"})

func email_ponte_salvar(config: Dictionary):
	send_to_brain({"action": "email_ponte_salvar", "config": config})

func email_ponte_testar(config: Dictionary):
	send_to_brain({"action": "email_ponte_testar", "config": config})

func send_to_brain(data_dict: Dictionary):
	var state = websocket.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		var json_string = JSON.stringify(data_dict)
		websocket.send_text(json_string)
	elif _modo_celular():
		var acao := str(data_dict.get("action", ""))
		if acao == "save_ai_entry" or acao == "add_ai_endpoint":
			_salvar_endpoint_mobile_dict(data_dict)
		elif acao == "remove_ai_entry" or acao == "remove_ai_endpoint":
			_remover_endpoint_mobile(str(data_dict.get("id", "")))
		elif acao == "chat" and str(data_dict.get("text", "")).strip_edges() == "/parar":
			if DisplayServer.tts_is_speaking():
				DisplayServer.tts_stop()
			if _audio_player_el != null and is_instance_valid(_audio_player_el) and _audio_player_el.playing:
				_audio_player_el.stop()
			_encerrar_estado_fala_tts()
	else:
		print("Cérebro offline. Não foi possível enviar.")

# ---------- Helpers do protocolo v3 (usados pelo zenith_chat_ui.gd) ----------
func send_chat(text: String, attachment_path: String = "", attachment_paths: Array = []):
	if is_connected_to_brain():
		var lista: Array = []
		for p in attachment_paths:
			var s: String = str(p)
			if s != "" and not lista.has(s):
				lista.append(s)
		if attachment_path != "" and not lista.has(attachment_path):
			lista.insert(0, attachment_path)
		var payload = {"action": "chat", "text": text}
		if lista.size() > 0:
			payload["attachment_path"] = lista[0]
			payload["attachment_paths"] = lista
		send_to_brain(payload)
	elif _modo_celular():
		_processar_chat_standalone(text, attachment_paths)
	else:
		emit_signal("akira_chat_message", "ai", "⚠ Não estou conectado ao Cérebro agora — a mensagem não foi enviada. Confira se só existe UM Zenith/Godot aberto e tente de novo.")

func request_anexo(path: String):
	send_to_brain({"action": "ver_anexo", "path": path})       # v28: clicou num anexo -> mini janela


func request_comandos():
	send_to_brain({"action": "pedir_comandos"})                 # v28: autocompletar


# ---------- v1.1 — página Chaves (a chave só viaja daqui pro Cérebro, nunca volta inteira) ----------
func request_chaves():
	if is_connected_to_brain():
		send_to_brain({"action": "chaves_listar"})
	elif _modo_celular():
		_emitir_chaves_locais()

func chave_add(provedor: String, chave: String):
	if is_connected_to_brain():
		send_to_brain({"action": "chave_add", "provedor": provedor, "chave": chave})
	if not _modo_celular():
		return          # no PC a chave fica só no Cérebro (cofre dele), nunca em arquivo do Corpo
	var chaves = _carregar_chaves_locais_dict()
	var tinha_ativa: bool = chaves.has(_provedor_atual) and not chaves[_provedor_atual].is_empty()
	if not chaves.has(provedor):
		chaves[provedor] = []
	if not chave in chaves[provedor]:
		chaves[provedor].append(chave)
	_gravar_chaves_locais_dict(chaves)
	if not tinha_ativa or _ultimo_provedor_falhou:
		_provedor_atual = provedor
		_ultimo_provedor_falhou = false
		_salvar_config_mobile()
	if not is_connected_to_brain():
		_emitir_chaves_locais()
		_emitir_configuracoes_mobile()

func chave_remover(provedor: String, idx: int):
	if is_connected_to_brain():
		send_to_brain({"action": "chave_remover", "provedor": provedor, "idx": idx})
	elif _modo_celular():
		var chaves = _carregar_chaves_locais_dict()
		if chaves.has(provedor) and idx < chaves[provedor].size():
			chaves[provedor].remove_at(idx)
			if chaves[provedor].is_empty():
				chaves.erase(provedor)
			_gravar_chaves_locais_dict(chaves)
		_emitir_chaves_locais()

func chaves_testar():
	if is_connected_to_brain():
		send_to_brain({"action": "chaves_testar"})
	elif _modo_celular():
		_testar_chaves_locais()

func ia_local(acao: String):
	send_to_brain({"action": "ia_local", "acao": acao})

func request_diagnostico():
	send_to_brain({"action": "diagnostico_rodar"})

func request_conversations():
	if is_connected_to_brain():
		send_to_brain({"action": "list_conversations"})
	elif _modo_celular():
		_emitir_conversas_mobile()

func request_new_conversation():
	if is_connected_to_brain():
		send_to_brain({"action": "new_conversation"})
	elif _modo_celular():
		_iniciar_store_mobile()
		if _store_mobile != null:
			var cid: String = _store_mobile.criar_conversa("Nova conversa", false)
			_store_mobile.adicionar_mensagem("ai", "Nova conversa iniciada! Como posso te ajudar agora?")
			_historico_mobile = _store_mobile.mensagens_ativas()
			emit_signal("conversations_list", _store_mobile.listar_itens())
			emit_signal("conversation_loaded", cid, _store_mobile.titulo_ativo(), _historico_mobile)

func request_load_conversation(id: String):
	if is_connected_to_brain():
		send_to_brain({"action": "load_conversation", "id": id})
	elif _modo_celular():
		_iniciar_store_mobile()
		if _store_mobile != null and _store_mobile.selecionar_conversa(id):
			_historico_mobile = _store_mobile.mensagens_ativas()
			emit_signal("conversation_loaded", _store_mobile.ativa_id, _store_mobile.titulo_ativo(), _historico_mobile)

func request_pin_conversation(id: String, pinned: bool):
	if is_connected_to_brain():
		send_to_brain({"action": "pin_conversation", "id": id, "pinned": pinned})
	elif _modo_celular() and _store_mobile != null:
		_store_mobile.fixar_conversa(id, pinned)
		emit_signal("conversations_list", _store_mobile.listar_itens())

func request_rename_conversation(id: String, title: String):
	if is_connected_to_brain():
		send_to_brain({"action": "rename_conversation", "id": id, "title": title})
	elif _modo_celular() and _store_mobile != null:
		_store_mobile.renomear_conversa(id, title)
		emit_signal("conversations_list", _store_mobile.listar_itens())

func _listar_arquivos_pasta_local(pasta_user: String, exts: Array) -> Array:
	var itens: Array = []
	var abs_p := ProjectSettings.globalize_path(pasta_user)
	if not DirAccess.dir_exists_absolute(abs_p):
		return itens
	var d := DirAccess.open(abs_p)
	if d == null:
		return itens
	for arq in d.get_files():
		var ext := arq.get_extension().to_lower()
		if not exts.is_empty() and not (ext in exts):
			continue
		var cam := abs_p.path_join(arq)
		var tam := 0
		var f := FileAccess.open(cam, FileAccess.READ)
		if f:
			tam = f.get_length()
			f.close()
		itens.append({
			"nome": arq,
			"caminho": cam,
			"extensao": ext,
			"tamanho": tam,
			"modificado": float(FileAccess.get_modified_time(cam)),
			"tipo": "arquivo"
		})
	itens.sort_custom(func(a, b): return float(a.get("modificado", 0.0)) > float(b.get("modificado", 0.0)))
	return itens

func request_projetos():
	if is_connected_to_brain():
		send_to_brain({"action": "list_projetos"})
	elif _modo_celular():
		var progs := _listar_arquivos_pasta_local("user://programas_criados", ["gd", "py", "js", "html", "css", "java", "cpp", "c", "ino", "sql", "txt"])
		var imgs := _listar_arquivos_pasta_local("user://imagens_geradas", ["png", "jpg", "jpeg", "webp"])
		var eqs := _listar_arquivos_pasta_local("user://equacoes", ["png"])
		var cats: Array = [
			{
				"id": "programas",
				"grupo": "criacoes",
				"titulo": "Programas",
				"total": progs.size(),
				"dica": "Códigos e scripts criados no chat ou na área de Programação deste aparelho.",
				"grupos": [] if progs.is_empty() else [{"titulo": "Scripts salvos no celular", "itens": progs}]
			},
			{
				"id": "imagens",
				"grupo": "criacoes",
				"titulo": "Imagens",
				"total": imgs.size() + eqs.size(),
				"dica": "Artes geradas pela Zenith e equações matemáticas renderizadas neste aparelho.",
				"grupos": (
					([] if imgs.is_empty() else [{"titulo": "Imagens geradas", "itens": imgs}]) +
					([] if eqs.is_empty() else [{"titulo": "Equações renderizadas", "itens": eqs}])
				)
			}
		]
		emit_signal("projetos_dados", {"categorias": cats})


# v1.6.1 — Biblioteca > Fontes / Bíblia (o que ela usa como base)
func request_fonte_add(caminho: String):
	send_to_brain({"action": "fonte_add", "caminho": caminho})

func request_fonte_remover(id: String):
	send_to_brain({"action": "fonte_remover", "id": id})

func request_fonte_apagar_aprendido(id: String):
	send_to_brain({"action": "fonte_apagar_aprendido", "id": id})

func request_abrir_projeto(caminho: String):
	if is_connected_to_brain():
		send_to_brain({"action": "open_projeto", "caminho": caminho})
	elif _modo_celular() and FileAccess.file_exists(caminho):
		OS.shell_open(caminho)

func request_ver_projeto(caminho: String):
	if is_connected_to_brain():
		send_to_brain({"action": "view_projeto", "caminho": caminho})
	elif _modo_celular() and FileAccess.file_exists(caminho):
		var ext := caminho.get_extension().to_lower()
		if ext in ["png", "jpg", "jpeg", "webp", "bmp"]:
			emit_signal("chat_image", caminho, caminho.get_file())
		else:
			var f := FileAccess.open(caminho, FileAccess.READ)
			if f:
				var txt := f.get_as_text()
				f.close()
				emit_signal("akira_chat_message", "ai", "📄 **" + caminho.get_file() + "**\n```" + ext + "\n" + txt + "\n```")

func request_memories(limit: int = 30):
	if is_connected_to_brain():
		send_to_brain({"action": "list_memories", "limit": limit})
	elif _modo_celular():
		_iniciar_store_mobile()
		if _store_mobile != null:
			emit_signal("memories_list", _store_mobile.listar_memorias_ui(limit))
		else:
			emit_signal("memories_list", [])

func concluir_memoria(mem_id: String) -> void:
	if is_connected_to_brain():
		send_to_brain({"action": "concluir_memoria", "id": mem_id})
	elif _modo_celular() and _store_mobile != null:
		if _store_mobile.concluir_memoria(mem_id):
			emit_signal("memories_list", _store_mobile.listar_memorias_ui(40))

func obter_telemetria_raio_x() -> Dictionary:
	var em_pc: bool = is_connected_to_brain()
	var mem_cont: Dictionary = _store_mobile.contagem_memorias() if _store_mobile != null else {"perfil": 0, "tarefas": 0}
	var mic_on: bool = _voz_ao_vivo != null and bool(_voz_ao_vivo.get("_escutando"))
	var voz_on: bool = bool(_config_mobile.get("voice_enabled", true))
	return {
		"provedor": _provedor_atual,
		"modelo": _ultimo_modelo_usado if _ultimo_modelo_usado != "" else ("automático" if not em_pc else "controlado pelo Cérebro PC"),
		"latencia_ms": _ultima_latencia_ms,
		"mem_perfil": int(mem_cont.get("perfil", 0)),
		"mem_tarefas": int(mem_cont.get("tarefas", 0)),
		"voz_ativa": voz_on,
		"mic_ativo": mic_on,
		"tts_falando": DisplayServer.tts_is_speaking(),
		"modo_conexao": "Conectado ao Cérebro PC (WebSocket)" if em_pc else "Standalone 100% no aparelho (chaves criptografadas AES-256)",
		"conversas": _store_mobile.conversas.size() if _store_mobile != null else 1,
		"conversas_qtd": _store_mobile.conversas.size() if _store_mobile != null else 1
	}

func request_delete_conversation(id: String):
	if is_connected_to_brain():
		send_to_brain({"action": "delete_conversation", "id": id})
	elif _modo_celular():
		_iniciar_store_mobile()
		if _store_mobile != null:
			_store_mobile.apagar_conversa(id)
			_historico_mobile = _store_mobile.mensagens_ativas()
			emit_signal("conversations_list", _store_mobile.listar_itens())
			emit_signal("conversation_loaded", _store_mobile.ativa_id, _store_mobile.titulo_ativo(), _historico_mobile)

func request_settings():
	if is_connected_to_brain():
		send_to_brain({"action": "get_settings"})
	elif _modo_celular():
		_emitir_configuracoes_mobile()

func save_settings(changes: Dictionary):
	if _modo_celular():
		for k in changes.keys():
			_config_mobile[k] = changes[k]
		if changes.has("active_ai"):
			_provedor_atual = str(changes["active_ai"])
		_salvar_config_mobile()
		if not is_connected_to_brain():
			_emitir_configuracoes_mobile()
			emit_signal("settings_saved", [])
	if is_connected_to_brain():
		send_to_brain({"action": "save_settings", "changes": changes})

func testar_voz() -> void:
	if is_connected_to_brain():
		send_to_brain({"action": "test_voice"})
	elif _modo_celular():
		var vozes = DisplayServer.tts_get_voices()
		var frase := "Olá! Minha voz no celular está ativa e pronta para conversar com você!"
		_entregar_resposta_ia("🔊 Teste de voz executado (%d vozes detectadas neste aparelho)." % vozes.size())
		_falar_tts_nativo_brasil(frase)

func send_approval_response(request_id: String, approved: bool):
	send_to_brain({"action": "approval_response", "request_id": request_id, "approved": approved})

func send_unlock(password: String):
	send_to_brain({"action": "unlock", "password": password})

func test_api_key(provider: String, key: String, custom_url: String = ""):
	if is_connected_to_brain():
		send_to_brain({"action": "test_api_key", "provider": provider, "key": key, "custom_url": custom_url})
	elif _modo_celular():
		var k_limpa := key.strip_edges()
		if k_limpa.is_empty() and provider != "":
			var ep := _achar_endpoint_mobile(provider)
			if not ep.is_empty():
				k_limpa = str(ep.get("chave", "")).strip_edges()
				if custom_url.is_empty():
					custom_url = str(ep.get("url", "")).strip_edges()
		if custom_url.strip_edges() != "":
			var u := custom_url.strip_edges().trim_suffix("/")
			if not u.ends_with("/models"):
				u = u.replace("/chat/completions", "") + "/models"
			var hdrs := PackedStringArray()
			if k_limpa != "":
				hdrs.append("Authorization: Bearer " + k_limpa)
			_teste_atual = {"provedor": provider, "idx": -1, "chave": k_limpa, "custom": true}
			if _http_test.request(u, hdrs) != OK:
				emit_signal("api_key_test_result", provider, false, "Não foi possível conectar à URL informada.")
		else:
			_testar_chaves_locais()
			emit_signal("api_key_test_result", provider, true, "Teste iniciado nas chaves salvas no aparelho.")

func _iniciar_voz_ao_vivo() -> void:
	if not _modo_celular():
		return
	if not ResourceLoader.exists("res://zenith_voz_ao_vivo.gd"):
		return
	var sc = load("res://zenith_voz_ao_vivo.gd")
	if sc == null or not sc.can_instantiate():
		return
	_voz_ao_vivo = Node.new()
	_voz_ao_vivo.name = "ZenithVozAoVivo"
	_voz_ao_vivo.set_script(sc)
	add_child(_voz_ao_vivo)
	if _voz_ao_vivo.has_method("configurar"):
		_voz_ao_vivo.configurar(self)

func obter_chaves_locais_para_voz() -> Dictionary:
	return _carregar_chaves_locais_dict()

func request_mic_start():
	if DisplayServer.tts_is_speaking():
		DisplayServer.tts_stop()
	if _audio_player_el != null and is_instance_valid(_audio_player_el) and _audio_player_el.playing:
		_audio_player_el.stop()
	if get_node_or_null("/root/ZenithUX") != null:
		get_node("/root/ZenithUX").tocar("mic_on")
	if is_connected_to_brain():
		send_to_brain({"action": "mic_start"})
	elif _modo_celular():
		if OS.get_name() == "Android":
			OS.request_permission("android.permission.RECORD_AUDIO")
		if _voz_ao_vivo != null and is_instance_valid(_voz_ao_vivo) and _voz_ao_vivo.has_method("iniciar"):
			_voz_ao_vivo.iniciar()
			return
		emit_signal("mic_state_changed", true)
		var ponte = get_node_or_null("PonteAndroid")
		if ponte != null and ponte.get("_plugin") != null:
			ponte.chamar_local("mic.iniciar", {})
		else:
			DisplayServer.virtual_keyboard_show("")

func request_mic_stop():
	if get_node_or_null("/root/ZenithUX") != null:
		get_node("/root/ZenithUX").tocar("mic_off")
	if is_connected_to_brain():
		send_to_brain({"action": "mic_stop"})
	elif _modo_celular():
		if _voz_ao_vivo != null and is_instance_valid(_voz_ao_vivo) and _voz_ao_vivo.has_method("parar"):
			_voz_ao_vivo.parar(true)
			return
		var ponte = get_node_or_null("PonteAndroid")
		if ponte != null and ponte.get("_plugin") != null:
			ponte.chamar_local("mic.parar", {})
		emit_signal("mic_state_changed", false)

func add_ai_endpoint(name: String, api_url: String, api_key: String, model_name: String):
	send_to_brain({"action": "add_ai_endpoint", "name": name, "api_url": api_url,
		"api_key": api_key, "model_name": model_name})

func remove_ai_endpoint(id: String):
	send_to_brain({"action": "remove_ai_endpoint", "id": id})


func checar_atualizacao():
	send_to_brain({"action": "checar_atualizacao"})

func aplicar_atualizacao():
	send_to_brain({"action": "aplicar_atualizacao"})
