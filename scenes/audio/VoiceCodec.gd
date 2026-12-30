## VoiceCodec.gd — LAN sesi için IMA ADPCM (statik; sınıf adı YOK, kullanan preload eder). 16 kHz mono, 40 ms = 640 örnek → 324 bayt.
## Her paket kendi başlangıç durumunu taşır (s16 tahmin + adım indeksi) → kayıp paket sonrakini bozmaz.

extends RefCounted

const RATE := 16000
const FRAME := 640
const PACKET_BYTES := 4 + FRAME / 2

const _IDX: PackedInt32Array = [-1, -1, -1, -1, 2, 4, 6, 8]
const _STEPS: PackedInt32Array = [7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97,
	107, 118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876, 963, 1060, 1166, 1282,
	1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487,
	12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767]


## x: FRAME örnek (-1..1); st: [tahmin, indeks] — çağrılar arasında aynı dizi verilir
static func encode(x: PackedFloat32Array, st: Array[int]) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(PACKET_BYTES)
	var p := st[0]
	var i := st[1]
	out.encode_s16(0, p)
	out[2] = i
	for n in FRAME:
		var d := clampi(int(x[n] * 32767.0), -32768, 32767) - p
		var c := 0
		if d < 0:
			c = 8
			d = -d
		var s := _STEPS[i]
		var q := s >> 3
		if d >= s:
			c |= 4
			d -= s
			q += s
		if d >= (s >> 1):
			c |= 2
			d -= s >> 1
			q += s >> 1
		if d >= (s >> 2):
			c |= 1
			q += s >> 2
		p = clampi(p - q if c & 8 else p + q, -32768, 32767)
		i = clampi(i + _IDX[c & 7], 0, 88)
		if n & 1:
			out[4 + (n >> 1)] |= c << 4
		else:
			out[4 + (n >> 1)] = c
	st[0] = p
	st[1] = i
	return out


## Bozuk paket → boş dizi (ağdan gelen veri: boy ve indeks denetlenir)
static func decode(b: PackedByteArray) -> PackedVector2Array:
	var out := PackedVector2Array()
	if b.size() != PACKET_BYTES or b[2] > 88:
		return out
	out.resize(FRAME)
	var p := b.decode_s16(0)
	var i := int(b[2])
	for n in FRAME:
		var c := (b[4 + (n >> 1)] >> 4) if n & 1 else (b[4 + (n >> 1)] & 15)
		var s := _STEPS[i]
		var q := s >> 3
		if c & 4:
			q += s
		if c & 2:
			q += s >> 1
		if c & 1:
			q += s >> 2
		p = clampi(p - q if c & 8 else p + q, -32768, 32767)
		i = clampi(i + _IDX[c & 7], 0, 88)
		var v := p / 32768.0
		out[n] = Vector2(v, v)
	return out
