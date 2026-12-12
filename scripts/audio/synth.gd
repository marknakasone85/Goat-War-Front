extends RefCounted
## Sound-building blocks for the Sfx autoload: every sound in the game is made from these, in code.
## Buffers are PackedFloat32Array (mono samples, -1..1). Packed arrays are copied when written in Godot 4,
## so every function returns the changed buffer: always write  b = S.something(b, ...).
## Times are seconds, frequencies Hz, `rate` is the buffer's sample rate.
## One-shots are built with burst/thump/ring/band/crackle/echo and end with finish().
## Loops (engines, warning tones) use the *_loop functions: everything wraps around the end, so a loop has no seam.
## Speed matters (GDScript runs about 30 ns per simple sample step): each function is one tight loop.

const NOISE_SIZE := 262144          # 2^18 samples of shared white noise
const NOISE_MASK := NOISE_SIZE - 1
const PAD := 8                      # loops get this many wrapped samples before and after (for the resampler)

static var noise := PackedFloat32Array()


## Makes the shared white-noise table. Call once on the main thread before building any sound.
static func init_noise() -> void:
	if noise.size() == NOISE_SIZE:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 90210
	var n := PackedFloat32Array()
	n.resize(NOISE_SIZE)
	for i in NOISE_SIZE:
		n[i] = rng.randf() * 2.0 - 1.0
	noise = n


## A silent buffer of `sec` seconds.
static func make(sec: float, rate: int) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(maxi(1, int(sec * rate)))
	b.fill(0.0)
	return b


## One-pole filter coefficient for a cutoff (0 = shut, 1 = wide open).
static func pole(fc: float, rate: int) -> float:
	if fc <= 0.0:
		return 0.0
	if fc >= rate * 0.45:
		return 1.0
	return 1.0 - exp(-TAU * fc / rate)


## A random start in the noise table for `count` samples, so the loop never has to wrap.
static func _off(rng: RandomNumberGenerator, count: int) -> int:
	return rng.randi() % maxi(1, NOISE_SIZE - count)


## Filtered noise with a linear attack, then an exponential decay (time constant tau): the body of every bang.
## The low-pass (2 poles) glides from lp0 to lp1 over the burst, so it gets darker as it fades; hp > 0 adds a
## one-pole high-pass. Dark noise is lifted so a 300 Hz rumble isn't much quieter than a bright crack.
## It stops at -66 dB (7.6 time constants) or after dur seconds.
static func burst(b: PackedFloat32Array, rate: int, at: float, gain: float, attack: float, tau: float,
		lp0: float, lp1: float, hp: float, rng: RandomNumberGenerator, dur: float = -1.0) -> PackedFloat32Array:
	var i0 := int(at * rate)
	var na := maxi(1, int(attack * rate))
	var count := na + int(tau * rate * 7.6)
	if dur > 0.0:
		count = mini(count, int(dur * rate))
	count = mini(count, mini(b.size() - i0, NOISE_SIZE - 1))
	if count <= 0 or i0 < 0:
		return b
	na = mini(na, count)
	var c := pole(lp0, rate)
	var ck := pow(maxf(pole(lp1, rate), 1e-6) / maxf(c, 1e-6), 1.0 / count)
	var hc := pole(hp, rate)
	var dk := exp(-1.0 / maxf(tau * rate, 1.0))
	var g := gain * clampf(sqrt(rate / (2.2 * maxf(lp0, 50.0))), 1.0, 12.0)
	var y1 := 0.0
	var y2 := 0.0
	var hl := 0.0
	var nz := noise
	var off := _off(rng, count)
	var sh := i0 - off
	# attack: a straight ramp up
	var e := 0.0
	var de := g / na
	for j in range(off, off + na):
		y1 += c * (nz[j] - y1)
		y2 += c * (y1 - y2)
		hl += hc * (y2 - hl)
		b[j + sh] += e * (y2 - hl)
		e += de
		c *= ck
	# decay
	e = g
	for j in range(off + na, off + count):
		y1 += c * (nz[j] - y1)
		y2 += c * (y1 - y2)
		hl += hc * (y2 - hl)
		b[j + sh] += e * (y2 - hl)
		e *= dk
		c *= ck
	return b


## A sine that glides from f0 to f1 (time constant `glide`), with an attack and an exponential decay:
## the low boom of guns and explosions, thuds, bubbles (f1 > f0).
static func thump(b: PackedFloat32Array, rate: int, at: float, gain: float, f0: float, f1: float, glide: float,
		attack: float, tau: float, dur: float = -1.0) -> PackedFloat32Array:
	var i0 := int(at * rate)
	var na := maxi(1, int(attack * rate))
	var count := na + int(tau * rate * 7.6)
	if dur > 0.0:
		count = mini(count, int(dur * rate))
	count = mini(count, b.size() - i0)
	if count <= 0 or i0 < 0:
		return b
	na = mini(na, count)
	var gk := exp(-1.0 / maxf(glide * rate, 1.0))
	var w1 := TAU * f1 / rate
	var wd := TAU * (f0 - f1) / rate        # the glide part of the step, shrinking by gk each sample
	var dk := exp(-1.0 / maxf(tau * rate, 1.0))
	var ph := 0.0
	var e := 0.0
	var de := gain / na
	for j in range(i0, i0 + na):
		ph += w1 + wd
		wd *= gk
		b[j] += e * sin(ph)
		e += de
	e = gain
	for j in range(i0 + na, i0 + count):
		ph += w1 + wd
		wd *= gk
		b[j] += e * sin(ph)
		e *= dk
	return b


## Ringing partials (metal, bells, pings, clangs): parts = [freq, amp, tau, freq, amp, tau, ...].
## Each is a damped resonator (a recurrence, no sin() per sample).
static func ring(b: PackedFloat32Array, rate: int, at: float, gain: float, parts: PackedFloat32Array) -> PackedFloat32Array:
	var i0 := int(at * rate)
	if i0 < 0 or i0 >= b.size():
		return b
	for p in range(0, parts.size() - 2, 3):
		var f := parts[p]
		if f <= 0.0 or f >= rate * 0.45:
			continue
		var tau := parts[p + 2]
		var w := TAU * f / rate
		var r := exp(-1.0 / maxf(tau * rate, 1.0))
		var c2 := 2.0 * r * cos(w)
		var r2 := r * r
		var count := mini(b.size() - i0, int(tau * rate * 7.6))
		var y2 := 0.0
		var y1 := gain * parts[p + 1] * sin(w)
		for j in range(i0, i0 + count):
			b[j] += y1
			var y := c2 * y1 - r2 * y2
			y2 = y1
			y1 = y
	return b


## The N-shaped pressure wave of a supersonic crack or a muzzle blast: a jump up, a straight fall, a jump back.
static func nwave(b: PackedFloat32Array, rate: int, at: float, gain: float, width: float) -> PackedFloat32Array:
	var i0 := int(at * rate)
	var w := maxi(3, int(width * rate))
	var count := mini(w, b.size() - i0)
	var step := 2.0 / (w - 1.0)
	for k in count:
		b[i0 + k] += gain * (1.0 - step * k)
	return b


## Noise through a resonant band-pass whose centre glides from f0 to f1 (whooshes, hiss, scrapes, spray),
## fading in over `attack` and out over `release` (linear). q: 0.5 wide .. 10 narrow (a whistle).
## The filter is the "TPT" state-variable filter (stable at any frequency); its coefficients and the envelope
## are updated every 32 samples, which is plenty for a glide and saves a division per sample.
static func band(b: PackedFloat32Array, rate: int, at: float, dur: float, gain: float, f0: float, f1: float,
		q: float, attack: float, release: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var i0 := int(at * rate)
	var count := mini(mini(int(dur * rate), b.size() - i0), NOISE_SIZE - 1)
	if count <= 0 or i0 < 0:
		return b
	var g := tan(PI * minf(f0, rate * 0.45) / rate)
	var g1 := tan(PI * minf(f1, rate * 0.45) / rate)
	var gk := pow(g1 / g, 32.0 / count)
	var kq := 1.0 / q
	var fm := sqrt(f0 * f1)
	var amp := gain * clampf(sqrt(rate * q / (3.0 * fm)), 1.0, 30.0) * kq
	var na := maxf(1.0, attack * rate)
	var nr := maxf(1.0, release * rate)
	var ic1 := 0.0
	var ic2 := 0.0
	var nz := noise
	var off := _off(rng, count)
	var sh := i0 - off
	var e := 0.0
	var k := 0
	while k < count:
		var kend := mini(k + 32, count)
		var a1 := 1.0 / (1.0 + g * (g + kq))
		var a2 := g * a1
		var a3 := g * a2
		var e_end := amp * minf(1.0, kend / na) * minf(1.0, (count - kend) / nr)
		var de := (e_end - e) / (kend - k)
		for j in range(off + k, off + kend):
			var v3: float = nz[j] - ic2
			var v1 := a1 * ic1 + a2 * v3
			ic2 += 2.0 * (a2 * ic1 + a3 * v3)
			ic1 = 2.0 * v1 - ic1
			e += de
			b[j + sh] += e * v1
		g *= gk
		k = kend
	return b


## A tone that glides (exponentially) from f0 to f1 over its length, with vibrato, linear attack/release and
## a little 2nd/3rd harmonic: whistles, whines, beeps.
static func tone(b: PackedFloat32Array, rate: int, at: float, dur: float, gain: float, f0: float, f1: float,
		attack: float, release: float, h2: float = 0.0, h3: float = 0.0, vib_hz: float = 0.0,
		vib: float = 0.0) -> PackedFloat32Array:
	var i0 := int(at * rate)
	var count := mini(int(dur * rate), b.size() - i0)
	if count <= 0 or i0 < 0:
		return b
	var w := TAU * f0 / rate
	var wk := pow(f1 / f0, 1.0 / count)
	var vw := TAU * vib_hz / rate
	var vp := 0.0
	var ph := 0.0
	var na := maxi(1, int(attack * rate))
	var nr := maxi(1, int(release * rate))
	var ia := 1.0 / na
	var ir := 1.0 / nr
	var norm := gain / (1.0 + h2 + h3)
	for k in count:
		vp += vw
		ph += w * (1.0 + vib * sin(vp))
		w *= wk
		var e := 1.0
		if k < na:
			e = k * ia
		var rem := count - k
		if rem < nr:
			e *= rem * ir
		var s := sin(ph)
		if h2 != 0.0:
			s += h2 * sin(2.0 * ph)
		if h3 != 0.0:
			s += h3 * sin(3.0 * ph)
		b[i0 + k] += norm * e * s
	return b


## Sparse crackles: `count` tiny noise clicks between at and at+dur, more of them early (fade > 0) and
## quieter later: dirt raining down, debris, fire, sparks, gravel. grain = click length (s), lp = brightness.
static func crackle(b: PackedFloat32Array, rate: int, at: float, dur: float, gain: float, count: int,
		grain: float, lp: float, rng: RandomNumberGenerator, fade: float = 1.0) -> PackedFloat32Array:
	var c := pole(lp, rate)
	var g0 := gain * clampf(sqrt(rate / (2.2 * maxf(lp, 50.0))), 1.0, 12.0)
	var nz := noise
	var n := b.size()
	for e in count:
		var u := pow(rng.randf(), 1.0 + fade)
		var i0 := int((at + dur * u) * rate)
		if i0 < 0 or i0 >= n:
			continue
		var a := g0 * rng.randf_range(0.2, 1.0) * (1.0 - 0.75 * u)
		var gl := maxi(4, int(grain * rate * rng.randf_range(0.5, 1.6)))
		var dk := exp(-5.0 / gl)
		var amp := a
		var y := 0.0
		var cnt := mini(gl, n - i0)
		var off := _off(rng, cnt)
		var sh := i0 - off
		for j in range(off, off + cnt):
			y += c * (nz[j] - y)
			b[j + sh] += amp * y
			amp *= dk
	return b


## Echo off hills and buildings: the sound comes back after `delay` s, `fb` as loud and darker (low-pass lp)
## each time. It feeds back, so one call makes a whole fading row of echoes.
static func echo(b: PackedFloat32Array, rate: int, delay: float, fb: float, lp: float) -> PackedFloat32Array:
	var d := maxi(1, int(delay * rate))
	var c := pole(lp, rate)
	var y := 0.0
	for i in range(d, b.size()):
		y += c * (b[i - d] - y)
		b[i] += fb * y
	return b


## Low-pass (1 or 2 poles) over the whole buffer.
static func lowpass(b: PackedFloat32Array, rate: int, fc: float, poles: int = 1) -> PackedFloat32Array:
	var c := pole(fc, rate)
	var y1 := 0.0
	var y2 := 0.0
	if poles >= 2:
		for i in b.size():
			y1 += c * (b[i] - y1)
			y2 += c * (y1 - y2)
			b[i] = y2
	else:
		for i in b.size():
			y1 += c * (b[i] - y1)
			b[i] = y1
	return b


## One-pole high-pass over the whole buffer.
static func highpass(b: PackedFloat32Array, rate: int, fc: float) -> PackedFloat32Array:
	var c := pole(fc, rate)
	var y := 0.0
	for i in b.size():
		y += c * (b[i] - y)
		b[i] -= y
	return b


## Multiplies the buffer by a piecewise-linear envelope: pts = [t0, v0, t1, v1, ...] (seconds, gain).
## Before the first point the first value holds, after the last point the last value holds.
static func env(b: PackedFloat32Array, rate: int, pts: PackedFloat32Array) -> PackedFloat32Array:
	var n := b.size()
	var v := pts[1]
	for i in mini(n, int(pts[0] * rate)):
		b[i] *= v
	for p in range(0, pts.size() - 2, 2):
		var ia := maxi(0, int(pts[p] * rate))
		var ib := mini(n, int(pts[p + 2] * rate))
		if ib <= ia:
			continue
		v = pts[p + 1]
		var dv := (pts[p + 3] - v) / (ib - ia)
		for i in range(ia, ib):
			b[i] *= v
			v += dv
	v = pts[pts.size() - 1]
	for i in range(maxi(0, int(pts[pts.size() - 2] * rate)), n):
		b[i] *= v
	return b


## Adds `src` into `b` at time `at`, times gain.
static func mix(b: PackedFloat32Array, src: PackedFloat32Array, rate: int, at: float, gain: float) -> PackedFloat32Array:
	var i0 := int(at * rate)
	if i0 < 0:
		return b
	for k in mini(src.size(), b.size() - i0):
		b[i0 + k] += gain * src[k]
	return b


## Soft clipping (tanh) after scaling the peak to 1: `amount` 1 = gentle, 4 = squashed and punchy.
static func drive(b: PackedFloat32Array, amount: float) -> PackedFloat32Array:
	var pk := peak(b)
	if pk < 1e-9:
		return b
	var g := amount / pk
	var o := 1.0 / tanh(amount)
	for i in b.size():
		b[i] = tanh(g * b[i]) * o
	return b


## Scales the buffer so its peak is `target` (no other change).
static func normalize(b: PackedFloat32Array, target: float = 1.0) -> PackedFloat32Array:
	var pk := peak(b)
	if pk < 1e-9:
		return b
	var sc := target / pk
	for i in b.size():
		b[i] *= sc
	return b


## The largest absolute sample.
static func peak(b: PackedFloat32Array) -> float:
	var pk := 0.0
	for i in b.size():
		var x := b[i]
		if x > pk:
			pk = x
		elif -x > pk:
			pk = -x
	return pk


## Last step for every one-shot: removes DC (high-pass at dc_hz), cuts the silent tail (below -70 dB),
## soft-clips (tanh, `drv` 1 = gentle .. 4 = squashed and punchy; 0 = none), scales the peak to `target`
## and fades the last 12 ms to zero. Two passes over the buffer.
static func finish(b: PackedFloat32Array, rate: int, target: float = 0.89, drv: float = 0.0,
		dc_hz: float = 18.0) -> PackedFloat32Array:
	var n := b.size()
	var r := 1.0 - TAU * dc_hz / rate
	var x1 := 0.0
	var y := 0.0
	var pk := 0.0
	for i in n:
		var x := b[i]
		y = x - x1 + r * y
		x1 = x
		b[i] = y
		if y > pk:
			pk = y
		elif -y > pk:
			pk = -y
	if pk < 1e-9:
		return b
	var lim := pk * 0.0003
	var end := n
	while end > 1 and absf(b[end - 1]) < lim:
		end -= 1
	end = mini(n, end + int(0.004 * rate))
	b.resize(end)
	if drv > 0.0:
		var g := drv / pk
		var o := target / tanh(drv)
		for i in end:
			b[i] = tanh(g * b[i]) * o
	else:
		var sc := target / pk
		for i in end:
			b[i] *= sc
	var nf := mini(end, int(0.012 * rate))
	for k in nf:
		b[end - nf + k] *= 1.0 - float(k + 1) / nf
	return b


# ------------------------------------------------------------------ loops (no seam: everything wraps around)

## A slice of the noise table as a loop of n samples (white noise has no seam to worry about).
static func noise_loop(n: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var off := rng.randi() % (NOISE_SIZE - n)
	return noise.slice(off, off + n)


## Low-pass a loop: the filter runs round twice so its end flows into its start.
static func lowpass_loop(b: PackedFloat32Array, rate: int, fc: float, poles: int = 1) -> PackedFloat32Array:
	var c := pole(fc, rate)
	var n := b.size()
	var y1 := 0.0
	var y2 := 0.0
	for i in n:
		y1 += c * (b[i] - y1)
		y2 += c * (y1 - y2)
	if poles >= 2:
		for i in n:
			y1 += c * (b[i] - y1)
			y2 += c * (y1 - y2)
			b[i] = y2
	else:
		for i in n:
			y1 += c * (b[i] - y1)
			b[i] = y1
	return b


## High-pass a loop (one pole), running round twice like lowpass_loop.
static func highpass_loop(b: PackedFloat32Array, rate: int, fc: float) -> PackedFloat32Array:
	var c := pole(fc, rate)
	var n := b.size()
	var y := 0.0
	for i in n:
		y += c * (b[i] - y)
	for i in n:
		y += c * (b[i] - y)
		b[i] -= y
	return b


## Adds a resonance (band-pass at fc, quality q) on top of a loop: exhaust pipes, rotor body, motor housing.
static func resonate_loop(b: PackedFloat32Array, rate: int, fc: float, q: float, amount: float) -> PackedFloat32Array:
	var g := tan(PI * minf(fc, rate * 0.45) / rate)
	var kq := 1.0 / q
	var a1 := 1.0 / (1.0 + g * (g + kq))
	var a2 := g * a1
	var a3 := g * a2
	var n := b.size()
	var ic1 := 0.0
	var ic2 := 0.0
	for i in n:
		var v3 := b[i] - ic2
		var v1 := a1 * ic1 + a2 * v3
		var v2 := ic2 + a2 * ic1 + a3 * v3
		ic1 = 2.0 * v1 - ic1
		ic2 = 2.0 * v2 - ic2
	var m := amount * kq
	for i in n:
		var v3 := b[i] - ic2
		var v1 := a1 * ic1 + a2 * v3
		var v2 := ic2 + a2 * ic1 + a3 * v3
		ic1 = 2.0 * v1 - ic1
		ic2 = 2.0 * v2 - ic2
		b[i] += m * v1
	return b


## Adds src into a loop at sample `pos`, wrapping past the end back to the start.
static func add_wrapped(b: PackedFloat32Array, src: PackedFloat32Array, pos: int, gain: float) -> PackedFloat32Array:
	var n := b.size()
	var j := posmod(pos, n)
	for k in src.size():
		b[j] += gain * src[k]
		j += 1
		if j >= n:
			j = 0
	return b


## Whole cycles: the nearest frequency to f that fits a loop of n samples exactly.
static func fit(f: float, n: int, rate: int) -> float:
	return maxf(1.0, roundf(f * n / rate)) * rate / n


## Adds a steady tone to a loop (frequency rounded to whole cycles), with optional harmonics and a slow wobble.
static func sine_loop(b: PackedFloat32Array, rate: int, f: float, gain: float, h2: float = 0.0, h3: float = 0.0,
		wob_hz: float = 0.0, wob: float = 0.0) -> PackedFloat32Array:
	var n := b.size()
	var w := TAU * fit(f, n, rate) / rate
	var ww := TAU * fit(maxf(wob_hz, 0.01), n, rate) / rate
	# frequency wobble of +-wob (a fraction) = a phase swing that returns to the same place every loop
	var wa := wob * f / maxf(wob_hz, 0.01)
	for i in n:
		var ph := w * i + wa * sin(ww * i)
		var s := sin(ph)
		if h2 != 0.0:
			s += h2 * sin(2.0 * ph)
		if h3 != 0.0:
			s += h3 * sin(3.0 * ph)
		b[i] += gain * s
	return b


## Multiplies a loop by 1 + depth*sin() at a whole number of cycles (throb, flutter, rotor beat).
static func am_loop(b: PackedFloat32Array, rate: int, f: float, depth: float, phase: float = 0.0) -> PackedFloat32Array:
	var n := b.size()
	var w := TAU * fit(f, n, rate) / rate
	for i in n:
		b[i] *= 1.0 + depth * sin(w * i + phase)
	return b


## Last step for a loop: removes the mean (exact for a loop) and scales the peak to `target`. Two passes.
static func finish_loop(b: PackedFloat32Array, target: float = 0.8) -> PackedFloat32Array:
	var n := b.size()
	var sum := 0.0
	var hi := -1e9
	var lo := 1e9
	for i in n:
		var x := b[i]
		sum += x
		if x > hi:
			hi = x
		if x < lo:
			lo = x
	var m := sum / n
	var pk := maxf(hi - m, m - lo)
	if pk < 1e-9:
		return b
	var sc := target / pk
	for i in n:
		b[i] = (b[i] - m) * sc
	return b


## Soft-clips a loop in place (tanh), keeping its peak: grit and growl.
static func drive_loop(b: PackedFloat32Array, amount: float) -> PackedFloat32Array:
	return drive(b, amount)


# ------------------------------------------------------------------ to Godot

## Turns samples into a 16-bit mono AudioStreamWAV (the conversion runs in the engine, not in GDScript).
## A loop gets PAD wrapped samples before and after, so the resampler never reads past its ends.
static func to_wav(b: PackedFloat32Array, rate: int, loop: bool = false) -> AudioStreamWAV:
	var src := b
	if loop:
		var n := b.size()
		src = b.slice(n - PAD, n)
		src.append_array(b)
		src.append_array(b.slice(0, PAD))
	var data := src.to_byte_array()
	var h := PackedByteArray()
	h.resize(44)
	h.encode_u32(0, 0x46464952)          # "RIFF"
	h.encode_u32(4, 36 + data.size())
	h.encode_u32(8, 0x45564157)          # "WAVE"
	h.encode_u32(12, 0x20746d66)         # "fmt "
	h.encode_u32(16, 16)
	h.encode_u16(20, 3)                  # IEEE float
	h.encode_u16(22, 1)                  # mono
	h.encode_u32(24, rate)
	h.encode_u32(28, rate * 4)
	h.encode_u16(32, 4)
	h.encode_u16(34, 32)
	h.encode_u32(36, 0x61746164)         # "data"
	h.encode_u32(40, data.size())
	h.append_array(data)
	var w := AudioStreamWAV.load_from_buffer(h, {
		"force/8_bit": false, "force/mono": false, "force/max_rate": false, "force/max_rate_hz": 44100,
		"edit/trim": false, "edit/normalize": false, "edit/loop_mode": 0, "edit/loop_begin": 0,
		"edit/loop_end": -1, "compress/mode": 0})
	if w and loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = PAD
		w.loop_end = PAD + b.size()
	return w
