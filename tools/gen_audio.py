#!/usr/bin/env python3
"""
SQUISH - procedural audio generator.

Synthesises every sound effect and every music loop of the game from scratch (numpy only; ffmpeg is used
just to encode OGG Vorbis). All material is original and royalty-free.

    python3 tools/gen_audio.py                 # everything
    python3 tools/gen_audio.py sfx             # only sound effects
    python3 tools/gen_audio.py music [names]   # only (some) music loops

SFX:   44.1 kHz, 16-bit, mono WAV, peak-normalised to -3 dBFS, faded in/out (no clicks).
Music: 44.1 kHz stereo OGG Vorbis ~96 kbps, seamless loops. Each song is rendered with a tail of two bars;
       the tail (note releases, delay and reverb) is folded back onto the start so the end flows into the
       beginning exactly like the song playing in a circle.
"""
import math
import os
import subprocess
import sys
import tempfile
import wave

import numpy as np

SR = 44100
TAU = 2.0 * np.pi
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SFX_DIR = os.path.join(ROOT, "assets", "audio", "sfx")
MUSIC_DIR = os.path.join(ROOT, "assets", "audio", "music")


# =========================================================================================== primitives

def ns(sec):
	return max(1, int(round(sec * SR)))


def tv(n):
	return np.arange(n) / SR


_PC = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def midi_of(name):
	s = name.strip()
	pc = _PC[s[0].upper()]
	i = 1
	while i < len(s) and s[i] in "#b":
		pc += 1 if s[i] == "#" else -1
		i += 1
	return pc + 12 * (int(s[i:]) + 1)


def mtof(m):
	return 440.0 * 2.0 ** ((m - 69.0) / 12.0)


def hz(name):
	return mtof(midi_of(name))


def as_arr(v, n):
	a = np.asarray(v, dtype=np.float64)
	if a.ndim == 0:
		return np.full(n, float(a))
	if len(a) >= n:
		return a[:n]
	return np.pad(a, (0, n - len(a)), mode="edge")


def phase(freq, n, ph0=0.0):
	f = as_arr(freq, n)
	ph = np.empty(n)
	ph[0] = 0.0
	if n > 1:
		np.cumsum(f[:-1], out=ph[1:])
	return ph / SR + ph0


def osc(freq, n, ph0=0.0):
	return np.sin(TAU * phase(freq, n, ph0))


def glide(f0, f1, n, shape=1.0):
	"""Exponential (musical) glide from f0 to f1; shape < 1 = fast start."""
	x = np.linspace(0.0, 1.0, n) ** shape
	return f0 * (f1 / f0) ** x


def env_exp(n, tau, a=0.002):
	t = tv(n)
	e = np.exp(-t / max(tau, 1e-5))
	if a > 0:
		e *= np.sin(0.5 * np.pi * np.clip(t / a, 0.0, 1.0))
	return e


def env_adsr(n, a, d, s, r, gate):
	t = tv(n)
	a = max(a, 1e-4)
	e = np.where(t < a, np.sin(0.5 * np.pi * np.clip(t / a, 0, 1)), s + (1.0 - s) * np.exp(-(t - a) / max(d, 1e-4)))
	if gate < a:
		g_level = math.sin(0.5 * math.pi * gate / a)
	else:
		g_level = s + (1.0 - s) * math.exp(-(gate - a) / max(d, 1e-4))
	rel = t >= gate
	e[rel] = g_level * np.exp(-(t[rel] - gate) / max(r, 1e-4))
	return e


def env_hump(n, peak_frac=0.4, p=1.5):
	x = np.linspace(0.0, 1.0, n)
	up = np.clip(x / peak_frac, 0, 1)
	down = np.clip((1 - x) / (1 - peak_frac), 0, 1)
	return (np.sin(0.5 * np.pi * np.minimum(up, down))) ** p


def fades(x, fi=0.001, fo=0.01):
	n = x.shape[-1]
	a = min(ns(fi), n // 2)
	b = min(ns(fo), n // 2)
	if a > 0:
		x[..., :a] *= 0.5 - 0.5 * np.cos(np.pi * np.arange(a) / a)
	if b > 0:
		x[..., -b:] *= 0.5 + 0.5 * np.cos(np.pi * np.arange(1, b + 1) / b)
	return x


def svf(x, fc, q=0.707, mode="lp"):
	"""Zero-delay-feedback state variable filter (time-varying cutoff allowed). bp has unity peak gain."""
	n = len(x)
	fcs = np.clip(as_arr(fc, n), 12.0, SR * 0.46)
	g = np.tan(np.pi * fcs / SR)
	k = 1.0 / q
	a1 = 1.0 / (1.0 + g * (g + k))
	a2 = g * a1
	a3 = g * a2
	xs = x.tolist()
	A1 = a1.tolist()
	A2 = a2.tolist()
	A3 = a3.tolist()
	out = [0.0] * n
	ic1 = 0.0
	ic2 = 0.0
	if mode == "lp":
		for i in range(n):
			v3 = xs[i] - ic2
			v1 = A1[i] * ic1 + A2[i] * v3
			v2 = ic2 + A2[i] * ic1 + A3[i] * v3
			ic1 = 2.0 * v1 - ic1
			ic2 = 2.0 * v2 - ic2
			out[i] = v2
	elif mode == "bp":
		for i in range(n):
			v3 = xs[i] - ic2
			v1 = A1[i] * ic1 + A2[i] * v3
			v2 = ic2 + A2[i] * ic1 + A3[i] * v3
			ic1 = 2.0 * v1 - ic1
			ic2 = 2.0 * v2 - ic2
			out[i] = v1 * k
	else:
		for i in range(n):
			v0 = xs[i]
			v3 = v0 - ic2
			v1 = A1[i] * ic1 + A2[i] * v3
			v2 = ic2 + A2[i] * ic1 + A3[i] * v3
			ic1 = 2.0 * v1 - ic1
			ic2 = 2.0 * v2 - ic2
			out[i] = v0 - k * v1 - v2
	return np.array(out)


def svf2(x, fc, q=0.707, mode="lp"):
	if x.ndim == 1:
		return svf(x, fc, q, mode)
	return np.stack([svf(x[c], fc, q, mode) for c in range(x.shape[0])])


def svf_circ(x, fc, q=0.707, mode="lp", pad=8192):
	"""Filter a loop circularly (for seamless textures)."""
	p = min(pad, len(x))
	y = svf(np.concatenate([x[-p:], x]), fc, q, mode)
	return y[p:]


def norm_peak(x, db=-3.0):
	p = np.max(np.abs(x))
	if p < 1e-9:
		return x
	return x * (10 ** (db / 20.0) / p)


def place(buf, sig, at, gain=1.0):
	"""Mix `sig` into `buf` at time `at`; the placed part always ends with a short fade (never clicks)."""
	i = int(round(at * SR))
	if i >= buf.shape[-1] or i < 0:
		return
	m = min(sig.shape[-1], buf.shape[-1] - i)
	fo = min(0.02, 0.15 * m / SR) if m == sig.shape[-1] else 0.03
	part = fades(np.array(sig[..., :m], dtype=np.float64), 0.0, fo)
	buf[..., i:i + m] += part * gain


# ---------------------------------------------------------------------------------- band-limited tables

TBL = 2048
_TABLES = {}


def _table(kind, nh, ratio):
	key = (kind, nh, ratio)
	tab = _TABLES.get(key)
	if tab is not None:
		return tab
	k = np.arange(1, nh + 1, dtype=np.float64)
	if kind == "saw":
		a = 1.0 / k
	elif kind == "square":
		a = np.where(k % 2 == 1, 1.0 / k, 0.0)
	elif kind == "tri":
		a = np.where(k % 2 == 1, 1.0 / k ** 2, 0.0) * np.where(((k - 1) // 2) % 2 == 0, 1.0, -1.0)
	elif kind == "pulse":
		a = np.sin(np.pi * k * 0.25) / k
	else:
		raise ValueError(kind)
	a = a / np.sqrt(1.0 + (k / ratio) ** 4)
	ph = np.arange(TBL) / TBL
	tab = a @ np.sin(TAU * np.outer(k, ph))
	tab /= max(1e-9, np.max(np.abs(tab)))
	_TABLES[key] = tab
	return tab


def wt(kind, freq, n, cutoff=8000.0, ph0=0.0):
	"""Band-limited wavetable oscillator with a soft 2-pole style rolloff at `cutoff` Hz."""
	f = as_arr(freq, n)
	fmax = max(20.0, float(np.max(f)))
	f0 = max(20.0, float(np.median(f)))
	nh = int(max(1, min(96, (SR * 0.45) / fmax)))
	r = max(cutoff / f0, 0.6)
	r = 2.0 ** (round(math.log2(r) * 6) / 6.0)
	tab = _table(kind, nh, r)
	p = (phase(f, n, ph0) % 1.0) * TBL
	i0 = p.astype(np.int64)
	fr = p - i0
	i1 = (i0 + 1) % TBL
	return tab[i0 % TBL] * (1.0 - fr) + tab[i1] * fr


def wt_env(kind, freq, n, c_lo, c_hi, env, ph0=0.0):
	"""Filter-envelope approximation: coherent crossfade between a dark and a bright table."""
	e = np.clip(as_arr(env, n), 0, 1)
	return wt(kind, freq, n, c_lo, ph0) * (1 - e) + wt(kind, freq, n, c_hi, ph0) * e


def fm(fc, n, ratio, index, ph0=0.0):
	f = as_arr(fc, n)
	mod = np.sin(TAU * phase(f * ratio, n)) * as_arr(index, n)
	return np.sin(TAU * phase(f, n, ph0) + mod)


def ks(freq, n, t60=1.0, bright=0.6, rng=None, pick=0.5):
	"""Karplus-Strong plucked string, vectorised per period, resampled for exact tuning."""
	rng = rng or np.random.default_rng(1)
	P = max(3, int(SR / freq))
	s = 0.5
	fa = SR / (P + (1.0 - s))
	m = int(n * freq / fa) + P + 4
	exc = rng.uniform(-1.0, 1.0, P)
	cut = freq * (1.5 + 18.0 * bright)
	exc = svf(np.tile(exc, 3), min(cut, SR * 0.45), 0.6)[-P:]
	# pick position comb (removes some harmonics -> more natural)
	d = max(1, int(P * pick * 0.25))
	exc = exc - np.roll(exc, d) * 0.5
	exc -= exc.mean()
	exc /= max(1e-9, np.max(np.abs(exc)))
	y = np.zeros(m + 1)
	y[1:P + 1] = exc
	dec = 10.0 ** (-3.0 / (max(t60, 0.02) * fa))
	pos = P + 1
	while pos < m + 1:
		end = min(pos + P, m + 1)
		y[pos:end] = dec * (s * y[pos - P:end - P] + (1 - s) * y[pos - P - 1:end - P - 1])
		pos = end
	y = y[1:]
	src = np.arange(n) * (freq / fa)
	return np.interp(src, np.arange(len(y)), y)


def pan2(sig, pan=0.0, gain=1.0):
	a = (np.clip(pan, -1, 1) + 1.0) * np.pi / 4.0
	if sig.ndim == 1:
		return np.stack([sig * math.cos(a) * gain, sig * math.sin(a) * gain]) * math.sqrt(2.0)
	if pan == 0:
		return sig * gain
	return np.stack([sig[0] * math.cos(a) * math.sqrt(2.0), sig[1] * math.sin(a) * math.sqrt(2.0)]) * gain


def fft_conv(x, ir):
	n = len(x) + len(ir) - 1
	nfft = 1 << (n - 1).bit_length()
	y = np.fft.irfft(np.fft.rfft(x, nfft) * np.fft.rfft(ir, nfft), nfft)
	return y[:len(x)]


def make_ir(rt60=2.0, dur=None, damp=5200.0, pre=0.012, seed=7, stereo=True, er=True):
	dur = dur or min(rt60 * 1.05, 3.2)
	n = ns(dur)
	t = tv(n)
	rng = np.random.default_rng(seed)
	chans = 2 if stereo else 1
	out = np.zeros((chans, n + ns(pre)))
	for c in range(chans):
		nz = rng.standard_normal(n)
		lo = svf(nz, damp, 0.6)
		hi = nz - lo
		e1 = 10 ** (-3 * t / rt60)
		e2 = 10 ** (-3 * t / (rt60 * 0.35))
		ir = lo * e1 + hi * e2 * 0.5
		ir *= np.clip(t / 0.01, 0, 1) ** 2
		if er:
			for k in range(7):
				p = ns(rng.uniform(0.003, 0.04))
				ir[p:p + 24] += rng.uniform(-1, 1) * 0.5 * (1 - k / 9) * np.hanning(24)
		out[c, ns(pre):] = ir
	out /= np.sqrt(np.sum(out ** 2) / chans)
	return out if stereo else out[0]


# ===================================================================================== sound-effect kit

def sparkle(n, rng, count=14, t0=0.0, t1=0.5, fmin=3500, fmax=8000, amp=0.25):
	out = np.zeros(n)
	for _ in range(count):
		at = rng.uniform(t0, t1)
		f = rng.uniform(fmin, fmax)
		gn = ns(rng.uniform(0.03, 0.08))
		g = osc(f, gn) * env_exp(gn, rng.uniform(0.01, 0.025), a=0.0015)
		place(out, g, at, amp * rng.uniform(0.4, 1.0))
	return out


def mallet(f, n, bright=1.0, tau=None):
	"""Vibraphone/marimba-like bar: clean fundamental, tuned overtones, soft mallet thump."""
	t = tv(n)
	tau = tau or float(np.clip(0.55 * (262.0 / f) ** 0.45, 0.12, 0.9))
	x = np.sin(TAU * f * t) * np.exp(-t / tau)
	for mult, amp, tm in ((4.0, 0.30, 0.22), (10.0, 0.08, 0.06), (2.0, 0.10, 0.5)):
		if f * mult < SR * 0.45:
			x += bright * amp * np.sin(TAU * f * mult * t + 0.3) * np.exp(-t / (tau * tm))
	x *= np.sin(0.5 * np.pi * np.clip(t / 0.0015, 0, 1))
	nz = np.random.default_rng(int(f)).standard_normal(n)
	x += svf(nz, 2200, 0.7) * np.exp(-t / 0.004) * 0.12 * bright
	return x


def bell(f, n, ratio=2.0, index=1.6, tau=0.4, itau=None, a=0.0015):
	t = tv(n)
	itau = itau or tau * 0.35
	x = fm(f, n, ratio, index * np.exp(-t / itau) + 0.15)
	return x * env_exp(n, tau, a=a)


def coin(f, n, tau=0.13):
	t = tv(n)
	x = np.sin(TAU * f * t) + 0.55 * np.sin(TAU * f * 1.502 * t + 1.0) * np.exp(-t / (tau * 0.6))
	x += 0.25 * np.sin(TAU * f * 2.73 * t) * np.exp(-t / (tau * 0.25))
	return x * env_exp(n, tau, a=0.0008)


def rounded(x, k=2.5):
	return np.tanh(k * x) / np.tanh(k)


def finish(x, rev=0.0, rt=0.45, hp=35.0, db=-3.0, fo=0.015, seed=3, tail_db=-50.0, max_len=1.15):
	x = fades(svf(x, hp, 0.7, "hp"), 0.0, 0.03)
	if rev > 0:
		ir = make_ir(rt, dur=rt * 1.1, damp=6000, pre=0.006, seed=seed, stereo=False, er=False)
		wet = fft_conv(np.concatenate([x, np.zeros(len(ir))]), ir)
		dry = np.concatenate([x, np.zeros(len(ir))])
		x = dry + wet * rev * (np.max(np.abs(dry)) / max(1e-9, np.max(np.abs(wet))))
	# trim the silent tail
	thr = np.max(np.abs(x)) * 10 ** (tail_db / 20.0)
	idx = np.nonzero(np.abs(x) > thr)[0]
	if len(idx):
		x = x[:min(len(x), idx[-1] + ns(0.01))]
	if len(x) > ns(max_len):
		x = x[:ns(max_len)]
		fo = max(fo, 0.25)
	x = fades(x.copy(), 0.0008, fo)
	return norm_peak(x, db)


# -------------------------------------------------------------------------------------- the sounds

def s_squish(v):
	rng = np.random.default_rng(100 + v)
	n = ns(0.3)
	t = tv(n)
	nz = rng.standard_normal(n)
	wob = 1.0 + 0.28 * np.sin(TAU * rng.uniform(20, 30) * t + rng.uniform(0, 6))
	fc = glide(rng.uniform(1600, 2200), rng.uniform(360, 480), n, 0.55) * wob
	body = svf(nz, fc, 4.5, "bp") * env_exp(n, 0.055, a=0.005)
	f = glide(rng.uniform(290, 350), rng.uniform(140, 175), n, 0.65) * (1 + 0.07 * np.sin(TAU * 27 * t))
	tone = rounded(osc(f, n), 3.0)
	tone = svf(tone, glide(1500, 520, n, 0.7), 2.8, "bp") + 0.55 * osc(f, n)
	tone *= env_exp(n, 0.07, a=0.006)
	out = 0.6 * body + 0.75 * tone
	bn = ns(0.06)
	bub = osc(glide(rng.uniform(420, 520), rng.uniform(1000, 1300), bn, 0.5), bn) * env_exp(bn, 0.014, a=0.002)
	place(out, bub, 0.045 + rng.uniform(0, 0.035), 0.32)
	return finish(out, rev=0.08)


def s_stretch():
	rng = np.random.default_rng(7)
	n = ns(0.5)
	t = tv(n)
	jit = 1.0 + 0.05 * svf(rng.standard_normal(n), 25.0, 0.7) * 8.0
	f0 = glide(92, 150, n, 0.9) * jit
	src = wt("saw", f0, n, 5000)
	creak = svf(src, glide(650, 1500, n) * (1 + 0.22 * np.sin(TAU * 8.5 * t)), 6.0, "bp")
	sq = osc(glide(560, 940, n, 0.9) * (1 + 0.025 * np.sin(TAU * 6.5 * t)), n)
	sq = svf(rounded(sq, 1.8), 1800, 1.2, "bp")
	amp = env_adsr(n, 0.04, 0.2, 0.75, 0.08, 0.38) * (1.0 + 0.3 * np.sin(TAU * 21 * t))
	out = (creak * 0.85 + sq * 0.22) * amp
	return finish(out, rev=0.06)


def s_bounce():
	n = ns(0.36)
	t = tv(n)
	f = (520 - 270 * np.exp(-t / 0.018)) * (1 + 0.09 * np.sin(TAU * 15 * t) * np.exp(-t / 0.09))
	x = rounded(osc(f, n), 1.6) * env_exp(n, 0.085, a=0.002)
	tn = ns(0.12)
	th = osc(glide(140, 65, tn, 0.5), tn) * env_exp(tn, 0.035, a=0.001)
	out = x * 0.8
	place(out, th, 0.0, 0.7)
	return finish(out, rev=0.07)


def s_boing():
	n = ns(0.75)
	t = tv(n)
	f = (330 - 195 * np.exp(-t / 0.022)) * (1 + 0.13 * np.sin(TAU * 11.5 * t) * np.exp(-t / 0.25))
	idx = 2.2 * np.exp(-t / 0.12) + 0.4
	x = fm(f, n, 1.0, idx)
	x = 0.65 * x + 0.5 * svf(rounded(osc(f, n), 3.5), 1300, 2.0, "bp")
	x *= env_exp(n, 0.22, a=0.003)
	tn = ns(0.1)
	th = osc(glide(160, 80, tn, 0.5), tn) * env_exp(tn, 0.03, a=0.001)
	place(x, th, 0.0, 0.5)
	return finish(x, rev=0.08)


def s_wall():
	rng = np.random.default_rng(11)
	n = ns(0.22)
	t = tv(n)
	th = osc(glide(170, 68, n, 0.5), n) * env_exp(n, 0.05, a=0.0015)
	slap = svf(rng.standard_normal(n), 1100, 0.8) * env_exp(n, 0.018, a=0.001)
	sq = svf(rng.standard_normal(n), glide(1200, 500, n), 3.5, "bp") * env_exp(n, 0.035, a=0.003)
	return finish(th * 0.9 + slap * 0.55 + sq * 0.35, rev=0.05)


def s_collect(v):
	rng = np.random.default_rng(200 + v)
	n = ns(0.42)
	t = tv(n)
	out = np.zeros(n)
	bn = ns(0.08)
	blip = osc(glide(rng.uniform(480, 580), rng.uniform(1150, 1400), bn, 0.45), bn) * env_exp(bn, 0.035, a=0.0015)
	place(out, blip, 0.0, 0.55)
	f = hz("A5")
	pn = ns(0.4)
	pl = fm(f, pn, 2.0, 1.7 * np.exp(-tv(pn) / 0.045) + 0.2) * env_exp(pn, 0.15 + 0.02 * v, a=0.0015)
	pl += 0.28 * osc(f * 2, pn) * env_exp(pn, 0.06, a=0.001)
	place(out, pl, 0.018 + 0.004 * v, 0.75)
	pop = svf(rng.standard_normal(ns(0.02)), 3500, 0.7, "hp") * env_exp(ns(0.02), 0.003, a=0.0004)
	place(out, pop, 0.0, 0.25)
	return finish(out, rev=0.1)


def s_collect_rare():
	rng = np.random.default_rng(31)
	n = ns(1.0)
	out = np.zeros(n)
	for i, nm in enumerate(["E6", "G#6", "B6", "E7"]):
		bn = ns(0.7)
		b = bell(hz(nm), bn, ratio=2.0, index=1.4, tau=0.3 + 0.06 * i) + 0.25 * bell(hz(nm), bn, 5.4, 0.6, 0.08)
		place(out, b, 0.045 * i, 0.55 + 0.08 * i)
	bn = ns(0.08)
	place(out, osc(glide(600, 1500, bn, 0.5), bn) * env_exp(bn, 0.03), 0.0, 0.35)
	out += sparkle(n, rng, 18, 0.08, 0.6, 4000, 9000, 0.18)
	return finish(out, rev=0.22, rt=0.7)


def s_collect_multi():
	rng = np.random.default_rng(41)
	n = ns(0.85)
	t = tv(n)
	notes = [hz(x) for x in ("C5", "E5", "G5", "C6", "E6", "G6", "C7")]
	step = 0.05
	fseq = np.array([notes[min(int(tt / step), len(notes) - 1)] for tt in t])
	fseq = svf(fseq, 120.0, 0.7)  # portamento between steps
	lead = 0.5 * wt("square", fseq * 1.004, n, 4500) + 0.5 * wt("square", fseq * 0.996, n, 4500, 0.3)
	sweep = osc(glide(300, 1500, n, 0.8), n) * 0.35
	amp = env_adsr(n, 0.004, 0.3, 0.8, 0.12, 0.38)
	out = (lead * 0.55 + sweep) * amp
	out += sparkle(n, rng, 14, 0.25, 0.65, 5000, 9500, 0.2)
	return finish(out, rev=0.18, rt=0.6)


def s_collect_heart():
	n = ns(0.95)
	out = np.zeros(n)
	for at, nm, tau in ((0.0, "E5", 0.22), (0.12, "A5", 0.42)):
		f = hz(nm)
		k = ns(0.8)
		tt = tv(k)
		fr = f * (1 + 0.006 * np.sin(TAU * 5.5 * tt) * np.clip((tt - 0.08) / 0.15, 0, 1))
		x = 0.6 * wt("tri", fr, k, 3000) + 0.5 * osc(fr, k) + 0.22 * osc(fr * 0.5, k)
		x += 0.12 * bell(f * 2, k, 2.0, 0.8, 0.12)
		place(out, x * env_adsr(k, 0.008, tau, 0.0, 0.1, 0.7), at, 0.8)
	return finish(out, rev=0.2, rt=0.6)


def s_combo():
	n = ns(0.85)
	f = hz("C5")
	x = mallet(f, n, 1.0, tau=0.42)
	x += 0.18 * bell(f * 2, n, 3.0, 1.0, 0.18)
	return finish(x, rev=0.12, rt=0.55)


def s_combo_big():
	rng = np.random.default_rng(51)
	n = ns(1.35)
	t = tv(n)
	out = np.zeros(n)
	for i, nm in enumerate(["C5", "E5", "G5", "C6"]):
		place(out, mallet(hz(nm), ns(1.2), 1.0, tau=0.6), 0.018 * i, 0.5)
	place(out, bell(hz("C7"), ns(1.0), 2.0, 1.2, 0.35), 0.07, 0.3)
	place(out, bell(hz("G6"), ns(1.0), 2.0, 1.2, 0.3), 0.11, 0.22)
	tn = ns(0.5)
	place(out, osc(glide(130, 65, tn, 0.4), tn) * env_exp(tn, 0.16, a=0.002), 0.0, 0.7)
	sh = svf(rng.standard_normal(n), 6500, 0.7, "hp") * env_hump(n, 0.2, 2.0) * np.exp(-t / 0.5)
	out += sh * 0.12
	out += sparkle(n, rng, 22, 0.05, 0.9, 4000, 9500, 0.16)
	return finish(out, rev=0.22, rt=0.8, max_len=1.6)


def bloop(f0, f1, dur, tau):
	n = ns(dur)
	t = tv(n)
	f = glide(f0, f1, n, 0.45)
	x = rounded(osc(f, n), 2.0)
	x = 0.6 * x + 0.6 * svf(x, f * 2.2, 3.0, "bp")
	return x * env_exp(n, tau, a=0.003)


def s_split():
	rng = np.random.default_rng(61)
	n = ns(0.45)
	out = np.zeros(n)
	place(out, bloop(720, 330, 0.2, 0.05), 0.0, 0.8)
	place(out, bloop(900, 430, 0.2, 0.05), 0.095, 0.8)
	for at in (0.0, 0.095):
		pn = ns(0.015)
		place(out, svf(rng.standard_normal(pn), 2500, 0.7, "hp") * env_exp(pn, 0.003, 0.0004), at, 0.3)
	return finish(out, rev=0.1)


def s_merge():
	rng = np.random.default_rng(71)
	n = ns(0.6)
	out = np.zeros(n)
	sn = ns(0.27)
	st = tv(sn)
	slurp = svf(rng.standard_normal(sn), glide(300, 2300, sn, 1.3), 6.0, "bp")
	slurp *= (1 + 0.5 * np.sin(TAU * 34 * st)) * env_hump(sn, 0.75, 1.2)
	gur = rounded(osc(glide(210, 560, sn, 1.2) * (1 + 0.08 * np.sin(TAU * 29 * st)), sn), 2.0)
	gur *= env_hump(sn, 0.8, 1.0)
	place(out, slurp * 0.55 + gur * 0.45, 0.0)
	tn = ns(0.3)
	thunk = osc(glide(165, 58, tn, 0.45), tn) * env_exp(tn, 0.075, a=0.0015)
	thunk += svf(rng.standard_normal(tn), 900, 0.8) * env_exp(tn, 0.012, a=0.0008) * 0.6
	place(out, thunk, 0.245, 0.95)
	place(out, bloop(420, 240, 0.15, 0.04), 0.25, 0.4)
	return finish(out, rev=0.1)


def s_squeeze():
	n = ns(0.32)
	t = tv(n)
	f = glide(360, 820, n, 0.8) * (1 + 0.02 * np.sin(TAU * 13 * t))
	x = rounded(osc(f, n), 2.2)
	x = svf(x, glide(900, 2600, n), 3.0, "bp") * 0.8 + osc(f, n) * 0.35
	cr = svf(wt("saw", 115 * (1 + 0.04 * np.sin(TAU * 31 * t)), n, 4000), 1200, 5.0, "bp") * 0.4
	amp = env_adsr(n, 0.02, 0.15, 0.6, 0.05, 0.24)
	return finish((x + cr) * amp, rev=0.06)


def s_unsqueeze():
	rng = np.random.default_rng(81)
	n = ns(0.34)
	t = tv(n)
	f = glide(950, 330, n, 0.35)
	x = (0.7 * rounded(osc(f, n), 2.0) + 0.4 * osc(f, n)) * env_exp(n, 0.075, a=0.002)
	pn = ns(0.02)
	place(x, svf(rng.standard_normal(pn), 1800, 0.7, "hp") * env_exp(pn, 0.004, 0.0004), 0.0, 0.35)
	place(x, bloop(220, 120, 0.15, 0.05), 0.02, 0.45)
	return finish(x, rev=0.07)


def s_hit():
	rng = np.random.default_rng(91)
	n = ns(0.55)
	t = tv(n)
	sq = svf(rng.standard_normal(n), glide(1600, 240, n, 0.5), 3.0, "bp") * env_exp(n, 0.075, a=0.002)
	th = osc(120 * np.exp(-t / 0.06) + 44, n) * env_exp(n, 0.15, a=0.001)
	click = svf(rng.standard_normal(n), 2500, 0.7) * env_exp(n, 0.004, a=0.0003)
	crunch = svf(wt("saw", 88, n, 6000), 650, 2.0, "bp") * env_exp(n, 0.05, a=0.001)
	x = sq * 0.75 + th * 1.0 + click * 0.35 + crunch * 0.4
	x = rounded(x * 1.2, 1.8)
	return finish(x, rev=0.1)


def s_death():
	rng = np.random.default_rng(101)
	n = ns(1.15)
	t = tv(n)
	gn = ns(0.8)
	gt = tv(gn)
	vib = 1 + (0.02 + 0.09 * gt / 0.8) * np.sin(TAU * 8.5 * gt)
	f = glide(640, 105, gn, 0.75) * vib
	tone = rounded(osc(f, gn), 2.5)
	tone = svf(tone, glide(1700, 380, gn), 2.2, "bp") * 0.9 + osc(f, gn) * 0.4
	tone *= (1 + 0.35 * np.sin(TAU * 23 * gt)) * env_adsr(gn, 0.01, 0.6, 0.6, 0.06, 0.74)
	out = np.zeros(n)
	place(out, tone, 0.0, 0.8)
	place(out, bloop(380, 160, 0.22, 0.05), 0.74, 0.8)
	sn = ns(0.3)
	splat = svf(rng.standard_normal(sn), glide(1500, 300, sn), 1.2) * env_exp(sn, 0.07, a=0.001)
	place(out, splat, 0.75, 0.55)
	tn = ns(0.35)
	place(out, osc(glide(110, 45, tn, 0.4), tn) * env_exp(tn, 0.12, a=0.002), 0.75, 0.6)
	return finish(out, rev=0.16, rt=0.6)


def soft_lead(f, n, gate, vib=0.008, cut=2600, kind="square"):
	t = tv(n)
	fr = f * (1 + vib * np.sin(TAU * 5.6 * t) * np.clip((t - 0.1) / 0.2, 0, 1))
	x = 0.55 * wt(kind, fr, n, cut) + 0.45 * wt("tri", fr, n, 4000)
	return x * env_adsr(n, 0.01, 0.25, 0.7, 0.07, gate)


def s_game_over():
	n = ns(2.6)
	out = np.zeros(n)
	seq = [("G5", 0.0, 0.2), ("F#5", 0.24, 0.2), ("F5", 0.48, 0.2), ("E5", 0.74, 1.1)]
	for nm, at, d in seq:
		f = hz(nm)
		k = ns(d + 0.5)
		vib = 0.022 if d > 0.5 else 0.004
		place(out, soft_lead(f, k, d, vib, 2200) * 0.45, at)
		place(out, mallet(f, ns(0.9), 0.8), at, 0.5)
	for nm in ("C4", "E4", "G4", "C5"):
		k = ns(1.8)
		tt = tv(k)
		x = (0.6 * osc(hz(nm), k) + 0.4 * wt("tri", hz(nm) * 1.003, k, 2000)) * env_adsr(k, 0.18, 0.6, 0.6, 0.4, 1.2)
		place(out, x, 0.74, 0.16)
	place(out, bell(hz("E6"), ns(0.9), 2.0, 1.0, 0.3), 1.86, 0.28)
	place(out, bell(hz("C7"), ns(0.9), 2.0, 1.0, 0.3), 1.98, 0.18)
	return finish(out, rev=0.22, rt=0.8, fo=0.05, max_len=3.0)


def s_milestone():
	rng = np.random.default_rng(111)
	n = ns(1.0)
	out = np.zeros(n)
	for i, nm in enumerate(["C5", "E5", "G5", "C6"]):
		f = hz(nm)
		d = 0.06 if i < 3 else 0.35
		place(out, mallet(f, ns(0.9), 1.0), 0.062 * i, 0.6)
		place(out, soft_lead(f, ns(d + 0.4), d, 0.006, 3500), 0.062 * i, 0.25)
	place(out, bell(hz("G6"), ns(0.7), 2.0, 1.2, 0.25), 0.2, 0.25)
	out += sparkle(n, rng, 12, 0.18, 0.6, 4500, 9000, 0.15)
	return finish(out, rev=0.18, rt=0.6, max_len=1.3)


def brass(f, n, gate, bright=1.0):
	t = tv(n)
	env_f = np.clip(1.0 - np.exp(-t / 0.03), 0, 1) * (0.6 + 0.4 * np.exp(-t / 0.25))
	fr = f * (1 + 0.005 * np.sin(TAU * 5.2 * t) * np.clip((t - 0.15) / 0.2, 0, 1))
	x = 0.5 * wt_env("saw", fr * 1.003, n, 500, 4200 * bright, env_f) + 0.5 * wt_env("saw", fr * 0.997, n, 500, 4200 * bright, env_f, 0.4)
	return x * env_adsr(n, 0.02, 0.3, 0.75, 0.12, gate)


def s_new_best():
	rng = np.random.default_rng(121)
	n = ns(2.4)
	t = tv(n)
	out = np.zeros(n)
	seq = [("G4", 0.0, 0.08), ("G4", 0.12, 0.08), ("G4", 0.24, 0.08), ("C5", 0.36, 0.22), ("E5", 0.62, 0.1), ("G5", 0.76, 0.1)]
	for nm, at, d in seq:
		place(out, brass(hz(nm), ns(d + 0.4), d), at, 0.45)
		place(out, mallet(hz(nm) * 2, ns(0.6), 0.8), at, 0.18)
	for nm in ("C5", "E5", "G5", "C6"):
		place(out, brass(hz(nm), ns(1.6), 1.05, 1.1), 0.9, 0.28)
	for i, nm in enumerate(("C6", "E6", "G6", "C7")):
		place(out, bell(hz(nm), ns(1.0), 2.0, 1.2, 0.4), 0.9 + 0.04 * i, 0.16)
	tn = ns(0.6)
	place(out, osc(glide(110, 55, tn, 0.4), tn) * env_exp(tn, 0.2, a=0.002), 0.9, 0.55)
	cn = ns(1.4)
	cym = svf(rng.standard_normal(cn), 5500, 0.7, "hp") * env_exp(cn, 0.45, a=0.002)
	place(out, cym, 0.9, 0.1)
	out += sparkle(n, rng, 26, 0.9, 1.9, 4500, 9500, 0.12)
	return finish(out, rev=0.22, rt=0.9, fo=0.06, max_len=2.8)


def s_warning():
	n = ns(0.4)
	out = np.zeros(n)
	for at in (0.0, 0.17):
		k = ns(0.17)
		f = hz("B5")
		x = 0.75 * osc(f, k) + 0.25 * wt("tri", f * 2, k, 4000)
		x *= env_adsr(k, 0.012, 0.08, 0.7, 0.025, 0.09)
		place(out, x, at)
	return finish(out, rev=0.06)


def s_whoosh():
	rng = np.random.default_rng(131)
	n = ns(0.5)
	t = tv(n)
	x = rng.standard_normal(n)
	fc = np.where(t < 0.22, glide(400, 2600, n, 1.0), 2600 * (800 / 2600) ** np.clip((t - 0.22) / 0.28, 0, 1))
	y = svf(x, fc, 1.4, "bp") * 0.8 + svf(x, 5000, 0.7, "hp") * 0.08
	return finish(y * env_hump(n, 0.45, 1.6), rev=0.05, fo=0.03)


def s_safe_zone():
	rng = np.random.default_rng(141)
	n = ns(1.4)
	t = tv(n)
	out = np.zeros(n)
	for i, nm in enumerate(("C5", "E5", "G5", "B5", "D6")):
		f = hz(nm)
		x = 0.6 * osc(f * 1.002, n, rng.random()) + 0.4 * wt("tri", f * 0.998, n, 2500, rng.random())
		place(out, x * env_adsr(n, 0.32, 0.5, 0.55, 0.35, 0.65), 0.0, 0.2)
	br = svf(rng.standard_normal(n), 2600, 1.5, "bp") * env_adsr(n, 0.35, 0.4, 0.4, 0.3, 0.6)
	out += br * 0.12
	place(out, bell(hz("G6"), ns(0.8), 2.0, 0.8, 0.3, a=0.01), 0.28, 0.12)
	out += sparkle(n, rng, 10, 0.2, 0.9, 5000, 9000, 0.06)
	return finish(out, rev=0.3, rt=1.0, fo=0.08)


def s_spawn():
	rng = np.random.default_rng(151)
	n = ns(0.45)
	out = np.zeros(n)
	place(out, osc(glide(250, 900, ns(0.09), 0.5), ns(0.09)) * env_exp(ns(0.09), 0.045, 0.002), 0.0, 0.6)
	place(out, osc(glide(600, 1600, ns(0.1), 0.5), ns(0.1)) * env_exp(ns(0.1), 0.05, 0.002), 0.055, 0.45)
	pn = ns(0.02)
	place(out, svf(rng.standard_normal(pn), 2000, 0.7, "hp") * env_exp(pn, 0.004, 0.0004), 0.0, 0.3)
	out += sparkle(n, rng, 8, 0.06, 0.3, 5000, 9000, 0.14)
	return finish(out, rev=0.12)


def tick(f, dur=0.06, tau=0.012):
	n = ns(dur)
	x = osc(f, n) * env_exp(n, tau, a=0.0025) + 0.45 * osc(f * 0.5, n) * env_exp(n, tau * 1.4, a=0.003)
	return x


def s_ui_click():
	return finish(tick(1250, 0.07), rev=0.04)


def s_ui_back():
	n = ns(0.13)
	out = np.zeros(n)
	place(out, tick(940, 0.06, 0.012), 0.0, 0.8)
	place(out, tick(660, 0.07, 0.016), 0.038, 0.9)
	return finish(out, rev=0.04)


def s_ui_toggle():
	n = ns(0.13)
	out = np.zeros(n)
	place(out, tick(1000, 0.06, 0.011), 0.0, 0.8)
	place(out, tick(1500, 0.07, 0.014), 0.04, 0.8)
	return finish(out, rev=0.04)


def s_purchase():
	rng = np.random.default_rng(161)
	n = ns(1.15)
	out = np.zeros(n)
	pitches = [1760, 1976, 2093, 2349, 2637, 2794, 3136]
	at = 0.0
	for i in range(7):
		f = pitches[min(i + rng.integers(0, 2), len(pitches) - 1)]
		place(out, coin(f, ns(0.3), 0.09 + rng.uniform(0, 0.04)), at, 0.32 + 0.03 * i)
		at += rng.uniform(0.045, 0.065)
	for nm, g in (("E6", 0.45), ("B6", 0.35), ("E7", 0.2)):
		place(out, coin(hz(nm), ns(0.7), 0.3), at + 0.02, g)
	out += sparkle(n, rng, 10, at, at + 0.4, 5000, 9500, 0.12)
	return finish(out, rev=0.15, rt=0.6, max_len=1.5)


def s_unlock():
	rng = np.random.default_rng(171)
	n = ns(1.5)
	out = np.zeros(n)
	for i, nm in enumerate(("C6", "E6", "G6", "C7")):
		place(out, bell(hz(nm), ns(1.0), 2.0, 1.3, 0.35), 0.07 * i, 0.4)
	for nm in ("C5", "E5", "G5"):
		k = ns(1.35)
		x = (0.6 * osc(hz(nm), k) + 0.4 * wt("tri", hz(nm), k, 3000)) * env_adsr(k, 0.08, 0.4, 0.5, 0.22, 0.6)
		place(out, x, 0.25, 0.22)
	place(out, mallet(hz("C4"), ns(1.0), 0.6), 0.25, 0.35)
	out += sparkle(n, rng, 24, 0.2, 1.0, 4500, 9500, 0.14)
	return finish(out, rev=0.25, rt=0.9, fo=0.06, max_len=2.0)


def s_error():
	n = ns(0.36)
	out = np.zeros(n)
	for at, nm in ((0.0, "E4"), (0.11, "C4")):
		k = ns(0.22)
		tt = tv(k)
		f = hz(nm) * (1 + 0.04 * np.exp(-tt / 0.02))
		x = fm(f, k, 1.0, 1.3 * np.exp(-tt / 0.03) + 0.2) * env_exp(k, 0.07, a=0.002)
		x += 0.4 * osc(f * 0.5, k) * env_exp(k, 0.06, a=0.002)
		place(out, svf(x, 1800, 0.7), at, 0.8)
	return finish(out, rev=0.06)


def s_reward():
	rng = np.random.default_rng(181)
	n = ns(1.05)
	out = np.zeros(n)
	place(out, coin(2349, ns(0.4), 0.12), 0.0, 0.3)
	place(out, bell(hz("G5"), ns(0.8), 2.0, 1.4, 0.3), 0.02, 0.45)
	place(out, bell(hz("C6"), ns(0.9), 2.0, 1.4, 0.45), 0.12, 0.5)
	for nm in ("C5", "E5", "G5"):
		k = ns(0.9)
		x = (0.6 * osc(hz(nm), k) + 0.4 * wt("tri", hz(nm), k, 3000)) * env_adsr(k, 0.05, 0.3, 0.5, 0.25, 0.45)
		place(out, x, 0.12, 0.15)
	out += sparkle(n, rng, 14, 0.1, 0.6, 4500, 9500, 0.14)
	return finish(out, rev=0.2, rt=0.7, max_len=1.4)


def s_countdown():
	n = ns(0.45)
	f = hz("A5")
	x = bell(f, n, 2.0, 1.1, 0.13) * 0.8 + osc(f * 0.5, n) * env_exp(n, 0.08, a=0.002) * 0.35
	return finish(x, rev=0.1)


def s_go():
	rng = np.random.default_rng(191)
	n = ns(0.85)
	out = np.zeros(n)
	for nm, g in (("A5", 0.45), ("E6", 0.35), ("A6", 0.35), ("C#6", 0.25)):
		place(out, bell(hz(nm), ns(0.8), 2.0, 1.4, 0.28) + mallet(hz(nm), ns(0.8), 0.6) * 0.4, 0.0, g)
	wn = ns(0.25)
	w = svf(rng.standard_normal(wn), glide(500, 4000, wn), 1.2, "bp") * env_hump(wn, 0.85, 1.3)
	place(out, w, 0.0, 0.25)
	out += sparkle(n, rng, 12, 0.05, 0.45, 5000, 9500, 0.15)
	return finish(out, rev=0.15, rt=0.6)


SFX = {
	"squish": lambda: s_squish(0), "squish_2": lambda: s_squish(1), "squish_3": lambda: s_squish(2),
	"stretch": s_stretch, "bounce": s_bounce, "boing": s_boing, "wall": s_wall,
	"collect": lambda: s_collect(0), "collect_2": lambda: s_collect(1), "collect_3": lambda: s_collect(2),
	"collect_rare": s_collect_rare, "collect_multi": s_collect_multi, "collect_heart": s_collect_heart,
	"combo": s_combo, "combo_big": s_combo_big, "split": s_split, "merge": s_merge,
	"squeeze": s_squeeze, "unsqueeze": s_unsqueeze, "hit": s_hit, "death": s_death,
	"game_over": s_game_over, "milestone": s_milestone, "new_best": s_new_best, "warning": s_warning,
	"whoosh": s_whoosh, "safe_zone": s_safe_zone, "spawn": s_spawn, "ui_click": s_ui_click,
	"ui_back": s_ui_back, "ui_toggle": s_ui_toggle, "purchase": s_purchase, "unlock": s_unlock,
	"error": s_error, "reward": s_reward, "countdown": s_countdown, "go": s_go,
}


def write_wav(path, x, channels=1, dither_seed=0):
	rng = np.random.default_rng(dither_seed)
	x = np.clip(x, -1.0, 1.0)
	d = (rng.random(x.shape) - rng.random(x.shape)) / 32768.0
	pcm = np.clip(np.round((x + d) * 32767.0), -32768, 32767).astype("<i2")
	if channels == 2:
		pcm = np.ascontiguousarray(pcm.T)
	with wave.open(path, "wb") as w:
		w.setnchannels(channels)
		w.setsampwidth(2)
		w.setframerate(SR)
		w.writeframes(pcm.tobytes())


def build_sfx():
	os.makedirs(SFX_DIR, exist_ok=True)
	for name, fn in SFX.items():
		x = fn()
		write_wav(os.path.join(SFX_DIR, name + ".wav"), x)
		print("sfx  %-14s %5.2fs  peak %.2f dBFS" % (name, len(x) / SR, 20 * math.log10(np.max(np.abs(x)))))


# ============================================================================================= music

SCALES = {
	"major": [0, 2, 4, 5, 7, 9, 11],
	"minor": [0, 2, 3, 5, 7, 8, 10],
	"dorian": [0, 2, 3, 5, 7, 9, 10],
	"mixolydian": [0, 2, 4, 5, 7, 9, 10],
	"lydian": [0, 2, 4, 6, 7, 9, 11],
}


# ------------------------------------------------------------------------------------- instruments
# Every instrument: fn(freq, dur, vel, rng) -> mono (n,) or stereo (2, n) array.

def i_marimba(f, dur, vel, rng, bright=1.0):
	tau = float(np.clip(0.5 * (262.0 / f) ** 0.55, 0.1, 0.85))
	return mallet(f, ns(tau * 5 + 0.03), bright * (0.6 + 0.5 * vel), tau) * vel


def i_kalimba(f, dur, vel, rng):
	tau = float(np.clip(0.8 * (330.0 / f) ** 0.5, 0.25, 1.2))
	n = ns(tau * 4)
	t = tv(n)
	fr = f * (1 + 0.012 * np.exp(-t / 0.015))
	x = osc(fr, n) * np.exp(-t / tau)
	if f * 5.95 < SR * 0.45:
		x += 0.3 * np.sin(TAU * f * 5.95 * t) * np.exp(-t / 0.05)
	x += 0.12 * np.sin(TAU * f * 2.0 * t) * np.exp(-t / (tau * 0.35))
	x += svf(rng.standard_normal(n), 3200, 2.0, "bp") * np.exp(-t / 0.004) * 0.12
	x *= np.sin(0.5 * np.pi * np.clip(t / 0.001, 0, 1))
	return x * vel


def i_pluck(f, dur, vel, rng, t60=1.1, bright=0.55, rel=0.12):
	n = ns(dur + rel * 4)
	x = ks(f, n, t60, bright * (0.7 + 0.4 * vel), rng)
	x *= env_adsr(n, 0.001, 10.0, 1.0, rel, dur)
	return x * vel


def i_bell(f, dur, vel, rng, ratio=3.5, index=2.0, tau=1.0, oct_amt=0.15):
	n = ns(tau * 4)
	t = tv(n)
	x = fm(f, n, ratio, index * (0.6 + 0.5 * vel) * np.exp(-t / (0.3 * tau)) + 0.2) * env_exp(n, tau, a=0.002)
	if f * 2 < SR * 0.45:
		x += oct_amt * np.sin(TAU * f * 2 * t) * env_exp(n, tau * 0.5, a=0.002)
	return x * vel


def i_celesta(f, dur, vel, rng):
	return i_bell(f, dur, vel, rng, ratio=4.0, index=1.2, tau=0.55, oct_amt=0.25)


def i_glass(f, dur, vel, rng, a=0.03):
	n = ns(dur + 1.6)
	t = tv(n)
	L = np.zeros(n)
	R = np.zeros(n)
	for mult, amp, tm in ((1.0, 1.0, 1.0), (2.0, 0.35, 0.5), (3.0, 0.14, 0.3), (4.12, 0.08, 0.15)):
		if f * mult >= SR * 0.45:
			continue
		e = np.exp(-t / (1.4 * tm))
		L += amp * np.sin(TAU * f * mult * 1.0015 * t) * e
		R += amp * np.sin(TAU * f * mult * 0.9985 * t + 0.7) * e
	env = env_adsr(n, a, 10.0, 1.0, 0.6, dur + 0.3)
	return np.stack([L * env, R * env]) * vel * 0.7


def i_epiano(f, dur, vel, rng):
	n = ns(dur + 0.9)
	t = tv(n)
	idx = (0.5 + 1.3 * vel) * np.exp(-t / 0.3) + 0.22
	x = 0.85 * fm(f, n, 1.0, idx)
	if f * 14 < SR * 0.45:
		x += 0.12 * vel * fm(f * 14, n, 1.0, 0.5) * np.exp(-t / 0.025)
	x *= env_adsr(n, 0.003, 1.6, 0.0, 0.2, dur) * 0.6 + env_adsr(n, 0.003, 0.4, 0.0, 0.2, dur) * 0.4
	tr = 0.16 * np.sin(TAU * 4.3 * t)
	return np.stack([x * (1 + tr), x * (1 - tr)]) * vel


def i_lead(f, dur, vel, rng, kind="square", cut=2800, vib=0.006, a=0.008, rel=0.08, sub=0.35):
	n = ns(dur + rel * 5)
	t = tv(n)
	fr = f * (1 + vib * np.sin(TAU * 5.4 * t + rng.uniform(0, 6)) * np.clip((t - 0.14) / 0.25, 0, 1))
	x = wt(kind, fr, n, cut * (0.7 + 0.5 * vel)) * 0.7 + osc(fr, n) * sub
	return x * env_adsr(n, a, 0.3, 0.72, rel, dur) * vel


def i_flute(f, dur, vel, rng):
	n = ns(dur + 0.4)
	t = tv(n)
	fr = f * (1 + 0.007 * np.sin(TAU * 5.0 * t) * np.clip((t - 0.18) / 0.3, 0, 1))
	x = osc(fr, n) + 0.22 * osc(fr * 2, n) + 0.06 * osc(fr * 3, n)
	x += svf(rng.standard_normal(n), f * 2, 6.0, "bp") * 0.12
	return x * env_adsr(n, 0.05, 0.4, 0.8, 0.12, dur) * vel * 0.8


def i_arp(f, dur, vel, rng, kind="saw", c_lo=700, c_hi=5200, tau=0.11, det=0.004, rel=0.05):
	n = ns(dur + rel * 5)
	t = tv(n)
	e = np.exp(-t / tau)
	L = wt_env(kind, f * (1 - det), n, c_lo, c_hi * (0.6 + 0.5 * vel), e)
	R = wt_env(kind, f * (1 + det), n, c_lo, c_hi * (0.6 + 0.5 * vel), e, 0.25)
	amp = env_adsr(n, 0.002, tau * 2.0, 0.35, rel, dur)
	return np.stack([L * amp, R * amp]) * vel


def i_pad(f, dur, vel, rng, kind="saw", cut=1600, voices=4, cents=14, a=0.5, r=0.9, s=0.85):
	n = ns(dur + r * 4)
	L = np.zeros(n)
	R = np.zeros(n)
	for v in range(voices):
		c = cents * ((v / (voices - 1)) * 2 - 1) if voices > 1 else 0
		sig = wt(kind, f * 2 ** (c / 1200.0), n, cut, rng.random())
		if v % 2 == 0:
			L += sig
		else:
			R += sig
	env = env_adsr(n, a, 1.2, s, r, dur)
	g = 1.0 / math.sqrt(voices)
	return np.stack([L * env, R * env]) * vel * g * 1.4


def i_air(f, dur, vel, rng, a=0.9, r=1.4):
	n = ns(dur + r * 4)
	t = tv(n)
	L = 0.6 * osc(f * 1.003, n, rng.random()) + 0.35 * wt("tri", f * 0.997, n, 2200, rng.random())
	R = 0.6 * osc(f * 0.997, n, rng.random()) + 0.35 * wt("tri", f * 1.003, n, 2200, rng.random())
	trem = 1 + 0.12 * np.sin(TAU * 0.35 * t + rng.uniform(0, 6))
	env = env_adsr(n, a, 1.5, 0.85, r, dur) * trem
	br = svf(rng.standard_normal(n), min(f * 3, 9000), 4.0, "bp") * 0.07
	return np.stack([(L + br) * env, (R + br) * env]) * vel


def i_bass_sub(f, dur, vel, rng, rel=0.06):
	n = ns(dur + rel * 5)
	t = tv(n)
	x = osc(f, n) + 0.22 * wt("tri", f, n, 900)
	x = rounded(x * 1.2, 1.5)
	return x * env_adsr(n, 0.005, 0.4, 0.8, rel, dur) * vel


def i_bass_round(f, dur, vel, rng):
	n = ns(dur + 0.3)
	t = tv(n)
	fr = f * (1 + 0.06 * np.exp(-t / 0.02))
	x = 0.7 * wt("tri", fr, n, 2000) + 0.5 * osc(fr, n)
	return x * env_adsr(n, 0.003, 0.18, 0.55, 0.05, dur) * vel


def i_bass_pluck(f, dur, vel, rng, c_hi=2200, tau=0.09):
	n = ns(dur + 0.3)
	t = tv(n)
	x = 0.6 * wt_env("saw", f, n, 220, c_hi, np.exp(-t / tau)) + 0.6 * osc(f, n)
	return x * env_adsr(n, 0.003, 0.25, 0.7, 0.04, dur) * vel


def i_bass_drive(f, dur, vel, rng):
	n = ns(dur + 0.2)
	t = tv(n)
	e = np.exp(-t / 0.1)
	x = 0.5 * wt_env("saw", f * 1.004, n, 300, 3200, e) + 0.4 * wt_env("square", f * 0.996, n, 300, 2500, e, 0.2)
	x = rounded(x * 1.8, 2.2) * 0.7 + 0.6 * osc(f, n)
	return x * env_adsr(n, 0.002, 0.2, 0.75, 0.03, dur) * vel


# ------------------------------------------------------------------------------------------- drums

def d_kick(vel, rng, f0=155, f1=47, tau=0.28, click=0.3, punch=0.035, drive=1.6):
	n = ns(tau * 3 + 0.05)
	t = tv(n)
	f = f1 + (f0 - f1) * np.exp(-t / punch)
	x = osc(f, n) * env_exp(n, tau, a=0.0008)
	x += svf(rng.standard_normal(n), 3000, 0.7) * np.exp(-t / 0.0025) * click
	return rounded(x, drive) * vel


def d_snare(vel, rng, tone=190, tau=0.13, bright=1.0):
	n = ns(0.45)
	t = tv(n)
	body = (osc(tone * (1 + 0.3 * np.exp(-t / 0.01)), n) + 0.5 * osc(tone * 1.78, n)) * env_exp(n, 0.06, 0.001)
	nz = svf(rng.standard_normal(n), 1800, 0.6, "hp")
	nz = svf(nz, 7500 * bright, 0.6) * env_exp(n, tau, 0.0008)
	return (body * 0.55 + nz * 0.9) * vel


def d_clap(vel, rng, tau=0.12):
	n = ns(0.4)
	t = tv(n)
	nz = svf(rng.standard_normal(n), 1300, 1.2, "bp")
	e = np.zeros(n)
	for k, at in enumerate((0.0, 0.009, 0.019)):
		e += np.where(t >= at, np.exp(-(t - at) / 0.006), 0) * (0.7 if k < 2 else 1.0)
	e += np.where(t >= 0.019, np.exp(-(t - 0.019) / tau), 0) * 0.6
	return nz * e * vel * 1.3


_HAT_F = [205.3, 304.4, 369.6, 522.7, 540.0, 800.0]


def d_hat(vel, rng, tau=0.035, tone=1.0):
	n = ns(tau * 6 + 0.02)
	t = tv(n)
	m = np.zeros(n)
	for hf in _HAT_F:
		m += np.sign(np.sin(TAU * hf * 1.7 * tone * t + rng.uniform(0, 6)))
	m = m / 6.0 + 0.6 * rng.standard_normal(n)
	m = svf(svf(m, 7200, 0.8, "hp"), 13000, 0.7)
	return m * env_exp(n, tau, 0.0006) * vel * 0.6


def d_shaker(vel, rng):
	n = ns(0.12)
	t = tv(n)
	x = svf(rng.standard_normal(n), 6500, 1.3, "bp")
	return x * env_adsr(n, 0.012, 0.035, 0.0, 0.03, 0.05) * vel * 0.8


def d_rim(vel, rng):
	n = ns(0.08)
	t = tv(n)
	x = osc(1700, n) * np.exp(-t / 0.01) + 0.5 * osc(520, n) * np.exp(-t / 0.015)
	x += svf(rng.standard_normal(n), 3000, 2.0, "bp") * np.exp(-t / 0.004)
	return x * vel * 0.7


def d_wood(vel, rng, f=950):
	n = ns(0.12)
	t = tv(n)
	x = osc(f, n) * np.exp(-t / 0.028) + 0.4 * osc(f * 2.7, n) * np.exp(-t / 0.01)
	x *= np.sin(0.5 * np.pi * np.clip(t / 0.0007, 0, 1))
	return x * vel * 0.7


def d_conga(vel, rng, f=330, tau=0.16):
	n = ns(tau * 4)
	t = tv(n)
	fr = f * (1 + 0.22 * np.exp(-t / 0.012))
	x = osc(fr, n) * env_exp(n, tau, 0.0008)
	x += svf(rng.standard_normal(n), 1600, 1.4, "bp") * np.exp(-t / 0.008) * 0.45
	return x * vel


def d_tom(vel, rng, f=120):
	n = ns(0.5)
	t = tv(n)
	x = osc(f * (1 + 0.35 * np.exp(-t / 0.04)), n) * env_exp(n, 0.18, 0.001)
	return rounded(x, 1.4) * vel


def d_crash(vel, rng, tau=1.0):
	n = ns(tau * 3)
	t = tv(n)
	m = np.zeros(n)
	for hf in _HAT_F:
		m += np.sign(np.sin(TAU * hf * 1.13 * t + rng.uniform(0, 6)))
	m = m / 6.0 * 0.5 + rng.standard_normal(n)
	m = svf(svf(m, 4200, 0.7, "hp"), 12000, 0.7)
	return m * env_exp(n, tau, 0.001) * vel * 0.45


def d_brush(vel, rng):
	n = ns(0.25)
	x = svf(svf(rng.standard_normal(n), 1400, 0.7, "hp"), 5200, 0.7)
	return x * env_adsr(n, 0.018, 0.08, 0.0, 0.06, 0.1) * vel * 0.8


def d_snap(vel, rng):
	n = ns(0.12)
	t = tv(n)
	x = svf(rng.standard_normal(n), 2400, 2.0, "bp") * np.exp(-t / 0.012)
	return x * vel * 1.2


# ------------------------------------------------------------------------------------- song engine

def parse_rhythm(s):
	"""'x' onset, 'X' accent, 'g' ghost, '-' hold, '.' rest -> [(step, len, vel)]"""
	s = s.replace(" ", "")
	out = []
	for i, ch in enumerate(s):
		if ch in "xXg":
			out.append([i, 1, {"x": 0.8, "X": 1.0, "g": 0.45}[ch]])
		elif ch == "-" and out and out[-1][0] + out[-1][1] == i:
			out[-1][1] += 1
	return out


CHORD_TONES = [-7, -5, -3, 0, 2, 4, 7, 9, 11, 14]


def make_motif(rng, rhythm, lo=-3, hi=9, start=(2, 4, 7), end_tone=None):
	ons = parse_rhythm(rhythm)
	notes = []
	cur = int(rng.choice(start))
	direction = int(rng.choice([-1, 1]))
	for j, (st, ln, vel) in enumerate(ons):
		if j > 0:
			strong = (st % 4 == 0) or ln >= 3
			if strong:
				target = cur + direction * int(rng.integers(1, 4))
				cands = [c for c in CHORD_TONES if lo <= c <= hi and c != cur]
				cur = min(cands, key=lambda c: abs(c - target) + rng.uniform(0, 0.9))
			else:
				cur += direction * int(rng.choice([1, 1, 1, 2]))
			if cur >= hi - 1:
				direction = -1
			elif cur <= lo + 1:
				direction = 1
			elif rng.random() < 0.28:
				direction = -direction
			cur = int(np.clip(cur, lo, hi))
		notes.append((st, ln, cur, vel))
	if notes:
		st, ln, r, vel = notes[-1]
		if end_tone is not None:
			r = end_tone
		elif r not in CHORD_TONES:
			r = min([c for c in CHORD_TONES if lo <= c <= hi], key=lambda c: abs(c - r))
		notes[-1] = (st, ln, r, vel)
	return notes


class Song:
	def __init__(self, name, bpm, bars, root, scale, seed, swing=0.0, rt60=2.0, damp=5200):
		self.name = name
		self.bpm = bpm
		self.beat = 60.0 / bpm
		self.bar_s = 4 * self.beat
		self.bars = bars
		self.L = int(round(bars * self.bar_s * SR))
		self.N = self.L + ns(max(2 * self.bar_s, 3.4))
		self.root = root
		self.scale = SCALES[scale]
		self.rng = np.random.default_rng(seed)
		self.swing = swing
		self.stems = {}
		self.cfg = {}
		self.texture = np.zeros((2, self.L))
		self.ir = make_ir(rt60, damp=damp, seed=seed + 5)
		self.delay_beats = 0.75
		self.delay_fb = 0.38
		self.delay_lp = 3800.0
		self.master_lp = 0.0
		self.duck_tau = 0.11

	# -- structure
	def stem(self, name, db=0.0, rev=0.0, dly=0.0, duck=0.0, hp=0.0, lp=0.0):
		self.stems[name] = np.zeros((2, self.N))
		self.cfg[name] = dict(db=db, rev=rev, dly=dly, duck=duck, hp=hp, lp=lp)

	def t(self, bar, step):
		tt = bar * self.bar_s + step * self.beat / 4.0
		if self.swing and int(round(step * 2)) % 4 == 2:
			tt += self.swing * self.beat / 4.0
		return tt

	def midi(self, deg, octave=0):
		o, i = divmod(int(deg), len(self.scale))
		return self.root + 12 * (o + octave) + self.scale[i]

	def put(self, stem, sig, at, pan=0.0, gain=1.0):
		i = int(round(at * SR))
		if i < 0:
			i += self.L
		if i >= self.N:
			return
		s2 = fades(pan2(sig, pan, gain), 0.0, 0.008)
		m = min(s2.shape[1], self.N - i)
		self.stems[stem][:, i:i + m] += s2[:, :m]

	def human(self, amt=0.004):
		return float(self.rng.uniform(-amt, amt))

	# -- render
	def render(self):
		mix = np.zeros((2, self.N))
		rev = np.zeros(self.N)
		dly = np.zeros(self.N)
		tt = tv(self.N)
		for name, buf in self.stems.items():
			c = self.cfg[name]
			if not np.any(buf):
				continue
			if c["hp"]:
				buf = svf2(buf, c["hp"], 0.7, "hp")
			if c["lp"]:
				buf = svf2(buf, c["lp"], 0.7, "lp")
			if c["duck"]:
				dt = tt % self.beat
				shape = np.exp(-dt / self.duck_tau) * np.clip(dt / 0.004, 0, 1)
				buf = buf * (1.0 - c["duck"] * shape)
			buf = buf * 10 ** (c["db"] / 20.0)
			if os.environ.get("SQUISH_AUDIO_DEBUG"):
				print("   stem %-6s rms %6.1f dB" % (name, 20 * math.log10(max(1e-9, math.sqrt(float(np.mean(buf[:, :self.L] ** 2)))))))
			mix += buf
			if c["rev"]:
				rev += (buf[0] + buf[1]) * 0.5 * c["rev"]
			if c["dly"]:
				dly += (buf[0] + buf[1]) * 0.5 * c["dly"]
		if np.any(dly):
			d = ns(self.beat * self.delay_beats)
			src = svf(svf(dly, self.delay_lp, 0.7), 300, 0.7, "hp")
			for k in range(1, 9):
				off = k * d
				if off >= self.N:
					break
				g = 0.75 * self.delay_fb ** (k - 1)
				ch = (k - 1) % 2
				mix[ch, off:] += src[:self.N - off] * g
				rev[off:] += src[:self.N - off] * g * 0.25
		if np.any(rev):
			rev = svf(rev, 250, 0.7, "hp")
			mix[0] += fft_conv(rev, self.ir[0])
			mix[1] += fft_conv(rev, self.ir[1])
		mix = svf2(mix, 28.0, 0.7, "hp")
		if self.master_lp:
			mix = svf2(mix, self.master_lp, 0.7)
		# fold the tail back onto the start -> seamless loop
		out = mix[:, :self.L].copy()
		out[:, :self.N - self.L] += mix[:, self.L:]
		out += self.texture
		return master(out)


def master(x, target_rms_db=-15.5, ceiling_db=-1.0):
	rms = math.sqrt(float(np.mean(x ** 2)))
	x = x * (10 ** (target_rms_db / 20.0) / max(rms, 1e-9))
	# circular look-ahead peak limiter (block based, smoothed, wraps around the loop)
	thr = 10 ** ((ceiling_db - 0.6) / 20.0)
	blk = 256
	n = x.shape[1]
	nb = int(math.ceil(n / blk))
	pad = nb * blk - n
	a = np.abs(np.concatenate([x, x[:, :pad]], axis=1)).max(axis=0).reshape(nb, blk).max(axis=1)
	g = np.minimum(1.0, thr / np.maximum(a, 1e-9))
	for _ in range(3):
		g = np.minimum(g, np.minimum(np.roll(g, 1), np.roll(g, -1)))
	# smooth (circular moving average) then hold minimum again so peaks are always covered
	k = 5
	gs = sum(np.roll(g, s) for s in range(-(k // 2), k // 2 + 1)) / k
	g = np.minimum(g, gs)
	centers = (np.arange(nb) + 0.5) * blk
	pos = np.arange(n)
	ge = np.interp(pos, np.concatenate([[centers[-1] - nb * blk], centers, [centers[0] + nb * blk]]),
		np.concatenate([[g[-1]], g, [g[0]]]))
	x = x * ge
	# gentle safety saturation above the ceiling
	c = 10 ** (ceiling_db / 20.0)
	over = np.abs(x) > c * 0.9
	x[over] = np.sign(x[over]) * (c * 0.9 + c * 0.1 * np.tanh((np.abs(x[over]) - c * 0.9) / (c * 0.1)))
	return x


# ------------------------------------------------------------------------------------- arrangement

def section_of(spec, bar):
	for a, b, name in spec["sections"]:
		if a <= bar < b:
			return name, bar - a
	return spec["sections"][-1][2], 0


def add_drums(song, spec):
	kit = spec["kit"]
	fills = spec.get("fill_bars", [])
	for bar in range(song.bars):
		sec, _ = section_of(spec, bar)
		pats = dict(spec["drums"].get(sec, {}))
		if bar in fills and "fill" in spec["drums"]:
			pats.update(spec["drums"]["fill"])
		for inst, pat in pats.items():
			if inst not in kit:
				continue
			fn, pan, stem, hum = kit[inst]
			for st, ln, vel in parse_rhythm(pat):
				v = vel * float(song.rng.uniform(0.9, 1.05))
				song.put(stem, fn(v, song.rng), song.t(bar, st) + song.human(hum), pan)
	for bar in spec.get("crash_bars", []):
		if "crash" in kit:
			fn, pan, stem, _ = kit["crash"]
			song.put(stem, fn(0.9, song.rng), song.t(bar, 0), pan)


def chord_degs(spec, bar):
	return spec["chords"][bar % len(spec["chords"])]


def add_bass(song, spec):
	b = spec["bass"]
	for bar in range(song.bars):
		sec, _ = section_of(spec, bar)
		pat = b["pattern"].get(sec)
		if not pat:
			continue
		c = chord_degs(spec, bar)
		nxt = chord_degs(spec, bar + 1)
		s = pat.replace(" ", "")
		i = 0
		while i < len(s):
			ch = s[i]
			if ch in "R5O3L7":
				ln = 1
				while i + ln < len(s) and s[i + ln] == "-":
					ln += 1
				deg = {"R": c, "5": c + 4, "O": c + 7, "3": c + 2, "7": c + 6, "L": nxt - 1}[ch]
				m = song.midi(deg, b.get("octave", -2))
				if ch == "5" and m - song.midi(c, b.get("octave", -2)) > 7:
					m -= 12
				dur = ln * song.beat / 4 * b.get("gate", 0.85)
				vel = 1.0 if i % 4 == 0 else 0.85
				song.put(b.get("stem", "bass"), b["inst"](mtof(m), dur, vel, song.rng), song.t(bar, i) + song.human(0.002), 0.0)
				i += ln
			else:
				i += 1


def voicing(song, c, center, sevenths=False, add9=False):
	degs = [c, c + 2, c + 4] + ([c + 6] if sevenths else []) + ([c + 8] if add9 else [])
	notes = []
	for d in degs:
		m = song.midi(d)
		while m < center - 6:
			m += 12
		while m >= center + 6:
			m -= 12
		notes.append(m)
	return sorted(set(notes))


def add_pad(song, spec):
	p = spec["pad"]
	bar = 0
	while bar < song.bars:
		sec, _ = section_of(spec, bar)
		mode = p["sections"].get(sec)
		c = chord_degs(spec, bar)
		if not mode:
			bar += 1
			continue
		if mode == "hold":
			ln = 1
			while bar + ln < song.bars and chord_degs(spec, bar + ln) == c and section_of(spec, bar + ln)[0] == sec and ln < 2:
				ln += 1
			for m in voicing(song, c, p.get("center", 64), p.get("sevenths", False), p.get("add9", False)):
				sig = p["inst"](mtof(m), ln * song.bar_s * 0.97, p.get("vel", 0.7), song.rng)
				song.put(p.get("stem", "pad"), sig, song.t(bar, 0), 0.0)
			bar += ln
		else:
			for st, ln, vel in parse_rhythm(mode):
				for m in voicing(song, c, p.get("center", 64), p.get("sevenths", False), p.get("add9", False)):
					sig = p["inst"](mtof(m), ln * song.beat / 4 * 0.9, vel * p.get("vel", 0.7), song.rng)
					song.put(p.get("stem", "pad"), sig, song.t(bar, st) + song.human(0.003), 0.0)
			bar += 1


def penta_fix(song, deg):
	# keep melodies on the major pentatonic: avoid scale steps 4 and 7
	i = deg % 7
	if i == 3:
		return deg - 1
	if i == 6:
		return deg + 1
	return deg


def add_lead(song, spec, key="lead"):
	ld = spec[key]
	rng = np.random.default_rng(ld.get("seed", 1))
	motifs = {}
	for letter, rh in ld["motifs"].items():
		end = ld.get("ends", {}).get(letter)
		motifs[letter] = make_motif(rng, rh, ld.get("lo", -3), ld.get("hi", 9), ld.get("start", (2, 4, 7)), end)
	for bar in range(song.bars):
		sec, rel_bar = section_of(spec, bar)
		form = ld["form"].get(sec)
		if not form:
			continue
		letter = form[rel_bar % len(form)]
		if letter == ".":
			continue
		c = chord_degs(spec, bar)
		notes = []
		for st, ln, r, vel in motifs[letter]:
			deg = c + r
			if ld.get("penta"):
				deg = penta_fix(song, deg)
			notes.append((st, ln, song.midi(deg), vel))
		if not notes:
			continue
		mean = sum(n[2] for n in notes) / len(notes)
		shift = 12 * round((ld.get("center", 76) - mean) / 12.0)
		for st, ln, m, vel in notes:
			dur = ln * song.beat / 4 * ld.get("gate", 0.9)
			v = vel * float(rng.uniform(0.9, 1.0))
			sig = ld["inst"](mtof(m + shift), dur, v, song.rng)
			song.put(ld.get("stem", key), sig, song.t(bar, st) + song.human(ld.get("human", 0.003)), ld.get("pan", 0.0))
			if ld.get("double"):
				song.put(ld.get("stem", key), ld["inst"](mtof(m + shift + 12), dur, v * ld["double"], song.rng),
					song.t(bar, st) + song.human(0.003), -ld.get("pan", 0.0))


def add_arp(song, spec, key="arp"):
	ar = spec[key]
	tones = [0, 2, 4, 7, 9, 11, 14, 16, 18]
	pat = ar["pattern"]
	for bar in range(song.bars):
		sec, _ = section_of(spec, bar)
		rh = ar["sections"].get(sec)
		if not rh:
			continue
		c = chord_degs(spec, bar)
		k = 0
		for st, ln, vel in parse_rhythm(rh):
			idx = pat[k % len(pat)]
			k += 1
			deg = c + tones[idx]
			if ar.get("sevenths") and idx in (3,):
				deg = c + 6
			m = song.midi(deg, ar.get("octave", 1))
			dur = ln * song.beat / 4 * ar.get("gate", 0.8)
			pan = ar.get("pan", 0.0) * (1 if k % 2 else -1)
			song.put(ar.get("stem", key), ar["inst"](mtof(m), dur, vel * ar.get("vel", 0.8), song.rng), song.t(bar, st) + song.human(ar.get("human", 0.002)), pan)


def arrange(song, spec):
	if "kit" in spec:
		add_drums(song, spec)
	if "bass" in spec:
		add_bass(song, spec)
	if "pad" in spec:
		add_pad(song, spec)
	for key in ("lead", "lead2"):
		if key in spec:
			add_lead(song, spec, key)
	for key in ("arp", "arp2"):
		if key in spec:
			add_arp(song, spec, key)


def P(fn, **kw):
	return lambda *a: fn(*a, **kw)


# --------------------------------------------------------------------------------------- the songs

def song_menu():
	s = Song("menu", 100, 16, midi_of("F4"), "major", 11, swing=0.12, rt60=1.8)
	s.stem("drums", -5, rev=0.12)
	s.stem("kick", -6)
	s.stem("bass", -9)
	s.stem("pad", -17, rev=0.35)
	s.stem("lead", 5, rev=0.22, dly=0.18)
	s.stem("arp", -10, rev=0.25, dly=0.2)
	kit = {
		"kick": (P(d_kick, f0=130, tau=0.22, click=0.15), 0.0, "kick", 0.0),
		"rim": (d_rim, 0.25, "drums", 0.004),
		"snare": (P(d_snare, tone=210, tau=0.1), 0.05, "drums", 0.002),
		"shaker": (d_shaker, -0.35, "drums", 0.004),
		"hat": (P(d_hat, tau=0.03), 0.3, "drums", 0.003),
	}
	spec = dict(
		chords=[0, 5, 3, 4] * 2 + [3, 4, 5, 0, 3, 4, 1, 4],
		sections=[(0, 8, "A"), (8, 16, "B")], fill_bars=[7, 15], kit=kit,
		drums={
			"A": {"kick": "x.....x...x.....", "rim": "....x.......x...", "shaker": "x.g.x.g.x.g.x.g."},
			"B": {"kick": "x.....x...x...x.", "snare": "....x.......x...", "shaker": "xgxgxgxgxgxgxgxg", "hat": "..x...x...x...x."},
			"fill": {"snare": "....x.......x.xg", "kick": "x.....x...x....."},
		},
		bass=dict(inst=i_bass_round, pattern={"A": "R-....R-..5-..O.", "B": "R-..R-..5-..O-L."}),
		pad=dict(inst=P(i_pad, cut=1300, a=0.6), sections={"A": "hold", "B": "hold"}, center=62, vel=0.55),
		lead=dict(inst=P(i_pluck, t60=0.9, bright=0.6), center=74, seed=4, motifs={
			"a": "x-.x..x-x-..x-..", "b": "x-x-x-..x-----..", "c": "..x-x-x-x...x-x-", "d": "x---x---x-------"},
			form={"A": "abab", "B": "cdcd"}, double=0.0, gate=0.9),
		arp=dict(inst=P(i_marimba, bright=0.8), pattern=[0, 2, 1, 3, 2, 1], sections={"B": "x.x.x.x.x.x.x.x."}, octave=1, vel=0.55, pan=0.4),
	)
	arrange(s, spec)
	return s


def song_candy():
	s = Song("candy", 124, 16, midi_of("C4"), "major", 21, rt60=1.5)
	s.stem("drums", -5.5, rev=0.08)
	s.stem("kick", -7)
	s.stem("bass", -8.5)
	s.stem("pad", -11.5, rev=0.15, duck=0.35)
	s.stem("lead", -9, rev=0.15, dly=0.12)
	s.stem("lead2", -15, rev=0.25)
	s.stem("arp", -16, rev=0.3, dly=0.15)
	kit = {
		"kick": (P(d_kick, f0=165, tau=0.2), 0.0, "kick", 0.0),
		"clap": (d_clap, 0.0, "drums", 0.002),
		"shaker": (d_shaker, 0.35, "drums", 0.003),
		"hat": (P(d_hat, tau=0.025), -0.3, "drums", 0.002),
		"wood": (P(d_wood, f=1200), 0.5, "drums", 0.003),
		"wood2": (P(d_wood, f=850), -0.5, "drums", 0.003),
	}
	spec = dict(
		chords=[0, 4, 5, 3] * 2 + [3, 0, 4, 5, 3, 0, 1, 4],
		sections=[(0, 8, "A"), (8, 16, "B")], fill_bars=[7, 15], kit=kit,
		drums={
			"A": {"kick": "x...x...x...x...", "clap": "....x.......x...", "shaker": "gxgxgxgxgxgxgxgx", "hat": "..x...x...x...x."},
			"B": {"kick": "x...x...x...x...", "clap": "....x.......x...", "shaker": "gxgxgxgxgxgxgxgx", "hat": "..x...x...x...x.", "wood": "...x.....x....x."},
			"fill": {"wood": "........x.x.x.x.", "wood2": ".........x.x.x.x", "clap": "....x.......x.xx"},
		},
		bass=dict(inst=i_bass_round, pattern={"A": "R..R..O.R..5..O.", "B": "R..R..O.R..5.O.L"}, gate=0.7),
		pad=dict(inst=P(i_lead, kind="square", cut=1800, vib=0.0, a=0.004, rel=0.05, sub=0.0), sections={"B": "..x...x...x...x."}, center=66, vel=0.5),
		lead=dict(inst=i_marimba, center=79, seed=9, motifs={
			"a": "x.x.x.xxx...x.x.", "b": "x.x.x.x.x---....", "c": "xx.xx.x.xx.xx...", "d": "x.xxx.x.x-------"},
			form={"A": "aaab", "B": "cccd"}, double=0.3, gate=0.8),
		lead2=dict(inst=P(i_bell, ratio=2.0, index=1.0, tau=0.5), center=86, seed=19, stem="lead2", pan=0.3, motifs={
			"a": "x.......x.......", "b": "x...x...x......."}, form={"B": "abab"}),
		arp=dict(inst=P(i_celesta), pattern=[0, 1, 2, 3], sections={"A": "........x.x.x.x."}, octave=1, vel=0.5, pan=0.5),
	)
	arrange(s, spec)
	return s


def song_bubble():
	s = Song("bubble", 108, 16, midi_of("G4"), "major", 31, rt60=2.0)
	s.stem("drums", -3, rev=0.12)
	s.stem("kick", -7)
	s.stem("bass", -12)
	s.stem("pad", -17, rev=0.3)
	s.stem("lead", 4.5, rev=0.22, dly=0.2)
	s.stem("arp", 10, rev=0.25, dly=0.1)
	s.stem("fx", -1, rev=0.35)
	kit = {
		"kick": (P(d_kick, f0=120, tau=0.25, click=0.1), 0.0, "kick", 0.0),
		"rim": (d_rim, 0.2, "drums", 0.003),
		"snap": (d_snap, -0.2, "drums", 0.003),
		"shaker": (d_shaker, 0.4, "drums", 0.004),
	}
	spec = dict(
		chords=[0, 2, 3, 4] * 2 + [5, 3, 0, 4, 5, 3, 1, 4],
		sections=[(0, 8, "A"), (8, 16, "B")], fill_bars=[15], kit=kit,
		drums={
			"A": {"kick": "x.......x.x.....", "rim": "....x.......x...", "shaker": "..x...x...x...x."},
			"B": {"kick": "x.......x.x.....", "snap": "....x.......x...", "rim": ".......x......x.", "shaker": "g.x.g.x.g.x.g.x."},
			"fill": {"rim": "....x..x..x.x.xx"},
		},
		bass=dict(inst=i_bass_sub, pattern={"A": "R-----..R-..5-..", "B": "R-...R..5-..O-.."}),
		pad=dict(inst=i_air, sections={"A": "hold", "B": "hold"}, center=64, vel=0.45, add9=True),
		lead=dict(inst=P(i_pluck, t60=0.7, bright=0.35), center=76, seed=31, penta=True, motifs={
			"a": "x.x...x.x.x.....", "b": "x.x.x...x-------", "c": "x...x.x.x...x.x.", "d": "x.x.x.x.x-------"},
			form={"A": "abab", "B": "cdcd"}, double=0.25),
		arp=dict(inst=P(i_pluck, t60=0.5, bright=0.8), pattern=[0, 2, 4, 2, 1, 3], sections={"B": "x.x.x.x.x.x.x.x."}, octave=1, vel=0.45, pan=0.5),
	)
	arrange(s, spec)
	# bubble blips: little upward sine glides sprinkled on off-beats
	rng = np.random.default_rng(5)
	for bar in range(16):
		for st in rng.choice(range(16), size=3, replace=False):
			if st % 2 == 0:
				continue
			n = ns(0.09)
			f0 = rng.uniform(500, 900)
			sig = osc(glide(f0, f0 * 2.2, n, 0.5), n) * env_exp(n, 0.03, 0.003)
			s.put("fx", sig, s.t(bar, int(st)), float(rng.uniform(-0.7, 0.7)), float(rng.uniform(0.25, 0.5)))
	return s


def song_neon():
	s = Song("neon", 118, 16, midi_of("A3"), "minor", 41, rt60=2.4, damp=4500)
	s.delay_beats = 0.75
	s.delay_fb = 0.45
	s.stem("drums", -8, rev=0.18)
	s.stem("kick", -9)
	s.stem("bass", -11, duck=0.45)
	s.stem("pad", -15, rev=0.25, duck=0.75)
	s.stem("lead", -9.5, rev=0.2, dly=0.3)
	s.stem("arp", -9, rev=0.15, dly=0.35, duck=0.3)
	kit = {
		"kick": (P(d_kick, f0=170, tau=0.3, click=0.35, drive=2.0), 0.0, "kick", 0.0),
		"snare": (P(d_snare, tone=180, tau=0.18), 0.0, "drums", 0.0),
		"clap": (P(d_clap, tau=0.18), 0.0, "drums", 0.0),
		"hat": (P(d_hat, tau=0.03), 0.25, "drums", 0.0),
		"ohat": (P(d_hat, tau=0.14), -0.25, "drums", 0.0),
		"tom": (P(d_tom, f=110), -0.3, "drums", 0.0),
		"tom2": (P(d_tom, f=82), 0.3, "drums", 0.0),
		"crash": (P(d_crash, tau=1.1), 0.0, "drums", 0.0),
	}
	spec = dict(
		chords=[0, 5, 2, 6] * 2 + [5, 6, 0, 0, 5, 6, 4, 4],
		sections=[(0, 8, "A"), (8, 16, "B")], fill_bars=[7, 15], crash_bars=[0, 8], kit=kit,
		drums={
			"A": {"kick": "x...x...x...x...", "snare": "....x.......x...", "hat": "x.x.x.x.x.x.x.x.", "ohat": "..x...x...x...x."},
			"B": {"kick": "x...x...x...x...", "snare": "....x.......x...", "clap": "....x.......x...", "hat": "xgxgxgxgxgxgxgxg", "ohat": "..x...x...x...x."},
			"fill": {"tom": "........x.x.....", "tom2": "............x.x.", "snare": "....x.......x..."},
		},
		bass=dict(inst=P(i_bass_pluck, c_hi=1800), pattern={"A": "RORORORORORORORO", "B": "RORORORORORORORL"}, gate=0.6),
		pad=dict(inst=P(i_pad, cut=2400, voices=6, cents=18, a=0.25), sections={"A": "hold", "B": "hold"}, center=60, vel=0.6),
		arp=dict(inst=P(i_arp, kind="saw", c_lo=600, c_hi=4800), pattern=[0, 1, 2, 3, 2, 1, 2, 4], sections={"A": "xxxxxxxxxxxxxxxx", "B": "xxxxxxxxxxxxxxxx"}, octave=1, vel=0.55, pan=0.35, gate=0.6),
		lead=dict(inst=P(i_lead, kind="saw", cut=3200, vib=0.009, a=0.012), center=76, seed=41, motifs={
			"a": "x--.x--.x-x-x---", "b": "x---x---x-------", "c": "..x-x-x-x--.x-x-", "d": "x-x-x-x-x-------"},
			form={"B": "abcd"}, gate=0.95),
	)
	arrange(s, spec)
	return s


def song_ocean():
	s = Song("ocean", 84, 12, midi_of("D4"), "major", 51, rt60=3.0, damp=4200)
	s.delay_beats = 1.5
	s.delay_fb = 0.45
	s.stem("drums", -5, rev=0.2)
	s.stem("kick", -7)
	s.stem("bass", -15)
	s.stem("pad", -14, rev=0.4)
	s.stem("lead", -10, rev=0.35, dly=0.25)
	s.stem("arp", -14.5, rev=0.35, dly=0.3)
	kit = {
		"kick": (P(d_kick, f0=110, tau=0.3, click=0.05, drive=1.2), 0.0, "kick", 0.0),
		"brush": (d_brush, 0.1, "drums", 0.006),
		"shaker": (d_shaker, -0.4, "drums", 0.006),
	}
	spec = dict(
		chords=[0, 3, 5, 4, 0, 3, 5, 4, 3, 4, 1, 4],
		sections=[(0, 4, "A"), (4, 12, "B")], kit=kit,
		drums={
			"A": {"kick": "x.........x.....", "shaker": "..x...x...x...x."},
			"B": {"kick": "x.........x.....", "brush": "....x.......x...", "shaker": "g.x.g.x.g.x.g.x."},
		},
		bass=dict(inst=P(i_bass_sub, rel=0.3), pattern={"A": "R-------5-------", "B": "R-------R---5---"}),
		pad=dict(inst=P(i_air, a=1.2, r=1.8), sections={"A": "hold", "B": "hold"}, center=64, vel=0.6, sevenths=True),
		arp=dict(inst=P(i_bell, ratio=2.0, index=0.8, tau=0.9, oct_amt=0.05), pattern=[0, 1, 2, 4, 3, 2], sections={"A": "x.x.x.x.x.x.x.x.", "B": "x.x.x.x.x.x.x.x."}, octave=1, vel=0.4, pan=0.45),
		lead=dict(inst=i_flute, center=76, seed=55, motifs={
			"a": "x-----x-x-------", "b": "x---x---x-------", "c": "....x-x-x---x---"},
			form={"B": "abca"}, gate=0.95, human=0.008),
	)
	arrange(s, spec)
	# sea swell texture: filtered noise breathing over two bars (period divides the loop)
	rng = np.random.default_rng(9)
	L = s.L
	tt = tv(L)
	period = 2 * s.bar_s
	sw = 0.5 - 0.5 * np.cos(TAU * tt / period)
	for c in range(2):
		nz = svf_circ(rng.standard_normal(L), 900, 0.6)
		nz = svf_circ(nz, 150, 0.7, "hp")
		s.texture[c] += nz * (0.2 + 0.8 * np.roll(sw, int(c * L / 24))) * 0.03
	return s


def song_galaxy():
	s = Song("galaxy", 92, 12, midi_of("E4"), "dorian", 61, rt60=3.2, damp=4800)
	s.delay_beats = 0.75
	s.delay_fb = 0.5
	s.stem("drums", -1.5, rev=0.25)
	s.stem("kick", -8)
	s.stem("bass", -15)
	s.stem("pad", -16, rev=0.4)
	s.stem("lead", -9.5, rev=0.35, dly=0.3)
	s.stem("arp", -7.5, rev=0.4, dly=0.25)
	s.stem("fx", -11, rev=0.6, dly=0.3)
	kit = {
		"kick": (P(d_kick, f0=120, tau=0.35, click=0.08), 0.0, "kick", 0.0),
		"clap": (P(d_clap, tau=0.2), 0.0, "drums", 0.0),
		"hat": (P(d_hat, tau=0.02, tone=1.3), 0.35, "drums", 0.003),
	}
	spec = dict(
		chords=[0, 3, 2, 6, 0, 3, 2, 6, 2, 6, 3, 3],
		sections=[(0, 4, "A"), (4, 12, "B")], kit=kit,
		drums={
			"A": {"kick": "x...............", "hat": "..x...x...x...x."},
			"B": {"kick": "x.........x.....", "clap": "........x.......", "hat": "..x...x.gxx...x."},
		},
		bass=dict(inst=P(i_bass_sub, rel=0.2), pattern={"A": "R---------------", "B": "R-------5---O---"}),
		pad=dict(inst=P(i_pad, cut=900, voices=4, cents=10, a=1.0, r=1.6), sections={"A": "hold", "B": "hold"}, center=60, vel=0.7),
		lead=dict(inst=P(i_bell, ratio=3.5, index=2.2, tau=1.1), center=79, seed=61, motifs={
			"a": "x.....x...x.....", "b": "x...x...x-------", "c": "x.x...x...x.x..."},
			form={"A": "a.b.", "B": "acab"}),
		arp=dict(inst=P(i_glass, a=0.02), pattern=[0, 2, 1, 3], sections={"B": "x...x...x...x..."}, octave=1, vel=0.35, pan=0.5),
	)
	arrange(s, spec)
	rng = np.random.default_rng(66)
	for bar in range(12):
		for _ in range(2):
			st = int(rng.integers(0, 16))
			deg = int(rng.choice([7, 9, 11, 14, 16]))
			m = s.midi(chord_degs(spec, bar) + deg, 1)
			s.put("fx", i_bell(mtof(m), 0.2, 0.35, rng, ratio=5.0, index=0.8, tau=0.5), s.t(bar, st), float(rng.uniform(-0.8, 0.8)))
	return s


def song_jungle():
	s = Song("jungle", 112, 16, midi_of("A#3"), "major", 71, swing=0.18, rt60=1.6)
	s.stem("drums", -11, rev=0.1)
	s.stem("kick", -7)
	s.stem("bass", -13.5)
	s.stem("lead", -10, rev=0.18, dly=0.12)
	s.stem("arp", -10, rev=0.2)
	s.stem("pad", -16, rev=0.3)
	s.stem("fx", -3, rev=0.4)
	kit = {
		"kick": (P(d_kick, f0=120, tau=0.22, click=0.1), 0.0, "kick", 0.0),
		"conga": (P(d_conga, f=330), 0.3, "drums", 0.006),
		"congal": (P(d_conga, f=220, tau=0.2), -0.25, "drums", 0.006),
		"bongo": (P(d_conga, f=520, tau=0.08), 0.5, "drums", 0.005),
		"shaker": (d_shaker, -0.45, "drums", 0.004),
		"wood": (P(d_wood, f=1050), 0.55, "drums", 0.004),
		"rim": (d_rim, -0.1, "drums", 0.003),
	}
	spec = dict(
		chords=[0, 3, 0, 4] * 2 + [5, 3, 0, 4, 5, 3, 4, 4],
		sections=[(0, 8, "A"), (8, 16, "B")], fill_bars=[7, 15], kit=kit,
		drums={
			"A": {"kick": "x.....x...x.....", "conga": "..x..x....x..x..", "congal": "x.....x.....x...", "shaker": "xgxgxgxgxgxgxgxg", "rim": "....x.......x..."},
			"B": {"kick": "x.....x...x.....", "conga": "..x..x.x..x..x.x", "congal": "x.....x.....x...", "bongo": ".x.x....x.x.....", "shaker": "xgxgxgxgxgxgxgxg", "wood": "...x......x....."},
			"fill": {"bongo": "........xxxxx.xx", "congal": "x.....x.x.x.x.x."},
		},
		bass=dict(inst=P(i_marimba, bright=0.5), pattern={"A": "R..R5..RR..O5.R.", "B": "R..R5..RR..O5.RL"}, octave=-1, gate=0.8),
		lead=dict(inst=i_kalimba, center=77, seed=71, penta=True, motifs={
			"a": "x.x.xx..x.x.x...", "b": "x.xx.x.xx---....", "c": "xx.x.xx.x.x.xx..", "d": "x.x.x.x.x-------"},
			form={"A": "abab", "B": "cdcd"}, double=0.2, human=0.006),
		arp=dict(inst=P(i_marimba, bright=0.7), pattern=[0, 2, 1, 2], sections={"B": "..x...x...x...x."}, octave=0, vel=0.5, pan=0.4),
		pad=dict(inst=i_air, sections={"B": "hold"}, center=62, vel=0.5),
	)
	arrange(s, spec)
	rng = np.random.default_rng(77)
	for bar in (2, 5, 10, 13):
		at = s.t(bar, int(rng.integers(4, 12)))
		for k in range(int(rng.integers(2, 4))):
			n = ns(0.07)
			f0 = rng.uniform(2200, 3000)
			sig = osc(glide(f0, f0 * rng.uniform(1.25, 1.5), n, 0.6) * (1 + 0.03 * np.sin(TAU * 60 * tv(n))), n) * env_hump(n, 0.3, 1.0)
			s.put("fx", sig, at + k * 0.09, 0.6, 0.5)
	return s


def song_crystal():
	s = Song("crystal", 104, 16, midi_of("E4"), "major", 81, rt60=2.6, damp=7000)
	s.delay_beats = 0.75
	s.stem("drums", 0.5, rev=0.15)
	s.stem("kick", -6)
	s.stem("bass", -11)
	s.stem("pad", -9.5, rev=0.35)
	s.stem("lead", -9.5, rev=0.28, dly=0.22)
	s.stem("arp", -10, rev=0.3, dly=0.3)
	kit = {
		"kick": (P(d_kick, f0=140, tau=0.24, click=0.2), 0.0, "kick", 0.0),
		"snap": (d_snap, 0.0, "drums", 0.002),
		"hat": (P(d_hat, tau=0.02, tone=1.4), 0.35, "drums", 0.002),
		"rim": (d_rim, -0.3, "drums", 0.002),
	}
	spec = dict(
		chords=[0, 5, 3, 4] * 2 + [3, 4, 2, 5, 3, 4, 1, 4],
		sections=[(0, 8, "A"), (8, 16, "B")], fill_bars=[15], kit=kit,
		drums={
			"A": {"kick": "x.......x.......", "snap": "....x.......x...", "hat": "gxgxgxgxgxgxgxgx"},
			"B": {"kick": "x.....x...x.....", "snap": "....x.......x...", "hat": "gxgxgxgxgxgxgxgx", "rim": "...x.....x....x."},
			"fill": {"rim": "........x.x.xxxx"},
		},
		bass=dict(inst=P(i_bass_pluck, c_hi=1400, tau=0.07), pattern={"A": "R-..R-..5-..R-..", "B": "R-.RR-..5-.5O-L."}),
		pad=dict(inst=P(i_glass, a=0.4), sections={"A": "hold", "B": "hold"}, center=64, vel=0.55, add9=True),
		lead=dict(inst=i_celesta, center=81, seed=83, motifs={
			"a": "x.x.x...x.xx....", "b": "x.x.x.x.x-------", "c": "..x.x.x.x.x.x...", "d": "x...x...x-------"},
			form={"A": "abab", "B": "cdcd"}, double=0.2),
		arp=dict(inst=P(i_bell, ratio=3.5, index=1.2, tau=0.45), pattern=[0, 1, 2, 3, 4, 3, 2, 1], sections={"A": "x.x.x.x.x.x.x.x.", "B": "xxxxxxxxxxxxxxxx"}, octave=1, vel=0.3, pan=0.5, gate=0.6),
	)
	arrange(s, spec)
	return s


def song_sunset():
	s = Song("sunset", 82, 12, midi_of("D#4"), "major", 91, swing=0.33, rt60=1.8, damp=3800)
	s.master_lp = 11000
	s.stem("drums", -2.5, rev=0.12, lp=7000)
	s.stem("kick", -6)
	s.stem("bass", -11.5)
	s.stem("pad", -8, rev=0.22, lp=5000)
	s.stem("lead", -4.5, rev=0.25, dly=0.15, lp=6000)
	kit = {
		"kick": (P(d_kick, f0=105, tau=0.26, click=0.04, drive=1.2), 0.0, "kick", 0.006),
		"snare": (P(d_snare, tone=200, tau=0.11, bright=0.6), 0.05, "drums", 0.008),
		"hat": (P(d_hat, tau=0.03, tone=0.9), 0.3, "drums", 0.006),
		"brush": (d_brush, -0.2, "drums", 0.008),
	}
	spec = dict(
		chords=[0, 5, 1, 4, 0, 5, 1, 4, 3, 2, 1, 4],
		sections=[(0, 4, "A"), (4, 12, "B")], fill_bars=[11], kit=kit,
		drums={
			"A": {"kick": "x.......x.x.....", "snare": "....x.......x...", "hat": "x.x.x.x.x.x.x.x."},
			"B": {"kick": "x.......x.x...g.", "snare": "....x.......x..g", "hat": "x.xgx.x.x.xgx.x.", "brush": "..x.......x....."},
			"fill": {"snare": "....x.......x.gg"},
		},
		bass=dict(inst=P(i_bass_sub, rel=0.08), pattern={"A": "R-----..5-...R..", "B": "R-----..5-..O-L."}),
		pad=dict(inst=i_epiano, sections={"A": "x-----..x-x-....", "B": "x-----..x-x-..x."}, center=63, vel=0.55, sevenths=True),
		lead=dict(inst=P(i_epiano), center=77, seed=93, motifs={
			"a": "..x.x.x---..x...", "b": "x.x.x...x-------", "c": "x..x..x.x.x.x..."},
			form={"B": "abcb"}, gate=0.85, human=0.01, pan=0.2),
	)
	arrange(s, spec)
	# vinyl crackle + hiss (circular texture)
	rng = np.random.default_rng(99)
	L = s.L
	hiss = svf_circ(svf_circ(rng.standard_normal(L), 6000, 0.6), 800, 0.7, "hp") * 0.004
	cr = np.zeros(L)
	idx = rng.integers(0, L, size=int(L / SR * 12))
	cr[idx] = rng.uniform(-1, 1, len(idx)) * rng.uniform(0.2, 1.0, len(idx)) ** 2
	cr = svf_circ(cr, 3500, 1.2, "bp") * 0.12
	s.texture[0] += hiss + cr
	s.texture[1] += np.roll(hiss, 977) + np.roll(cr, 331) * 0.8
	return s


def song_aurora():
	s = Song("aurora", 96, 12, midi_of("A3"), "lydian", 101, rt60=3.4, damp=6000)
	s.delay_beats = 1.0
	s.delay_fb = 0.5
	s.stem("drums", -6.5, rev=0.25)
	s.stem("kick", -9)
	s.stem("bass", -16)
	s.stem("pad", -14, rev=0.45)
	s.stem("lead", -10, rev=0.4, dly=0.25)
	s.stem("arp", 1, rev=0.3, dly=0.2)
	s.stem("fx", -15, rev=0.6)
	kit = {
		"kick": (P(d_kick, f0=115, tau=0.32, click=0.05, drive=1.2), 0.0, "kick", 0.0),
		"hat": (P(d_hat, tau=0.025, tone=1.2), 0.3, "drums", 0.004),
		"shaker": (d_shaker, -0.35, "drums", 0.005),
	}
	spec = dict(
		chords=[0, 1, 5, 4, 0, 1, 5, 4, 2, 1, 0, 4],
		sections=[(0, 4, "A"), (4, 12, "B")], kit=kit,
		drums={
			"A": {"kick": "x...............", "shaker": "..x...x...x...x."},
			"B": {"kick": "x.......x.......", "hat": "..x...x...x...x.", "shaker": "g.x.g.x.g.x.g.x."},
		},
		bass=dict(inst=P(i_bass_sub, rel=0.25), pattern={"A": "R---------------", "B": "R-------R---5---"}),
		pad=dict(inst=P(i_air, a=1.4, r=2.0), sections={"A": "hold", "B": "hold"}, center=64, vel=0.65, add9=True),
		lead=dict(inst=i_flute, center=79, seed=103, motifs={
			"a": "x-----x-x-x-----", "b": "x---x---x-------", "c": "..x-x-x-x-------"},
			form={"B": "abcb"}, gate=0.95, human=0.008),
		arp=dict(inst=P(i_pluck, t60=0.6, bright=0.45), pattern=[0, 1, 2, 1], sections={"B": "x.x.x.x.x.x.x.x."}, octave=0, vel=0.4, pan=0.45),
	)
	arrange(s, spec)
	rng = np.random.default_rng(107)
	for bar in range(12):
		for _ in range(3):
			st = int(rng.integers(0, 16))
			m = s.midi(chord_degs(spec, bar) + int(rng.choice([7, 9, 11, 14])), 1)
			s.put("fx", i_bell(mtof(m), 0.2, 0.3, rng, ratio=2.0, index=0.7, tau=0.8), s.t(bar, st), float(rng.uniform(-0.8, 0.8)))
	return s


def song_lava():
	s = Song("lava", 136, 20, midi_of("D3"), "dorian", 111, rt60=1.6, damp=5000)
	s.delay_beats = 0.75
	s.stem("drums", -9, rev=0.1)
	s.stem("kick", -8)
	s.stem("bass", -11.5, duck=0.35)
	s.stem("pad", -7, rev=0.2, duck=0.5)
	s.stem("lead", -9, rev=0.15, dly=0.2)
	s.stem("arp", -10.5, rev=0.15, dly=0.2, duck=0.3)
	kit = {
		"kick": (P(d_kick, f0=175, tau=0.22, click=0.4, drive=2.2), 0.0, "kick", 0.0),
		"snare": (P(d_snare, tone=200, tau=0.15, bright=1.1), 0.0, "drums", 0.0),
		"clap": (P(d_clap, tau=0.12), 0.0, "drums", 0.0),
		"hat": (P(d_hat, tau=0.025), 0.3, "drums", 0.0),
		"ohat": (P(d_hat, tau=0.12), -0.3, "drums", 0.0),
		"tom": (P(d_tom, f=130), -0.35, "drums", 0.0),
		"tom2": (P(d_tom, f=95), 0.35, "drums", 0.0),
		"crash": (P(d_crash, tau=1.0), 0.0, "drums", 0.0),
	}
	spec = dict(
		chords=[0, 6, 2, 3] * 2 + [2, 6, 3, 3, 2, 6, 4, 4] + [0, 6, 2, 3],
		sections=[(0, 8, "A"), (8, 16, "B"), (16, 20, "C")], fill_bars=[7, 15, 19], crash_bars=[0, 8, 16], kit=kit,
		drums={
			"A": {"kick": "x...x...x...x...", "snare": "....x.......x...", "hat": "xgxgxgxgxgxgxgxg", "ohat": "..x...x...x...x."},
			"B": {"kick": "x...x...x...x.x.", "snare": "....x.......x...", "clap": "....x.......x...", "hat": "xgxgxgxgxgxgxgxg", "ohat": "..x...x...x...x."},
			"C": {"kick": "x...x...x...x...", "snare": "....x..g....x.gg", "hat": "xxxxxxxxxxxxxxxx"},
			"fill": {"tom": "........x.x.x...", "tom2": ".........x.x.xx.", "snare": "....x.......x..."},
		},
		bass=dict(inst=i_bass_drive, pattern={"A": "R.RRR.RRR.RRO.RR", "B": "R.RRR.RRR.RRO.RL", "C": "RRRRRRRRRRRRORRR"}, gate=0.7),
		pad=dict(inst=P(i_lead, kind="saw", cut=2600, vib=0.0, a=0.003, rel=0.06, sub=0.0), sections={"A": "..x...x...x...x.", "B": "x-..x-..x-..x-..", "C": "..x...x...x...x."}, center=62, vel=0.45),
		lead=dict(inst=P(i_lead, kind="saw", cut=3600, vib=0.008, a=0.006), center=74, seed=113, motifs={
			"a": "x-x-x.x-x---x.x.", "b": "x-x-x-x-x-------", "c": "x.xx.xx.x-x-x---", "d": "x---x---x-x-x---"},
			form={"A": "abab", "B": "cdcd", "C": "abab"}, double=0.25, gate=0.9),
		arp=dict(inst=P(i_arp, kind="square", c_lo=800, c_hi=4500, tau=0.08), pattern=[0, 2, 1, 3, 2, 4, 3, 2], sections={"B": "xxxxxxxxxxxxxxxx", "C": "xxxxxxxxxxxxxxxx"}, octave=1, vel=0.45, pan=0.4, gate=0.5),
	)
	arrange(s, spec)
	return s


SONGS = {
	"menu": song_menu, "candy": song_candy, "bubble": song_bubble, "neon": song_neon, "ocean": song_ocean,
	"galaxy": song_galaxy, "jungle": song_jungle, "crystal": song_crystal, "sunset": song_sunset,
	"aurora": song_aurora, "lava": song_lava,
}


def build_music(names=None):
	os.makedirs(MUSIC_DIR, exist_ok=True)
	for name in (names or list(SONGS.keys())):
		song = SONGS[name]()
		x = song.render()
		with tempfile.TemporaryDirectory() as td:
			wav = os.path.join(td, name + ".wav")
			write_wav(wav, x, channels=2)
			out = os.path.join(MUSIC_DIR, name + ".ogg")
			subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", wav, "-c:a", "libvorbis", "-b:a", "96k",
				"-ac", "2", "-ar", str(SR), out], check=True)
		print("music %-8s %5.1fs  %3d bpm  %6.0f KB  rms %.1f dBFS  peak %.2f dBFS" % (
			name, x.shape[1] / SR, song.bpm, os.path.getsize(out) / 1024,
			20 * math.log10(math.sqrt(float(np.mean(x ** 2)))), 20 * math.log10(float(np.max(np.abs(x))))))


def main(argv):
	what = argv[1] if len(argv) > 1 else "all"
	if what in ("all", "sfx"):
		build_sfx()
	if what in ("all", "music"):
		build_music(argv[2:] or None)
	total = 0
	for d in (SFX_DIR, MUSIC_DIR):
		if os.path.isdir(d):
			for f in os.listdir(d):
				if f.endswith((".wav", ".ogg")):
					total += os.path.getsize(os.path.join(d, f))
	print("total audio size: %.2f MB" % (total / 1048576.0))


if __name__ == "__main__":
	main(sys.argv)
