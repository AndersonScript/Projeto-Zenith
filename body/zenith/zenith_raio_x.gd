extends RefCounted
# ==============================================================================
#  zenith_raio_x.gd — Painel Expansível "ⓘ Raio-X da Zenith" (PC & Celular)
#
#  Mantém e amplia a transparência total do sistema: mostra ao vivo qual IA e
#  modelo responderam, tempo da última resposta, memórias ativas, estado da voz
#  e microfone, criptografia/conexão e FPS, com atalhos diretos para Diagnóstico
#  e Chaves & IAs.
# ==============================================================================

var ui: Node = null
var brain: Node = null
var overlay: Control = null
var card: PanelContainer = null
var _lbl_ia: Label = null
var _lbl_latencia: Label = null
var _lbl_memoria: Label = null
var _lbl_voz: Label = null
var _lbl_conexao: Label = null
var _lbl_fps: Label = null
var _timer: Timer = null

func montar(ui_node: Node, brain_node: Node, root: Control) -> Control:
	ui = ui_node
	brain = brain_node

	overlay = Control.new()
	overlay.name = "RaioXOverlay"
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.visible = false
	overlay.z_index = 80

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.58)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed:
			fechar())
	overlay.add_child(dim)

	card = PanelContainer.new()
	card.name = "RaioXCard"
	card.add_theme_stylebox_override("panel", ui._panel_style(ui.BG_SURFACE, 16, ui.CYAN, 1))
	card.anchor_left = 0.08
	card.anchor_right = 0.92
	card.anchor_top = 0.14
	card.anchor_bottom = 0.86
	overlay.add_child(card)

	var m := MarginContainer.new()
	for lado in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + lado, 18)
	card.add_child(m)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	m.add_child(vb)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 8)
	vb.add_child(hdr)

	var tit := Label.new()
	tit.text = "ⓘ  Raio-X da Zenith"
	tit.add_theme_color_override("font_color", ui.CYAN)
	tit.add_theme_font_size_override("font_size", 18)
	tit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(tit)

	var btn_x: Button = ui._make_button("Fechar", ui.BG_SURFACE_2, ui.BG_SURFACE_3)
	btn_x.custom_minimum_size = Vector2(76, 38)
	btn_x.pressed.connect(fechar)
	hdr.add_child(btn_x)

	var sub := Label.new()
	sub.text = "Diagnóstico ao vivo do cérebro, memória, voz, segurança e desempenho."
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.add_theme_color_override("font_color", ui.TEXT_MUTED)
	sub.add_theme_font_size_override("font_size", 12)
	vb.add_child(sub)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(scroll)

	var lista := VBoxContainer.new()
	lista.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lista.add_theme_constant_override("separation", 8)
	scroll.add_child(lista)

	_lbl_ia = _add_linha(lista, "🤖 IA & Modelo Ativo")
	_lbl_latencia = _add_linha(lista, "⚡ Última Resposta")
	_lbl_memoria = _add_linha(lista, "🧠 Memória em 3 Camadas")
	_lbl_voz = _add_linha(lista, "🎙️ Voz & Microfone")
	_lbl_conexao = _add_linha(lista, "🔒 Conexão & Segurança")
	_lbl_fps = _add_linha(lista, "📊 Desempenho & Avatar")

	var acoes := HBoxContainer.new()
	acoes.add_theme_constant_override("separation", 8)
	vb.add_child(acoes)

	var btn_chaves: Button = ui._make_button("🔑 Chaves & IAs", ui.BG_SURFACE_2, ui.BG_SURFACE_3)
	btn_chaves.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_chaves.custom_minimum_size.y = 44
	btn_chaves.pressed.connect(func():
		fechar()
		_abrir_aba_config("Chaves & IAs"))
	acoes.add_child(btn_chaves)

	var btn_saude: Button = ui._make_button("🩺 Saúde / Diagnóstico", ui.CYAN, ui.CYAN_DIM, Color("04141a"))
	btn_saude.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_saude.custom_minimum_size.y = 44
	btn_saude.pressed.connect(func():
		fechar()
		_abrir_aba_config("Sobre"))
	acoes.add_child(btn_saude)

	root.add_child(overlay)

	_timer = Timer.new()
	_timer.wait_time = 0.8
	_timer.one_shot = false
	_timer.timeout.connect(_atualizar_se_visivel)
	overlay.add_child(_timer)
	_timer.start()

	return overlay

func _add_linha(parent: VBoxContainer, titulo: String) -> Label:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", ui._panel_style(ui.BG_SURFACE_2, 10, ui.BORDER, 1))
	parent.add_child(p)
	var mg := MarginContainer.new()
	for lado in ["left", "right", "top", "bottom"]:
		mg.add_theme_constant_override("margin_" + lado, 10)
	p.add_child(mg)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 3)
	mg.add_child(col)
	var t := Label.new()
	t.text = titulo
	t.add_theme_color_override("font_color", ui.CYAN)
	t.add_theme_font_size_override("font_size", 11)
	col.add_child(t)
	var val := Label.new()
	val.text = "—"
	val.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	val.add_theme_color_override("font_color", ui.TEXT_PRIMARY)
	val.add_theme_font_size_override("font_size", 13)
	col.add_child(val)
	return val

func _abrir_aba_config(nome_aba: String) -> void:
	if ui == null:
		return
	var tabs: TabContainer = ui.get("settings_tabs")
	if tabs != null:
		for i in tabs.get_tab_count():
			if tabs.get_tab_title(i) == nome_aba:
				tabs.current_tab = i
				break
	if ui.has_method("_show_overlay"):
		ui._show_overlay(ui.settings_overlay, ui.settings_card)

func abrir() -> void:
	if overlay == null:
		return
	atualizar()
	if ui.has_method("_show_overlay"):
		ui._show_overlay(overlay, card)
	else:
		overlay.visible = true

func fechar() -> void:
	if overlay == null or not overlay.visible:
		return
	if ui.has_method("_hide_overlay"):
		ui._hide_overlay(overlay)
	else:
		overlay.visible = false

func _atualizar_se_visivel() -> void:
	if overlay != null and overlay.visible:
		atualizar()

func atualizar() -> void:
	if ui == null:
		return
	var dados: Dictionary = {}
	if brain != null and brain.has_method("obter_telemetria_raio_x"):
		dados = brain.obter_telemetria_raio_x()
	var conectado_pc: bool = brain != null and brain.has_method("is_connected_to_brain") and bool(brain.is_connected_to_brain())
	var em_celular: bool = OS.get_name() == "Android" or OS.get_cmdline_user_args().has("--layout-celular")

	if _lbl_ia:
		var prov := str(dados.get("provedor", ui.current_settings.get("active_ai", "gemini")))
		var mod := str(dados.get("modelo", "automático"))
		_lbl_ia.text = "%s · modelo: %s" % [prov.to_upper(), mod]

	if _lbl_latencia:
		var ms := int(dados.get("latencia_ms", 0))
		_lbl_latencia.text = ("%d ms (%.2f s)" % [ms, float(ms) / 1000.0]) if ms > 0 else "Aguardando primeira mensagem desta sessão"

	if _lbl_memoria:
		var p_n := int(dados.get("mem_perfil", 0))
		var t_n := int(dados.get("mem_tarefas", 0))
		var c_n := int(dados.get("conversas", 1))
		_lbl_memoria.text = "Perfil fixo: %d · Tarefas ativas (<7 dias): %d · Conversas: %d" % [p_n, t_n, c_n]

	if _lbl_voz:
		var voz_on := bool(ui.current_settings.get("voice_enabled", true))
		var mic_on := bool(ui.get("_mic_listening"))
		var fal := DisplayServer.tts_is_speaking()
		_lbl_voz.text = "Voz pt-BR: %s (%s) · Microfone: %s" % [
			"Ligada" if voz_on else "Desligada",
			"falando agora" if fal else "pronta",
			"ouvindo ao vivo" if mic_on else "em espera"
		]

	if _lbl_conexao:
		if conectado_pc:
			_lbl_conexao.text = "Conectada ao Cérebro PC (WebSocket local) · Chaves no cofre do PC"
		elif em_celular:
			_lbl_conexao.text = "100% no Celular (Autônomo) · Chaves criptografadas (chaves_local.bin) · Header x-goog-api-key"
		else:
			_lbl_conexao.text = "Aguardando Cérebro Python em ws://localhost:8765"

	if _lbl_fps:
		var fps := int(Engine.get_frames_per_second())
		var plat := "Android" if OS.get_name() == "Android" else ("Simulação Celular" if em_celular else "Windows Desktop")
		_lbl_fps.text = "%d FPS · %s · Avatar: Zenith 1.0.vrm · Versão 1.30" % [fps, plat]
