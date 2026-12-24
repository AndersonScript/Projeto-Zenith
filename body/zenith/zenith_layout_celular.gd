extends RefCounted
# ═══════════════════════════════════════════════════════════════════════════════════════════════════════════════════
#  zenith_layout_celular.gd — v1.12 (port celular), FASE 1: a interface em pé, com o avatar sempre visível em cima.
#
#  No PC o Zenith tem DUAS janelas (o avatar, flutuando; e a interface, grande). No celular só existe UMA tela: o
#  avatar fica numa FAIXA no alto e a interface ocupa o resto, embaixo. Este script só liga quando é Android (ou com
#  --layout-celular no PC, para teste) — no PC normal ele não faz nada, então o Zenith do PC fica igual.
#
#  O que a fase 1 faz:  (1) coloca a janela da interface embaixo da faixa do avatar;  (2) esconde o que só existe no
#  PC (botão de mover janela);  (3) transforma a barra lateral numa GAVETA aberta pelo botão ☰ da barra de cima;
#  (4) tira "Parar"/"Parar observação"/atividade da barra de cima e os põe numa faixa própria (cabem em 390 px).
#  FASE 2 (v1.13): os cartões de PC viram TELAS CHEIAS (Configurações, Memórias, Biblioteca) ou DIÁLOGOS LARGOS (aprovação
#  de ações, primeiro uso). As Configurações ganham navegação de celular: lista de seções -> seção em tela cheia, com ‹ voltar.
#  FASE 3 (v1.14): o avatar 3D é ENQUADRADO na faixa de cima (a câmera recua e sobe; fórmula calibrada), o TECLADO VIRTUAL
#  empurra a interface para cima, e o botão/gesto VOLTAR do Android fecha gaveta -> seção -> tela, sem fechar o app.
#  Tudo isto só foi visto no Godot de PC; o teclado e o 'voltar' de verdade só existem no aparelho.
#
#  Carregado pela ui_manager com load() CONFERIDO (nunca preload): se este arquivo falhar, a interface abre como no PC.
#  Argumentos de teste (depois do "--"):  --layout-celular   --celular-tela=390x844   --visual-gaveta   --visual-atividade
#                                     --visual-memorias   --visual-aprovacao   --celular-teclado=330   --visual-voltar   --visual-modelo=63   (e o já existente --visual-abrir=Voz)
# ═══════════════════════════════════════════════════════════════════════════════════════════════════════════════════

const FRACAO_AVATAR := 0.34        # a faixa do avatar ocupa ~1/3 da altura
const AVATAR_MIN := 160            # ...mas nunca menos que isto (px)
const GAVETA_MAX := 300            # largura máxima da gaveta (px); em tela estreita é 82% da largura
const ALVO_TOQUE := 44             # tamanho mínimo de um botão para o dedo (px)

var ui = null                      # a janela da interface (ui_manager.gd). Sem tipo de propósito: o acesso é dinâmico.
var tela := Vector2i(420, 840)
var fracao_avatar: float = 0.35    # proporção da tela dedicada ao avatar (0.22, 0.35, 0.50, 0.65)
var faixa_avatar := 0              # altura (px) da faixa do avatar, no alto
var gaveta: Control = null
var _escurecer: ColorRect = null
var modo_layout: String = "meio"      # v1.30: padrão "meio" (palco fixo estilo YouTube — não cobre o chat!) | "flutuante" | "corpo_todo" | "chat"
var modo_avatar: String = "busto"    # mantido para compatibilidade
var maximizado: bool = false         # true se o avatar está maximizado
var _btn_modo_ref: Button = null
var _btn_max_ref: Button = null
var _cam_pos_base: Vector3 = Vector3.ZERO
var _menu_btn: Button = null

# v1.30 — Barra inferior fixa de 5 destinos (Chat, Biblioteca, Código, Memórias, Ajustes)
var _barra_inferior: PanelContainer = null
var _botoes_nav: Dictionary = {}
var _aba_nav_ativa: String = "chat"

# Janela Flutuante Móvel (PiP), Modo Meio (estilo YouTube) e Controles de Eixos / Rotação 3D
var _card_movel: PanelContainer = null
var _textura_avatar: TextureRect = null
var _bolha_avatar: Button = null
var _palco_meio: PanelContainer = null
var _textura_meio: TextureRect = null
var _painel_eixos: PanelContainer = null
var _aba_eixos: String = "mover"          # "mover" | "rotacionar"
var _linha_mover_box: HFlowContainer = null
var _linha_rot_box: HFlowContainer = null
var _btn_aba_mover: Button = null
var _btn_aba_rot: Button = null
var _avatar_sobre_overlay: bool = false
var _cam_pitch_extra: float = 0.0
var _arraste_card: bool = false
var _pos_toque_card: Vector2 = Vector2.ZERO
var _arraste_giro: bool = false
var _pos_toque_giro: Vector2 = Vector2.ZERO
var _pos_card_flutuante: Vector2 = Vector2(-1, -1)
var _tam_janelinha_idx: int = 1

func ativo() -> bool:
	if OS.get_name() == "Android":
		return true
	return OS.get_cmdline_user_args().has("--layout-celular")

# Tamanho LÓGICO do canvas do Godot (coordenadas do Viewport, compatível com stretch mode canvas_items)
func _tamanho_da_tela() -> Vector2i:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--celular-tela="):
			var p = a.get_slice("=", 1).split("x")
			if p.size() == 2 and int(p[0]) > 0 and int(p[1]) > 0:
				return Vector2i(int(p[0]), int(p[1]))
	if ui != null and is_instance_valid(ui) and ui.get_tree() and ui.get_tree().root:
		var vis: Vector2 = ui.get_tree().root.get_visible_rect().size
		if vis.x > 0 and vis.y > 0:
			return Vector2i(int(round(vis.x)), int(round(vis.y)))
	if OS.get_name() == "Android":
		var wsz = DisplayServer.window_get_size(0)
		var wf = maxf(1.0, float(wsz.x))
		var hf = maxf(1.0, float(wsz.y))
		# Se o Android escalou com base no viewport de 420:
		var log_w = 420
		var log_h = int(round(420.0 * (hf / wf)))
		return Vector2i(log_w, log_h)
	return Vector2i(420, 840)

func _margem_topo() -> int:
	if OS.get_name() != "Android":
		return 0
	var seguro: Rect2i = DisplayServer.get_display_safe_area()
	var wsz = DisplayServer.window_get_size(0)
	if seguro.size.y <= 0 or wsz.y <= 0:
		return 0
	var topo_px = maxi(0, seguro.position.y)
	var escala = float(tela.y) / float(wsz.y)
	return clampi(int(round(float(topo_px) * escala)), 0, 44)

# Quanto da borda de baixo o sistema ocupa (barra de gestos). Convertido para escala lógica.
func _margem_baixo() -> int:
	var pad_min := 14
	if OS.get_name() != "Android":
		return pad_min
	var seguro: Rect2i = DisplayServer.get_display_safe_area()
	var wsz = DisplayServer.window_get_size(0)
	if seguro.size.y <= 0 or wsz.y <= 0:
		return pad_min
	var sobra_px = maxi(0, wsz.y - (seguro.position.y + seguro.size.y))
	var escala = float(tela.y) / float(wsz.y)
	return clampi(maxi(pad_min, int(round(float(sobra_px) * escala))), pad_min, 48)

func _tocar_ux(som: String) -> void:
	if ui != null and is_instance_valid(ui) and ui.get_node_or_null("/root/ZenithUX") != null:
		ui.get_node("/root/ZenithUX").tocar(som)

func _vincular_ux(b: Button) -> void:
	if b != null and is_instance_valid(b) and ui != null and is_instance_valid(ui) and ui.get_node_or_null("/root/ZenithUX") != null:
		ui.get_node("/root/ZenithUX").vincular_botao(b)

# Chamado pela ui_manager NA HORA (antes do aplicar() adiado): textos e botões criados depois (listas, avisos) também são
# ajustados. Se ligasse só no aplicar(), um cartão aberto antes dele (ex.: nos testes) escaparia.
func ligar_observador() -> void:
	if ui != null and not ui.get_tree().node_added.is_connected(_ao_entrar_no):
		ui.get_tree().node_added.connect(_ao_entrar_no)

func aplicar(janela) -> void:
	ui = janela
	if ui == null or not is_instance_valid(ui):
		return
	tela = _tamanho_da_tela()
	faixa_avatar = maxi(AVATAR_MIN, int(tela.y * fracao_avatar))
	_esconder_o_que_e_de_pc()
	_montar_gaveta()
	_montar_palco_meio()
	_montar_barra_inferior()
	_montar_card_flutuante()
	_montar_painel_eixos_vrm()
	_injetar_botoes_vrm_telas()
	_atualizar_botoes_modo()
	_posicionar_janela()
	_configurar_toque_3d.call_deferred()
	_enquadrar_avatar.call_deferred()
	_iniciar_teclado()
	_ligar_voltar()
	if ui.get("aparencia") != null and ui.aparencia.has_signal("mudou"):
		if not ui.aparencia.mudou.is_connected(_ao_tema_mudar):
			ui.aparencia.mudou.connect(_ao_tema_mudar)
	if ui and ui.get_tree() and ui.get_tree().root:
		if not ui.get_tree().root.size_changed.is_connected(_ao_tamanho_mudou):
			ui.get_tree().root.size_changed.connect(_ao_tamanho_mudou)
	if OS.get_cmdline_user_args().has("--visual-voltar"):        # teste: simula o botão voltar duas vezes (seção -> lista -> fecha)
		ui.get_tree().create_timer(2.0).timeout.connect(func():
			voltar()
			print("VOLTAR 1: lista visível=", _lista_cfg != null and _lista_cfg.visible, " configurações visíveis=", ui.settings_overlay.visible))
		ui.get_tree().create_timer(3.0).timeout.connect(func():
			voltar()
			ui.get_tree().create_timer(1.0).timeout.connect(func():           # o fechar tem animação: confere depois dela
				print("VOLTAR 2: configurações visíveis=", ui.settings_overlay.visible)))
	if OS.get_cmdline_user_args().has("--visual-atividade"):     # teste: mostra os botões que aparecem durante o uso
		ui.atividade_lbl.text = "Pesquisando na web..."
		ui.atividade_lbl.visible = true
		ui.parar_btn.visible = true
		ui.obs_btn.visible = true
	if OS.get_cmdline_user_args().has("--visual-gaveta"):
		abrir_gaveta.call_deferred()
	if OS.get_cmdline_user_args().has("--visual-memorias"):
		ui._show_overlay.call_deferred(ui.memories_overlay, ui.memories_card)
	if OS.get_cmdline_user_args().has("--visual-aprovacao"):     # teste: uma aprovação de mentira, como o Cérebro mandaria
		ui._on_approval_request.call_deferred("teste-1", "run_code", "Rodar o programa jogo_da_velha.py", "print('olá')")

func _ao_tamanho_mudou() -> void:
	tela = _tamanho_da_tela()
	faixa_avatar = maxi(AVATAR_MIN, int(tela.y * fracao_avatar))
	_posicionar_janela()
	_enquadrar_avatar()

func alternar_modo_layout() -> void:
	match modo_layout:
		"flutuante":
			modo_layout = "meio"
		"meio":
			modo_layout = "corpo_todo"
		"corpo_todo":
			modo_layout = "chat"
		"chat":
			modo_layout = "flutuante"
		_:
			modo_layout = "flutuante"
	_atualizar_botoes_modo()
	_posicionar_janela()
	_enquadrar_avatar()

func alternar_modo_avatar() -> void:
	alternar_modo_layout()

func maximizar_avatar() -> void:
	if modo_layout == "corpo_todo":
		modo_layout = "flutuante"
	else:
		modo_layout = "corpo_todo"
	_atualizar_botoes_modo()
	_posicionar_janela()
	_enquadrar_avatar()

func _atualizar_botoes_modo() -> void:
	if _btn_modo_ref != null and is_instance_valid(_btn_modo_ref):
		match modo_layout:
			"flutuante":
				_btn_modo_ref.text = "📱 Janelinha"
				_btn_modo_ref.tooltip_text = "Modo: Janelinha Flutuante. Toque para ir ao Modo Meio (estilo YouTube)."
			"meio":
				_btn_modo_ref.text = "🎬 Meio"
				_btn_modo_ref.tooltip_text = "Modo: Meio (palco fixo estilo YouTube + chat embaixo). Toque para Corpo Cheio."
			"corpo_todo":
				_btn_modo_ref.text = "🧍 Corpo"
				_btn_modo_ref.tooltip_text = "Modo: Corpo Cheio 3D (dos pés à cabeça). Toque para Só Chat."
			"chat":
				_btn_modo_ref.text = "💬 Só Chat"
				_btn_modo_ref.tooltip_text = "Modo: 100% Chat. Toque para voltar à Janelinha."
			"topo":
				_btn_modo_ref.text = "🎬 Meio"
				_btn_modo_ref.tooltip_text = "Modo: Meio no Topo."

func _posicionar_janela() -> void:
	if ui == null or not is_instance_valid(ui):
		return
	if ui.has_method("_clamp_no_monitor") and ui.size_changed.is_connected(ui._clamp_no_monitor):
		ui.size_changed.disconnect(ui._clamp_no_monitor)
	ui.borderless = true
	ui.unresizable = true
	ui.min_size = Vector2i(180, 180)
	var teclado: int = maxi(0, _teclado_px)
	var corpo = ui.get_parent()
	
	# Aplica margem segura inferior na barra de navegação (ou na entrada quando o teclado abre)
	var inp = ui.get("input_field")
	if inp is Control and inp.get_parent() != null and inp.get_parent().get_parent() is MarginContainer:
		var mc_inp: MarginContainer = inp.get_parent().get_parent()
		mc_inp.add_theme_constant_override("margin_bottom", 6 if (_barra_inferior != null and teclado == 0) else 8)
	if _barra_inferior != null and is_instance_valid(_barra_inferior):
		_barra_inferior.visible = (teclado == 0)
		var mc_nav := _barra_inferior.get_child(0) if _barra_inferior.get_child_count() > 0 else null
		if mc_nav is MarginContainer:
			mc_nav.add_theme_constant_override("margin_bottom", maxi(6, _margem_baixo() - 4))
	
	if _palco_meio != null and is_instance_valid(_palco_meio):
		var mostrar_meio := (modo_layout == "meio")
		_palco_meio.visible = mostrar_meio
		if mostrar_meio:
			var alt_palco := mini(140, int(tela.y * 0.22)) if teclado > 0 else clampi(int(tela.y * 0.30), 190, 260)
			_palco_meio.custom_minimum_size.y = alt_palco
	
	match modo_layout:
		"flutuante":
			ui.position = Vector2i(0, 0)
			ui.size = Vector2i(tela.x, maxi(200, tela.y - teclado))
			if corpo != null and corpo.has_method("definir_render_fundo_celular"):
				corpo.definir_render_fundo_celular(false, true)
			if _card_movel != null and is_instance_valid(_card_movel):
				_card_movel.visible = true
			if _bolha_avatar != null and is_instance_valid(_bolha_avatar):
				_bolha_avatar.visible = false
		"meio":
			ui.position = Vector2i(0, 0)
			ui.size = Vector2i(tela.x, maxi(200, tela.y - teclado))
			if corpo != null and corpo.has_method("definir_render_fundo_celular"):
				corpo.definir_render_fundo_celular(false, true)
			if _card_movel != null and is_instance_valid(_card_movel):
				_card_movel.visible = _avatar_sobre_overlay
			if _bolha_avatar != null and is_instance_valid(_bolha_avatar):
				_bolha_avatar.visible = false
		"corpo_todo":
			var alt_chat = mini(250, int(tela.y * 0.38))
			var base = tela.y - teclado
			ui.position = Vector2i(0, maxi(0, base - alt_chat))
			ui.size = Vector2i(tela.x, alt_chat)
			if corpo != null and corpo.has_method("definir_render_fundo_celular"):
				corpo.definir_render_fundo_celular(true, false)
			if _card_movel != null and is_instance_valid(_card_movel):
				_card_movel.visible = _avatar_sobre_overlay
			if _bolha_avatar != null and is_instance_valid(_bolha_avatar):
				_bolha_avatar.visible = false
		"chat":
			ui.position = Vector2i(0, 0)
			ui.size = Vector2i(tela.x, maxi(200, tela.y - teclado))
			if corpo != null and corpo.has_method("definir_render_fundo_celular"):
				corpo.definir_render_fundo_celular(false, _avatar_sobre_overlay)
			if _card_movel != null and is_instance_valid(_card_movel):
				_card_movel.visible = _avatar_sobre_overlay
			if _bolha_avatar != null and is_instance_valid(_bolha_avatar):
				_bolha_avatar.visible = not _avatar_sobre_overlay
		"topo":
			var alt_topo = int(tela.y * 0.34) if teclado == 0 else mini(int(tela.y * 0.34), FAIXA_COM_TECLADO)
			var base_t = tela.y - teclado
			ui.size = Vector2i(tela.x, maxi(180, base_t - alt_topo))
			ui.position = Vector2i(0, maxi(0, base_t - ui.size.y))
			if corpo != null and corpo.has_method("definir_render_fundo_celular"):
				corpo.definir_render_fundo_celular(true, false)
			if _card_movel != null and is_instance_valid(_card_movel):
				_card_movel.visible = false
			if _bolha_avatar != null and is_instance_valid(_bolha_avatar):
				_bolha_avatar.visible = false

func _estilizar_botao_topo(btn: Button) -> void:
	var bg_n: Color = ui.BG_SURFACE_2 if ui != null else Color(0.14, 0.16, 0.22)
	var bg_h: Color = ui.BG_SURFACE_3 if ui != null else Color(0.20, 0.24, 0.32)
	var brd: Color = ui.BORDER if ui != null else Color(0.28, 0.32, 0.42)
	var txt: Color = ui.TEXT_PRIMARY if ui != null else Color(0.92, 0.93, 0.96)
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_n
	sb.border_color = brd
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	var sb_hover := sb.duplicate()
	sb_hover.bg_color = bg_h
	sb_hover.border_color = ui.CYAN if ui != null else Color(0.40, 0.45, 0.60)
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("hover", sb_hover)
	btn.add_theme_stylebox_override("pressed", sb_hover)
	btn.add_theme_stylebox_override("focus", sb)
	btn.add_theme_color_override("font_color", txt)
	btn.add_theme_color_override("font_hover_color", txt)

func _ao_tema_mudar() -> void:
	if ui == null or not is_instance_valid(ui):
		return
	if _palco_meio != null and is_instance_valid(_palco_meio):
		var sb_p := StyleBoxFlat.new()
		sb_p.bg_color = ui.BG_BASE
		sb_p.border_color = ui.BORDER
		sb_p.border_width_bottom = 1
		_palco_meio.add_theme_stylebox_override("panel", sb_p)
	if _painel_eixos != null and is_instance_valid(_painel_eixos):
		var sb_e := StyleBoxFlat.new()
		sb_e.bg_color = ui.BG_SURFACE
		sb_e.border_color = ui.CYAN
		sb_e.set_border_width_all(1)
		sb_e.set_corner_radius_all(14)
		sb_e.shadow_color = Color(0, 0, 0, 0.45)
		sb_e.shadow_size = 12
		_painel_eixos.add_theme_stylebox_override("panel", sb_e)
		_selecionar_aba_eixos(_aba_eixos)
	if _card_movel != null and is_instance_valid(_card_movel):
		var sb_c := StyleBoxFlat.new()
		sb_c.bg_color = Color(ui.BG_SURFACE.r, ui.BG_SURFACE.g, ui.BG_SURFACE.b, 0.94)
		sb_c.border_color = ui.CYAN
		sb_c.set_border_width_all(1)
		sb_c.set_corner_radius_all(14)
		sb_c.shadow_color = Color(0, 0, 0, 0.48)
		sb_c.shadow_size = 10
		_card_movel.add_theme_stylebox_override("panel", sb_c)
	if _menu_btn != null and is_instance_valid(_menu_btn):
		_menu_btn.icon = _icone_menu(ui.TEXT_PRIMARY)
	_atualizar_estilo_barra_inferior()

func _esconder_o_que_e_de_pc() -> void:
	if ui.get("move_btn") != null:
		ui.move_btn.visible = false          # "mover a janela do avatar": só faz sentido com duas janelas
	if ui.get("_btn_atualizar") != null:
		ui._btn_atualizar.visible = false
	if ui.get("quick_ai_selector") != null:
		ui.quick_ai_selector.visible = false # economiza 150px de largura que estourariam a tela do celular
	var rx_btn = ui.get("raio_x_btn")
	if rx_btn is Button:
		rx_btn.custom_minimum_size = Vector2(ALVO_TOQUE, ALVO_TOQUE)
		rx_btn.visible = true
	var titulo = ui.get("title_label")
	if titulo != null:
		titulo.custom_minimum_size.x = 0
		titulo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		titulo.clip_text = true
		titulo.add_theme_font_size_override("font_size", 16)

		# Botão seletor de modo do avatar (Meio estilo YouTube / Janelinha / Corpo Cheio / Só Chat)
		var btn_modo := Button.new()
		btn_modo.text = "🎬 Meio"
		btn_modo.tooltip_text = "Alternar modo: Meio (estilo YouTube) -> Corpo Cheio -> Só Chat -> Janelinha"
		btn_modo.focus_mode = Control.FOCUS_NONE
		btn_modo.custom_minimum_size = Vector2(92, ALVO_TOQUE)
		btn_modo.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		btn_modo.add_theme_font_size_override("font_size", 12)
		_estilizar_botao_topo(btn_modo)
		btn_modo.pressed.connect(alternar_modo_layout)
		_btn_modo_ref = btn_modo
		titulo.get_parent().add_child(btn_modo)

		for c in titulo.get_parent().get_children():
			if c.get_class() == "Control" and c != titulo and c != _menu_btn and c != btn_modo and c != rx_btn and c != ui.get("status_dot"):
				c.visible = false
	_montar_faixa_de_atividade()

# "Parar", "Parar observação" e a linha "o que ela está fazendo" aparecem durante o uso e somam ~500 px: não cabem
# na barra de cima de 390 px. O "Parar" é trava de segurança (Pilar 1: sempre à mão), então ganha uma FAIXA PRÓPRIA logo
# abaixo da barra. Quem liga/desliga esses botões continua sendo a ui_manager (eles só mudam de lugar); com todos
# escondidos a faixa tem altura zero.
func _montar_faixa_de_atividade() -> void:
	var titulo = ui.get("title_label")
	if titulo == null:
		return
	var barra: Node = titulo.get_parent().get_parent().get_parent()
	var coluna: Node = barra.get_parent()
	var faixa := HBoxContainer.new()
	faixa.add_theme_constant_override("separation", 8)
	coluna.add_child(faixa)
	coluna.move_child(faixa, barra.get_index() + 1)
	
	var ativ = ui.get("atividade_lbl")
	if ativ != null:
		ativ.reparent(faixa, false)
		ativ.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ativ.add_theme_font_size_override("font_size", 12)
		ativ.add_theme_color_override("font_color", ui.TEXT_SECOND)

	var parar = ui.get("parar_btn")
	if parar != null:
		parar.reparent(faixa, false)
		parar.text = "Parar"
		parar.custom_minimum_size = Vector2(78, 34)
		parar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		parar.add_theme_font_size_override("font_size", 12)
		_estilizar_botao_topo(parar)

	var obs = ui.get("obs_btn")
	if obs != null:
		obs.reparent(faixa, false)
		obs.custom_minimum_size = Vector2(78, 34)
		obs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		obs.add_theme_font_size_override("font_size", 12)
		_estilizar_botao_topo(obs)

# Uma linha horizontal com margem de 4 px à esquerda (+8 de separação). Os espaçadores têm altura ZERO: com os botões
# escondidos a linha inteira some, sem deixar um vão.
func _linha_com_margem() -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	var esq := Control.new()
	esq.custom_minimum_size = Vector2(4, 0)
	h.add_child(esq)
	return h

# ---------- gaveta (a barra lateral) ----------
func _montar_gaveta() -> void:
	var raiz: Control = ui.get("_raiz_ui")
	var barra = ui.get("sidebar")
	if raiz == null or barra == null:
		push_warning("[Zenith/Celular] Barra lateral não encontrada; a gaveta não foi montada.")
		return
	var painel: Control = barra.get_parent().get_parent()       # PanelContainer > MarginContainer > VBox (sidebar)
	var linha_principal: Node = painel.get_parent()              # o HBox que hoje divide a tela entre barra lateral e chat
	painel.reparent(raiz, false)                                 # sai do HBox: deixa de dividir a tela com o chat
	var largura: int = mini(GAVETA_MAX, int(tela.x * 0.82))
	painel.custom_minimum_size.x = largura
	painel.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE, Control.PRESET_MODE_MINSIZE)
	painel.visible = false
	gaveta = painel

	_escurecer = ColorRect.new()
	_escurecer.color = Color(0, 0, 0, 0.55)
	_escurecer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_escurecer.mouse_filter = Control.MOUSE_FILTER_STOP
	_escurecer.visible = false
	_escurecer.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed:
			fechar_gaveta())
	raiz.add_child(_escurecer)
	# Camadas: logo DEPOIS do HBox principal (por cima do chat) e ANTES das telas cheias (Configurações etc.).
	# Não dá para usar números fixos: o sistema de aparência põe camadas de efeito no meio dos filhos da raiz
	# (foi o erro da 1ª versão: a gaveta ficava desenhada por baixo do chat — achado no teste com o Godot).
	var acima: int = linha_principal.get_index() + 1
	raiz.move_child(_escurecer, acima)
	raiz.move_child(painel, acima + 1)

	_montar_botao_menu()
	# qualquer botão tocado dentro da gaveta (nova conversa, uma conversa, Memórias, Configurações...) fecha a gaveta
	_ligar_fechamento(painel)
	ui.get_tree().node_added.connect(func(no): if gaveta != null and gaveta.is_ancestor_of(no): _ligar_fechamento(no))

func _montar_botao_menu() -> void:
	var titulo = ui.get("title_label")
	if titulo == null:
		return
	var linha: Node = titulo.get_parent()                        # o HBox da barra de cima
	_menu_btn = Button.new()
	_menu_btn.flat = true
	_menu_btn.icon = _icone_menu(Color(0.93, 0.93, 0.95))
	_menu_btn.custom_minimum_size = Vector2(ALVO_TOQUE, ALVO_TOQUE)
	_menu_btn.focus_mode = Control.FOCUS_NONE
	_menu_btn.tooltip_text = "Conversas"
	_menu_btn.pressed.connect(abrir_gaveta)
	linha.add_child(_menu_btn)
	linha.move_child(_menu_btn, 0)

# Três tracinhos desenhados em código (não depende de fonte nem de arquivo de imagem).
func _icone_menu(cor: Color) -> Texture2D:
	var img := Image.create(24, 24, false, Image.FORMAT_RGBA8)
	for y in [6, 11, 16]:
		for dy in 2:
			for x in range(4, 20):
				img.set_pixel(x, y + dy, cor)
	return ImageTexture.create_from_image(img)

func _ligar_fechamento(no: Node) -> void:
	if no is Button and not no.pressed.is_connected(_fechar_depois):
		no.pressed.connect(_fechar_depois)
	for filho in no.get_children():
		_ligar_fechamento(filho)

func _fechar_depois() -> void:
	fechar_gaveta.call_deferred()      # deixa o botão fazer o que faz primeiro; só depois a gaveta some

func abrir_gaveta() -> void:
	if gaveta == null:
		return
	_tocar_ux("menu_open")
	_escurecer.visible = true
	_escurecer.modulate.a = 0.0
	gaveta.visible = true
	var larg_g := maxf(240.0, gaveta.size.x if gaveta.size.x > 0 else float(mini(GAVETA_MAX, int(tela.x * 0.82))))
	gaveta.position.x = -larg_g
	var tw := gaveta.create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(gaveta, "position:x", 0.0, 0.22)
	tw.tween_property(_escurecer, "modulate:a", 1.0, 0.20)

func fechar_gaveta() -> void:
	if gaveta == null or not gaveta.visible:
		return
	_tocar_ux("menu_close")
	var larg_g := maxf(240.0, gaveta.size.x)
	var tw := gaveta.create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.tween_property(gaveta, "position:x", -larg_g, 0.16)
	tw.tween_property(_escurecer, "modulate:a", 0.0, 0.16)
	tw.chain().tween_callback(func():
		if is_instance_valid(gaveta):
			gaveta.visible = false
			gaveta.position.x = 0.0
		if is_instance_valid(_escurecer):
			_escurecer.visible = false)

# ═══════════════════════ FASE 2: cartões viram telas ═══════════════════════
# Chamado pela ui_manager ANTES de mostrar qualquer cartão (_show_overlay). Cartões que o PC desenha como janelinha em
# porcentagem da tela viram: tela cheia (Configurações, Memórias, Biblioteca) ou diálogo largo (aprovação, primeiro uso).
# O avatar continua visível: a interface é uma janela só da parte de baixo, a faixa de cima não é tocada.
func preparar_cartao(card: Control) -> void:
	if ui == null or card == null or not is_instance_valid(card):
		return
	if card == ui.get("settings_card"):
		_montar_navegacao_configuracoes()
	var cheia: bool = card == ui.get("settings_card") or card == ui.get("memories_card") or card == ui.get("projetos_card") or card == ui.get("programacao_card") or card == ui.get("raio_x_card")
	var dialogo: bool = card == ui.get("approval_card") or card == ui.get("onboarding_card")
	if not cheia and not dialogo:
		return                                   # ex.: o cartão de "carregando avatar" tem tamanho próprio: não mexe
	_quebrar_textos(card)
	if cheia:
		card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var caixa = card.get_theme_stylebox("panel")
		if caixa is StyleBoxFlat:                # sem cantos arredondados nem borda: é uma tela, não uma janelinha
			var nova: StyleBoxFlat = caixa.duplicate()
			nova.set_corner_radius_all(0)
			nova.set_border_width_all(0)
			card.add_theme_stylebox_override("panel", nova)
	else:
		_alvos_de_toque(card)                    # "Aprovar"/"Negar" são trava de segurança: têm de ser fáceis de acertar com o dedo
		card.anchor_left = 0.04
		card.anchor_right = 0.96
		card.anchor_top = 0.10
		card.anchor_bottom = 0.90
		card.offset_left = 0
		card.offset_right = 0
		card.offset_top = 0
		card.offset_bottom = 0

func _alvos_de_toque(no: Node) -> void:
	if no is Button:
		no.custom_minimum_size.y = maxf(no.custom_minimum_size.y, 48.0)
	for filho in no.get_children():
		_alvos_de_toque(filho)

# ---------- Configurações: lista de seções -> seção em tela cheia ----------
const LEGENDAS := {
	"Identidade": "Nome, personalidade e chat",
	"Voz": "Falar, escutar e sons de toque",
	"Corpo / VRM": "Avatar Zenith 1.0, ajuste e vida",
	"Aparência": "Fundo do chat",
	"Estúdio": "Temas, cores e efeitos",
	"Chaves & IAs": "IAs que respondem e suas chaves",
	"Ponte E-mail": "Conectar celular ↔ PC (Wi-Fi ou e-mail)",
	"Permissões": "O que ela pode fazer",
	"Sobre": "Versão, diagnóstico e créditos",
}
var _nav_pronta := false
var _navegando := false
var _abas: TabContainer = null
var _lista_cfg: Control = null
var _voltar_cfg: Button = null
var _titulo_cfg: Label = null
var _salvar_cfg: Control = null
var _aba_ao_fechar := 0

func _montar_navegacao_configuracoes() -> void:
	if _nav_pronta:
		return
	_abas = ui.get("settings_tabs")
	if _abas == null:
		return
	_nav_pronta = true
	var coluna: Node = _abas.get_parent()                       # VBox: cabeçalho, abas, botão "Salvar e Aplicar"
	var cabecalho: Node = coluna.get_child(0)                   # HBox: título + ✕
	_titulo_cfg = cabecalho.get_child(0)
	_salvar_cfg = coluna.get_child(coluna.get_child_count() - 1)
	_voltar_cfg = Button.new()
	_voltar_cfg.flat = true
	_voltar_cfg.icon = _icone_seta(true, Color(0.93, 0.93, 0.95))
	_voltar_cfg.custom_minimum_size = Vector2(ALVO_TOQUE, ALVO_TOQUE)
	_voltar_cfg.focus_mode = Control.FOCUS_NONE
	_voltar_cfg.tooltip_text = "Voltar às seções"
	_voltar_cfg.pressed.connect(_voltar_para_lista)
	cabecalho.add_child(_voltar_cfg)
	cabecalho.move_child(_voltar_cfg, 0)

	_abas.tabs_visible = false                                  # a barra de abas de PC não cabe: entra a lista
	var rolagem := ScrollContainer.new()
	rolagem.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rolagem.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var itens := VBoxContainer.new()
	itens.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	itens.add_theme_constant_override("separation", 8)
	rolagem.add_child(itens)
	coluna.add_child(rolagem)
	coluna.move_child(rolagem, _abas.get_index() + 1)
	_lista_cfg = rolagem
	for i in _abas.get_tab_count():
		itens.add_child(_linha_de_secao(i, _abas.get_tab_title(i)))

	_abas.tab_changed.connect(func(i):                          # quem abre numa seção direto (ex.: atalho para Chaves)
		if not _navegando and ui.settings_overlay.visible:
			_abrir_secao(i))
	ui.settings_overlay.visibility_changed.connect(func():
		if ui.settings_overlay.visible:
			if _abas.current_tab != _aba_ao_fechar:
				_abrir_secao(_abas.current_tab)
			else:
				_voltar_para_lista()
		else:
			_aba_ao_fechar = _abas.current_tab)
	_voltar_para_lista()
	_montar_linha_modelo_de_voz()

func _linha_de_secao(indice: int, titulo: String) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 64)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func(): _abrir_secao(indice))
	var margem := MarginContainer.new()
	margem.set_anchors_preset(Control.PRESET_FULL_RECT)
	margem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for lado in ["left", "right", "top", "bottom"]:
		margem.add_theme_constant_override("margin_" + lado, 12 if lado in ["left", "right"] else 6)
	var linha := HBoxContainer.new()
	linha.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var textos := VBoxContainer.new()
	textos.alignment = BoxContainer.ALIGNMENT_CENTER
	textos.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	textos.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t := Label.new()
	t.text = titulo
	t.add_theme_font_size_override("font_size", 16)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var c := Label.new()
	c.text = LEGENDAS.get(titulo, "")
	c.add_theme_font_size_override("font_size", 12)
	c.modulate = Color(1, 1, 1, 0.65)                          # esmaecido: acompanha qualquer tema do Estúdio
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	textos.add_child(t)
	textos.add_child(c)
	var seta := TextureRect.new()
	seta.texture = _icone_seta(false, Color(0.93, 0.93, 0.95, 0.7))
	seta.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	seta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	linha.add_child(textos)
	linha.add_child(seta)
	margem.add_child(linha)
	b.add_child(margem)
	return b

func _abrir_secao(i: int) -> void:
	_navegando = true
	_tocar_ux("click")
	_abas.current_tab = i
	_abas.visible = true
	_lista_cfg.visible = false
	_titulo_cfg.text = _abas.get_tab_title(i)
	_voltar_cfg.visible = true
	_salvar_cfg.visible = true
	_abas.modulate.a = 0.0
	var tw := _abas.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_abas, "modulate:a", 1.0, 0.18)
	_navegando = false

func _voltar_para_lista() -> void:
	_abas.visible = false
	_lista_cfg.visible = true
	_titulo_cfg.text = "Configurações"
	_voltar_cfg.visible = false
	_salvar_cfg.visible = false                                 # "Salvar e Aplicar" só faz sentido dentro de uma seção
	_lista_cfg.modulate.a = 0.0
	var tw := _lista_cfg.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_lista_cfg, "modulate:a", 1.0, 0.16)

# Seta (‹ ou ›) desenhada em código: não depende de fonte nem de arquivo de imagem.
func _icone_seta(para_esquerda: bool, cor: Color) -> Texture2D:
	var img := Image.create(24, 24, false, Image.FORMAT_RGBA8)
	for t in 8:
		for grossura in 2:
			var x_topo: int = (15 - t) if para_esquerda else (8 + t)
			var x_base: int = (8 + t) if para_esquerda else (15 - t)
			img.set_pixel(x_topo + grossura, 5 + t, cor)
			img.set_pixel(x_base + grossura, 12 + t, cor)
	return ImageTexture.create_from_image(img)

# ---------- o que não cabe em 390 px: textos, botões, linhas e grades ----------
# No PC a janela é larga e cada coisa fica numa linha só. Em 390 px isso estoura a tela. Regras gerais (valem para as 8
# seções das Configurações, Memórias, Biblioteca, aprovação...), sem mexer na ui_manager:
# - Texto (Label): quebra linha, exceto o texto solto numa linha com botões (viraria uma coluna estreita).
# - Botão ou caixa de marcar de linha inteira (numa coluna): o texto desce para a linha de baixo.
# - Botão que já ocupa a folga de uma linha: corta com "…" se faltar espaço. Os outros não são tocados (cortar o texto
#   deles os faria sumir).
# - Grade (GridContainer) com mais de 2 colunas: passa a 2 (ex.: os 10 temas do Estúdio, 5 por linha, viram 2 por linha).
# - Linha (HBoxContainer) cujos componentes não cabem juntos: eles passam a quebrar para a linha de baixo. A linha
#   ORIGINAL continua no lugar (só ganha um filho, o "fluxo"), então qualquer código que a esconda/mostre segue valendo.
const CARTOES := ["settings_card", "memories_card", "projetos_card", "programacao_card", "raio_x_card", "approval_card", "onboarding_card"]
const MARGEM_DO_CARTAO := 56      # margens internas do cartão + barra de rolagem (px)

func _largura_util() -> float:
	return float(ui.size.x - MARGEM_DO_CARTAO)

func _ajustar_um(no: Control) -> void:
	var ocupa_folga: bool = (no.size_flags_horizontal & Control.SIZE_EXPAND) != 0
	if no is Label:
		var em_linha_de_botoes: bool = no.get_parent() is HBoxContainer and not ocupa_folga
		if no.autowrap_mode == TextServer.AUTOWRAP_OFF and not em_linha_de_botoes:
			no.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			no.custom_minimum_size.x = 0
	elif no is Button and not (no is OptionButton):
		if no.autowrap_mode == TextServer.AUTOWRAP_OFF and no.get_parent() is VBoxContainer:
			no.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART      # botão/caixa de marcar de linha inteira: o texto desce
		elif ocupa_folga and not no.clip_text:
			no.clip_text = true
			no.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	elif no is GridContainer:
		if no.columns > 2:
			no.columns = 2
	elif no.get_class() == "HBoxContainer":
		_avaliar_linha.call_deferred(no)       # adiado: os filhos ainda estão sendo adicionados agora

# A largura mínima que a linha EXIGE de verdade. Um Label que quebra linha informa a largura do texto inteiro numa
# linha só (get_combined_minimum_size), mas na prática encolhe: conta como 80 px. Sem isso, "texto + seletor" parecia
# não caber e era convertido à toa (o texto ficava espremido numa coluna de letras).
func _largura_minima_real(linha: HBoxContainer, filhos: Array) -> float:
	var total: float = float(linha.get_theme_constant("separation")) * (filhos.size() - 1)
	for f in filhos:
		if f is Label and f.autowrap_mode != TextServer.AUTOWRAP_OFF:
			total += 80.0
		else:
			total += f.get_combined_minimum_size().x
	return total

func _avaliar_linha(linha: HBoxContainer) -> void:
	if not is_instance_valid(linha) or linha.has_meta("celular_fluxo"):
		return
	var filhos: Array = []
	for f in linha.get_children():
		if f is Control and f.visible:
			filhos.append(f)
	if filhos.size() < 2 or _largura_minima_real(linha, filhos) <= _largura_util():
		return
	var fluxo := HFlowContainer.new()
	fluxo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fluxo.add_theme_constant_override("h_separation", linha.get_theme_constant("separation"))
	fluxo.add_theme_constant_override("v_separation", 6)
	for f in linha.get_children():
		linha.remove_child(f)
		fluxo.add_child(f)
		if f is Control:
			f.size_flags_horizontal = Control.SIZE_FILL      # no fluxo cada um fica do seu tamanho; a folga não se reparte
			if f is Range or f is LineEdit or f is TextEdit:
				# controles SEM largura própria (barra de volume, campo de texto) sumiriam; ganham uma largura de uso.
				# (achado no print: o Volume virava só uma bolinha e o "Cole a chave" ficava com 8 letras de largura)
				f.custom_minimum_size.x = maxf(f.custom_minimum_size.x, 180.0)
	linha.set_meta("celular_fluxo", true)
	linha.add_child(fluxo)

func _quebrar_textos(no: Node) -> void:
	if no is Control:
		_ajustar_um(no)
	for filho in no.get_children():
		_quebrar_textos(filho)

func _ao_entrar_no(no: Node) -> void:
	if not (no is Label or no is Button or no is GridContainer or no is HBoxContainer):
		return
	for nome in CARTOES:
		var c = ui.get(nome)
		if c != null and is_instance_valid(c) and c.is_ancestor_of(no):
			_ajustar_um(no)
			return

# ═══════════════════════ FASE 3: avatar na faixa, teclado e "voltar" ═══════════════════════
# ---------- enquadrar o avatar na faixa de cima ----------
# A câmera do Corpo olha o busto do avatar e preenche a TELA INTEIRA (no PC a janela do avatar é pequena). No celular a
# interface cobre a parte de baixo; sobra a faixa de cima. A câmera RECUA (o avatar fica `faixa/altura` vezes menor, com
# a mesma perspectiva — mexer no FOV distorceria) e DESCE no próprio plano (o conteúdo sobe até o meio da faixa).
# Conferido numa cena de calibração com a mesma câmera: uma régua de 527 px virou 179 px (34%), com o centro em 141 px
# (meio da faixa de 286 px = 143). NÃO foi conferido com o avatar de verdade (aqui não há arquivo .vrm): se o
# enquadramento sair torto no aparelho, "Corpo / VRM > Ajustar arrastando" (já existe) corrige à mão.
var _camera_enquadrada := false

# Quanto mover a câmera (em coordenadas do mundo) para o avatar caber na faixa. `distancia_foco`: distância da câmera ao
# avatar medida ao longo do eixo de visão.
func deslocamento_da_camera(cam: Camera3D, distancia_foco: float, altura_tela: float, faixa: float) -> Vector3:
	var f: float = altura_tela / faixa                               # quantas vezes o avatar tem de ficar menor
	var recuo: Vector3 = cam.global_transform.basis.z * distancia_foco * (f - 1.0)
	var d2: float = distancia_foco * f                               # distância nova ao avatar
	var subir_px: float = (altura_tela - faixa) / 2.0                # do centro da tela ao centro da faixa
	var delta: float = subir_px / altura_tela * 2.0 * d2 * tan(deg_to_rad(cam.fov / 2.0))
	return recuo - cam.global_transform.basis.y * delta              # a câmera desce no plano: o conteúdo sobe

func _enquadrar_avatar() -> void:
	if ui == null:
		return
	var corpo = ui.get_parent()
	if corpo == null:
		return
	var cam = corpo.get_node_or_null("Camera3D")
	if not (cam is Camera3D):
		return
	if _cam_pos_base == Vector3.ZERO:
		_cam_pos_base = cam.global_position
	
	if modo_layout == "corpo_todo":
		# Modo Corpo Cheio: recua e abaixa para enquadrar dos pés à cabeça com amplitude!
		cam.global_position = Vector3(_cam_pos_base.x, 0.58 + _cam_pitch_extra, _cam_pos_base.z + 1.65)
		return
	
	if modo_layout == "flutuante" or modo_layout == "meio":
		# Janelinha & Modo Meio (estilo YouTube): enquadra cabeça, tronco e os DOIS braços com folga!
		cam.global_position = Vector3(_cam_pos_base.x, 0.96 + _cam_pitch_extra, _cam_pos_base.z + 0.52)
		return
	
	# Modo Busto / Faixa no Topo
	cam.global_position = _cam_pos_base
	var avatar = corpo.get_node_or_null("Akira")
	var ponto: Vector3 = cam.global_position - cam.global_transform.basis.z * 0.9
	if avatar is Node3D:
		ponto = avatar.global_position
		ponto.y = cam.global_position.y
	var d: float = clampf((ponto - cam.global_position).dot(-cam.global_transform.basis.z), 0.3, 6.0)
	
	if tela.x > tela.y:
		var delta_x: float = d * tan(deg_to_rad(cam.fov / 2.0)) * 0.65
		cam.global_position = _cam_pos_base + cam.global_transform.basis.x * delta_x
	else:
		var frac := 0.32 if modo_avatar == "busto" else 0.50
		cam.global_position = _cam_pos_base + deslocamento_da_camera(cam, d, float(tela.y), float(tela.y * frac))

# ---------- teclado virtual ----------
# Com o teclado aberto, a interface sobe para ficar acima dele (cobrindo parte da faixa do avatar, só enquanto se digita).
const FAIXA_COM_TECLADO := 120
var _teclado_px := -1

func _altura_do_teclado() -> int:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--celular-teclado="):                       # teste: simula o teclado no PC
			return int(a.get_slice("=", 1))
	if OS.get_name() == "Android":
		var h_raw = DisplayServer.virtual_keyboard_get_height()
		var wsz = DisplayServer.window_get_size(0)
		if wsz.y > 0 and h_raw > 0:
			var escala = float(tela.y) / float(wsz.y)
			return int(round(float(h_raw) * escala))
		return h_raw
	return 0

func _iniciar_teclado() -> void:
	var simulado := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--celular-teclado="):
			simulado = true
	if OS.get_name() != "Android" and not simulado:
		return
	_ciclo_teclado()

func _ciclo_teclado() -> void:
	if ui == null or not is_instance_valid(ui):
		return
	var h: int = _altura_do_teclado()
	if h != _teclado_px:
		_teclado_px = h
		_posicionar_janela()
	ui.get_tree().create_timer(0.15).timeout.connect(_ciclo_teclado)

# ---------- botão/gesto "voltar" do Android ----------
func _ligar_voltar() -> void:
	if OS.get_name() == "Android":
		if not ui.go_back_requested.is_connected(voltar):
			ui.go_back_requested.connect(voltar)
		var raiz: Window = ui.get_tree().root
		if not raiz.go_back_requested.is_connected(voltar):
			raiz.go_back_requested.connect(voltar)

# Voltar fecha UMA coisa por vez: gaveta -> (seção -> lista) -> tela. A aprovação de ação NÃO fecha com "voltar":
# negar ou aprovar tem de ser uma escolha explícita. Sem nada aberto, não faz nada (o app não fecha).
func voltar() -> void:
	var rx = ui.get("raio_x")
	if rx != null and rx.overlay != null and rx.overlay.visible:
		rx.fechar()
		return
	if _painel_eixos != null and _painel_eixos.visible:
		_fechar_painel_eixos()
		return
	if gaveta != null and gaveta.visible:
		fechar_gaveta()
		return
	var aprovacao = ui.get("approval_overlay")
	if aprovacao != null and aprovacao.visible:
		return
	if _nav_pronta and ui.settings_overlay.visible:
		if _abas.visible:
			_voltar_para_lista()
		else:
			_fechar_tela(ui.settings_overlay)
			_marcar_aba_nav("chat")
		return
	for nome in ["memories_overlay", "projetos_overlay", "programacao_overlay"]:
		var ov = ui.get(nome)
		if ov != null and ov.visible:
			_fechar_tela(ov)
			_marcar_aba_nav("chat")
			return

func _fechar_tela(overlay: Control) -> void:
	if ui.has_method("_hide_overlay"):
		ui._hide_overlay(overlay)                 # a mesma saída do botão ✕/Fechar (com a animação de sempre)
	else:
		overlay.visible = false

# ═══════════════════════ Voz: baixar o modelo de fala em português ═══════════════════════
# Sem o modelo o Zenith FALA no celular mas NÃO ENTENDE o que a pessoa diz. O download (~50 MB) é feito pelo plugin Android
# (quem escreve na pasta do app); aqui só há o botão, a barra e a frase de estado. No PC o botão avisa que é coisa do celular.
var _modelo_estado: Label = null
var _modelo_barra: ProgressBar = null
var _modelo_botao: Button = null
var _ponte: Node = null

func _montar_linha_modelo_de_voz() -> void:
	var pagina: Node = null
	for i in _abas.get_tab_count():
		if _abas.get_tab_title(i) == "Voz":
			pagina = _abas.get_child(i)
	if pagina == null:
		return
	var conteudo = pagina.find_child("content", true, false)
	if not (conteudo is VBoxContainer):
		return
	var titulo := Label.new()
	titulo.text = "Ditado por Voz ao Vivo (estilo Pesquisa Google)"
	titulo.add_theme_color_override("font_color", Color(0.28, 0.90, 0.65))
	titulo.add_theme_font_size_override("font_size", 13)
	_modelo_estado = Label.new()
	_modelo_estado.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_modelo_estado.add_theme_font_size_override("font_size", 12)
	_modelo_estado.text = "✓ Ativo automaticamente! Toque no ícone 🎙 ao lado do chat e fale normalmente: as palavras vão aparecendo escritas na caixa de texto enquanto você fala e são enviadas quando você faz uma breve pausa (usa sua chave gratuita do Gemini ou Groq)."
	conteudo.add_child(titulo)
	conteudo.add_child(_modelo_estado)

# ═══════════════════════ MODO MEIO (ESTILO YOUTUBE) ═══════════════════════
func _montar_palco_meio() -> void:
	if ui == null or (_palco_meio != null and is_instance_valid(_palco_meio)):
		return
	var chat_sc = ui.get("chat_scroll")
	if not (chat_sc is Control) or chat_sc.get_parent() == null:
		return
	var area_chat: Control = chat_sc.get_parent()
	var main_col: Node = area_chat.get_parent()
	if main_col == null:
		return

	var palco := PanelContainer.new()
	palco.name = "PalcoMeioYouTube"
	palco.custom_minimum_size = Vector2(0, 210)
	palco.visible = (modo_layout == "meio")
	var sb := StyleBoxFlat.new()
	sb.bg_color = ui.BG_BASE
	sb.border_color = ui.BORDER
	sb.border_width_bottom = 1
	palco.add_theme_stylebox_override("panel", sb)

	var camada := Control.new()
	camada.set_anchors_preset(Control.PRESET_FULL_RECT)
	palco.add_child(camada)

	var tex_meio := TextureRect.new()
	tex_meio.set_anchors_preset(Control.PRESET_FULL_RECT)
	tex_meio.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex_meio.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex_meio.mouse_filter = Control.MOUSE_FILTER_STOP
	tex_meio.gui_input.connect(_ao_gui_input_giro)
	var corpo = ui.get_parent()
	if corpo != null and corpo.has_method("obter_textura_avatar"):
		tex_meio.texture = corpo.obter_textura_avatar()
	camada.add_child(tex_meio)
	_textura_meio = tex_meio

	# Barra discreta no canto superior direito do palco estilo YouTube
	var barra_canto := HBoxContainer.new()
	barra_canto.add_theme_constant_override("separation", 6)
	barra_canto.anchor_left = 1.0
	barra_canto.anchor_right = 1.0
	barra_canto.offset_left = -182.0
	barra_canto.offset_right = -8.0
	barra_canto.offset_top = 8.0
	barra_canto.offset_bottom = 44.0
	barra_canto.alignment = BoxContainer.ALIGNMENT_END
	camada.add_child(barra_canto)

	var btn_aj := Button.new()
	btn_aj.text = "✥ Eixos"
	btn_aj.focus_mode = Control.FOCUS_NONE
	btn_aj.custom_minimum_size = Vector2(78, 36)
	btn_aj.add_theme_font_size_override("font_size", 12)
	_estilizar_botao_topo(btn_aj)
	btn_aj.pressed.connect(func():
		_tocar_ux("click")
		alternar_painel_eixos(false))
	barra_canto.add_child(btn_aj)

	var btn_pip := Button.new()
	btn_pip.text = "⤢ Janela"
	btn_pip.focus_mode = Control.FOCUS_NONE
	btn_pip.custom_minimum_size = Vector2(84, 36)
	btn_pip.add_theme_font_size_override("font_size", 12)
	_estilizar_botao_topo(btn_pip)
	btn_pip.pressed.connect(func():
		_tocar_ux("click")
		modo_layout = "flutuante"
		_atualizar_botoes_modo()
		_posicionar_janela()
		_enquadrar_avatar())
	barra_canto.add_child(btn_pip)

	main_col.add_child(palco)
	main_col.move_child(palco, area_chat.get_index())
	_palco_meio = palco

# ═══════════════════════ BARRA INFERIOR FIXA (5 DESTINOS) ═══════════════════════
func _montar_barra_inferior() -> void:
	if ui == null or (_barra_inferior != null and is_instance_valid(_barra_inferior)):
		return
	var chat_sc = ui.get("chat_scroll")
	if not (chat_sc is Control) or chat_sc.get_parent() == null:
		return
	var main_col: Node = chat_sc.get_parent().get_parent()
	if main_col == null:
		return

	var bar := PanelContainer.new()
	bar.name = "BarraNavegacaoInferior"
	var sb := StyleBoxFlat.new()
	sb.bg_color = ui.BG_SURFACE
	sb.border_color = ui.BORDER
	sb.border_width_top = 1
	bar.add_theme_stylebox_override("panel", sb)

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 6)
	m.add_theme_constant_override("margin_right", 6)
	m.add_theme_constant_override("margin_top", 4)
	m.add_theme_constant_override("margin_bottom", maxi(6, _margem_baixo() - 4))
	bar.add_child(m)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	m.add_child(row)

	var destinos := [
		["chat", "💬\nChat"],
		["biblioteca", "📚\nBiblio"],
		["codigo", "💻\nCódigo"],
		["memorias", "🧠\nMemória"],
		["ajustes", "⚙\nAjustes"]
	]
	_botoes_nav.clear()
	for d in destinos:
		var chave: String = str(d[0])
		var rotulo: String = str(d[1])
		var b := Button.new()
		b.text = rotulo
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(48, 50)
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.add_theme_font_size_override("font_size", 11)
		b.pressed.connect(func():
			_tocar_ux("click")
			_selecionar_aba_nav(chave))
		row.add_child(b)
		_botoes_nav[chave] = b

	main_col.add_child(bar)
	_barra_inferior = bar
	_atualizar_estilo_barra_inferior()

	# Quando qualquer overlay fecha pelo X/Voltar, restaura o destaque "Chat"
	for ov_nome in ["settings_overlay", "memories_overlay", "projetos_overlay", "programacao_overlay"]:
		var ov = ui.get(ov_nome)
		if ov is Control:
			ov.visibility_changed.connect(func():
				if not ov.visible and not _algum_overlay_principal_aberto():
					_marcar_aba_nav("chat"))

func _algum_overlay_principal_aberto() -> bool:
	for ov_nome in ["settings_overlay", "memories_overlay", "projetos_overlay", "programacao_overlay"]:
		var ov = ui.get(ov_nome)
		if ov is Control and ov.visible:
			return true
	return false

func _fechar_overlays_nav() -> void:
	for ov_nome in ["settings_overlay", "memories_overlay", "projetos_overlay", "programacao_overlay"]:
		var ov = ui.get(ov_nome)
		if ov is Control and ov.visible:
			ov.visible = false
	if gaveta != null and gaveta.visible:
		fechar_gaveta()

func _marcar_aba_nav(chave: String) -> void:
	_aba_nav_ativa = chave
	_atualizar_estilo_barra_inferior()

func _atualizar_estilo_barra_inferior() -> void:
	if _barra_inferior == null or not is_instance_valid(_barra_inferior) or ui == null:
		return
	var sb_bar := StyleBoxFlat.new()
	sb_bar.bg_color = ui.BG_SURFACE
	sb_bar.border_color = ui.BORDER
	sb_bar.border_width_top = 1
	_barra_inferior.add_theme_stylebox_override("panel", sb_bar)
	for chave in _botoes_nav.keys():
		var b: Button = _botoes_nav[chave]
		if not is_instance_valid(b):
			continue
		var ativa: bool = (chave == _aba_nav_ativa)
		var sb_b := StyleBoxFlat.new()
		sb_b.bg_color = ui.BG_SURFACE_2 if ativa else Color(0, 0, 0, 0)
		sb_b.border_color = ui.CYAN if ativa else Color(0, 0, 0, 0)
		sb_b.border_width_top = 2 if ativa else 0
		sb_b.set_corner_radius_all(10)
		sb_b.content_margin_top = 4
		sb_b.content_margin_bottom = 4
		b.add_theme_stylebox_override("normal", sb_b)
		b.add_theme_stylebox_override("hover", sb_b)
		b.add_theme_stylebox_override("pressed", sb_b)
		b.add_theme_color_override("font_color", ui.CYAN if ativa else ui.TEXT_MUTED)
		b.add_theme_color_override("font_hover_color", ui.CYAN if ativa else ui.TEXT_PRIMARY)

func _selecionar_aba_nav(chave: String) -> void:
	_fechar_overlays_nav()
	_marcar_aba_nav(chave)
	match chave:
		"chat":
			pass
		"biblioteca":
			if ui.get("brain") != null:
				ui.brain.request_projetos()
			ui._show_overlay(ui.projetos_overlay, ui.projetos_card)
		"codigo":
			ui._show_overlay(ui.programacao_overlay, ui.programacao_card)
		"memorias":
			if ui.get("brain") != null:
				ui.brain.request_memories()
			ui._show_overlay(ui.memories_overlay, ui.memories_card)
		"ajustes":
			if ui.has_method("_sync_adjust_fields"):
				ui._sync_adjust_fields()
			if ui.has_method("_refresh_project_avatar_list"):
				ui._refresh_project_avatar_list()
			ui._show_overlay(ui.settings_overlay, ui.settings_card)

# ═══════════════════════ CONTROLE FÁCIL DE EIXOS & ROTAÇÃO DO VRM ═══════════════════════
func _montar_painel_eixos_vrm() -> void:
	var raiz: Control = ui.get("_raiz_ui")
	if raiz == null or (_painel_eixos != null and is_instance_valid(_painel_eixos)):
		return

	var painel := PanelContainer.new()
	painel.name = "PainelEixosVRM"
	painel.visible = false
	painel.z_index = 70
	var sb := StyleBoxFlat.new()
	sb.bg_color = ui.BG_SURFACE
	sb.border_color = ui.CYAN
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(14)
	sb.shadow_color = Color(0, 0, 0, 0.50)
	sb.shadow_size = 12
	painel.add_theme_stylebox_override("panel", sb)

	var m := MarginContainer.new()
	for lado in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + lado, 10)
	painel.add_child(m)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	m.add_child(col)

	# 1. Abas de modo: [ ✥ Mover Eixos ] | [ ↻ Rotacionar ] | [ ✕ ]
	var topo := HBoxContainer.new()
	topo.add_theme_constant_override("separation", 6)
	col.add_child(topo)

	_btn_aba_mover = Button.new()
	_btn_aba_mover.text = "✥ Mover Eixos"
	_btn_aba_mover.focus_mode = Control.FOCUS_NONE
	_btn_aba_mover.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_aba_mover.custom_minimum_size.y = 34
	_btn_aba_mover.add_theme_font_size_override("font_size", 12)
	_btn_aba_mover.pressed.connect(func():
		_tocar_ux("click")
		_selecionar_aba_eixos("mover"))
	topo.add_child(_btn_aba_mover)

	_btn_aba_rot = Button.new()
	_btn_aba_rot.text = "↻ Rotacionar"
	_btn_aba_rot.focus_mode = Control.FOCUS_NONE
	_btn_aba_rot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_aba_rot.custom_minimum_size.y = 34
	_btn_aba_rot.add_theme_font_size_override("font_size", 12)
	_btn_aba_rot.pressed.connect(func():
		_tocar_ux("click")
		_selecionar_aba_eixos("rotacionar"))
	topo.add_child(_btn_aba_rot)

	var btn_fechar := Button.new()
	btn_fechar.text = "✕"
	btn_fechar.focus_mode = Control.FOCUS_NONE
	btn_fechar.custom_minimum_size = Vector2(34, 34)
	_estilizar_botao_topo(btn_fechar)
	btn_fechar.pressed.connect(func():
		_tocar_ux("click")
		_fechar_painel_eixos())
	topo.add_child(btn_fechar)

	# 2. Botões do modo MOVER EIXOS (X, Y, Zoom, Centralizar)
	_linha_mover_box = HFlowContainer.new()
	_linha_mover_box.add_theme_constant_override("h_separation", 6)
	_linha_mover_box.add_theme_constant_override("v_separation", 6)
	_linha_mover_box.alignment = FlowContainer.ALIGNMENT_CENTER
	col.add_child(_linha_mover_box)

	var botoes_mover := [
		["◀ Esq", func(): _ajustar_eixo_vrm(Vector3(-0.05, 0.0, 0.0), 0.0)],
		["Dir ▶", func(): _ajustar_eixo_vrm(Vector3(0.05, 0.0, 0.0), 0.0)],
		["▲ Subir", func(): _ajustar_eixo_vrm(Vector3(0.0, 0.05, 0.0), 0.0)],
		["▼ Descer", func(): _ajustar_eixo_vrm(Vector3(0.0, -0.05, 0.0), 0.0)],
		["＋ Zoom", func(): _ajustar_eixo_vrm(Vector3.ZERO, 0.08)],
		["－ Longe", func(): _ajustar_eixo_vrm(Vector3.ZERO, -0.08)],
		["⌖ Centro", func(): _resetar_eixos_vrm()]
	]
	for item in botoes_mover:
		var b := Button.new()
		b.text = str(item[0])
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(82, 42)
		b.add_theme_font_size_override("font_size", 12)
		_estilizar_botao_topo(b)
		var cb: Callable = item[1]
		b.pressed.connect(func():
			_tocar_ux("click")
			cb.call())
		_linha_mover_box.add_child(b)

	# 3. Botões do modo ROTACIONAR (Girar Esq/Dir, Altura Câmera, Frente)
	_linha_rot_box = HFlowContainer.new()
	_linha_rot_box.add_theme_constant_override("h_separation", 6)
	_linha_rot_box.add_theme_constant_override("v_separation", 6)
	_linha_rot_box.alignment = FlowContainer.ALIGNMENT_CENTER
	_linha_rot_box.visible = false
	col.add_child(_linha_rot_box)

	var botoes_rot := [
		["↶ Girar Esq", func(): _girar_avatar(-0.35)],
		["↷ Girar Dir", func(): _girar_avatar(0.35)],
		["▲ Câmera", func():
			_cam_pitch_extra = clampf(_cam_pitch_extra + 0.06, -0.45, 0.45)
			_enquadrar_avatar()],
		["▼ Câmera", func():
			_cam_pitch_extra = clampf(_cam_pitch_extra - 0.06, -0.45, 0.45)
			_enquadrar_avatar()],
		["👤 Frente", func():
			_cam_pitch_extra = 0.0
			_resetar_giro_avatar()
			_enquadrar_avatar()]
	]
	for item in botoes_rot:
		var b := Button.new()
		b.text = str(item[0])
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(92, 42)
		b.add_theme_font_size_override("font_size", 12)
		_estilizar_botao_topo(b)
		var cb: Callable = item[1]
		b.pressed.connect(func():
			_tocar_ux("click")
			cb.call())
		_linha_rot_box.add_child(b)

	raiz.add_child(painel)
	_painel_eixos = painel
	_selecionar_aba_eixos("mover")

func _selecionar_aba_eixos(modo: String) -> void:
	_aba_eixos = modo
	if _linha_mover_box != null:
		_linha_mover_box.visible = (modo == "mover")
	if _linha_rot_box != null:
		_linha_rot_box.visible = (modo == "rotacionar")
	for par in [[_btn_aba_mover, modo == "mover"], [_btn_aba_rot, modo == "rotacionar"]]:
		var b: Button = par[0]
		var ativo_b: bool = par[1]
		if b == null:
			continue
		var sb := StyleBoxFlat.new()
		sb.bg_color = ui.CYAN if ativo_b else ui.BG_SURFACE_2
		sb.border_color = ui.CYAN if ativo_b else ui.BORDER
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(8)
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sb)
		b.add_theme_stylebox_override("pressed", sb)
		b.add_theme_color_override("font_color", Color("04141a") if ativo_b else ui.TEXT_SECOND)

func _posicionar_painel_eixos() -> void:
	if _painel_eixos == null or not is_instance_valid(_painel_eixos):
		return
	var larg := clampf(float(tela.x) - 20.0, 260.0, 396.0)
	_painel_eixos.custom_minimum_size.x = larg
	_painel_eixos.size.x = larg
	var alt := 136.0
	var y_pos := maxf(64.0, float(tela.y) - alt - float(_margem_baixo()) - 72.0)
	_painel_eixos.position = Vector2((float(tela.x) - larg) * 0.5, y_pos)

func alternar_painel_eixos(elevar_sobre_tela: bool = false) -> void:
	if _painel_eixos == null or not is_instance_valid(_painel_eixos):
		return
	if _painel_eixos.visible and (not elevar_sobre_tela or _avatar_sobre_overlay):
		_fechar_painel_eixos()
		return
	if elevar_sobre_overlay_necessario() or elevar_sobre_tela:
		_avatar_sobre_overlay = true
		if _card_movel != null and is_instance_valid(_card_movel):
			_card_movel.z_index = 60
			_card_movel.visible = true
		var corpo = ui.get_parent()
		if corpo != null and corpo.has_method("definir_render_fundo_celular"):
			corpo.definir_render_fundo_celular(modo_layout == "corpo_todo", true)
	elif modo_layout == "chat":
		modo_layout = "flutuante"
		_atualizar_botoes_modo()
		_posicionar_janela()
		_enquadrar_avatar()
	_posicionar_painel_eixos()
	_painel_eixos.visible = true

func elevar_sobre_overlay_necessario() -> bool:
	for nome in ["projetos_overlay", "programacao_overlay"]:
		var ov = ui.get(nome)
		if ov is Control and ov.visible:
			return true
	return false

func _fechar_painel_eixos() -> void:
	if _painel_eixos != null and is_instance_valid(_painel_eixos):
		_painel_eixos.visible = false
	if _avatar_sobre_overlay:
		_avatar_sobre_overlay = false
		if _card_movel != null and is_instance_valid(_card_movel):
			_card_movel.z_index = 0
		_posicionar_janela()

func _ajustar_eixo_vrm(delta_offset: Vector3, delta_escala: float) -> void:
	if ui == null:
		return
	var corpo = ui.get_parent()
	if corpo == null or not corpo.has_method("set_manual_vrm_adjust"):
		return
	var off_atual: Vector3 = corpo.get("_vrm_manual_offset") if corpo.get("_vrm_manual_offset") is Vector3 else Vector3.ZERO
	var esc_atual: float = float(corpo.get("_vrm_manual_scale_mult")) if corpo.get("_vrm_manual_scale_mult") != null else 1.0
	var novo_off := Vector3(
		clampf(off_atual.x + delta_offset.x, -1.8, 1.8),
		clampf(off_atual.y + delta_offset.y, -1.8, 1.8),
		clampf(off_atual.z + delta_offset.z, -1.8, 1.8)
	)
	var nova_esc := clampf(esc_atual + delta_escala, 0.45, 2.60)
	corpo.set_manual_vrm_adjust(novo_off, nova_esc, true)
	if ui.has_method("_sync_adjust_fields"):
		ui._sync_adjust_fields()

func _resetar_eixos_vrm() -> void:
	if ui == null:
		return
	var corpo = ui.get_parent()
	if corpo != null and corpo.has_method("reset_manual_vrm_adjust"):
		corpo.reset_manual_vrm_adjust()
	_cam_pitch_extra = 0.0
	_resetar_giro_avatar()
	_enquadrar_avatar()
	if ui.has_method("_sync_adjust_fields"):
		ui._sync_adjust_fields()

# Injeta o botão [👤 Avatar & Eixos] nos cabeçalhos da Biblioteca e da Programação!
func _injetar_botoes_vrm_telas() -> void:
	for info in [["projetos_overlay", "projetos_card"], ["programacao_overlay", "programacao_card"]]:
		var ov = ui.get(info[0])
		var cd = ui.get(info[1])
		if not (ov is Control) or not (cd is Control):
			continue
		ov.visibility_changed.connect(func():
			if not ov.visible and _avatar_sobre_overlay:
				_fechar_painel_eixos())
		var hdr: HBoxContainer = _achar_primeiro_hbox(cd)
		if hdr != null:
			var btn_vrm := Button.new()
			btn_vrm.text = "👤 VRM / Eixos"
			btn_vrm.tooltip_text = "Mostrar Zenith e mover eixos / rotacionar aqui dentro"
			btn_vrm.focus_mode = Control.FOCUS_NONE
			btn_vrm.custom_minimum_size = Vector2(104, 32)
			btn_vrm.add_theme_font_size_override("font_size", 12)
			_estilizar_botao_topo(btn_vrm)
			btn_vrm.pressed.connect(func():
				_tocar_ux("click")
				alternar_painel_eixos(true))
			hdr.add_child(btn_vrm)
			if hdr.get_child_count() >= 2:
				hdr.move_child(btn_vrm, hdr.get_child_count() - 2)

func _achar_primeiro_hbox(raiz: Node) -> HBoxContainer:
	for c in raiz.get_children():
		if c is HBoxContainer:
			return c
		var achado := _achar_primeiro_hbox(c)
		if achado != null:
			return achado
	return null

# ═══════════════════════ JANELA FLUTUANTE MÓVEL & GIRO 3D ═══════════════════════
func _dimensoes_janelinha() -> Vector2:
	match _tam_janelinha_idx:
		0: return Vector2(mini(136, int(tela.x * 0.34)), mini(188, int(tela.y * 0.25)))
		2: return Vector2(mini(212, int(tela.x * 0.52)), mini(288, int(tela.y * 0.38)))
		_: return Vector2(mini(170, int(tela.x * 0.42)), mini(235, int(tela.y * 0.31)))

func _aplicar_tamanho_janelinha(animar: bool = true) -> void:
	if _card_movel == null or not is_instance_valid(_card_movel):
		return
	var d := _dimensoes_janelinha()
	var y_min := 56.0 + float(_margem_topo())
	var y_max := maxf(y_min, float(tela.y) - d.y - float(_margem_baixo()) - 68.0)
	var ny := clampf(_card_movel.position.y, y_min, y_max)
	var nx := 10.0 if (_card_movel.position.x + d.x * 0.5 < float(tela.x) * 0.5) else maxf(6.0, float(tela.x) - d.x - 10.0)
	_card_movel.custom_minimum_size = d
	if animar and _card_movel.is_inside_tree():
		var tw := _card_movel.create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(_card_movel, "size", d, 0.18)
		tw.tween_property(_card_movel, "position", Vector2(nx, ny), 0.18)
	else:
		_card_movel.size = d
		_card_movel.position = Vector2(nx, ny)
	_pos_card_flutuante = Vector2(nx, ny)

func _montar_card_flutuante() -> void:
	var raiz: Control = ui.get("_raiz_ui")
	if raiz == null:
		return
	if _card_movel != null and is_instance_valid(_card_movel):
		return
	
	var card := PanelContainer.new()
	card.name = "CardVRMFlutuante"
	var dim := _dimensoes_janelinha()
	card.custom_minimum_size = dim
	card.size = dim
	var y_ini := 76.0 + float(_margem_topo())
	if _pos_card_flutuante == Vector2(-1, -1):
		_pos_card_flutuante = Vector2(maxf(10.0, float(tela.x) - dim.x - 10.0), y_ini)
	card.position = _pos_card_flutuante
	card.clip_contents = true
	
	# Estilo translúcido acompanhando as cores vivas do Estúdio
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(ui.BG_SURFACE.r, ui.BG_SURFACE.g, ui.BG_SURFACE.b, 0.94)
	sb.border_color = ui.CYAN
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(14)
	sb.shadow_color = Color(0, 0, 0, 0.48)
	sb.shadow_size = 10
	card.add_theme_stylebox_override("panel", sb)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	card.add_child(vb)

	# Barra de arraste do card (header ergonômico para o dedo)
	var topo_card := HBoxContainer.new()
	topo_card.custom_minimum_size.y = 38
	topo_card.add_theme_constant_override("separation", 4)
	topo_card.mouse_filter = Control.MOUSE_FILTER_PASS
	topo_card.gui_input.connect(_ao_gui_input_card)
	vb.add_child(topo_card)

	var alca := Label.new()
	alca.text = " ⋮⋮"
	alca.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	alca.add_theme_font_size_override("font_size", 12)
	alca.add_theme_color_override("font_color", ui.TEXT_SECOND)
	alca.mouse_filter = Control.MOUSE_FILTER_PASS
	topo_card.add_child(alca)

	# Botão abrir painel Mover Eixos / Rotacionar
	var btn_eixos := Button.new()
	btn_eixos.text = "✥"
	btn_eixos.tooltip_text = "Mover Eixos ou Rotacionar"
	btn_eixos.focus_mode = Control.FOCUS_NONE
	btn_eixos.custom_minimum_size = Vector2(34, 34)
	btn_eixos.add_theme_font_size_override("font_size", 13)
	_estilizar_botao_topo(btn_eixos)
	btn_eixos.pressed.connect(func():
		_tocar_ux("click")
		alternar_painel_eixos(_avatar_sobre_overlay))
	topo_card.add_child(btn_eixos)

	# Botão alternar tamanho (P / M / G)
	var btn_tam := Button.new()
	btn_tam.text = "⤢"
	btn_tam.tooltip_text = "Mudar tamanho da Janelinha"
	btn_tam.focus_mode = Control.FOCUS_NONE
	btn_tam.custom_minimum_size = Vector2(34, 34)
	btn_tam.add_theme_font_size_override("font_size", 13)
	_estilizar_botao_topo(btn_tam)
	btn_tam.pressed.connect(func():
		_tocar_ux("click")
		_tam_janelinha_idx = (_tam_janelinha_idx + 1) % 3
		_aplicar_tamanho_janelinha(true))
	topo_card.add_child(btn_tam)

	# Botão resetar rotação para frente
	var btn_reset := Button.new()
	btn_reset.text = "↺"
	btn_reset.tooltip_text = "Centralizar avatar de frente"
	btn_reset.focus_mode = Control.FOCUS_NONE
	btn_reset.custom_minimum_size = Vector2(34, 34)
	btn_reset.add_theme_font_size_override("font_size", 13)
	_estilizar_botao_topo(btn_reset)
	btn_reset.pressed.connect(func():
		_tocar_ux("click")
		_resetar_giro_avatar())
	topo_card.add_child(btn_reset)

	# Botão minimizar
	var btn_min := Button.new()
	btn_min.text = "—"
	btn_min.tooltip_text = "Minimizar avatar"
	btn_min.focus_mode = Control.FOCUS_NONE
	btn_min.custom_minimum_size = Vector2(34, 34)
	btn_min.add_theme_font_size_override("font_size", 13)
	_estilizar_botao_topo(btn_min)
	btn_min.pressed.connect(func():
		_tocar_ux("click")
		card.visible = false
		if _bolha_avatar != null:
			_bolha_avatar.visible = true)
	topo_card.add_child(btn_min)
	
	# Textura do avatar com fundo transparente
	var tex_rect := TextureRect.new()
	tex_rect.name = "TexturaAvatar"
	tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex_rect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tex_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tex_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	tex_rect.tooltip_text = "Arraste na horizontal para virar o avatar em 3D. Toque duplo centraliza."
	tex_rect.gui_input.connect(_ao_gui_input_giro)
	
	var corpo = ui.get_parent()
	if corpo != null and corpo.has_method("obter_textura_avatar"):
		tex_rect.texture = corpo.obter_textura_avatar()
	vb.add_child(tex_rect)
	_textura_avatar = tex_rect
	
	raiz.add_child(card)
	# Posiciona ACIMA do chat/topbar/atividade e ABAIXO da gaveta, Configurações, Boas-vindas e Splash!
	var idx_pip: int = raiz.get_child_count() - 1
	if _escurecer != null and is_instance_valid(_escurecer) and _escurecer.get_parent() == raiz:
		idx_pip = _escurecer.get_index()
	elif ui.get("settings_overlay") != null and ui.settings_overlay.get_parent() == raiz:
		idx_pip = ui.settings_overlay.get_index()
	raiz.move_child(card, idx_pip)
	_card_movel = card
	
	# Bolha flutuante para reabrir quando minimizado
	var bolha := Button.new()
	bolha.text = "👤"
	bolha.tooltip_text = "Abrir avatar flutuante"
	bolha.focus_mode = Control.FOCUS_NONE
	bolha.custom_minimum_size = Vector2(48, 48)
	bolha.size = Vector2(48, 48)
	bolha.position = Vector2(maxf(10.0, float(tela.x) - 58.0), y_ini)
	bolha.visible = false
	_estilizar_botao_topo(bolha)
	bolha.pressed.connect(func():
		_tocar_ux("click")
		bolha.visible = false
		if modo_layout == "chat":
			modo_layout = "flutuante"
			_atualizar_botoes_modo()
			_posicionar_janela()
		else:
			card.visible = true)
	raiz.add_child(bolha)
	raiz.move_child(bolha, idx_pip + 1)
	_bolha_avatar = bolha

func _encaixar_janelinha_na_borda() -> void:
	if _card_movel == null or not is_instance_valid(_card_movel):
		return
	var cx := _card_movel.position.x + _card_movel.size.x * 0.5
	var alvo_x := 10.0 if cx < float(tela.x) * 0.5 else maxf(10.0, float(tela.x) - _card_movel.size.x - 10.0)
	var y_min := 56.0 + float(_margem_topo())
	var y_max := maxf(y_min, float(tela.y) - _card_movel.size.y - float(_margem_baixo()) - 68.0)
	var alvo_y := clampf(_card_movel.position.y, y_min, y_max)
	_pos_card_flutuante = Vector2(alvo_x, alvo_y)
	if _card_movel.is_inside_tree():
		var tw := _card_movel.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(_card_movel, "position", _pos_card_flutuante, 0.16)
	else:
		_card_movel.position = _pos_card_flutuante

func _ao_gui_input_card(ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		if ev.button_index == MOUSE_BUTTON_LEFT:
			_arraste_card = ev.pressed
			_pos_toque_card = ev.global_position
			if not ev.pressed:
				_encaixar_janelinha_na_borda()
	elif ev is InputEventScreenTouch:
		_arraste_card = ev.pressed
		_pos_toque_card = ev.position
		if not ev.pressed:
			_encaixar_janelinha_na_borda()
	elif (ev is InputEventMouseMotion or ev is InputEventScreenDrag) and _arraste_card:
		if _card_movel != null:
			var y_min := 52.0 + float(_margem_topo())
			var y_max := maxf(y_min, float(tela.y) - _card_movel.size.y - float(_margem_baixo()) - 58.0)
			var nova_pos = _card_movel.position + ev.relative
			nova_pos.x = clampf(nova_pos.x, 4.0, maxf(4.0, float(tela.x - _card_movel.size.x - 4)))
			nova_pos.y = clampf(nova_pos.y, y_min, y_max)
			_card_movel.position = nova_pos
			_pos_card_flutuante = nova_pos

func _ao_gui_input_giro(ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		if ev.button_index == MOUSE_BUTTON_LEFT:
			_arraste_giro = ev.pressed
			_pos_toque_giro = ev.position
			if ev.double_click:
				_resetar_giro_avatar()
	elif ev is InputEventScreenTouch:
		_arraste_giro = ev.pressed
		_pos_toque_giro = ev.position
		if ev.double_tap:
			_resetar_giro_avatar()
	elif (ev is InputEventMouseMotion or ev is InputEventScreenDrag) and _arraste_giro:
		var dx = ev.relative.x
		_girar_avatar(dx * 0.015)

func _configurar_toque_3d() -> void:
	var corpo = ui.get_parent()
	if corpo == null:
		return
	var area = corpo.get_node_or_null("AreaToque3D")
	if area == null:
		area = Control.new()
		area.name = "AreaToque3D"
		area.set_anchors_preset(Control.PRESET_FULL_RECT)
		area.mouse_filter = Control.MOUSE_FILTER_PASS
		area.gui_input.connect(_ao_gui_input_giro)
		corpo.add_child(area)

func _girar_avatar(delta: float) -> void:
	if ui == null or not is_instance_valid(ui):
		return
	var corpo = ui.get_parent()
	if corpo == null:
		return
	var avatar = corpo.get_node_or_null("Akira")
	if avatar != null:
		avatar.rotation.y += delta

func _resetar_giro_avatar() -> void:
	if ui == null or not is_instance_valid(ui):
		return
	var corpo = ui.get_parent()
	if corpo == null:
		return
	var avatar = corpo.get_node_or_null("Akira")
	if avatar != null:
		avatar.rotation.y = 0.0
