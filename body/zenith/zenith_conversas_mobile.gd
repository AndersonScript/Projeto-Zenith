extends RefCounted
# ==============================================================================
#  zenith_conversas_mobile.gd — Múltiplas Conversas + Busca + Memória 3 Camadas
#
#  Mantém brain_connector.gd limpo e entrega no celular:
#  1. Múltiplas conversas salvas (criar, abrir, renomear, fixar, apagar, buscar);
#  2. Memória em 3 camadas (sem insistir em assunto de 2 semanas atrás!):
#     - "perfil": fatos permanentes silenciosos (ex.: nome, hardware, curso)
#     - "tarefa": projetos/tarefas ativas com validade de 7 dias e botão Concluir
#     - "chat_raw": histórico comum com busca sob demanda
# ==============================================================================

const CONVERSAS_V2_PATH := "user://conversas_mobile_v2.json"
const CONVERSAS_LEGADO_PATH := "user://conversas_mobile.json"
const MEMORIA_V2_PATH := "user://memoria_mobile_v2.json"
const VALIDADE_TAREFA_SEG := 7 * 86400

var conversas: Dictionary = {}   # id -> {id, title, pinned, updated_at, updated_ts, messages:[]}
var ativa_id: String = ""
var memorias: Array = []         # [{id, text, mem_type: "perfil"|"tarefa", status: "ativa"|"concluida", ts, unix}]

func carregar() -> void:
	_carregar_conversas()
	_carregar_memorias()

func _carregar_conversas() -> void:
	conversas.clear()
	ativa_id = ""
	if FileAccess.file_exists(CONVERSAS_V2_PATH):
		var f := FileAccess.open(CONVERSAS_V2_PATH, FileAccess.READ)
		if f:
			var d = JSON.parse_string(f.get_as_text())
			f.close()
			if d is Dictionary:
				var cdict = d.get("conversas", {})
				if cdict is Dictionary:
					conversas = cdict
				ativa_id = str(d.get("ativa_id", ""))
	elif FileAccess.file_exists(CONVERSAS_LEGADO_PATH):
		var fl := FileAccess.open(CONVERSAS_LEGADO_PATH, FileAccess.READ)
		if fl:
			var arr = JSON.parse_string(fl.get_as_text())
			fl.close()
			if arr is Array and not arr.is_empty():
				var cid := "celular_main"
				conversas[cid] = {
					"id": cid,
					"title": "Conversa do Celular",
					"pinned": false,
					"updated_at": _agora_curto(),
					"updated_ts": Time.get_unix_time_from_system(),
					"messages": arr
				}
				ativa_id = cid
				salvar_conversas()
	if conversas.is_empty():
		criar_conversa("Nova conversa", true)
	elif not conversas.has(ativa_id):
		ativa_id = str(conversas.keys()[0])

func salvar_conversas() -> void:
	var f := FileAccess.open(CONVERSAS_V2_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"ativa_id": ativa_id, "conversas": conversas}))
		f.close()

func _agora_curto() -> String:
	return Time.get_time_string_from_system().substr(0, 5)

func criar_conversa(titulo: String = "Nova conversa", com_boas_vindas: bool = false) -> String:
	var cid := "conv_" + str(Time.get_unix_time_from_system()) + "_" + str(randi() % 9000 + 1000)
	var msgs: Array = []
	if com_boas_vindas:
		msgs.append({
			"text": "Olá! Eu sou a Zenith! 🌟\n\nEstou rodando 100% no seu celular! Se quiser conversar com IA, adicione sua chave gratuita do Google Gemini ou Groq em ⚙ > **Chaves & IAs**.",
			"sender": "ai",
			"ts": _agora_curto()
		})
	conversas[cid] = {
		"id": cid,
		"title": titulo,
		"pinned": false,
		"updated_at": _agora_curto(),
		"updated_ts": Time.get_unix_time_from_system(),
		"messages": msgs
	}
	ativa_id = cid
	salvar_conversas()
	return cid

func mensagens_ativas() -> Array:
	if not conversas.has(ativa_id):
		return []
	var m = conversas[ativa_id].get("messages", [])
	return m if m is Array else []

func titulo_ativo() -> String:
	if not conversas.has(ativa_id):
		return "Zenith"
	return str(conversas[ativa_id].get("title", "Conversa"))

func adicionar_mensagem(sender: String, text: String) -> void:
	if not conversas.has(ativa_id):
		criar_conversa("Conversa", false)
	var conv: Dictionary = conversas[ativa_id]
	var msgs: Array = conv.get("messages", [])
	msgs.append({"text": text, "sender": sender, "ts": _agora_curto()})
	conv["messages"] = msgs
	conv["updated_at"] = _agora_curto()
	conv["updated_ts"] = Time.get_unix_time_from_system()
	# Título automático a partir da primeira mensagem real do usuário
	if sender == "user" and str(conv.get("title", "")) in ["Nova conversa", "Conversa do Celular", ""]:
		var limpo := text.strip_edges().replace("\n", " ")
		if limpo.length() > 3:
			conv["title"] = limpo.left(34) + ("…" if limpo.length() > 34 else "")
	salvar_conversas()

func selecionar_conversa(cid: String) -> bool:
	if not conversas.has(cid):
		return false
	ativa_id = cid
	salvar_conversas()
	return true

func renomear_conversa(cid: String, novo_titulo: String) -> void:
	if conversas.has(cid) and not novo_titulo.strip_edges().is_empty():
		conversas[cid]["title"] = novo_titulo.strip_edges().left(48)
		salvar_conversas()

func fixar_conversa(cid: String, pinned: bool) -> void:
	if conversas.has(cid):
		conversas[cid]["pinned"] = pinned
		salvar_conversas()

func apagar_conversa(cid: String) -> void:
	if conversas.has(cid):
		conversas.erase(cid)
	if conversas.is_empty():
		criar_conversa("Nova conversa", false)
	elif ativa_id == cid or not conversas.has(ativa_id):
		ativa_id = str(conversas.keys()[0])
	salvar_conversas()

func listar_itens(filtro: String = "") -> Array:
	var fl := filtro.strip_edges().to_lower()
	var itens: Array = []
	for cid in conversas.keys():
		var c: Dictionary = conversas[cid]
		var tit := str(c.get("title", "Conversa"))
		if fl != "":
			var achou := fl in tit.to_lower()
			if not achou:
				for m in c.get("messages", []):
					if m is Dictionary and fl in str(m.get("text", "")).to_lower():
						achou = true
						break
			if not achou:
				continue
		itens.append({
			"id": str(cid),
			"title": tit,
			"pinned": bool(c.get("pinned", false)),
			"active": str(cid) == ativa_id,
			"updated_at": str(c.get("updated_at", "")),
			"updated_ts": int(c.get("updated_ts", 0))
		})
	itens.sort_custom(func(a, b):
		var pa := 1 if bool(a.get("pinned", false)) else 0
		var pb := 1 if bool(b.get("pinned", false)) else 0
		if pa != pb:
			return pa > pb
		return int(a.get("updated_ts", 0)) > int(b.get("updated_ts", 0)))
	return itens

# ==================== MEMÓRIA EM 3 CAMADAS (MOBILE) ====================
func _carregar_memorias() -> void:
	memorias.clear()
	if FileAccess.file_exists(MEMORIA_V2_PATH):
		var f := FileAccess.open(MEMORIA_V2_PATH, FileAccess.READ)
		if f:
			var arr = JSON.parse_string(f.get_as_text())
			f.close()
			if arr is Array:
				memorias = arr

func salvar_memorias() -> void:
	var f := FileAccess.open(MEMORIA_V2_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(memorias))
		f.close()

func adicionar_memoria(texto: String, tipo: String = "perfil") -> void:
	var limpo := texto.strip_edges()
	if limpo.is_empty():
		return
	var norm := limpo.to_lower()
	for m in memorias:
		if m is Dictionary and str(m.get("text", "")).strip_edges().to_lower() == norm:
			m["unix"] = Time.get_unix_time_from_system()
			m["status"] = "ativa"
			salvar_memorias()
			return
	var tipo_final := tipo if tipo in ["perfil", "tarefa"] else _classificar_tipo(limpo)
	memorias.append({
		"id": "mem_" + str(Time.get_unix_time_from_system()) + "_" + str(randi() % 9000 + 1000),
		"text": limpo,
		"mem_type": tipo_final,
		"status": "ativa",
		"timestamp": Time.get_datetime_string_from_system(),
		"unix": Time.get_unix_time_from_system()
	})
	salvar_memorias()

func _classificar_tipo(texto: String) -> String:
	var tl := texto.to_lower()
	for kw in ["fazer ", "arrumar ", "consertar ", "terminar ", "criar ", "estudar ", "tarefa", "amanhã", "hoje ", "semana", "lembrar de ", "precisa ", "quer fazer", "projeto atual"]:
		if kw in tl:
			return "tarefa"
	return "perfil"

func concluir_memoria(mem_id: String) -> bool:
	for m in memorias:
		if m is Dictionary and str(m.get("id", "")) == mem_id:
			m["status"] = "concluida"
			salvar_memorias()
			return true
	return false

func bloco_prompt_memoria() -> String:
	var agora := Time.get_unix_time_from_system()
	var perfis: PackedStringArray = []
	var tarefas: PackedStringArray = []
	for m in memorias:
		if not (m is Dictionary):
			continue
		var tipo := str(m.get("mem_type", "perfil"))
		var status := str(m.get("status", "ativa"))
		var txt := str(m.get("text", "")).strip_edges()
		if txt.is_empty():
			continue
		if tipo == "perfil":
			perfis.append("- " + txt)
		elif tipo == "tarefa" and status == "ativa":
			var idade := agora - int(m.get("unix", agora))
			if idade <= VALIDADE_TAREFA_SEG:
				tarefas.append("- " + txt)
	var out := ""
	if not perfis.is_empty():
		out += "\n[PERFIL PERMANENTE — use apenas como contexto silencioso; NUNCA puxe assunto antigo sem o usuário pedir]:\n" + "\n".join(perfis)
	if not tarefas.is_empty():
		out += "\n[TAREFAS RECENTES (<7 dias) — mencione só se o usuário tocar no assunto]:\n" + "\n".join(tarefas)
	return out

func contagem_memorias() -> Dictionary:
	var agora := Time.get_unix_time_from_system()
	var p := 0
	var t := 0
	for m in memorias:
		if not (m is Dictionary):
			continue
		if str(m.get("mem_type", "")) == "perfil":
			p += 1
		elif str(m.get("mem_type", "")) == "tarefa" and str(m.get("status", "ativa")) == "ativa":
			if agora - int(m.get("unix", agora)) <= VALIDADE_TAREFA_SEG:
				t += 1
	return {"perfil": p, "tarefas": t}

func listar_memorias_ui(limit: int = 30) -> Array:
	var agora := Time.get_unix_time_from_system()
	var saida: Array = []
	for i in range(memorias.size() - 1, -1, -1):
		var m = memorias[i]
		if not (m is Dictionary):
			continue
		var tipo := str(m.get("mem_type", "perfil"))
		var st := str(m.get("status", "ativa"))
		var expirou := (tipo == "tarefa" and st == "ativa" and (agora - int(m.get("unix", agora)) > VALIDADE_TAREFA_SEG))
		saida.append({
			"id": str(m.get("id", "")),
			"text": str(m.get("text", "")),
			"timestamp": str(m.get("timestamp", "")),
			"mem_type": "tarefa_concluida" if (st == "concluida" or expirou) else tipo,
			"status": "concluida" if (st == "concluida" or expirou) else st
		})
		if saida.size() >= limit:
			break
	return saida
