extends Node
# ==============================================================================
#  zenith_gif_loader.gd — Leitor e Reprodutor Nativo de GIF Animado (100% Offline)
#
#  Decodifica GIF87a / GIF89a (LZW + tabela de cores + transparência + delay por
#  quadro + disposal) diretamente em GDScript puro, sem depender de ffmpeg ou PC!
#  - Funciona no Android (Poco X5) e no Windows
#  - Limite inteligente de quadros e resolução para não pesar na RAM/bateria
#  - Pausa automaticamente quando o app vai para segundo plano ou fica invisível
# ==============================================================================

const MAX_QUADROS := 42
const MAX_DIM := 720

var _target_rect: TextureRect = null
var _quadros: Array[ImageTexture] = []
var _delays: PackedFloat32Array = PackedFloat32Array()
var _idx: int = 0
var _acc: float = 0.0
var _ativo: bool = false
var _em_foco: bool = true

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_em_foco = false
	elif what == NOTIFICATION_APPLICATION_RESUMED or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_em_foco = true

func parar() -> void:
	_ativo = false
	_quadros.clear()
	_delays.clear()
	_idx = 0
	_acc = 0.0

func carregar_em(rect: TextureRect, caminho: String) -> bool:
	parar()
	_target_rect = rect
	if rect == null or caminho.is_empty() or not FileAccess.file_exists(caminho):
		return false
	var f := FileAccess.open(caminho, FileAccess.READ)
	if f == null:
		return false
	var data: PackedByteArray = f.get_buffer(mini(f.get_length(), 14 * 1024 * 1024))
	f.close()
	if data.size() < 14:
		return false
	var sig := data.slice(0, 6).get_string_from_ascii()
	if sig != "GIF89a" and sig != "GIF87a":
		return false
	var ok := _decodificar_gif(data)
	if not ok or _quadros.is_empty():
		parar()
		return false
	_idx = 0
	_acc = 0.0
	_ativo = true
	rect.texture = _quadros[0]
	rect.visible = true
	return true

func _process(delta: float) -> void:
	if not _ativo or not _em_foco or _quadros.size() <= 1:
		return
	if _target_rect == null or not is_instance_valid(_target_rect) or not _target_rect.visible:
		return
	_acc += delta
	var espera := _delays[_idx] if _idx < _delays.size() else 0.08
	if _acc >= espera:
		_acc = fmod(_acc, maxf(0.03, espera))
		_idx = (_idx + 1) % _quadros.size()
		_target_rect.texture = _quadros[_idx]

func _decodificar_gif(b: PackedByteArray) -> bool:
	var n := b.size()
	var w := int(b[6]) | (int(b[7]) << 8)
	var h := int(b[8]) | (int(b[9]) << 8)
	if w <= 0 or h <= 0 or w > 2400 or h > 2400:
		return false
	var packed := int(b[10])
	var has_gct := (packed & 0x80) != 0
	var gct_size := 1 << ((packed & 0x07) + 1)
	var pos := 13
	var gct := PackedByteArray()
	if has_gct:
		if pos + gct_size * 3 > n:
			return false
		gct = b.slice(pos, pos + gct_size * 3)
		pos += gct_size * 3

	var canvas := PackedByteArray()
	canvas.resize(w * h * 4)
	canvas.fill(0)

	var delay_s := 0.08
	var transp_idx := -1
	var disposal := 0
	var prev_canvas := PackedByteArray()

	var escala := 1.0
	if maxi(w, h) > MAX_DIM:
		escala = float(MAX_DIM) / float(maxi(w, h))
	var rw := maxi(1, int(round(float(w) * escala)))
	var rh := maxi(1, int(round(float(h) * escala)))

	while pos < n and _quadros.size() < MAX_QUADROS:
		var bloco := int(b[pos])
		pos += 1
		if bloco == 0x3B: # Trailer
			break
		elif bloco == 0x21: # Extension
			if pos >= n:
				break
			var label := int(b[pos])
			pos += 1
			if label == 0xF9 and pos + 5 <= n: # Graphic Control Extension
				var bsize := int(b[pos])
				pos += 1
				if bsize >= 4 and pos + bsize <= n:
					var gpack := int(b[pos])
					disposal = (gpack >> 2) & 0x07
					var has_tr := (gpack & 0x01) != 0
					var d_cs := int(b[pos + 1]) | (int(b[pos + 2]) << 8)
					delay_s = clampf(float(d_cs) * 0.01, 0.04, 2.5) if d_cs >= 2 else 0.08
					transp_idx = int(b[pos + 3]) if has_tr else -1
				pos += bsize
				while pos < n and int(b[pos]) != 0:
					pos += int(b[pos]) + 1
				pos += 1
			else:
				while pos < n and int(b[pos]) != 0:
					pos += int(b[pos]) + 1
				pos += 1
		elif bloco == 0x2C: # Image Descriptor
			if pos + 9 > n:
				break
			var ix := int(b[pos]) | (int(b[pos + 1]) << 8)
			var iy := int(b[pos + 2]) | (int(b[pos + 3]) << 8)
			var iw := int(b[pos + 4]) | (int(b[pos + 5]) << 8)
			var ih := int(b[pos + 6]) | (int(b[pos + 7]) << 8)
			var ipack := int(b[pos + 8])
			pos += 9
			var has_lct := (ipack & 0x80) != 0
			var interlaced := (ipack & 0x40) != 0
			var ct := gct
			if has_lct:
				var lct_size := 1 << ((ipack & 0x07) + 1)
				if pos + lct_size * 3 > n:
					break
				ct = b.slice(pos, pos + lct_size * 3)
				pos += lct_size * 3
			if pos >= n:
				break
			var min_code := int(b[pos])
			pos += 1
			var sub := PackedByteArray()
			while pos < n:
				var slen := int(b[pos])
				pos += 1
				if slen == 0 or pos + slen > n:
					break
				sub.append_array(b.slice(pos, pos + slen))
				pos += slen
			if disposal == 3:
				prev_canvas = canvas.duplicate()
			var indices := _lzw_decode(min_code, sub, iw * ih)
			if indices.size() > 0 and ct.size() >= 3:
				_compor_quadro(canvas, w, h, ix, iy, iw, ih, indices, ct, transp_idx, interlaced)
				var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, canvas)
				if escala < 0.99:
					img.resize(rw, rh, Image.INTERPOLATE_BILINEAR)
				_quadros.append(ImageTexture.create_from_image(img))
				_delays.append(delay_s)
			if disposal == 2:
				for ry in range(iy, mini(h, iy + ih)):
					var row_base := (ry * w + ix) * 4
					for rx in range(mini(iw, w - ix)):
						var off := row_base + rx * 4
						canvas[off] = 0
						canvas[off + 1] = 0
						canvas[off + 2] = 0
						canvas[off + 3] = 0
			elif disposal == 3 and prev_canvas.size() == canvas.size():
				canvas = prev_canvas
			delay_s = 0.08
			transp_idx = -1
			disposal = 0
		else:
			break
	return not _quadros.is_empty()

func _compor_quadro(canvas: PackedByteArray, cw: int, ch: int, ix: int, iy: int, iw: int, ih: int, indices: PackedInt32Array, ct: PackedByteArray, transp_idx: int, interlaced: bool) -> void:
	var ct_len := ct.size() / 3
	var total := mini(indices.size(), iw * ih)
	var pass_start := PackedInt32Array([0, 4, 2, 1])
	var pass_step := PackedInt32Array([8, 8, 4, 2])
	var src_row := 0
	if interlaced:
		for p in range(4):
			var y: int = pass_start[p]
			while y < ih:
				var dst_y: int = iy + y
				if dst_y >= 0 and dst_y < ch:
					for x in range(iw):
						var si: int = src_row * iw + x
						if si >= total:
							break
						var ci: int = indices[si]
						if ci == transp_idx or ci < 0 or ci >= ct_len:
							continue
						var dst_x: int = ix + x
						if dst_x >= 0 and dst_x < cw:
							var off: int = (dst_y * cw + dst_x) * 4
							var c3: int = ci * 3
							canvas[off] = ct[c3]
							canvas[off + 1] = ct[c3 + 1]
							canvas[off + 2] = ct[c3 + 2]
							canvas[off + 3] = 255
				src_row += 1
				y += pass_step[p]
		return
	for y in range(ih):
		var dst_y := iy + y
		if dst_y < 0 or dst_y >= ch:
			continue
		var sbase := y * iw
		var dbase := dst_y * cw + ix
		for x in range(iw):
			var si := sbase + x
			if si >= total:
				break
			var ci := indices[si]
			if ci == transp_idx or ci < 0 or ci >= ct_len:
				continue
			var dst_x := ix + x
			if dst_x >= 0 and dst_x < cw:
				var off := (dbase + x) * 4
				var c3 := ci * 3
				canvas[off] = ct[c3]
				canvas[off + 1] = ct[c3 + 1]
				canvas[off + 2] = ct[c3 + 2]
				canvas[off + 3] = 255

func _lzw_decode(min_code_size: int, sub: PackedByteArray, esperado: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	if min_code_size < 2 or min_code_size > 11 or sub.is_empty():
		return out
	out.resize(esperado)
	var out_pos := 0
	var clear_code := 1 << min_code_size
	var eoi_code := clear_code + 1
	var code_size := min_code_size + 1
	var next_code := eoi_code + 1
	var prefix := PackedInt32Array()
	var suffix := PackedInt32Array()
	prefix.resize(4096)
	suffix.resize(4096)
	for i in range(clear_code):
		prefix[i] = -1
		suffix[i] = i
	var stack := PackedInt32Array()
	stack.resize(4096)

	var bit_pos := 0
	var total_bits := sub.size() * 8
	var prev_code := -1
	var first_char := 0

	while bit_pos + code_size <= total_bits and out_pos < esperado:
		var byte_i := bit_pos >> 3
		var bit_off := bit_pos & 7
		var chunk := int(sub[byte_i])
		if byte_i + 1 < sub.size():
			chunk |= int(sub[byte_i + 1]) << 8
		if byte_i + 2 < sub.size():
			chunk |= int(sub[byte_i + 2]) << 16
		var code := (chunk >> bit_off) & ((1 << code_size) - 1)
		bit_pos += code_size

		if code == clear_code:
			code_size = min_code_size + 1
			next_code = eoi_code + 1
			prev_code = -1
			continue
		if code == eoi_code:
			break

		var in_code := code
		var sp := 0
		if code >= next_code:
			if prev_code == -1:
				break
			stack[sp] = first_char
			sp += 1
			code = prev_code
		while code >= clear_code and sp < 4095:
			stack[sp] = suffix[code]
			sp += 1
			code = prefix[code]
		first_char = suffix[code]
		stack[sp] = first_char
		sp += 1

		while sp > 0 and out_pos < esperado:
			sp -= 1
			out[out_pos] = stack[sp]
			out_pos += 1

		if prev_code != -1 and next_code < 4096:
			prefix[next_code] = prev_code
			suffix[next_code] = first_char
			next_code += 1
			if next_code == (1 << code_size) and code_size < 12:
				code_size += 1
		prev_code = in_code

	if out_pos < esperado:
		out.resize(out_pos)
	return out
