extends RefCounted
# ============================================================
#  ZENITH — Área de Programação & Mentoria de Código (v1.29)
#
#  Permite criar, editar, salvar na Biblioteca e executar código
#  diretamente no celular ou no computador (GDScript nativo +
#  Python, Java, C++/ESP32, JS/HTML com mentoria e criação pela Zenith).
# ============================================================

var ui: Node
var brain: Node

var editor: TextEdit
var console: TextEdit
var campo_pedido: LineEdit
var opt_linguagem: OptionButton
var opt_exemplos: OptionButton
var lbl_status: Label
var btn_rodar: Button
var btn_salvar: Button
var btn_ensinar: Button
var btn_limpar: Button

const EXEMPLOS := {
	"0": {
		"nome": "1. Olá Mundo & Cálculo (GDScript)",
		"ling": 0,
		"codigo": """# Olá Mundo e Variáveis no Zenith
var criador = "Anderson"
var assistente = "Zenith 1.29"
print("Olá, " + criador + "! Aqui é a " + assistente)

var gravidade = 9.8
var altura = 50.0
var velocidade = sqrt(2.0 * gravidade * altura)
print("Velocidade de queda (50m): " + str(snapped(velocidade, 0.01)) + " m/s")
"""
	},
	"1": {
		"nome": "2. Laço de Repetição & Tabuada (GDScript)",
		"ling": 0,
		"codigo": """# Tabuada automática no aparelho
var numero = 7
print("=== Tabuada do " + str(numero) + " ===")
for i in range(1, 11):
	var res = numero * i
	print(str(numero) + " x " + str(i) + " = " + str(res))
"""
	},
	"2": {
		"nome": "3. Simulador Físico & Média (GDScript)",
		"ling": 0,
		"codigo": """# Análise rápida de leituras de sensores
var leituras = [23.4, 24.1, 25.0, 22.8, 24.7]
var soma = 0.0
for v in leituras:
	soma += v
var media = soma / float(leituras.size())
print("Leituras: " + str(leituras))
print("Temperatura média: " + str(snapped(media, 0.01)) + " °C")
"""
	},
	"3": {
		"nome": "4. Robótica: Sensor ESP32 / Arduino (C++)",
		"ling": 3,
		"codigo": """// Leitura de sensor analógico e controle no ESP32
const int PINO_SENSOR = 34;
const int PINO_LED = 2;

void setup() {
  Serial.begin(115200);
  pinMode(PINO_LED, OUTPUT);
  Serial.println("Zenith ESP32 pronta!");
}

void loop() {
  int valor = analogRead(PINO_SENSOR);
  Serial.print("Sensor: ");
  Serial.println(valor);
  digitalWrite(PINO_LED, valor > 2000 ? HIGH : LOW);
  delay(400);
}
"""
	},
	"4": {
		"nome": "5. Classe Orientada a Objetos (Java)",
		"ling": 2,
		"codigo": """// Estrutura de Classe em Java
public class AssistenteZenith {
    private String nome;
    private String versao;

    public AssistenteZenith(String nome, String versao) {
        this.nome = nome;
        this.versao = versao;
    }

    public void saudar(String criador) {
        System.out.println("Olá, " + criador + "! Sou a " + this.nome + " v" + this.versao);
    }

    public static void main(String[] args) {
        AssistenteZenith zenith = new AssistenteZenith("Zenith", "1.29");
        zenith.saudar("Anderson");
    }
}
"""
	},
	"5": {
		"nome": "6. Análise de Dados & Fórmulas (Python)",
		"ling": 1,
		"codigo": """# Script Python para Análise de Dados
dados = [12, 45, 67, 89, 34, 23, 90, 11]

maior = max(dados)
menor = min(dados)
media = sum(dados) / len(dados)

print(f"Total de itens: {len(dados)}")
print(f"Maior: {maior} | Menor: {menor}")
print(f"Média: {media:.2f}")
"""
	}
}

func montar(ui_node: Node, brain_node: Node, v: VBoxContainer) -> void:
	ui = ui_node
	brain = brain_node

	# Linha rápida: pedir para a Zenith criar um programa na hora
	var pedir_box := HBoxContainer.new()
	pedir_box.add_theme_constant_override("separation", 8)
	v.add_child(pedir_box)

	campo_pedido = LineEdit.new()
	campo_pedido.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	campo_pedido.custom_minimum_size.y = 36
	campo_pedido.placeholder_text = "Peça um código à Zenith (ex.: calculadora em Python, piscar LED ESP32...)"
	campo_pedido.add_theme_stylebox_override("normal", ui._panel_style(ui.BG_SURFACE_2, 8, ui.BORDER, 1))
	campo_pedido.add_theme_color_override("font_color", ui.TEXT_PRIMARY)
	campo_pedido.text_submitted.connect(func(_t): _pedir_criacao_codigo())
	pedir_box.add_child(campo_pedido)

	var btn_criar: Button = ui._make_button("✨ Gerar código", ui.CYAN, ui.CYAN_DIM, Color("04141a"))
	btn_criar.custom_minimum_size = Vector2(124, 36)
	btn_criar.pressed.connect(_pedir_criacao_codigo)
	pedir_box.add_child(btn_criar)

	# Barra superior de ferramentas
	var topo := HBoxContainer.new()
	topo.add_theme_constant_override("separation", 8)
	v.add_child(topo)

	opt_linguagem = OptionButton.new()
	opt_linguagem.add_item("GDScript (Roda no aparelho)")
	opt_linguagem.add_item("Python")
	opt_linguagem.add_item("Java")
	opt_linguagem.add_item("C++ / Arduino (ESP32)")
	opt_linguagem.add_item("JavaScript / HTML")
	topo.add_child(opt_linguagem)

	opt_exemplos = OptionButton.new()
	opt_exemplos.add_item("Exemplos prontos...")
	for k in ["0", "1", "2", "3", "4", "5"]:
		opt_exemplos.add_item(EXEMPLOS[k]["nome"])
	opt_exemplos.item_selected.connect(_ao_selecionar_exemplo)
	topo.add_child(opt_exemplos)

	var espaco := Control.new()
	espaco.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	topo.add_child(espaco)

	btn_salvar = ui._make_button("💾 Salvar", ui.BG_SURFACE_2, ui.BG_SURFACE_3)
	btn_salvar.tooltip_text = "Salvar código na Biblioteca do aparelho"
	btn_salvar.pressed.connect(_salvar_na_biblioteca)
	topo.add_child(btn_salvar)

	btn_limpar = ui._make_button("Limpar", ui.BG_SURFACE_2, ui.BG_SURFACE_3)
	btn_limpar.pressed.connect(func():
		editor.text = ""
		console.text = ""
		lbl_status.text = "Editor limpo.")
	topo.add_child(btn_limpar)

	# Editor de código
	editor = TextEdit.new()
	editor.custom_minimum_size = Vector2(0, 175)
	editor.size_flags_vertical = Control.SIZE_EXPAND_FILL
	editor.add_theme_stylebox_override("normal", ui._panel_style(ui.BG_SURFACE_2, 8, ui.BORDER, 1))
	editor.add_theme_color_override("font_color", ui.TEXT_PRIMARY)
	editor.placeholder_text = "# Escreva seu código aqui ou escolha um exemplo acima..."
	editor.draw_control_chars = false
	v.add_child(editor)

	# Barra de ações
	var barra_acoes := HBoxContainer.new()
	barra_acoes.add_theme_constant_override("separation", 8)
	v.add_child(barra_acoes)

	btn_rodar = ui._make_button("▶ Executar", ui.CYAN, ui.CYAN_DIM, Color("04141a"))
	btn_rodar.custom_minimum_size.y = 38
	btn_rodar.pressed.connect(_executar_codigo)
	barra_acoes.add_child(btn_rodar)

	btn_ensinar = ui._make_button("🧠 Analisar com a Zenith", ui.BG_SURFACE_3, ui.BG_SURFACE_2, ui.CYAN)
	btn_ensinar.custom_minimum_size.y = 38
	btn_ensinar.pressed.connect(_pedir_mentoria)
	barra_acoes.add_child(btn_ensinar)

	lbl_status = Label.new()
	lbl_status.text = "Pronto."
	lbl_status.add_theme_color_override("font_color", ui.TEXT_MUTED)
	lbl_status.add_theme_font_size_override("font_size", 11)
	lbl_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	barra_acoes.add_child(lbl_status)

	# Terminal / Console de Saída
	var lbl_con := Label.new()
	lbl_con.text = "Saída do Console:"
	lbl_con.add_theme_color_override("font_color", ui.TEXT_SECOND)
	lbl_con.add_theme_font_size_override("font_size", 12)
	v.add_child(lbl_con)

	console = TextEdit.new()
	console.custom_minimum_size = Vector2(0, 100)
	console.editable = false
	console.add_theme_stylebox_override("normal", ui._panel_style(Color("090b0e"), 8, ui.BORDER, 1))
	console.add_theme_color_override("font_color", Color("4ade80"))
	console.placeholder_text = "Os resultados da execução aparecerão aqui..."
	v.add_child(console)

	_carregar_exemplo("0")

func _ao_selecionar_exemplo(idx: int) -> void:
	if idx <= 0:
		return
	_carregar_exemplo(str(idx - 1))

func _carregar_exemplo(chave: String) -> void:
	if not EXEMPLOS.has(chave):
		return
	var ex: Dictionary = EXEMPLOS[chave]
	editor.text = str(ex["codigo"])
	opt_linguagem.selected = int(ex["ling"])
	console.text = "✓ Exemplo '" + str(ex["nome"]) + "' carregado.\nToque em '▶ Executar' para rodar agora."
	lbl_status.text = "Exemplo pronto."

func _ext_linguagem() -> String:
	match opt_linguagem.selected:
		0: return "gd"
		1: return "py"
		2: return "java"
		3: return "ino"
		4: return "js"
		_: return "txt"

func _nome_linguagem_curto() -> String:
	match opt_linguagem.selected:
		0: return "gdscript"
		1: return "python"
		2: return "java"
		3: return "cpp"
		4: return "javascript"
		_: return "python"

func _salvar_na_biblioteca() -> void:
	var codigo := editor.text.strip_edges()
	if codigo.is_empty():
		lbl_status.text = "Nada para salvar."
		return
	var pasta := ProjectSettings.globalize_path("user://programas_criados")
	DirAccess.make_dir_recursive_absolute(pasta)
	var nome_arq := "projeto_" + _nome_linguagem_curto() + "_" + str(Time.get_unix_time_from_system()) + "." + _ext_linguagem()
	var cam := pasta.path_join(nome_arq)
	var f := FileAccess.open(cam, FileAccess.WRITE)
	if f:
		f.store_string(codigo)
		f.close()
		console.text = "💾 Salvo na Biblioteca com sucesso:\n" + nome_arq
		lbl_status.text = "Salvo na Biblioteca!"

func _executar_codigo() -> void:
	var codigo := editor.text.strip_edges()
	if codigo.is_empty():
		console.text = "⚠ O editor está vazio. Escreva um código ou escolha um exemplo!"
		lbl_status.text = "Código vazio."
		return
	if opt_linguagem.selected == 0:
		_executar_gdscript(codigo)
	else:
		_executar_outra_linguagem(codigo, opt_linguagem.get_item_text(opt_linguagem.selected))

const TOKENS_PROIBIDOS_SANDBOX := [
	"OS.execute", "OS.create_process", "OS.kill", "OS.crash", "OS.shell_open",
	"DirAccess", "FileAccess", "JavaClassWrapper", "Engine.get_singleton",
	"ProjectSettings.save", "HTTPClient", "TCPServer", "PacketPeerUDP"
]

func _validar_sandbox_gdscript(codigo: String) -> String:
	for tok in TOKENS_PROIBIDOS_SANDBOX:
		if codigo.find(tok) >= 0:
			return "⚠ Bloqueado pela trava de segurança do Sandbox: `" + tok + "` não é permitido em scripts rápidos."
	return ""

func _injetar_guarda_loops(linhas: PackedStringArray, indent_extra: String) -> String:
	var rx_print := RegEx.new()
	rx_print.compile("(?<![A-Za-z0-9_.])print\\s*\\(")
	var out := ""
	for i in range(linhas.size()):
		var linha := rx_print.sub(linhas[i], "__z_print(", true)
		out += indent_extra + linha + "\n"
		var strip := linha.strip_edges()
		if (strip.begins_with("while ") or strip.begins_with("for ")) and strip.ends_with(":"):
			var ws := ""
			for ch in linha:
				if ch == "\t" or ch == " ":
					ws += ch
				else:
					break
			var corpo_indent := indent_extra + ws + "\t"
			out += corpo_indent + "__z_steps += 1\n"
			out += corpo_indent + "if __z_steps > 200000:\n"
			out += corpo_indent + "\t__z_print(\"⚠ Loop interrompido automaticamente (limite de segurança de 200.000 passos).\")\n"
			out += corpo_indent + "\treturn saidas\n"
	return out

func _montar_script_sandbox(codigo: String) -> String:
	var linhas := codigo.replace("\r\n", "\n").split("\n")
	var defs_topo: PackedStringArray = []
	var corpo_solto: PackedStringArray = []
	var em_func := false
	var tem_main := false
	var tem_rodar := false

	for linha in linhas:
		var strip := linha.strip_edges()
		var sem_indent := (not linha.begins_with("\t") and not linha.begins_with(" "))
		if sem_indent and (strip.begins_with("func ") or strip.begins_with("static func ")):
			em_func = true
			if strip.begins_with("func main("):
				tem_main = true
			elif strip.begins_with("func rodar("):
				tem_rodar = true
			defs_topo.append(linha)
		elif em_func:
			if strip == "" or not sem_indent:
				defs_topo.append(linha)
			else:
				em_func = false
				corpo_solto.append(linha)
		else:
			corpo_solto.append(linha)

	var cab := "extends RefCounted\nvar saidas: Array = []\nvar __z_steps: int = 0\nfunc __z_print(a = \"\", b = null, c = null, d = null):\n\tvar s := str(a)\n\tif b != null: s += \" \" + str(b)\n\tif c != null: s += \" \" + str(c)\n\tif d != null: s += \" \" + str(d)\n\tsaidas.append(s)\n\n"
	if not defs_topo.is_empty():
		cab += _injetar_guarda_loops(defs_topo, "") + "\n"
	cab += "func __zenith_exec():\n"
	if not corpo_solto.is_empty():
		cab += _injetar_guarda_loops(corpo_solto, "\t")
	if tem_main:
		cab += "\tmain()\n"
	elif tem_rodar:
		cab += "\trodar()\n"
	cab += "\treturn saidas\n"
	return cab

func _executar_gdscript(codigo: String) -> void:
	lbl_status.text = "Executando GDScript..."
	console.text = "=== Executando no Zenith (Sandbox v1.30) ===\n"
	var aviso_seg := _validar_sandbox_gdscript(codigo)
	if not aviso_seg.is_empty():
		console.text += aviso_seg + "\n"
		lbl_status.text = "Bloqueado por segurança."
		return
	var script_completo := _montar_script_sandbox(codigo)
	var sc := GDScript.new()
	sc.source_code = script_completo
	var err := sc.reload()
	if err != OK:
		console.text += "❌ Erro de sintaxe (código %d).\nConfira indentação e parênteses, ou toque em '🧠 Analisar com a Zenith'!" % err
		lbl_status.text = "Erro de sintaxe."
		return
	var instancia = sc.new()
	var res = instancia.__zenith_exec()
	if res is Array and not res.is_empty():
		for s in res:
			console.text += str(s) + "\n"
	else:
		console.text += "(Executado sem chamadas print)\n"
	console.text += "=== Concluído com sucesso ✓ ==="
	lbl_status.text = "Sucesso!"

func _executar_outra_linguagem(codigo: String, nome_ling: String) -> void:
	_salvar_na_biblioteca()
	var prompt := "Execute mentalmente passo a passo este código em " + nome_ling + ", mostre a saída exata do console e avise se houver algum bug:\n\n```" + _nome_linguagem_curto() + "\n" + codigo + "\n```"
	_enviar_para_chat(prompt)

func _pedir_criacao_codigo() -> void:
	var pedido := campo_pedido.text.strip_edges()
	if pedido.is_empty():
		campo_pedido.grab_focus()
		return
	var ling := opt_linguagem.get_item_text(opt_linguagem.selected)
	campo_pedido.text = ""
	var prompt := "Crie um código completo, funcional e bem comentado em " + ling + " para: " + pedido
	_enviar_para_chat(prompt)

func _pedir_mentoria() -> void:
	var codigo := editor.text.strip_edges()
	if codigo.is_empty():
		return
	var nome_ling := opt_linguagem.get_item_text(opt_linguagem.selected)
	var prompt := "Analise meu código em " + nome_ling + ", explique de forma clara como ele funciona, corrija possíveis erros e sugira uma melhoria legal:\n\n```" + _nome_linguagem_curto() + "\n" + codigo + "\n```"
	_enviar_para_chat(prompt)

func _enviar_para_chat(prompt: String) -> void:
	if ui == null:
		return
	var ov = ui.get("programacao_overlay")
	if ov is Control and ui.has_method("_hide_overlay"):
		ui._hide_overlay(ov)
	if ui.get("input_field") != null:
		ui.input_field.text = prompt
		if ui.has_method("_send"):
			ui._send()
