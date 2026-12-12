extends RefCounted
## One radio call: a soldier talking over a field radio, made in code (no recordings, no real words).
## Sfx.radio() makes one of these per call: plan() turns the text into a timeline at once (cheap, so the length is
## known straight away) and render() makes the sound on a worker thread (`wav` is set when it is done).
##
## The voice is a small formant synthesiser, the way speech synthesisers worked before recordings were used:
## - the vocal folds: a glottal pulse train (Rosenberg pulses; their slope is what the lips radiate) at the voice's
##   pitch, with jitter and shimmer (no two periods alike) and a little breath noise,
## - the mouth: three resonators in a row (the formants F1-F3) that glide between vowel targets,
## - consonants: a closure and a burst for p/t/k (b/d/g with a voice bar), hiss for s/sh/f, breath for h, a hummed
##   murmur for m/n, glides for l/r/w/y, each with the formant movement a mouth makes going into the vowel.
## The text drives it: about one syllable per 2.8 letters, and the letters of each syllable pick its consonants
## and vowel, so the same words always "sound" alike. Short gaps between words, pauses at commas and full stops.
## Pitch falls through a sentence and drops at its end; "?" rises at the end; "!" is higher, louder and faster.
## urgency 0..1: faster, higher and more strained (tenser pulses, harder clipping).
## Then the radio: the squelch opening when the button is pressed, band-pass (about 300-3000 Hz), the set's
## clipping, hiss and crackle under the voice, a roger beep on some sets, and the squelch tail when it is let go.

const S := preload("res://scripts/audio/synth.gd")
const RATE := 22050
const SQ_IN := 0.15          # press to first sound of speech (s)
const TAIL := 0.07           # end of speech to letting go
const BEEP := 0.1            # roger beep
const SQ_OUT := 0.22         # squelch tail
const MAX_SYLLABLES := 70    # a very long text is cut short (about 14 s)

## [pitch Hz, formant scale (smaller mouth = higher), speed, breath, jitter (gravel), intonation range,
##  radio low cut Hz, radio high cut Hz, static, clipping drive, roger beep]
const VOICES := [
	[88.0, 0.92, 0.93, 0.05, 0.030, 0.85, 330.0, 2700.0, 0.45, 3.0, 0],   # 0 deep, gravelly sergeant
	[104.0, 0.97, 1.0, 0.05, 0.014, 1.0, 300.0, 3000.0, 0.35, 2.4, 0],    # 1 baritone
	[128.0, 1.03, 1.1, 0.06, 0.012, 1.1, 300.0, 3100.0, 0.3, 2.2, 1],     # 2 tenor, quick, roger beep
	[150.0, 1.08, 1.06, 0.08, 0.010, 1.15, 350.0, 3000.0, 0.4, 2.6, 0],   # 3 young soldier
	[192.0, 1.16, 1.04, 0.10, 0.008, 1.2, 330.0, 3100.0, 0.3, 2.3, 1],    # 4 alto, roger beep
	[222.0, 1.2, 1.1, 0.12, 0.008, 1.25, 350.0, 3100.0, 0.35, 2.2, 0],    # 5 higher
	[96.0, 0.95, 0.86, 0.04, 0.018, 0.8, 280.0, 2800.0, 0.25, 2.0, 0],    # 6 slow, deep commander, clean set
	[118.0, 1.0, 1.16, 0.05, 0.014, 1.0, 420.0, 2500.0, 0.55, 3.2, 0],    # 7 nasal and fast, poor set
	[112.0, 0.99, 1.02, 0.07, 0.012, 1.05, 300.0, 3000.0, 0.65, 2.6, 1],  # 8 pilot: static, roger beep
	[138.0, 1.05, 0.98, 0.06, 0.018, 0.95, 320.0, 2900.0, 0.35, 2.4, 0],  # 9 middle
	[205.0, 1.18, 0.95, 0.09, 0.008, 1.1, 300.0, 3000.0, 0.3, 2.2, 0],    # 10 calm, higher (HQ)
	[100.0, 0.94, 1.08, 0.08, 0.026, 1.0, 340.0, 2800.0, 0.45, 2.8, 0],   # 11 rough
]

## Vowel targets (F1, F2, F3 in Hz, an adult man's mouth; scaled per voice).
const VOWELS := {
	"a": [730.0, 1100.0, 2450.0], "ae": [660.0, 1700.0, 2400.0], "e": [530.0, 1840.0, 2480.0],
	"i": [290.0, 2250.0, 2900.0], "ih": [400.0, 1920.0, 2560.0], "o": [560.0, 880.0, 2400.0],
	"u": [320.0, 900.0, 2250.0], "uh": [620.0, 1200.0, 2400.0], "er": [480.0, 1350.0, 1700.0],
	"schwa": [500.0, 1450.0, 2450.0],
}
## Consonant kinds.
enum {NONE, STOP, STOP_V, HISS, SH, SOFT, BREATH, NASAL, GLIDE}
## Places (lips, tongue tip, back of the tongue) for stops and nasals.
enum {LIPS, TIP, BACK}
const GLIDES := {"l": [360.0, 1300.0, 2700.0], "r": [420.0, 1250.0, 1650.0], "w": [300.0, 650.0, 2200.0],
	"y": [260.0, 2100.0, 3000.0]}
const DIGITS := ["zero", "wun", "too", "tree", "fower", "fife", "six", "seven", "ait", "niner"]
const LETTERS := {"a": "ay", "b": "bee", "c": "see", "d": "dee", "e": "ee", "f": "ef", "g": "jee", "h": "aych",
	"i": "eye", "j": "jay", "k": "kay", "l": "el", "m": "em", "n": "en", "o": "oh", "p": "pee", "q": "kew",
	"r": "ar", "s": "es", "t": "tee", "u": "you", "v": "vee", "w": "dubyu", "x": "ex", "y": "why", "z": "zed"}
const VOWEL_LETTERS := "aeiouy"

# tracks (keyframes: time, value)
enum {AV, AH, AF, FF, F1, F2, F3, F0, TRACKS}

var voice := 0
var text := ""
var urgency := 0.5
var length := 0.0            # seconds, from the press to the end of the squelch tail
var speech_end := 0.0
var loud := 0.0              # 0..1: "!" or urgent = louder
var wav: AudioStreamWAV = null
var task := -1               # WorkerThreadPool task id (Sfx)
var keep_samples := false    # tests: keep the finished samples in `samples` too
var samples := PackedFloat32Array()
var seed_value := 0

var _v: Array = []           # the voice's parameters (VOICES row, varied for ids past the table)
var _tr: Array = []          # TRACKS arrays of [t, v, t, v ...] (plain Arrays while planning)
var _cur := PackedFloat32Array()
var _rng := RandomNumberGenerator.new()
var _syllables := 0


## Builds the timeline for `txt` (main thread, quick) and sets `length`.
func plan(voice_id: int, txt: String, urg: float, seed_in: int) -> void:
	voice = voice_id
	text = txt
	urgency = clampf(urg, 0.0, 1.0)
	seed_value = seed_in
	_rng.seed = seed_in
	_v = (VOICES[posmod(voice_id, VOICES.size())] as Array).duplicate()
	var round_n := floori(float(voice_id) / VOICES.size())
	if round_n != 0:          # ids past the table: the same kinds of voice, a little different
		var h := absi(hash(voice_id * 7919 + 17))
		_v[0] = float(_v[0]) * (0.92 + 0.16 * float(h % 101) / 100.0)
		_v[1] = float(_v[1]) * (0.96 + 0.08 * float((h >> 7) % 101) / 100.0)
		_v[2] = float(_v[2]) * (0.94 + 0.12 * float((h >> 14) % 101) / 100.0)
	_tr.clear()
	for k in TRACKS:
		_tr.append([])
	_cur.resize(TRACKS)
	_cur.fill(0.0)
	var schwa: Array = VOWELS["schwa"]
	var fs: float = _v[1]
	_cur[F1] = float(schwa[0]) * fs
	_cur[F2] = float(schwa[1]) * fs
	_cur[F3] = float(schwa[2]) * fs
	_cur[FF] = 3000.0
	_cur[F0] = float(_v[0])
	for k in TRACKS:
		_key(k, 0.0, _cur[k])
	var sentences := _parse(txt)
	var t := SQ_IN
	_syllables = 0
	for sen: Dictionary in sentences:
		t = _sentence(sen, t)
		if _syllables >= MAX_SYLLABLES:
			break
	for k in TRACKS:
		_key(k, t + 0.01, _cur[k])
	speech_end = t
	length = t + TAIL + (BEEP if int(_v[10]) == 1 else 0.0) + SQ_OUT


# ------------------------------------------------------------------ text -> syllables

## [{words: [[syllable...]...], pauses: [s...], stress: [[bool...]...], end: "." "!" "?"}]
## A syllable is [onset events, vowel (one or two names), coda events]; an event is [kind, place or glide, voiced].
func _parse(txt: String) -> Array:
	var out: Array = []
	var words: Array = []
	var pauses: Array = []
	var cur := ""
	var cur_raw := ""
	var count := 0
	for ch in txt + " ":
		var lo := ch.to_lower()
		var is_letter := lo >= "a" and lo <= "z"
		var is_digit := ch >= "0" and ch <= "9"
		if is_letter or ch == "'":
			if is_letter:
				cur += lo
				cur_raw += ch
			continue
		if cur != "":
			for w in _spoken(cur, cur_raw, words.is_empty()):
				words.append(w)
				pauses.append(0.0)
				count += 1
			cur = ""
			cur_raw = ""
		if is_digit:
			words.append(DIGITS[int(ch)])
			pauses.append(0.0)
			count += 1
		elif ch in ",;:-()/" and not pauses.is_empty():
			pauses[pauses.size() - 1] = 0.17
		elif ch in ".!?" and not words.is_empty():
			out.append({"words": words, "pauses": pauses, "end": ch})
			words = []
			pauses = []
		elif ch in "!?" and not out.is_empty() and words.is_empty():
			var last: Dictionary = out[out.size() - 1]
			if last["end"] != "?":        # "?!" counts as a question, "!!" as one "!"
				last["end"] = ch
		if count > MAX_SYLLABLES:
			break
	if not words.is_empty():
		out.append({"words": words, "pauses": pauses, "end": "."})
	if out.is_empty():
		out.append({"words": ["uh"], "pauses": [0.0], "end": "."})
	return out


## Single letters are said by name ("flag B" = "flag bee"), "a" is "uh" and "I" is "eye".
func _spoken(w: String, raw: String, first: bool) -> Array:
	if w.length() == 1:
		if w == "a" and (raw == "a" or first):
			return ["uh"]
		return [LETTERS[w]]
	return [w]


## The syllables of a word: one per 2.8 letters, split so that each one starts on a consonant before a vowel
## where it can.
func _syllabify(w: String) -> Array:
	var n := w.length()
	var count := clampi(roundi(n / 2.8), 1, maxi(1, n))
	var cuts: Array[int] = [0]
	for i in range(1, count):
		var c := roundi(float(n) * i / count)
		for d in [0, -1, 1]:
			var p: int = c + d
			if p > cuts[cuts.size() - 1] and p < n - 1 and not _vowel(w, p) and _vowel(w, p + 1):
				c = p
				break
		if c > cuts[cuts.size() - 1] and c < n:
			cuts.append(c)
	cuts.append(n)
	var out: Array = []
	for i in cuts.size() - 1:
		out.append(_syllable(w.substr(cuts[i], cuts[i + 1] - cuts[i]), cuts[i + 1] == n, i == 0))
	return out


func _vowel(w: String, i: int) -> bool:
	var ch := w[i]
	if ch == "y":
		return i > 0 and not _vowel(w, i - 1)     # "y" after a consonant is a vowel (enemy, rhythm)
	return VOWEL_LETTERS.contains(ch)


## [onset events, vowel names, coda events] from the letters of one syllable.
func _syllable(s: String, word_end: bool, word_start: bool) -> Array:
	var i := 0
	var n := s.length()
	while i < n and not _vowel(s, i):
		i += 1
	var onset := s.substr(0, i)
	var j := i
	while j < n and j < i + 2 and _vowel(s, j):
		j += 1
	var nucleus := s.substr(i, j - i)
	var coda := s.substr(j)
	var vowel: Array = _vowel_of(nucleus, coda, word_end and word_start)
	return [_events(onset, true), vowel, _events(coda, false)]


func _vowel_of(nuc: String, coda: String, whole_word: bool) -> Array:
	var r := coda.begins_with("r")
	match nuc:
		"":
			return ["schwa"]
		"a":
			if r:
				return ["a"]
			if coda.begins_with("l") or coda.begins_with("w"):
				return ["o"]
			return ["ae"]
		"e":
			if r:
				return ["er"]
			if coda == "" and not whole_word:
				return ["schwa"]
			return ["e"]
		"i", "y":
			if r:
				return ["er"]
			if nuc == "y" and coda == "":
				return ["i"]
			if coda.begins_with("gh"):
				return ["a", "ih"]
			return ["ih"]
		"o":
			return ["o"]
		"u":
			return ["er"] if r else ["uh"]
		"ee", "ea", "ie":
			return ["i"]
		"ay", "ai", "ey", "ei":
			return ["e", "ih"]
		"oo", "ue", "ui", "ew":
			return ["u"]
		"ou", "ow", "au", "aw":
			return ["a", "u"] if nuc.begins_with("o") else ["o"]
		"oi", "oy":
			return ["o", "ih"]
		"io", "ia", "eo":
			return ["ih", "schwa"]
		"oa":
			return ["o", "u"]
	return [_vowel_of(nuc.substr(0, 1), coda, whole_word)[0]]


## Consonant letters -> up to two events [kind, place / glide letter, voiced].
func _events(c: String, onset: bool) -> Array:
	var out: Array = []
	var i := 0
	var n := c.length()
	while i < n and out.size() < 2:
		var ch := c[i]
		var two := c.substr(i, 2)
		var step := 1
		var ev: Array = []
		match two:
			"sh":
				ev = [SH, TIP, false]
				step = 2
			"ch":
				if onset and out.is_empty():
					out.append([STOP, TIP, false])
				ev = [SH, TIP, false]
				step = 2
			"th", "ph":
				ev = [SOFT, TIP, two == "th"]
				step = 2
			"ng":
				ev = [NASAL, BACK, true]
				step = 2
			"ck":
				ev = [STOP, BACK, false]
				step = 2
			"qu":
				out.append([STOP, BACK, false])
				ev = [GLIDE, "w", true]
				step = 2
		if ev.is_empty():
			match ch:
				"p": ev = [STOP, LIPS, false]
				"t": ev = [STOP, TIP, false]
				"k", "q", "c": ev = [STOP, BACK, false]
				"b": ev = [STOP_V, LIPS, true]
				"d": ev = [STOP_V, TIP, true]
				"g": ev = [STOP_V, BACK, true]
				"j": ev = [STOP_V, TIP, true]
				"s": ev = [HISS, TIP, false]
				"z": ev = [HISS, TIP, true]
				"x":
					out.append([STOP, BACK, false])
					ev = [HISS, TIP, false]
				"f": ev = [SOFT, LIPS, false]
				"v": ev = [SOFT, LIPS, true]
				"h": ev = [BREATH, TIP, false]
				"m": ev = [NASAL, LIPS, true]
				"n": ev = [NASAL, TIP, true]
				"l", "r", "w", "y": ev = [GLIDE, ch, true]
		if not ev.is_empty() and out.size() < 2:
			out.append(ev)
		i += step
	return out


# ------------------------------------------------------------------ syllables -> keyframes

func _key(k: int, t: float, v: float) -> void:
	var a: Array = _tr[k]
	if a.size() >= 2 and t < float(a[a.size() - 2]):
		t = a[a.size() - 2]
	a.append(t)
	a.append(v)
	_cur[k] = v


## Holds track k at its value until t0, then moves to v by t1.
func _to(k: int, t0: float, t1: float, v: float) -> void:
	_key(k, t0, _cur[k])
	_key(k, t1, v)


func _formants(t0: float, t1: float, f: Array) -> void:
	_to(F1, t0, t1, f[0])
	_to(F2, t0, t1, f[1])
	_to(F3, t0, t1, f[2])


func _scaled(f: Array) -> Array:
	var s: float = _v[1]
	return [float(f[0]) * s, float(f[1]) * s, float(f[2]) * s]


## Where the formants start when the mouth opens from a consonant into vowel `vt` (or closes into it).
func _locus(ev: Array, vt: Array) -> Array:
	var s: float = _v[1]
	match int(ev[0]):
		GLIDE:
			return _scaled(GLIDES[ev[1]])
		NASAL:
			return [260.0 * s, (1000.0 if ev[1] == LIPS else (2000.0 if ev[1] == BACK else 1500.0)) * s, 2300.0 * s]
		STOP, STOP_V, SOFT:
			var f2 := 800.0 * s
			var f3 := 2200.0 * s
			if typeof(ev[1]) == TYPE_INT and ev[1] == TIP:
				f2 = 1750.0 * s
				f3 = 2650.0 * s
			elif typeof(ev[1]) == TYPE_INT and ev[1] == BACK:
				f2 = clampf(float(vt[1]) + 300.0 * s, 1600.0 * s, 2400.0 * s)
				f3 = f2 + 250.0 * s
			return [250.0 * s, lerpf(f2, float(vt[1]), 0.45), lerpf(f3, float(vt[2]), 0.45)]
	return vt


## One sentence from time t; returns the time after it.
func _sentence(sen: Dictionary, t: float) -> float:
	var end: String = sen["end"]
	var words: Array = sen["words"]
	var pauses: Array = sen["pauses"]
	var bang := end == "!"
	var ask := end == "?"
	loud = maxf(loud, 1.0 if bang else urgency * 0.8)
	var speed := float(_v[2]) * (0.85 + 0.45 * urgency) * (1.12 if bang else 1.0)
	var k := 1.0 / speed
	var range_ := float(_v[5])
	var base := float(_v[0]) * (1.0 + 0.16 * urgency) * (1.12 if bang else 1.0)
	# all the syllables first, to know where the sentence ends
	var syl: Array = []
	for wi in words.size():
		var w: String = words[wi]
		var parts := _syllabify(w)
		var function_word := w.length() <= 3 and w in ["the", "a", "uh", "of", "to", "in", "on", "at", "is", "and",
			"for", "we", "it", "an", "are", "our", "my", "me", "you", "be", "by"]
		for si in parts.size():
			var stressed := si == 0 and not function_word
			syl.append([parts[si], wi, si == parts.size() - 1, stressed])
	var total := syl.size()
	for i in total:
		if _syllables >= MAX_SYLLABLES:
			break
		_syllables += 1
		var s: Array = syl[i][0]
		var wi: int = syl[i][1]
		var word_last: bool = syl[i][2]
		var stressed: bool = syl[i][3]
		var last := i == total - 1
		var p := float(i) / maxf(1.0, total - 1.0)
		var vowel: Array = s[1]
		var vt := _scaled(VOWELS[vowel[0]])
		if not stressed and vowel.size() == 1:
			var sc := _scaled(VOWELS["schwa"])
			for q in 3:
				vt[q] = lerpf(float(vt[q]), float(sc[q]), 0.35)
		var vt2 := _scaled(VOWELS[vowel[1]]) if vowel.size() > 1 else vt
		var amp := (1.0 if stressed else 0.78) * _rng.randf_range(0.92, 1.05)
		# pitch: declination, stress, the end of the sentence
		var f_start := base * (1.06 - 0.15 * p * range_) * (1.0 + (0.09 * range_ if stressed else 0.0))
		f_start *= 1.0 + 0.035 * range_ * _rng.randf_range(-1.0, 1.0)
		var f_end := f_start * 0.96
		if last:
			amp *= 0.92
			if ask:
				f_end = f_start * (1.0 + 0.45 * range_)
			elif bang:
				f_start *= 1.1
				f_end = f_start * (1.0 - 0.25 * range_)
			else:
				f_end = f_start * (1.0 - 0.24 * range_)
		elif word_last and float(pauses[wi]) > 0.0:
			f_end = f_start * 1.05            # a comma: keep going up a little
		# onset
		for ev: Array in s[0]:
			t = _consonant(ev, t, k, vt, true)
		# vowel
		var dv := (0.115 if stressed else 0.08) * (1.0 + (0.35 if vowel.size() > 1 else 0.0))
		dv *= (1.65 if last else 1.0) * _rng.randf_range(0.9, 1.1) * k
		_to(AV, t, t + 0.018, amp)
		_to(AH, t, t + 0.02, 0.0)
		_to(AF, t, t + 0.015, 0.0)
		_formants(t, t + minf(0.045, dv * 0.4), vt)
		if vowel.size() > 1:
			_formants(t + dv * 0.35, t + dv * 0.9, vt2)
		_to(F0, t, t + 0.02, f_start)
		_to(F0, t + 0.02, t + dv, f_end)
		t += dv
		# coda
		var vend: Array = vt2
		for ev: Array in s[2]:
			t = _consonant(ev, t, k, vend, false)
		# between words
		if word_last:
			var gap := 0.022 * k
			if float(pauses[wi]) > 0.0:
				gap = float(pauses[wi]) * k
			if last:
				gap = 0.3 * k
			_to(AV, t, t + 0.025, 0.0)
			_to(AF, t, t + 0.015, 0.0)
			_to(AH, t, t + 0.015, 0.0)
			t += gap
	return t


## One consonant event from time t (k = 1 / speed); returns the time after it. vt = the vowel it leads into
## (onset) or comes out of (coda).
func _consonant(ev: Array, t: float, k: float, vt: Array, onset: bool) -> float:
	var kind: int = ev[0]
	var loc := _locus(ev, vt)
	match kind:
		STOP, STOP_V:
			var voiced := kind == STOP_V
			var cl := (0.025 if voiced else 0.032) * k
			_to(AV, t, t + 0.012, 0.12 if voiced else 0.0)
			_to(AH, t, t + 0.01, 0.0)
			_formants(t, t + 0.02, loc)
			if voiced:
				_to(F1, t + 0.012, t + 0.02, 220.0 * float(_v[1]))
			t += cl
			if not onset and _rng.randf() < 0.3:
				return t                           # a final stop that isn't let go ("tank" said fast)
			var place: int = ev[1]
			var fb: float = [900.0, 3300.0, 2000.0][place] * float(_v[1])
			_to(FF, t - 0.002, t, fb)
			_to(AF, t, t + 0.002, (0.45 if voiced else 0.9) * (1.0 if onset else 0.5))
			var burst := (0.006 if voiced else 0.01) * k
			_to(AF, t + 0.002, t + burst, 0.0)
			t += burst
			if onset and not voiced:               # breath before the voice starts (p, t, k)
				var asp := 0.028 * k
				_to(AH, t - 0.004, t + 0.004, 0.5)
				_to(AH, t + asp - 0.01, t + asp, 0.0)
				_to(F1, t, t + asp, float(loc[0]) * 1.3)
				t += asp
			elif onset:
				_to(AV, t - 0.003, t + 0.006, 0.5)
		HISS, SH, SOFT:
			var voiced: bool = ev[2]
			var d: float = (0.075 if kind == HISS else (0.08 if kind == SH else 0.055)) * k
			var ff: float = (3100.0 if kind == HISS else (2200.0 if kind == SH else 2700.0)) * float(_v[1])
			var amp := 0.8 if kind == HISS else (0.8 if kind == SH else 0.3)
			_to(AV, t, t + 0.015, 0.22 if voiced else 0.0)
			_to(AH, t, t + 0.01, 0.0)
			_to(FF, t, t + 0.005, ff)
			_to(AF, t, t + 0.02, amp)
			_to(AF, t + d - 0.02, t + d, 0.0)
			_formants(t, t + d, loc if not onset else vt)
			t += d
		BREATH:
			var d := 0.045 * k
			_to(AV, t, t + 0.012, 0.0)
			_to(AH, t, t + 0.015, 0.55)
			_formants(t, t + 0.01, vt)
			_to(AH, t + d - 0.01, t + d, 0.15)
			t += d
		NASAL:
			var d := (0.048 if onset else 0.045) * k
			_to(AV, t, t + 0.015, 0.42)
			_to(AF, t, t + 0.01, 0.0)
			_to(AH, t, t + 0.01, 0.0)
			_formants(t, t + 0.02, loc)
			t += d
		GLIDE:
			var d := 0.04 * k
			_to(AV, t, t + 0.015, 0.7)
			_to(AF, t, t + 0.01, 0.0)
			_to(AH, t, t + 0.01, 0.0)
			_formants(t, t + 0.025, loc)
			t += d
	return t


# ------------------------------------------------------------------ rendering (worker thread)

## Makes the sound: the voice, then the radio. Sets `wav`. Safe on a worker thread (it only touches this object
## and reads the shared noise table).
func render() -> void:
	var b := S.make(length, RATE)
	b = _voice(b)
	# a radio handset microphone: thin and bright (pre-emphasis: +6 dB per octave, the lows gone)
	var x1 := 0.0
	for i in b.size():
		var x := b[i]
		b[i] = x - 0.96 * x1
		x1 = x
	b = S.normalize(b, 1.0)
	b = _radio(b)
	if keep_samples:
		samples = b
	wav = S.to_wav(b, RATE)


func _voice(b: PackedFloat32Array) -> PackedFloat32Array:
	var tracks: Array = []
	for k in TRACKS:
		tracks.append(PackedFloat32Array(_tr[k]))
	var ix := PackedInt32Array()
	ix.resize(TRACKS)
	ix.fill(0)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + 1
	var nz := S.noise
	var mask := S.NOISE_MASK
	var o1 := rng.randi() % S.NOISE_SIZE
	var o2 := rng.randi() % S.NOISE_SIZE
	var fs: float = _v[1]
	var breath: float = _v[3]
	var jitter: float = _v[4]
	# formant bandwidths (Hz): wider for a bigger, softer voice, a bit wider on a radio anyway
	var e1 := exp(-PI * 90.0 * fs / RATE)
	var e2 := exp(-PI * 110.0 * fs / RATE)
	var e3 := exp(-PI * 170.0 * fs / RATE)
	var c1 := -e1 * e1
	var c2 := -e2 * e2
	var c3 := -e3 * e3
	# glottal pulse shape: opening part tp, closing part tn (shorter = tenser and brighter)
	var tp := 0.4
	var tn := 0.16 - 0.06 * urgency - 0.02 * loud
	var r1a := 0.0
	var r1b := 0.0
	var r2a := 0.0
	var r2b := 0.0
	var r3a := 0.0
	var r3b := 0.0
	var ic1 := 0.0
	var ic2 := 0.0
	var ph := 0.0
	var g_prev := 0.0
	var per := 1.0                 # jitter of this period
	var shim := 1.0
	var av := 0.0
	var ah := 0.0
	var af := 0.0
	var i0 := int(SQ_IN * RATE * 0.9)
	var i1 := mini(b.size(), int((speech_end + 0.03) * RATE))
	var blk := 16
	var i := i0
	while i < i1:
		var iend := mini(i + blk, i1)
		var t := float(iend) / RATE
		var av1 := _eval(tracks, ix, AV, t)
		var ah1 := _eval(tracks, ix, AH, t)
		var af1 := _eval(tracks, ix, AF, t)
		var ff := _eval(tracks, ix, FF, t)
		var f1 := _eval(tracks, ix, F1, t)
		var f2 := _eval(tracks, ix, F2, t)
		var f3 := _eval(tracks, ix, F3, t)
		var f0 := _eval(tracks, ix, F0, t)
		var cnt := float(iend - i)
		var dav := (av1 - av) / cnt
		var dah := (ah1 - ah) / cnt
		var daf := (af1 - af) / cnt
		var b1 := 2.0 * e1 * cos(TAU * f1 / RATE)
		var b2 := 2.0 * e2 * cos(TAU * f2 / RATE)
		var b3 := 2.0 * e3 * cos(TAU * f3 / RATE)
		var a1 := 1.0 - b1 - c1
		var a2 := 1.0 - b2 - c2
		var a3 := 1.0 - b3 - c3
		var g := tan(PI * minf(ff, RATE * 0.45) / RATE)
		var kq := 0.6
		var s1 := 1.0 / (1.0 + g * (g + kq))
		var s2 := g * s1
		var s3 := g * s2
		var w := f0 / RATE
		var dnorm := 1.0 / (w * 5.0)
		for j in range(i, iend):
			ph += w * per
			if ph >= 1.0:
				ph -= 1.0
				per = 1.0 + jitter * (rng.randf() * 2.0 - 1.0)
				shim = 1.0 + 1.5 * jitter * (rng.randf() * 2.0 - 1.0)
			var gl := 0.0
			if ph < tp:
				gl = 0.5 - 0.5 * cos(PI * ph / tp)
			elif ph < tp + tn:
				gl = cos(0.5 * PI * (ph - tp) / tn)
			var src := (gl - g_prev) * dnorm * shim
			g_prev = gl
			var n1: float = nz[(o1 + j) & mask]
			var x := av * src + (ah + breath * av * gl) * n1 * 0.6
			var y1 := a1 * x + b1 * r1a + c1 * r1b
			r1b = r1a
			r1a = y1
			var y2 := a2 * y1 + b2 * r2a + c2 * r2b
			r2b = r2a
			r2a = y2
			var y3 := a3 * y2 + b3 * r3a + c3 * r3b
			r3b = r3a
			r3a = y3
			# hiss and bursts: noise through a band-pass, beside the mouth
			var v3: float = nz[(o2 + j) & mask] - ic2
			var v1 := s1 * ic1 + s2 * v3
			ic2 += 2.0 * (s2 * ic1 + s3 * v3)
			ic1 = 2.0 * v1 - ic1
			b[j] += y3 + af * v1 * 1.4
			av += dav
			ah += dah
			af += daf
		i = iend
	return b


## Value of track k at time t (keyframes in order; ix keeps each track's place).
func _eval(tracks: Array, ix: PackedInt32Array, k: int, t: float) -> float:
	var tr: PackedFloat32Array = tracks[k]
	var i := ix[k]
	var n := tr.size()
	while i + 2 < n and tr[i + 2] <= t:
		i += 2
	ix[k] = i
	if i + 3 >= n or t <= tr[i]:
		return tr[i + 1]
	var t0 := tr[i]
	var t1 := tr[i + 2]
	return lerpf(tr[i + 1], tr[i + 3], (t - t0) / maxf(t1 - t0, 1e-6))


## The radio around the voice (peak 1 when it arrives here).
func _radio(b: PackedFloat32Array) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + 2
	var lo: float = _v[6]
	var hi: float = _v[7]
	var stat: float = _v[8]
	var drv: float = float(_v[9]) * (0.8 + 0.3 * urgency + 0.2 * loud)
	var release := speech_end + TAIL
	# the set's noise while the button is held: hiss and a few crackles
	b = S.band(b, RATE, 0.0, release, 0.018 + 0.03 * stat, 1800.0, 1800.0, 0.6, 0.02, 0.01, rng)
	b = S.crackle(b, RATE, SQ_IN, release - SQ_IN, 0.12 * stat, int(stat * 8.0 * release), 0.0015, 3500.0, rng, 0.0)
	# squelch opening: a click and a short burst of noise
	b = S.nwave(b, RATE, 0.0, 0.5, 0.0008)
	b = S.burst(b, RATE, 0.003, 0.5, 0.001, 0.022, 5000.0, 2500.0, 600.0, rng, 0.09)
	# roger beep, then the squelch tail and a click when it closes
	var t := release
	if int(_v[10]) == 1:
		b = S.tone(b, RATE, t, 0.07, 0.35, 1250.0, 1250.0, 0.004, 0.008)
		t += BEEP
	b = S.burst(b, RATE, t, 0.55, 0.002, 0.07, 4500.0, 1800.0, 500.0, rng, SQ_OUT - 0.02)
	b = S.band(b, RATE, t, SQ_OUT - 0.03, 0.35, 2600.0, 2000.0, 0.7, 0.004, 0.08, rng)
	b = S.nwave(b, RATE, t + SQ_OUT - 0.03, -0.3, 0.0006)
	# the radio itself: band-pass, a peaky little speaker, clipping, and the band-pass again
	b = _hp2(b, lo)
	b = _hp2(b, lo)
	b = S.lowpass(b, RATE, hi, 2)
	b = _peak(b, 1900.0, 1.5, 1.2)
	b = S.drive(b, drv)
	b = _hp2(b, lo * 0.8)
	b = S.lowpass(b, RATE, hi * 1.15, 2)
	return S.finish(b, RATE, 0.72 + 0.2 * loud, 0.0, 60.0)


## A 2-pole high-pass (12 dB per octave) over a one-shot.
func _hp2(b: PackedFloat32Array, fc: float) -> PackedFloat32Array:
	var g := tan(PI * fc / RATE)
	var kq := 1.41421
	var a1 := 1.0 / (1.0 + g * (g + kq))
	var a2 := g * a1
	var a3 := g * a2
	var ic1 := 0.0
	var ic2 := 0.0
	for i in b.size():
		var x := b[i]
		var v3 := x - ic2
		var v1 := a1 * ic1 + a2 * v3
		var v2 := ic2 + a2 * ic1 + a3 * v3
		ic1 = 2.0 * v1 - ic1
		ic2 = 2.0 * v2 - ic2
		b[i] = x - kq * v1 - v2
	return b


## Adds a resonant peak (band-pass at fc, quality q) on top of a one-shot.
func _peak(b: PackedFloat32Array, fc: float, q: float, amount: float) -> PackedFloat32Array:
	var g := tan(PI * fc / RATE)
	var kq := 1.0 / q
	var a1 := 1.0 / (1.0 + g * (g + kq))
	var a2 := g * a1
	var a3 := g * a2
	var ic1 := 0.0
	var ic2 := 0.0
	var m := amount * kq
	for i in b.size():
		var v3 := b[i] - ic2
		var v1 := a1 * ic1 + a2 * v3
		ic2 += 2.0 * (a2 * ic1 + a3 * v3)
		ic1 = 2.0 * v1 - ic1
		b[i] += m * v1
	return b
