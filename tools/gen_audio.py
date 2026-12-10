#!/usr/bin/env python3
"""
SQUISH - procedural audio generator.

Synthesises every sound effect and every music loop of the game from scratch (numpy only; ffmpeg is used
just to encode OGG Vorbis). All material is original and royalty-free.

    python3 tools/gen_audio.py                 # everything
    python3 tools/gen_audio.py sfx             # only sound effects
    python3 tools/gen_audio.py music [names]   # only (some) music loops
    python3 tools/gen_audio.py check           # objective QA report (peak/RMS/loudness/DC/clicks/seams/size)

SFX:   44.1 kHz, 16-bit, mono WAV, peak-normalised to -3 dBFS, faded in/out (no clicks).
Music: 44.1 kHz stereo OGG Vorbis ~96 kbps, seamless loops. Each song is rendered with a tail of two bars;
       the tail (note releases, delay and reverb) is folded back onto the start so the end flows into the
       beginning exactly like the song playing in a circle.
"""
import math
import os
import re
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
# Every effect is built from three layers, mixed and finished by finish():
#   transient  - click / snap / smack / thump: the first 2-15 ms that make it feel punchy and tight
#   body       - tonal or formant "goo" (pitch-bent resonant voices, bubbles, bells): the character
#   tail       - sparkle / air / short room: the polish (kept below ~7 kHz -> never harsh)
# finish() then adds tasteful saturation, tames the top end, trims the tail and normalises by short-term
# loudness (not peak), so every sound sits at a consistent level before the per-sound mix in AudioManager.

VOWELS = {  # formants F1, F2, F3 (Hz) - a cartoon-sized mouth (slightly smaller/higher than adult speech)
	"oo": (340, 820, 2300), "oh": (480, 900, 2450), "ah": (780, 1250, 2600), "uh": (620, 1100, 2450),
	"eh": (560, 1800, 2550), "ee": (320, 2250, 2950), "mm": (260, 720, 2150),
}


def noise(n, rng):
	return rng.standard_normal(n)


def lpf(x, fc, q=0.707):
	return svf(x, fc, q, "lp")


def hpf(x, fc, q=0.707):
	return svf(x, fc, q, "hp")


def bpf(x, fc, q=1.0):
	return svf(x, fc, q, "bp")


def rounded(x, k=2.5):
	return np.tanh(k * x) / np.tanh(k)


# ---- transients

def t_click(rng, fc=3000.0, q=1.0, tau=0.0016):
	n = ns(max(0.006, tau * 7))
	return bpf(noise(n, rng), fc, q) * env_exp(n, tau, a=0.0002)


def t_smack(rng, fc=1400.0, tau=0.011):
	"""Wet slap: low-passed noise burst."""
	n = ns(tau * 6)
	return lpf(noise(n, rng), fc, 0.9) * env_exp(n, tau, a=0.0004)


def t_thump(f0=170.0, f1=55.0, tau=0.05, punch=0.012, knock=0.8):
	"""Pitch-dropping body thump + a harmonic 'knock' (saturated 2nd/3rd partials, fast decay): the low body
	carries weight on headphones, the knock makes the impact read on small phone speakers (which roll off
	below ~300 Hz)."""
	n = ns(tau * 5 + 0.01)
	t = tv(n)
	f = f1 + (f0 - f1) * np.exp(-t / punch)
	ph = TAU * phase(f, n)
	body = np.sin(ph) * env_exp(n, tau, a=0.0006)
	kn = (np.tanh(2.6 * np.sin(ph)) * 0.6 + 0.45 * np.sin(2 * ph + 0.4) + 0.3 * np.sin(3 * ph + 1.1))
	kn *= env_exp(n, min(tau, 0.04) * 0.55, a=0.0006)
	return body + knock * kn


def t_crunch(rng, tau=0.03, rate=5200.0, fc=4200.0):
	"""Crunchy debris burst: sample-and-hold noise (lo-fi grit) low-passed."""
	n = ns(tau * 5)
	step = max(1, int(SR / rate))
	nz = np.repeat(rng.uniform(-1, 1, n // step + 1), step)[:n]
	return lpf(nz, fc, 0.8) * env_exp(n, tau, a=0.0005)


# ---- bodies

def goo(n, f0, v0="oo", v1="uh", rng=None, breath=0.3, shape=0.7, q=(5.0, 7.0, 9.0), amps=(1.0, 0.6, 0.22), fshift=1.0):
	"""Formant-filtered wet voice: a buzzy source + breath noise through 3 gliding vowel formants."""
	rng = rng or np.random.default_rng(0)
	f = as_arr(f0, n)
	src = wt("saw", f, n, 6000) + breath * noise(n, rng)
	a, b = VOWELS[v0], VOWELS[v1]
	y = np.zeros(n)
	for k in range(3):
		y += svf(src, glide(a[k] * fshift, b[k] * fshift, n, shape), q[k], "bp") * amps[k]
	return y


def bubble(f0, dur=0.05, rise=2.2, tau=None):
	"""Single water bubble: sine with an exponentially rising pitch (the classic 'bloop')."""
	n = ns(dur)
	return osc(glide(f0, f0 * rise, n, 0.6), n) * env_exp(n, tau or dur * 0.35, a=0.0012)


def bubbles(n, rng, count, t0, t1, fmin, fmax, amp, dmin=0.03, dmax=0.07):
	out = np.zeros(n)
	for _ in range(count):
		b = bubble(rng.uniform(fmin, fmax), rng.uniform(dmin, dmax), rng.uniform(1.7, 2.6))
		place(out, b, rng.uniform(t0, t1), amp * rng.uniform(0.45, 1.0))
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


def chime(f, dur=0.8, tau=0.35, bright=1.0):
	"""Layered glassy chime: FM bell + soft octave + inharmonic glint (decays fast)."""
	n = ns(dur)
	t = tv(n)
	x = bell(f, n, 2.0, 1.3 * bright, tau)
	if f * 2 < 9000:
		x += 0.22 * np.sin(TAU * f * 2 * t) * env_exp(n, tau * 0.5, a=0.001)
	if f * 2.76 < 9000:
		x += 0.12 * bright * np.sin(TAU * f * 2.76 * t) * env_exp(n, tau * 0.18, a=0.001)
	return x


def pluck_pop(f, dur=0.35, tau=0.12, index=1.8):
	"""Juicy tonal pop: fast FM pluck with a sine body."""
	n = ns(dur)
	t = tv(n)
	x = fm(f, n, 2.0, index * np.exp(-t / 0.03) + 0.15) * env_exp(n, tau, a=0.0008)
	return x + 0.4 * osc(f, n) * env_exp(n, tau * 1.4, a=0.001)


def stab(freqs, dur, gate, bright=1.0, det=0.006, a=0.006):
	"""Brassy synth stab/chord: detuned saws through a filter envelope, gently driven."""
	n = ns(dur)
	t = tv(n)
	fe = np.clip(1.0 - np.exp(-t / 0.012), 0, 1) * (0.45 + 0.55 * np.exp(-t / 0.18))
	x = np.zeros(n)
	for i, f in enumerate(freqs):
		x += wt_env("saw", f * (1 + det), n, 450, 4200 * bright, fe, 0.13 * i)
		x += wt_env("saw", f * (1 - det), n, 450, 4200 * bright, fe, 0.31 + 0.17 * i)
	x = rounded(x / max(1.0, len(freqs)) * 0.8, 1.6)
	return x * env_adsr(n, a, 0.25, 0.7, 0.1, gate)


def swell_pad(freqs, dur, peak=0.6, cut0=500, cut1=3200, voices=3, cents=12, rng=None):
	n = ns(dur)
	rng = rng or np.random.default_rng(3)
	x = np.zeros(n)
	for f in freqs:
		for v in range(voices):
			c = cents * ((v / max(1, voices - 1)) * 2 - 1)
			x += wt("saw", f * 2 ** (c / 1200.0), n, 4000, rng.random())
	x = svf(x, glide(cut0, cut1, n, 0.6), 0.9)
	return x * env_hump(n, peak, 1.3) / (len(freqs) * voices) ** 0.5


def sparkle(n, rng, count=14, t0=0.0, t1=0.5, fmin=2600, fmax=6800, amp=0.2):
	out = np.zeros(n)
	for _ in range(count):
		at = rng.uniform(t0, t1)
		f = rng.uniform(fmin, fmax)
		gn = ns(rng.uniform(0.035, 0.09))
		g = osc(f, gn) * env_exp(gn, rng.uniform(0.012, 0.028), a=0.0015)
		place(out, g, at, amp * rng.uniform(0.4, 1.0))
	return out


def air(n, rng, fc=4200.0, q=0.9, tau=0.08, a=0.004):
	return bpf(noise(n, rng), fc, q) * env_exp(n, tau, a=a)


def whoosh_noise(n, rng, f0, f1, f2=None, q=1.3, peak=0.4, shape=1.4):
	"""Band-passed noise sweep (f0 -> f1 [-> f2]) with a hump envelope: air rushing past."""
	if f2 is None:
		fc = glide(f0, f1, n, 0.8)
	else:
		h = int(n * peak)
		fc = np.concatenate([glide(f0, f1, h, 0.8), glide(f1, f2, n - h, 1.0)])
	x = bpf(noise(n, rng), fc, q) + 0.35 * bpf(noise(n, rng), fc * 0.5, q * 0.7)
	return x * env_hump(n, peak, shape)


def pw(x):
	"""'Phone weighting' for loudness: 2-pole high-pass at 150 Hz (small speakers roll off below ~200-300 Hz)
	plus a gentle presence lift (+3 dB around 2-5 kHz), roughly what a K-weighted meter on a phone would see."""
	y = svf(x, 150.0, 0.6, "hp")
	return y + 0.4 * svf(y, 3200.0, 0.5, "bp")


def st_loud(x, win=0.04):
	"""Max short-term (win s) RMS of the phone-weighted signal, dBFS."""
	y = pw(np.asarray(x, dtype=np.float64))
	w = min(len(y), ns(win))
	c = np.cumsum(np.concatenate([[0.0], y * y]))
	return 10 * math.log10(max(1e-12, float(np.max(c[w:] - c[:-w]) / w)))


def finish(x, rev=0.0, rt=0.4, hp=70.0, loud=-13.0, drive=1.3, lp=12500.0, fo=0.015, seed=3, tail_db=-48.0,
		max_len=1.15, ceil_db=-1.0, max_limit_db=3.5):
	"""Saturate, room, tame highs, trim, then normalise by short-term loudness with a soft peak ceiling."""
	x = np.asarray(x, dtype=np.float64)
	x = x / max(1e-9, np.max(np.abs(x)))
	if drive > 0:
		x = rounded(x, drive)
	x = svf(x, hp, 0.7, "hp")
	if rev > 0:
		ir = make_ir(rt, dur=rt * 1.1, damp=5200, pre=0.005, seed=seed, stereo=False, er=True)
		dry = np.concatenate([x, np.zeros(len(ir))])
		wet = fft_conv(dry, ir)
		x = dry + wet * rev * (np.max(np.abs(dry)) / max(1e-9, np.max(np.abs(wet))))
	if lp:
		x = svf(x, lp, 0.6)
	thr = np.max(np.abs(x)) * 10 ** (tail_db / 20.0)
	idx = np.nonzero(np.abs(x) > thr)[0]
	if len(idx):
		x = x[:min(len(x), idx[-1] + ns(0.01))]
	if len(x) > ns(max_len):
		x = x[:ns(max_len)]
		fo = max(fo, 0.2)
	x = fades(x.copy(), 0.0006, fo)
	# loudness: max 40 ms RMS of the phone-weighted signal (see pw()) -> `loud` dBFS, but never push peaks
	# more than `max_limit_db` into the ceiling. Weighting = sub-bass the device cannot play does not count.
	st = 10 ** (st_loud(x) / 20.0)
	ceil = 10 ** (ceil_db / 20.0)
	g = min(10 ** (loud / 20.0) / st, ceil * 10 ** (max_limit_db / 20.0) / max(1e-9, np.max(np.abs(x))))
	x = x * g
	k = 0.7 * ceil
	a = np.abs(x)
	over = a > k
	x[over] = np.sign(x[over]) * (k + (ceil - k) * np.tanh((a[over] - k) / (ceil - k)))
	return x


def sfx_stats(x):
	"""-> (phone-weighted short-term loudness dB, spectral centroid Hz, >8 kHz energy share, <100 Hz energy share)"""
	spec = np.abs(np.fft.rfft(x * np.hanning(len(x)))) ** 2
	fr = np.fft.rfftfreq(len(x), 1.0 / SR)
	tot = max(1e-12, float(np.sum(spec)))
	cen = float(np.sum(fr * spec) / tot)
	return st_loud(x), cen, float(np.sum(spec[fr > 8000]) / tot), float(np.sum(spec[fr < 100]) / tot)


# -------------------------------------------------------------------------------------- movement / impacts

def s_squish(v):
	rng = np.random.default_rng(100 + v)
	n = ns(0.32)
	t = tv(n)
	out = np.zeros(n)
	place(out, t_smack(rng, rng.uniform(1100, 1700), 0.010), 0.0, 0.9)
	place(out, t_click(rng, rng.uniform(2000, 2800), 1.2, 0.0014), 0.0, 0.3)
	f0 = glide(rng.uniform(210, 270), rng.uniform(100, 130), n, 0.5) * (1 + 0.06 * np.sin(TAU * rng.uniform(22, 30) * t))
	vs = [("oo", "uh"), ("mm", "oh"), ("uh", "oo"), ("oh", "mm")][v % 4]
	out += goo(n, f0, vs[0], vs[1], rng, breath=0.45, shape=0.6) * env_exp(n, rng.uniform(0.055, 0.075), a=0.004) * 0.9
	pn = ns(0.12)
	place(out, osc(glide(rng.uniform(150, 185), 68, pn, 0.4), pn) * env_exp(pn, 0.035, 0.001), 0.0, 0.55)
	for k in range(2):
		place(out, bubble(rng.uniform(380, 700), rng.uniform(0.035, 0.06), rng.uniform(1.8, 2.6)),
			0.035 + 0.05 * k + rng.uniform(0, 0.03), rng.uniform(0.16, 0.28))
	return finish(out, rev=0.05, rt=0.3, drive=1.6, loud=-14)


def s_stretch():
	rng = np.random.default_rng(7)
	n = ns(0.5)
	t = tv(n)
	jit = 1.0 + 0.4 * svf(rng.standard_normal(n), 25.0, 0.7)
	f0 = glide(95, 150, n, 0.9) * jit
	creak = goo(n, f0, "oo", "ee", rng, breath=0.15, shape=1.0, q=(7, 9, 10))
	slip = 1.0 + 0.35 * np.sign(np.sin(TAU * glide(16, 26, n) * t)) * 0.5
	sq = osc(glide(560, 940, n, 0.9) * (1 + 0.02 * np.sin(TAU * 6.5 * t)), n)
	amp = env_adsr(n, 0.04, 0.2, 0.75, 0.08, 0.38)
	out = (creak * slip * 0.9 + rounded(sq, 1.8) * 0.12) * amp
	place(out, t_click(rng, 1800, 1.4, 0.002), 0.0, 0.25)
	return finish(out, rev=0.05, loud=-15)


def s_bounce(v):
	rng = np.random.default_rng(300 + v)
	n = ns(0.46)
	t = tv(n)
	out = np.zeros(n)
	place(out, t_thump(rng.uniform(150, 180), 52, 0.05, 0.01), 0.0, 1.0)
	place(out, t_click(rng, 2600, 1.0, 0.0012), 0.0, 0.28)
	base = 310.0 * [1.0, 1.12, 0.9][v % 3]
	f = base * (1 + 0.6 * (1 - np.exp(-t / 0.018))) * (1 + 0.08 * np.sin(TAU * 14 * t) * np.exp(-t / 0.1))
	body = rounded(osc(f, n), 1.8) * 0.55 + goo(n, f * 0.5, "oo", "oh", rng, breath=0.1) * 0.45
	out += body * env_exp(n, 0.085, a=0.003)
	place(out, bubble(rng.uniform(600, 800), 0.05, 2.0), 0.06 + rng.uniform(0, 0.03), 0.2)
	return finish(out, rev=0.07, rt=0.35, drive=1.5, loud=-13.5)


def s_boing(v):
	rng = np.random.default_rng(320 + v)
	n = ns(0.7)
	t = tv(n)
	b = [330.0, 370.0][v % 2]
	f = (b - 190 * np.exp(-t / 0.022)) * (1 + 0.13 * np.sin(TAU * 11.5 * t) * np.exp(-t / 0.25))
	x = fm(f, n, 1.0, 2.0 * np.exp(-t / 0.12) + 0.35) * 0.6
	x += goo(n, f, "oo", "ah", rng, breath=0.05, shape=0.5) * 0.45
	x *= env_exp(n, 0.2, a=0.003)
	place(x, t_thump(165, 55, 0.04), 0.0, 0.9)
	place(x, t_click(rng, 3000, 1.0, 0.0012), 0.0, 0.25)
	zn = ns(0.25)
	zing = osc(glide(2200, 2600, zn), zn) * env_exp(zn, 0.05, a=0.002) * (1 + 0.5 * np.sin(TAU * 60 * tv(zn)))
	place(x, zing, 0.01, 0.08)
	return finish(x, rev=0.07, drive=1.4, loud=-13)


def s_wall(v):
	rng = np.random.default_rng(340 + v)
	n = ns(0.24)
	t = tv(n)
	out = np.zeros(n)
	place(out, t_thump(rng.uniform(130, 155), 82, 0.04, 0.01), 0.0, 0.7)
	place(out, t_smack(rng, rng.uniform(1000, 1500), 0.014), 0.0, 0.75)
	f0 = glide(rng.uniform(150, 175), 90, n, 0.5)
	out += goo(n, f0, ["uh", "oh", "ah"][v % 3], "oo", rng, breath=0.5) * env_exp(n, 0.03, a=0.002) * 0.5
	return finish(out, rev=0.04, rt=0.25, drive=1.8, hp=110.0, loud=-15)


def s_squeeze():
	rng = np.random.default_rng(61)
	n = ns(0.34)
	t = tv(n)
	f = glide(880, 560, n, 0.7) * (1 + 0.015 * np.sin(TAU * 30 * t))
	sq = goo(n, f * 0.5, "ee", "oo", rng, breath=0.05, q=(8, 10, 10)) * 0.6 + rounded(osc(f, n), 1.5) * 0.25
	out = sq * env_adsr(n, 0.015, 0.1, 0.6, 0.06, 0.2)
	place(out, t_click(rng, 2200, 1.2, 0.0015), 0.0, 0.3)
	return finish(out, rev=0.05, loud=-14)


def s_unsqueeze():
	rng = np.random.default_rng(62)
	n = ns(0.36)
	out = np.zeros(n)
	place(out, bubble(300, 0.14, 3.0, 0.05), 0.0, 0.9)
	place(out, t_click(rng, 2600, 1.0, 0.0012), 0.0, 0.35)
	place(out, goo(ns(0.12), glide(180, 300, ns(0.12)), "oo", "ah", rng, breath=0.2) * env_exp(ns(0.12), 0.03), 0.0, 0.4)
	out += sparkle(n, rng, 3, 0.06, 0.15, 3000, 5000, 0.1)
	return finish(out, rev=0.06, loud=-14)


def s_split():
	rng = np.random.default_rng(63)
	n = ns(0.5)
	t = tv(n)
	out = np.zeros(n)
	place(out, t_click(rng, 2400, 0.9, 0.002), 0.0, 0.5)
	place(out, t_smack(rng, 1600, 0.012), 0.0, 0.5)
	tear = goo(n, glide(160, 260, n, 0.6), "uh", "ee", rng, breath=0.4) * env_exp(n, 0.07, a=0.01)
	out += tear * 0.55
	for f0, f1, pan_g in ((320, 760, 0.6), (300, 150, 0.6)):
		k = ns(0.22)
		b = rounded(osc(glide(f0, f1, k, 0.45), k), 2.0) * env_exp(k, 0.06, a=0.003)
		place(out, b, 0.06, pan_g)
	out += bubbles(n, rng, 3, 0.08, 0.2, 450, 800, 0.16)
	return finish(out, rev=0.08, loud=-13)


def s_merge():
	rng = np.random.default_rng(64)
	n = ns(0.6)
	t = tv(n)
	out = np.zeros(n)
	sl = goo(n, glide(130, 230, n, 0.8) * (1 + 0.05 * np.sin(TAU * 18 * t)), "oo", "ah", rng, breath=0.5, shape=1.2)
	out += sl * env_hump(n, 0.55, 1.2) * 0.6
	out += bubbles(n, rng, 5, 0.02, 0.3, 300, 650, 0.25)
	place(out, t_thump(140, 68, 0.06), 0.3, 0.7)
	place(out, t_smack(rng, 900, 0.02), 0.3, 0.5)
	out += sparkle(n, rng, 3, 0.33, 0.45, 2800, 4500, 0.08)
	return finish(out, rev=0.08, hp=90.0, loud=-14)


def s_hit(v):
	rng = np.random.default_rng(400 + v)
	n = ns(0.45)
	t = tv(n)
	out = np.zeros(n)
	place(out, t_click(rng, rng.uniform(1700, 2400), 0.8, 0.004), 0.0, 0.8)
	place(out, t_crunch(rng, 0.025, rng.uniform(3500, 5500), 3600), 0.0, 0.55)
	place(out, t_thump(rng.uniform(170, 210), 62, 0.08, 0.014), 0.0, 0.75)
	f0 = glide(rng.uniform(290, 340), rng.uniform(170, 200), n, 0.5)
	oof = goo(n, f0, "ah", "uh", rng, breath=0.25, shape=0.5) * env_exp(n, 0.07, a=0.008)
	place(out, oof, 0.012, 0.55)
	return finish(out, rev=0.07, rt=0.3, drive=2.0, hp=80.0, loud=-12)


def s_death():
	rng = np.random.default_rng(71)
	n = ns(1.15)
	t = tv(n)
	out = np.zeros(n)
	place(out, t_thump(150, 38, 0.2, 0.02), 0.0, 1.0)
	place(out, t_crunch(rng, 0.05, 4000, 3000), 0.0, 0.5)
	burst = lpf(noise(n, rng), glide(3200, 260, n, 0.5), 0.9) * env_exp(n, 0.12, a=0.002)
	out += burst * 0.6
	out += bubbles(n, rng, 12, 0.02, 0.5, 250, 700, 0.22)
	f0 = glide(260, 85, n, 0.9) * (1 + 0.04 * np.sin(TAU * 7 * t))
	wob = goo(n, f0, "oh", "oo", rng, breath=0.3, shape=0.9) * env_adsr(n, 0.05, 0.3, 0.6, 0.25, 0.65)
	place(out, wob, 0.12, 0.45)
	return finish(out, rev=0.18, rt=0.6, drive=1.8, loud=-11.5, fo=0.15)


def s_whoosh(v):
	rng = np.random.default_rng(500 + v)
	n = ns(0.36)
	f1 = [2600, 3200, 2200][v % 3]
	x = whoosh_noise(n, rng, 600, f1, 900, 1.2, 0.45, 1.5)
	t = tv(n)
	x += 0.12 * osc(glide(500, 900, n) , n) * env_hump(n, 0.45, 2.0)
	return finish(x, rev=0.03, drive=1.1, loud=-16)


def s_near_miss(v):
	rng = np.random.default_rng(520 + v)
	n = ns(0.42)
	t = tv(n)
	f1 = [4200, 3600, 4800][v % 3]
	wn = ns(0.2)
	w = whoosh_noise(wn, rng, 900, f1, 1500, 1.5, 0.35, 1.2)
	w += 0.2 * osc(glide(700, 1500, wn, 0.6), wn) * env_hump(wn, 0.35, 2.0)
	out = np.zeros(n)
	place(out, w, 0.0, 1.0)
	notes = [("G6", "D7"), ("E6", "B6"), ("A6", "E7")][v % 3]
	for i, nm in enumerate(notes):
		place(out, chime(hz(nm), 0.25, 0.06, 0.6), 0.15 + 0.05 * i, 0.22)
	out += sparkle(n, rng, 3, 0.14, 0.26, 3500, 6000, 0.06)
	return finish(out, rev=0.06, rt=0.3, drive=1.1, loud=-15)


def s_dash(v):
	rng = np.random.default_rng(540 + v)
	n = ns(0.55)
	t = tv(n)
	out = np.zeros(n)
	place(out, t_click(rng, 2800, 1.0, 0.0018), 0.0, 0.6)
	place(out, t_thump(140, 60, 0.03), 0.0, 0.6)
	zn = ns(0.16)
	zt = tv(zn)
	f = glide([180, 210][v % 2], 1500, zn, 0.55) * (1 + 0.04 * np.sin(TAU * 40 * zt))
	zip_ = (0.6 * osc(f, zn) + 0.3 * wt("saw", f, zn, 3000)) * env_exp(zn, 0.06, a=0.002)
	place(out, zip_, 0.004, 0.55)
	place(out, goo(zn, f * 0.5, "oo", "ee", rng, breath=0.2) * env_exp(zn, 0.05), 0.004, 0.4)
	wn = ns(0.4)
	place(out, whoosh_noise(wn, rng, 1500, 4000, 800, 1.1, 0.15, 1.2), 0.03, 0.55)
	return finish(out, rev=0.05, drive=1.5, loud=-12.5)


def s_charge():
	rng = np.random.default_rng(560)
	n = ns(0.95)
	t = tv(n)
	jit = 1.0 + 0.5 * svf(rng.standard_normal(n), 30.0, 0.7)
	f0 = glide(80, 170, n, 0.9) * jit
	cr = goo(n, f0, "oo", "ee", rng, breath=0.15, shape=1.0, q=(7, 9, 11))
	rate = glide(14, 34, n)
	slip = 1.0 + 0.45 * np.maximum(0, np.sin(TAU * phase(rate, n))) ** 3
	sq = osc(glide(420, 980, n, 1.0) * (1 + 0.012 * np.sin(TAU * 9 * t)), n)
	out = (cr * slip * 0.8 + sq * 0.12 * np.linspace(0.2, 1, n)) * env_adsr(n, 0.12, 1.0, 1.0, 0.06, 0.88)
	out *= np.linspace(0.55, 1.0, n)
	return finish(out, rev=0.04, loud=-14.5, fo=0.06)


def s_smash(v):
	rng = np.random.default_rng(580 + v)
	n = ns(0.75)
	t = tv(n)
	out = np.zeros(n)
	place(out, hpf(t_click(rng, 2200, 0.7, 0.003), 900), 0.0, 1.0)
	place(out, t_crunch(rng, 0.04, [4800, 3800, 6000][v % 3], 4500), 0.0, 0.8)
	place(out, t_thump(rng.uniform(120, 140), 44, 0.1, 0.014), 0.0, 0.9)
	splat = lpf(noise(n, rng), glide(2600, 350, n, 0.5), 1.0) * env_exp(n, 0.07, a=0.002)
	out += splat * 0.5
	place(out, goo(ns(0.3), glide(200, 90, ns(0.3)), "ah", "oo", rng, breath=0.5) * env_exp(ns(0.3), 0.06), 0.005, 0.45)
	out += bubbles(n, rng, 6, 0.03, 0.3, 300, 900, 0.2)
	for _ in range(7):  # debris: little jelly chunks landing
		k = ns(0.03)
		d = osc(rng.uniform(1200, 3200), k) * env_exp(k, 0.006, a=0.0005) + bpf(noise(k, rng), 2500, 2.0) * env_exp(k, 0.004)
		place(out, d, rng.uniform(0.08, 0.45), rng.uniform(0.06, 0.16))
	return finish(out, rev=0.1, rt=0.4, drive=1.9, loud=-11.5)


# -------------------------------------------------------------------------------------------- pickups

def s_collect(v):
	"""Juicy pop + bright C-rooted pluck (C so combo_pitch() can transpose it into the track's key)."""
	rng = np.random.default_rng(200 + v)
	n = ns(0.45)
	out = np.zeros(n)
	place(out, bubble(rng.uniform(480, 620), 0.035, 2.7, 0.012), 0.0, 0.9)
	place(out, t_click(rng, 3200, 1.1, 0.0012), 0.0, 0.3)
	a, b = [("C6", "G6"), ("E6", "C7"), ("G6", "C7"), ("C6", "E6")][v % 4]
	place(out, pluck_pop(hz(a), 0.3, 0.09), 0.012, 0.55)
	place(out, pluck_pop(hz(b), 0.35, 0.13), 0.045, 0.45)
	out += sparkle(n, rng, 4, 0.05, 0.2, 3000, 6000, 0.08)
	return finish(out, rev=0.08, rt=0.35, drive=1.2, loud=-13)


def s_combo():
	"""Combo note, exactly C5 (AudioManager.combo_pitch() maps steps onto the current track's scale)."""
	rng = np.random.default_rng(210)
	n = ns(0.6)
	f = hz("C5")
	out = mallet(f, n, 1.0, tau=0.3) * 0.7
	out += 0.3 * bell(f * 2, n, 3.0, 1.0, 0.15)
	place(out, bubble(500, 0.03, 2.4, 0.01), 0.0, 0.35)
	place(out, t_click(rng, 3000, 1.0, 0.001), 0.0, 0.2)
	return finish(out, rev=0.1, rt=0.45, drive=1.1, loud=-14)


def s_collect_rare():
	rng = np.random.default_rng(31)
	n = ns(1.15)
	out = np.zeros(n)
	place(out, bubble(420, 0.05, 3.0, 0.02), 0.0, 0.8)
	place(out, t_click(rng, 3000, 1.0, 0.0015), 0.0, 0.3)
	place(out, mallet(hz("C5"), ns(0.8), 0.8, 0.35), 0.0, 0.35)
	for i, nm in enumerate(["C6", "E6", "G6", "C7"]):
		place(out, chime(hz(nm), 0.9, 0.32 + 0.05 * i), 0.04 + 0.05 * i, 0.4 + 0.05 * i)
	out += sparkle(n, rng, 16, 0.12, 0.7, 2800, 6800, 0.12)
	sh = ns(0.8)
	place(out, air(sh, rng, 5000, 0.8, 0.25, 0.05), 0.1, 0.06)
	return finish(out, rev=0.2, rt=0.7, drive=1.1, loud=-12.5)


def s_collect_multi():
	rng = np.random.default_rng(41)
	n = ns(0.9)
	t = tv(n)
	notes = [hz(x) for x in ("C5", "E5", "G5", "C6", "E6", "G6", "C7")]
	step = 0.045
	fseq = np.array([notes[min(int(tt / step), len(notes) - 1)] for tt in t])
	fseq = svf(fseq, 140.0, 0.7)
	lead = 0.5 * wt("pulse", fseq * 1.005, n, 4000) + 0.5 * wt("square", fseq * 0.995, n, 4000, 0.3)
	amp = env_adsr(n, 0.004, 0.3, 0.8, 0.12, 0.4)
	out = lead * amp * 0.5
	out += osc(glide(260, 1300, n, 0.8), n) * env_hump(n, 0.4, 1.5) * 0.2
	place(out, bubble(500, 0.04, 2.6, 0.015), 0.0, 0.7)
	out += sparkle(n, rng, 12, 0.25, 0.65, 3000, 6800, 0.14)
	return finish(out, rev=0.16, rt=0.55, drive=1.3, loud=-13)


def s_collect_heart():
	rng = np.random.default_rng(42)
	n = ns(1.0)
	out = np.zeros(n)
	for at in (0.0, 0.16):
		place(out, t_thump(110, 48, 0.06, 0.012), at, 0.8 if at == 0 else 0.6)
	for at, nm, tau in ((0.02, "E5", 0.25), (0.16, "A5", 0.45)):
		k = ns(0.8)
		x = fm(hz(nm), k, 1.0, 1.2 * np.exp(-tv(k) / 0.15) + 0.2) * env_exp(k, tau, a=0.004)
		place(out, x, at, 0.5)
		place(out, chime(hz(nm) * 2, 0.6, tau * 0.6, 0.6), at, 0.14)
	out += sparkle(n, rng, 8, 0.2, 0.6, 2800, 5500, 0.1)
	return finish(out, rev=0.2, rt=0.6, loud=-13)


def s_combo_big():
	rng = np.random.default_rng(51)
	n = ns(1.5)
	t = tv(n)
	out = np.zeros(n)
	place(out, stab([hz(x) for x in ("C4", "E4", "G4", "C5")], 0.9, 0.35), 0.0, 0.5)
	for i, nm in enumerate(["C5", "E5", "G5", "C6", "E6"]):
		place(out, chime(hz(nm), 1.0, 0.45), 0.05 * i, 0.32)
	place(out, t_thump(130, 48, 0.14, 0.015), 0.0, 0.8)
	cym = hpf(noise(n, rng), 5000) * env_exp(n, 0.4, a=0.002)
	out += lpf(cym, 7500) * 0.1
	out += sparkle(n, rng, 20, 0.05, 0.9, 2800, 6800, 0.13)
	return finish(out, rev=0.2, rt=0.8, loud=-11.5, max_len=1.6)


def s_perfect():
	"""Bright double chime (C-rooted): 'ding-DING!'"""
	rng = np.random.default_rng(600)
	n = ns(1.0)
	out = np.zeros(n)
	place(out, t_click(rng, 3500, 1.2, 0.001), 0.0, 0.3)
	for nm in ("C6", "G6"):
		place(out, chime(hz(nm), 0.5, 0.18), 0.0, 0.45)
	for nm in ("E6", "C7"):
		place(out, chime(hz(nm), 0.9, 0.38, 1.1), 0.1, 0.55)
	place(out, mallet(hz("C5"), ns(0.6), 0.6, 0.3), 0.1, 0.3)
	out += sparkle(n, rng, 10, 0.1, 0.45, 3000, 6800, 0.12)
	return finish(out, rev=0.14, rt=0.55, loud=-12.5)


# ------------------------------------------------------------------------------------------- big moments

def s_milestone():
	rng = np.random.default_rng(111)
	n = ns(1.1)
	out = np.zeros(n)
	wn = ns(0.35)
	place(out, whoosh_noise(wn, rng, 500, 3500, None, 1.2, 0.85, 1.5), 0.0, 0.25)
	for i, nm in enumerate(["C5", "E5", "G5", "C6"]):
		place(out, chime(hz(nm), 0.8, 0.3 if i < 3 else 0.5), 0.06 * i, 0.4)
		place(out, stab([hz(nm)], 0.3 if i < 3 else 0.6, 0.06 if i < 3 else 0.35), 0.06 * i, 0.2)
	out += sparkle(n, rng, 12, 0.18, 0.6, 3000, 6800, 0.12)
	return finish(out, rev=0.18, rt=0.6, loud=-12, max_len=1.3)


def s_new_best():
	rng = np.random.default_rng(121)
	n = ns(2.4)
	out = np.zeros(n)
	seq = [("G4", 0.0, 0.08), ("G4", 0.12, 0.08), ("G4", 0.24, 0.08), ("C5", 0.36, 0.22), ("E5", 0.62, 0.1), ("G5", 0.76, 0.1)]
	for nm, at, d in seq:
		place(out, stab([hz(nm), hz(nm) * 2], d + 0.35, d), at, 0.45)
		place(out, mallet(hz(nm) * 2, ns(0.5), 0.8), at, 0.15)
		place(out, t_click(rng, 2500, 1.0, 0.001), at, 0.08)
	place(out, stab([hz(x) for x in ("C4", "G4", "C5", "E5", "G5")], 1.7, 1.1, 1.1), 0.9, 0.55)
	for i, nm in enumerate(("C6", "E6", "G6", "C7")):
		place(out, chime(hz(nm), 1.0, 0.45), 0.9 + 0.045 * i, 0.2)
	place(out, t_thump(110, 42, 0.2, 0.02), 0.9, 0.7)
	cn = ns(1.4)
	place(out, lpf(hpf(noise(cn, rng), 5000), 8000) * env_exp(cn, 0.5, a=0.002), 0.9, 0.14)
	out += sparkle(n, rng, 22, 0.9, 1.9, 2800, 6800, 0.12)
	return finish(out, rev=0.2, rt=0.9, loud=-11.5, fo=0.25, max_len=2.5)


def s_level_up():
	rng = np.random.default_rng(620)
	n = ns(2.3)
	out = np.zeros(n)
	wn = ns(0.45)
	place(out, whoosh_noise(wn, rng, 400, 4000, None, 1.0, 0.9, 1.4), 0.0, 0.25)
	seq = [("C5", 0.0), ("E5", 0.09), ("G5", 0.18), ("C6", 0.27), ("E6", 0.36)]
	for nm, at in seq:
		place(out, chime(hz(nm), 0.7, 0.25), at, 0.35)
		place(out, stab([hz(nm)], 0.3, 0.07), at, 0.25)
	place(out, stab([hz(x) for x in ("F4", "A4", "C5", "F5")], 0.5, 0.12), 0.5, 0.4)
	place(out, stab([hz(x) for x in ("G4", "B4", "D5", "G5")], 0.5, 0.12), 0.65, 0.42)
	place(out, stab([hz(x) for x in ("C4", "G4", "C5", "E5", "G5", "D6")], 1.6, 1.0, 1.15), 0.8, 0.6)
	place(out, t_thump(120, 42, 0.2, 0.02), 0.8, 0.7)
	for i, nm in enumerate(("G6", "C7", "E7")):
		place(out, chime(hz(nm), 0.9, 0.4, 0.8), 0.85 + 0.06 * i, 0.16)
	cn = ns(1.3)
	place(out, lpf(hpf(noise(cn, rng), 5000), 8000) * env_exp(cn, 0.45, a=0.002), 0.8, 0.12)
	out += sparkle(n, rng, 24, 0.8, 1.9, 2800, 6800, 0.12)
	return finish(out, rev=0.2, rt=0.9, loud=-11.5, fo=0.25, max_len=2.4)


def s_fever_start():
	rng = np.random.default_rng(640)
	n = ns(2.1)
	out = np.zeros(n)
	rn = ns(0.78)
	rt = tv(rn)
	riser = bpf(noise(rn, rng), glide(400, 5200, rn, 1.6), 1.6) * 0.6
	sw = wt("saw", glide(110, 880, rn, 1.4), rn, 3000) + wt("saw", glide(110, 880, rn, 1.4) * 1.01, rn, 3000, 0.3)
	riser += lpf(sw, glide(400, 4000, rn, 1.5), 1.4) * 0.35
	trem = 0.75 + 0.25 * np.sin(TAU * phase(glide(6, 28, rn, 1.2), rn))
	riser *= trem * (np.linspace(0, 1, rn) ** 2.2)
	place(out, riser, 0.0, 0.8)
	hit = 0.78
	place(out, t_thump(140, 38, 0.28, 0.02), hit, 1.0)
	place(out, t_crunch(rng, 0.04, 5000, 4000), hit, 0.4)
	place(out, stab([hz(x) for x in ("C4", "G4", "C5", "E5", "G5")], 1.3, 0.6, 1.2), hit, 0.6)
	for i, nm in enumerate(("C6", "G6", "C7")):
		place(out, chime(hz(nm), 1.0, 0.5), hit + 0.03 * i, 0.2)
	cn = ns(1.3)
	place(out, lpf(hpf(noise(cn, rng), 4500), 8000) * env_exp(cn, 0.5, a=0.002), hit, 0.16)
	out += sparkle(n, rng, 20, hit, hit + 0.9, 2800, 6800, 0.12)
	return finish(out, rev=0.18, rt=0.9, loud=-11, fo=0.2, max_len=2.2)


def s_fever_end():
	rng = np.random.default_rng(660)
	n = ns(1.1)
	t = tv(n)
	fr = [hz(x) for x in ("C4", "E4", "G4", "C5")]
	x = np.zeros(n)
	for i, f in enumerate(fr):
		x += wt("saw", f * glide(1.0, 0.94, n, 1.2), n, 4000, 0.2 * i)
	x = lpf(x / 4, glide(5000, 280, n, 0.7), 1.3) * env_adsr(n, 0.004, 0.4, 0.7, 0.2, 0.75)
	out = x * 0.6
	out += whoosh_noise(n, rng, 3000, 300, None, 1.0, 0.1, 1.0) * 0.35
	place(out, goo(ns(0.6), glide(200, 80, ns(0.6)), "ah", "oo", rng, breath=0.4) * env_hump(ns(0.6), 0.3), 0.15, 0.35)
	return finish(out, rev=0.12, rt=0.6, loud=-13.5, fo=0.1)


def s_zone_change():
	rng = np.random.default_rng(680)
	n = ns(2.3)
	out = np.zeros(n)
	wn = ns(0.7)
	place(out, whoosh_noise(wn, rng, 300, 3600, 700, 1.1, 0.55, 1.3), 0.0, 0.7)
	pad = swell_pad([hz(x) for x in ("C4", "G4", "D5", "E5", "B5")], 2.1, 0.45, 500, 3400, rng=rng)
	place(out, pad, 0.15, 0.7)
	for i, nm in enumerate(("G5", "D6", "E6", "B6")):
		place(out, chime(hz(nm), 1.0, 0.5, 0.8), 0.95 + 0.08 * i, 0.16)
	place(out, t_thump(100, 40, 0.18, 0.02), 0.95, 0.35)
	out += sparkle(n, rng, 14, 0.95, 1.8, 2800, 6000, 0.08)
	return finish(out, rev=0.25, rt=1.0, loud=-13, fo=0.3, max_len=2.4)


def s_event_start():
	rng = np.random.default_rng(700)
	n = ns(1.3)
	out = np.zeros(n)
	for at, notes, g in ((0.0, ("A4", "E5"), 0.45), (0.14, ("C5", "G5"), 0.45), (0.32, ("D5", "A5", "D6"), 0.6)):
		d = 0.09 if g < 0.5 else 0.45
		place(out, stab([hz(x) for x in notes], d + 0.4, d, 1.15), at, g)
		place(out, t_thump(150, 50, 0.06, 0.01), at, 0.6)
		place(out, t_click(rng, 2000, 0.8, 0.004), at, 0.35)
	sn = ns(0.25)
	snare = hpf(noise(sn, rng), 1200) * env_exp(sn, 0.07, a=0.001)
	for at in (0.0, 0.14, 0.32):
		place(out, lpf(snare, 6500), at, 0.2)
	wo = ns(0.7)
	tw = tv(wo)
	siren = osc(hz("A5") * (1 + 0.03 * np.sin(TAU * 7 * tw)), wo) * env_adsr(wo, 0.05, 0.3, 0.5, 0.2, 0.4)
	place(out, siren, 0.32, 0.1)
	return finish(out, rev=0.14, rt=0.55, drive=1.5, loud=-11.5, max_len=1.3)


def s_chaser():
	"""Cute-scary gurgle roar of the goo monster."""
	rng = np.random.default_rng(720)
	n = ns(1.45)
	t = tv(n)
	f0 = np.concatenate([glide(70, 98, ns(0.35), 0.6), glide(98, 62, n - ns(0.35), 1.0)])
	f0 = f0 * (1 + 0.05 * np.sin(TAU * 6.5 * t) + 0.03 * svf(rng.standard_normal(n), 20.0, 0.7))
	roar = goo(n, f0, "oh", "ah", rng, breath=0.8, shape=0.5) * 0.7 + goo(n, f0 * 1.01, "ah", "oo", rng, breath=0.6, shape=1.4) * 0.5
	gurgle = 1.0 + 0.6 * np.maximum(0, np.sin(TAU * phase(9 + 5 * svf(rng.standard_normal(n), 3.0, 0.7), n))) ** 4
	roar = rounded(roar * gurgle / 2.0, 3.0)
	out = roar * env_adsr(n, 0.08, 0.5, 0.75, 0.35, 1.0)
	out += osc(f0 * 0.5, n) * env_adsr(n, 0.08, 0.5, 0.75, 0.35, 1.0) * 0.35
	out += bubbles(n, rng, 16, 0.0, 1.1, 140, 420, 0.3, 0.05, 0.11)
	return finish(out, rev=0.12, rt=0.5, drive=1.6, loud=-12, fo=0.2, max_len=1.45)


def s_capsule():
	"""Capsule machine: crank ratchet rattle accelerating, then a plastic pop + reveal chime."""
	rng = np.random.default_rng(740)
	n = ns(2.2)
	out = np.zeros(n)
	at = 0.0
	gap = 0.11
	k = 0
	while at < 0.95:
		cn = ns(0.04)
		ct = tv(cn)
		click = bpf(noise(cn, rng), rng.uniform(2200, 3000), 2.0) * env_exp(cn, 0.005, a=0.0003)
		knock = osc(rng.uniform(820, 980) * (1 + 0.2 * np.exp(-ct / 0.004)), cn) * env_exp(cn, 0.012, a=0.0005)
		rattle = bubbles(cn, rng, 2, 0.0, 0.02, 1500, 2600, 0.2, 0.01, 0.02)
		place(out, click * 0.6 + knock * 0.5 + rattle, at, 0.55 + 0.35 * (at / 0.95))
		k += 1
		at += gap
		gap = max(0.045, gap * 0.9)
	pop = 1.05
	place(out, bubble(260, 0.09, 3.2, 0.03), pop, 1.0)
	place(out, t_click(rng, 2600, 1.0, 0.0018), pop, 0.5)
	place(out, t_thump(150, 60, 0.05), pop, 0.6)
	for i, nm in enumerate(("G5", "C6", "E6", "G6", "C7")):
		place(out, chime(hz(nm), 0.9, 0.4), pop + 0.06 + 0.055 * i, 0.32)
	out += sparkle(n, rng, 18, pop + 0.1, pop + 0.9, 2800, 6800, 0.12)
	return finish(out, rev=0.16, rt=0.6, loud=-12, fo=0.25, max_len=2.3)


# ------------------------------------------------------------------------------------- jingles / misc

def s_game_over():
	rng = np.random.default_rng(130)
	n = ns(2.6)
	out = np.zeros(n)
	seq = [("G5", 0.0, 0.18), ("F#5", 0.22, 0.18), ("F5", 0.44, 0.18), ("E5", 0.68, 1.0)]
	for nm, at, d in seq:
		k = ns(d + 0.6)
		tt = tv(k)
		vib = 0.025 if d > 0.5 else 0.004
		f = hz(nm) * (1 + vib * np.sin(TAU * 5.5 * tt) * np.clip((tt - 0.15) / 0.3, 0, 1))
		v = goo(k, f * 0.5, "oo", "oh" if d > 0.5 else "oo", rng, breath=0.05, q=(6, 8, 9)) * env_adsr(k, 0.02, 0.3, 0.7, 0.2, d)
		place(out, v, at, 0.35)
		place(out, mallet(hz(nm), ns(0.9), 0.7), at, 0.4)
	pad = swell_pad([hz(x) for x in ("C4", "E4", "G4", "C5")], 1.8, 0.25, 400, 1600, rng=rng)
	place(out, pad, 0.68, 0.45)
	place(out, chime(hz("E6"), 0.9, 0.3), 1.86, 0.2)
	place(out, chime(hz("C7"), 0.9, 0.3), 1.98, 0.14)
	return finish(out, rev=0.22, rt=0.8, loud=-13, fo=0.1, max_len=2.9)


def s_warning():
	rng = np.random.default_rng(140)
	n = ns(0.62)
	out = np.zeros(n)
	for at, nm in ((0.0, "A5"), (0.2, "E5")):
		k = ns(0.32)
		tt = tv(k)
		x = (0.6 * wt("square", hz(nm), k, 2200) + 0.4 * osc(hz(nm), k)) * env_adsr(k, 0.005, 0.1, 0.6, 0.06, 0.15)
		x *= 1 + 0.3 * np.sin(TAU * 24 * tt)
		place(out, x, at, 0.5)
		place(out, t_click(rng, 2500, 1.2, 0.001), at, 0.15)
	return finish(out, rev=0.08, loud=-13.5)


def s_safe_zone():
	rng = np.random.default_rng(150)
	n = ns(1.15)
	out = np.zeros(n)
	for i, nm in enumerate(("C5", "E5", "G5", "B5", "D6")):
		k = ns(1.0)
		tt = tv(k)
		x = (osc(hz(nm) * 1.002, k) + osc(hz(nm) * 0.998, k, 0.3) + 0.3 * osc(hz(nm) * 2, k)) * env_adsr(k, 0.05, 0.5, 0.5, 0.3, 0.5)
		place(out, x, 0.04 * i, 0.18)
	out += bubbles(n, rng, 10, 0.0, 0.7, 400, 1100, 0.2)
	out += air(n, rng, 3500, 0.8, 0.4, 0.15) * 0.1
	out += sparkle(n, rng, 10, 0.1, 0.8, 2800, 6000, 0.08)
	return finish(out, rev=0.22, rt=0.8, loud=-14)


def s_spawn():
	rng = np.random.default_rng(160)
	n = ns(0.55)
	out = np.zeros(n)
	gn = ns(0.25)
	place(out, goo(gn, glide(120, 320, gn, 0.6), "mm", "ah", rng, breath=0.3) * env_hump(gn, 0.6, 1.2), 0.0, 0.6)
	place(out, bubble(300, 0.1, 3.0, 0.035), 0.18, 0.9)
	place(out, t_click(rng, 2800, 1.0, 0.0015), 0.18, 0.35)
	out += sparkle(n, rng, 8, 0.2, 0.4, 3000, 6000, 0.12)
	return finish(out, rev=0.1, loud=-13.5)


def tick(f, rng, dur=0.07, tau=0.012):
	n = ns(dur)
	x = osc(f * (1 + 0.15 * np.exp(-tv(n) / 0.003)), n) * env_exp(n, tau, a=0.0004)
	place(x, t_click(rng, 3200, 1.2, 0.0008), 0.0, 0.4)
	return x


def s_ui_click():
	rng = np.random.default_rng(170)
	n = ns(0.1)
	out = np.zeros(n)
	place(out, tick(1250, rng), 0.0, 1.0)
	place(out, bubble(700, 0.03, 1.8, 0.01), 0.0, 0.3)
	return finish(out, rev=0.0, drive=1.1, loud=-14)


def s_ui_toggle():
	rng = np.random.default_rng(172)
	n = ns(0.16)
	out = np.zeros(n)
	place(out, tick(900, rng), 0.0, 0.8)
	place(out, tick(1400, rng), 0.05, 0.9)
	place(out, bubble(800, 0.03, 1.6, 0.01), 0.05, 0.25)
	return finish(out, rev=0.0, drive=1.1, loud=-14)


def coin(f, n, tau=0.13):
	t = tv(n)
	x = np.sin(TAU * f * t) + 0.55 * np.sin(TAU * f * 1.502 * t + 1.0) * np.exp(-t / (tau * 0.6))
	x += 0.25 * np.sin(TAU * f * 2.73 * t) * np.exp(-t / (tau * 0.25))
	return x * env_exp(n, tau, a=0.0008)


def s_unlock():
	rng = np.random.default_rng(190)
	n = ns(1.7)
	out = np.zeros(n)
	wn = ns(0.5)
	place(out, whoosh_noise(wn, rng, 400, 3800, None, 1.1, 0.9, 1.4), 0.0, 0.3)
	place(out, bubble(280, 0.08, 3.0, 0.03), 0.42, 0.7)
	for i, nm in enumerate(("C5", "G5", "C6", "E6", "G6", "C7")):
		place(out, chime(hz(nm), 1.1, 0.5), 0.45 + 0.05 * i, 0.3)
	place(out, swell_pad([hz(x) for x in ("C4", "G4", "E5")], 1.2, 0.3, 600, 2500, rng=rng), 0.4, 0.3)
	out += sparkle(n, rng, 20, 0.45, 1.3, 2800, 6800, 0.13)
	return finish(out, rev=0.22, rt=0.8, loud=-12, fo=0.2, max_len=1.8)


def s_error():
	rng = np.random.default_rng(200)
	n = ns(0.42)
	out = np.zeros(n)
	for at, f in ((0.0, 196.0), (0.15, 165.0)):
		k = ns(0.16)
		x = goo(k, f, "uh", "uh", rng, breath=0.1) * 0.6 + lpf(wt("square", f, k, 1500), 1200) * 0.4
		place(out, x * env_adsr(k, 0.004, 0.08, 0.6, 0.04, 0.09), at, 0.7)
		place(out, t_thump(160, 80, 0.02), at, 0.4)
	return finish(out, rev=0.05, drive=1.4, loud=-14)


def s_reward():
	rng = np.random.default_rng(210)
	n = ns(1.0)
	out = np.zeros(n)
	for i, nm in enumerate(("E6", "G6", "C7")):
		place(out, coin(hz(nm), ns(0.6), 0.14 + 0.06 * i), 0.06 * i, 0.45)
	place(out, bubble(500, 0.04, 2.5, 0.015), 0.0, 0.5)
	out += sparkle(n, rng, 12, 0.1, 0.6, 3000, 6800, 0.12)
	return finish(out, rev=0.14, rt=0.5, loud=-12.5)


def s_countdown():
	rng = np.random.default_rng(220)
	n = ns(0.4)
	out = np.zeros(n)
	place(out, chime(hz("C6"), 0.4, 0.12), 0.0, 0.6)
	place(out, t_click(rng, 3000, 1.2, 0.001), 0.0, 0.25)
	place(out, t_thump(150, 70, 0.02), 0.0, 0.3)
	return finish(out, rev=0.08, loud=-13)


def s_go():
	rng = np.random.default_rng(230)
	n = ns(0.9)
	out = np.zeros(n)
	place(out, stab([hz(x) for x in ("C5", "E5", "G5", "C6")], 0.8, 0.3, 1.2), 0.0, 0.6)
	place(out, chime(hz("C7"), 0.7, 0.3), 0.0, 0.2)
	place(out, t_thump(150, 50, 0.08), 0.0, 0.6)
	wn = ns(0.4)
	place(out, whoosh_noise(wn, rng, 600, 4000, None, 1.1, 0.8, 1.2), 0.0, 0.2)
	out += sparkle(n, rng, 8, 0.05, 0.4, 3000, 6800, 0.1)
	return finish(out, rev=0.14, rt=0.5, loud=-12)


# ------------------------------------------------------------------------------------ v1.2 kit helpers

def riser(dur, rng, f0=300.0, f1=4200.0, tone=0.35, curve=1.6, q=1.4):
	"""Band-passed noise sweep + filtered detuned saw sweep, squared fade-in: tension builder."""
	n = ns(dur)
	fc = glide(f0, f1, n, curve)
	x = bpf(noise(n, rng), fc, q) * 0.6
	if tone:
		fs = glide(f0 * 0.5, f1 * 0.25, n, curve)
		sw = wt("saw", fs, n, 3200) + wt("saw", fs * 1.008, n, 3200, 0.37)
		x += lpf(sw * 0.5, fc * 0.8, 1.2) * tone
	return x * np.linspace(0.0, 1.0, n) ** 2


def shatter(n, rng, count=18, t1=0.22, fmin=2000.0, fmax=6200.0, amp=0.3):
	"""Glass shards: inharmonic 3-partial pings scattered (denser at the start), partials kept < 9 kHz."""
	out = np.zeros(n)
	for _ in range(count):
		at = t1 * rng.random() ** 2
		f = rng.uniform(fmin, fmax)
		k = ns(rng.uniform(0.04, 0.12))
		tt = tv(k)
		g = np.sin(TAU * f * tt)
		for mult, a in ((1.73, 0.5), (2.41, 0.28)):
			if f * mult < 9000:
				g += a * np.sin(TAU * f * mult * tt + rng.uniform(0, 6))
		g *= np.exp(-tt / rng.uniform(0.01, 0.035)) * np.clip(tt / 0.0004, 0, 1)
		place(out, g, at, amp * rng.uniform(0.3, 1.0))
	return out


def choir(freqs, dur, vowel="ah", rng=None, a=0.12, r=0.5, gate=None, vib=0.006):
	"""'Aah' pad: detuned saw stack (3 per note) through the vowel's three formants, light vibrato."""
	rng = rng or np.random.default_rng(5)
	n = ns(dur)
	t = tv(n)
	src = np.zeros(n)
	for f in freqs:
		for c in (-9.0, 0.0, 8.0):
			fr = f * 2 ** (c / 1200.0) * (1 + vib * np.sin(TAU * rng.uniform(4.6, 5.6) * t + rng.uniform(0, 6)))
			src += wt("saw", fr, n, 5000, rng.random())
	src = src / math.sqrt(3 * len(freqs)) + 0.05 * noise(n, rng)
	F = VOWELS[vowel]
	y = bpf(src, F[0], 4.0) + 0.7 * bpf(src, F[1], 6.0) + 0.25 * bpf(src, F[2], 8.0)
	return y * env_adsr(n, a, 0.5, 0.85, r, gate if gate is not None else dur - r * 2)


def sub_drop(f0, f1, dur, tau=None):
	n = ns(dur)
	x = osc(glide(f0, f1, n, 0.7), n)
	return rounded(x * env_exp(n, tau or dur * 0.35, a=0.003), 1.6)


def clang(f, n, rng, tau=0.12):
	"""Metallic hit: inharmonic partials (bar/plate ratios) + a noise strike."""
	t = tv(n)
	x = np.zeros(n)
	for mult, a, tm in ((1.0, 1.0, 1.0), (2.76, 0.6, 0.55), (5.4, 0.3, 0.3), (8.93, 0.15, 0.15)):
		if f * mult < 8500:
			x += a * np.sin(TAU * f * mult * t + rng.uniform(0, 6)) * np.exp(-t / (tau * tm))
	x += bpf(noise(n, rng), f * 3, 1.5) * np.exp(-t / 0.006) * 0.6
	return x * np.clip(t / 0.0004, 0, 1)


def fanfare_hit(out, rng, at, notes, gate, gain=0.55, drums=True, bright=1.15):
	"""Chord stab + octave chime + kick/snare punch at `at` (shared by the jingles)."""
	place(out, stab([hz(x) for x in notes], gate + 0.45, gate, bright), at, gain)
	if drums:
		place(out, t_thump(150, 50, 0.07, 0.01), at, 0.75)
		sn = ns(0.2)
		place(out, lpf(hpf(noise(sn, rng), 1500), 7000) * env_exp(sn, 0.06, a=0.0008), at, 0.22)
		place(out, t_click(rng, 2400, 0.9, 0.002), at, 0.25)


def drum_roll(dur, rng, rate0=14.0, rate1=26.0):
	n = ns(dur)
	out = np.zeros(n)
	at = 0.0
	while at < dur - 0.03:
		x = at / dur
		k = ns(0.09)
		hit = lpf(hpf(noise(k, rng), 1400), 6500) * env_exp(k, 0.035, a=0.0006)
		hit += 0.4 * osc(200 * (1 + 0.2 * np.exp(-tv(k) / 0.01)), k) * env_exp(k, 0.03)
		place(out, hit, at, 0.25 + 0.75 * x ** 1.5)
		at += 1.0 / (rate0 + (rate1 - rate0) * x)
	return out


# ------------------------------------------------------------------------------------ v1.2 power-ups

def s_powerup_spawn():
	"""A power-up bubble appears: soft rising bloop, airy swirl, quick G-C-E bell sparkle (quiet, inviting)."""
	rng = np.random.default_rng(800)
	n = ns(0.75)
	out = np.zeros(n)
	place(out, bubble(240, 0.12, 3.2, 0.04), 0.0, 0.8)
	place(out, t_click(rng, 2400, 1.0, 0.0015), 0.0, 0.2)
	wn = ns(0.35)
	place(out, whoosh_noise(wn, rng, 700, 3200, None, 2.0, 0.8, 1.4), 0.0, 0.18)
	for i, nm in enumerate(("G5", "C6", "E6")):
		place(out, chime(hz(nm), 0.5, 0.16, 0.7), 0.09 + 0.045 * i, 0.3)
	out += sparkle(n, rng, 6, 0.12, 0.4, 3000, 6000, 0.08)
	return finish(out, rev=0.14, rt=0.5, drive=1.1, loud=-15.5)


def s_powerup_pickup(v):
	"""Grab a power-up: juicy pop + rising power sweep + fast bright arpeggio (3 voicings, all C major)."""
	rng = np.random.default_rng(810 + v)
	n = ns(0.8)
	out = np.zeros(n)
	place(out, bubble(rng.uniform(380, 460), 0.05, 2.8, 0.018), 0.0, 0.9)
	place(out, t_click(rng, 3000, 1.0, 0.0012), 0.0, 0.35)
	place(out, t_thump(190, 90, 0.04, 0.008, knock=0.5), 0.0, 0.45)
	sw = ns(0.28)
	place(out, rounded(osc(glide(220, 900, sw, 0.7), sw), 1.6) * env_hump(sw, 0.3, 1.2), 0.0, 0.22)
	place(out, whoosh_noise(sw, rng, 900, 4200, None, 1.6, 0.85, 1.3), 0.0, 0.2)
	arps = [("C6", "E6", "G6", "C7"), ("C6", "G6", "C7", "E7"), ("E6", "G6", "C7", "G7")][v % 3]
	for i, nm in enumerate(arps):
		place(out, pluck_pop(hz(nm), 0.35, 0.09 + 0.03 * i, 1.4), 0.03 + 0.04 * i, 0.32 + 0.04 * i)
	place(out, chime(hz(arps[-1]), 0.6, 0.25, 0.8), 0.15, 0.18)
	out += sparkle(n, rng, 9, 0.12, 0.5, 3000, 6500, 0.1)
	return finish(out, rev=0.14, rt=0.5, drive=1.25, loud=-13)


def s_powerup_end():
	"""Power-up runs out: soft deflating two-note fall (G5 -> C5) with a gentle wobble."""
	rng = np.random.default_rng(830)
	n = ns(0.7)
	out = np.zeros(n)
	for at, a, b in ((0.0, "G5", "E5"), (0.14, "D5", "C5")):
		k = ns(0.35)
		f = glide(hz(a), hz(b), k, 0.5)
		x = (0.55 * wt("tri", f, k, 3000) + 0.45 * osc(f, k)) * env_adsr(k, 0.006, 0.12, 0.5, 0.08, 0.16)
		place(out, x, at, 0.45)
		place(out, mallet(hz(b), ns(0.4), 0.6, 0.18), at, 0.3)
	gn = ns(0.4)
	place(out, goo(gn, glide(240, 120, gn, 0.7), "oh", "oo", rng, breath=0.35) * env_hump(gn, 0.25, 1.2), 0.1, 0.3)
	return finish(out, rev=0.12, rt=0.45, drive=1.2, loud=-15)


def s_shield_up():
	"""Shield bubble forms: resonant rising sweep, warm two-note hum with shimmer, glassy 'ting' when sealed."""
	rng = np.random.default_rng(840)
	n = ns(0.95)
	t = tv(n)
	out = np.zeros(n)
	sw = ns(0.4)
	place(out, bpf(noise(sw, rng), glide(350, 3000, sw, 1.2), 4.0) * env_hump(sw, 0.85, 1.2), 0.0, 0.35)
	hum = (osc(hz("C5") * 1.003, n) + osc(hz("G5") * 0.997, n, 0.4) * 0.7 + 0.25 * osc(hz("C6"), n, 0.2))
	hum *= (1 + 0.25 * np.sin(TAU * 11 * t)) * env_adsr(n, 0.25, 0.3, 0.6, 0.25, 0.55)
	out += hum * 0.22
	place(out, bubble(300, 0.12, 2.6, 0.05), 0.3, 0.5)
	place(out, chime(hz("E6"), 0.6, 0.25, 1.0), 0.36, 0.35)
	place(out, chime(hz("B6"), 0.5, 0.18, 0.7), 0.4, 0.15)
	out += sparkle(n, rng, 8, 0.35, 0.7, 3000, 6000, 0.08)
	return finish(out, rev=0.18, rt=0.6, drive=1.1, loud=-14)


def s_shield_break():
	"""Shield absorbs a hit: bubble 'pop' + glass shards + a padded thump (you are safe, but it is gone)."""
	rng = np.random.default_rng(850)
	n = ns(0.8)
	out = np.zeros(n)
	place(out, t_click(rng, 2600, 0.8, 0.003), 0.0, 0.7)
	place(out, t_thump(170, 60, 0.06, 0.01), 0.0, 0.75)
	place(out, bubble(500, 0.04, 2.0, 0.012), 0.0, 0.6)
	nb = ns(0.25)
	place(out, lpf(noise(nb, rng), glide(6000, 900, nb, 0.5), 0.8) * env_exp(nb, 0.04, a=0.0005), 0.0, 0.5)
	out += shatter(n, rng, 20, 0.25, 1900, 6000, 0.26)
	place(out, clang(hz("E6"), ns(0.5), rng, 0.12), 0.004, 0.2)
	return finish(out, rev=0.16, rt=0.5, drive=1.4, loud=-13)


def s_magnet_on():
	"""Magnet power: electric 'vwom-vwom' hum swelling up + a bright metallic ping."""
	rng = np.random.default_rng(860)
	n = ns(0.9)
	t = tv(n)
	f = glide(110, 165, n, 0.8) * (1 + 0.02 * np.sin(TAU * 9 * t))
	buzz = wt("saw", f, n, 2500) * 0.5 + wt("square", f * 2.005, n, 2000, 0.3) * 0.3
	buzz = lpf(buzz, glide(400, 2600, n, 0.6) * (1 + 0.5 * np.sin(TAU * 7.5 * t)), 2.5)
	out = rounded(buzz * 1.5, 1.8) * env_adsr(n, 0.05, 0.3, 0.6, 0.2, 0.6) * 0.6
	place(out, t_click(rng, 2800, 1.2, 0.0015), 0.0, 0.35)
	place(out, clang(hz("A5"), ns(0.6), rng, 0.2), 0.02, 0.25)
	place(out, chime(hz("E6"), 0.5, 0.2, 0.8), 0.05, 0.2)
	out += sparkle(n, rng, 6, 0.1, 0.6, 2800, 5200, 0.06)
	return finish(out, rev=0.1, rt=0.45, drive=1.3, loud=-14.5)


def s_giant_on():
	"""Grow giant: low 'whooomp' growth glide + heavy stomp + a low power chord."""
	rng = np.random.default_rng(870)
	n = ns(1.1)
	t = tv(n)
	out = np.zeros(n)
	gn = ns(0.45)
	grow = goo(gn, glide(90, 200, gn, 0.8), "oo", "ah", rng, breath=0.3, fshift=0.8) * env_hump(gn, 0.85, 1.2)
	place(out, grow, 0.0, 0.55)
	place(out, rounded(osc(glide(55, 110, gn, 0.8), gn), 2.0) * env_hump(gn, 0.85, 1.4), 0.0, 0.4)
	hit = 0.42
	place(out, t_thump(140, 40, 0.16, 0.016), hit, 1.0)
	place(out, t_crunch(rng, 0.035, 3800, 3000), hit, 0.35)
	place(out, stab([hz(x) for x in ("C3", "G3", "C4", "E4")], 0.6, 0.25, 0.9), hit, 0.4)
	place(out, t_smack(rng, 900, 0.02), hit, 0.4)
	return finish(out, rev=0.14, rt=0.5, drive=1.6, loud=-13)


def s_ghost_on():
	"""Ghost mode: airy breathy 'wooo' with vibrato, a reverse-swelling shimmer, slightly eerie fifths."""
	rng = np.random.default_rng(880)
	n = ns(1.0)
	t = tv(n)
	f = hz("G4") * (1 + 0.03 * np.sin(TAU * 5.5 * t)) * glide(0.85, 1.0, n, 0.4)
	woo = goo(n, f, "oo", "oh", rng, breath=0.9, shape=0.8, q=(8, 10, 12)) * env_adsr(n, 0.15, 0.4, 0.6, 0.3, 0.6)
	out = woo * 0.55
	out += choir([hz("D5"), hz("A5")], 1.0, "oo", rng, a=0.3, r=0.35, gate=0.55, vib=0.012) * 0.35
	sw = air(n, rng, 2600, 1.0, 0.6, 0.35) * 0.35
	out += sw
	out += sparkle(n, rng, 6, 0.1, 0.6, 2400, 4800, 0.06)
	return finish(out, rev=0.3, rt=0.8, drive=1.1, loud=-15, fo=0.15)


def s_slowtime_on():
	"""Slow time: chord drops into a tape-stop, ticking clock slows, low whoosh underneath."""
	rng = np.random.default_rng(890)
	n = ns(1.2)
	t = tv(n)
	out = np.zeros(n)
	sl = glide(1.0, 0.5, n, 0.6)
	ch = np.zeros(n)
	for i, nm in enumerate(("C5", "E5", "G5", "C6")):
		ch += wt("tri", hz(nm) * sl, n, 3500, 0.2 * i) * (0.7 if i < 3 else 0.4)
	ch = lpf(ch, glide(4000, 700, n, 0.7), 0.9) * env_adsr(n, 0.004, 0.5, 0.6, 0.25, 0.8)
	out += ch * 0.35
	at = 0.0
	gap = 0.07
	while at < 0.95:
		k = ns(0.05)
		place(out, osc(2200 * (1 + 0.2 * np.exp(-tv(k) / 0.003)), k) * env_exp(k, 0.008, a=0.0003), at, 0.22)
		place(out, t_click(rng, 3000, 1.5, 0.001), at, 0.15)
		at += gap
		gap *= 1.32
	place(out, whoosh_noise(n, rng, 2500, 400, None, 1.0, 0.15, 1.0), 0.0, 0.35)
	place(out, sub_drop(120, 50, 0.6), 0.0, 0.35)
	return finish(out, rev=0.2, rt=0.7, drive=1.2, loud=-14, fo=0.12, max_len=1.25)


# ----------------------------------------------------------------------------------- v1.2 adventure

def s_star(level, v):
	"""Results star lands: soft thunk + chime, rising per star (E6 / G6 / C7); the 3rd adds a sparkle shower and
	a chord bloom. Variants keep the pitches (the trio must stay a clean rising sequence) and vary the sparkle."""
	rng = np.random.default_rng(900 + 10 * level + v)
	n = ns(0.85 if level < 3 else 1.1)
	out = np.zeros(n)
	note = ("E6", "G6", "C7")[level - 1]
	low = ("C5", "E5", "G5")[level - 1]
	place(out, t_thump(200, 80, 0.04, 0.008, knock=0.6), 0.0, 0.55)
	place(out, t_click(rng, 3200, 1.1, 0.0012), 0.0, 0.3)
	place(out, bubble(rng.uniform(420, 520), 0.04, 2.6, 0.014), 0.0, 0.45)
	place(out, mallet(hz(low), ns(0.6), 0.8, 0.28), 0.005, 0.38)
	place(out, chime(hz(note), 0.8, 0.32 + 0.06 * level, 1.0), 0.01, 0.5)
	place(out, chime(hz(note) * 1.5, 0.6, 0.2, 0.6), 0.05 + 0.01 * v, 0.14)
	out += sparkle(n, rng, 6 + 4 * level, 0.04, 0.5 + 0.1 * level, 3000, 6800, 0.08 + 0.02 * level)
	if level == 3:
		place(out, swell_pad([hz(x) for x in ("C5", "E5", "G5")], 0.9, 0.15, 900, 3400, rng=rng), 0.02, 0.3)
		for i, nm in enumerate(("E6", "G6", "C7")):
			place(out, chime(hz(nm), 0.7, 0.3), 0.08 + 0.05 * i, 0.16)
	return finish(out, rev=0.16, rt=0.6, drive=1.15, loud=-13.5 if level < 3 else -12.5, max_len=1.15)


def s_checkpoint():
	"""Checkpoint flag: whip-whoosh + bright 'ding-ding' (C6 -> G6) over a warm chord stab."""
	rng = np.random.default_rng(940)
	n = ns(1.05)
	out = np.zeros(n)
	wn = ns(0.22)
	place(out, whoosh_noise(wn, rng, 900, 4200, 1600, 1.6, 0.6, 1.2), 0.0, 0.35)
	place(out, t_click(rng, 2600, 0.9, 0.003), 0.15, 0.4)
	place(out, t_thump(170, 70, 0.04, 0.008), 0.15, 0.5)
	place(out, stab([hz(x) for x in ("C5", "E5", "G5")], 0.6, 0.22, 1.1), 0.16, 0.35)
	place(out, chime(hz("C6"), 0.6, 0.2), 0.16, 0.45)
	place(out, chime(hz("G6"), 0.8, 0.35), 0.28, 0.45)
	out += sparkle(n, rng, 10, 0.2, 0.7, 3000, 6500, 0.1)
	return finish(out, rev=0.16, rt=0.55, loud=-13.5)


def s_finish():
	"""Finish line: confetti popper burst + crackle + bright major stab and bell flourish."""
	rng = np.random.default_rng(950)
	n = ns(1.5)
	out = np.zeros(n)
	pn = ns(0.12)
	place(out, lpf(noise(pn, rng), 3800, 0.8) * env_exp(pn, 0.02, a=0.0005), 0.0, 0.7)
	place(out, t_thump(160, 55, 0.08, 0.01), 0.0, 0.8)
	place(out, t_click(rng, 2000, 0.8, 0.003), 0.0, 0.5)
	for _ in range(26):  # confetti crackle
		k = ns(0.012)
		place(out, bpf(noise(k, rng), rng.uniform(2500, 5000), 2.5) * env_exp(k, 0.002), rng.uniform(0.03, 0.6), rng.uniform(0.05, 0.16))
	place(out, stab([hz(x) for x in ("C4", "G4", "C5", "E5", "G5")], 1.0, 0.4, 1.2), 0.02, 0.5)
	for i, nm in enumerate(("G5", "C6", "E6", "G6", "C7")):
		place(out, chime(hz(nm), 0.8, 0.35), 0.05 + 0.045 * i, 0.26)
	out += sparkle(n, rng, 18, 0.08, 1.0, 2800, 6800, 0.12)
	return finish(out, rev=0.2, rt=0.8, loud=-12, fo=0.2, max_len=1.5)


def s_boss_roar():
	"""Boss roar: big, low, wet gurgling growl with sub weight and a slow pitch arc (scary-cute, not gory)."""
	rng = np.random.default_rng(960)
	n = ns(1.7)
	t = tv(n)
	f0 = np.concatenate([glide(52, 78, ns(0.4), 0.5), glide(78, 46, n - ns(0.4), 1.1)])
	f0 = f0 * (1 + 0.04 * np.sin(TAU * 5.5 * t) + 0.03 * svf(rng.standard_normal(n), 18.0, 0.7))
	r1 = goo(n, f0, "ah", "oh", rng, breath=0.9, shape=0.6, fshift=0.75)
	r2 = goo(n, f0 * 1.5, "oh", "uh", rng, breath=0.7, shape=1.2, fshift=0.8)
	growl = 1.0 + 0.7 * np.maximum(0, np.sin(TAU * phase(26 + 8 * svf(rng.standard_normal(n), 4.0, 0.7), n))) ** 3
	roar = rounded((r1 * 0.7 + r2 * 0.4) * growl / 1.6, 3.2)
	env = env_adsr(n, 0.07, 0.6, 0.75, 0.4, 1.15)
	out = roar * env
	out += rounded(osc(f0, n) * 1.5, 1.5) * env * 0.4
	place(out, t_thump(110, 38, 0.2, 0.02), 0.0, 0.6)
	out += bubbles(n, rng, 14, 0.2, 1.3, 110, 320, 0.25, 0.06, 0.12)
	return finish(out, rev=0.22, rt=0.9, drive=1.6, loud=-12, fo=0.25, max_len=1.75)


def s_boss_hit(v):
	"""Damage the boss: heavy wet impact + metallic armour clang + grunt (3 takes)."""
	rng = np.random.default_rng(970 + v)
	n = ns(0.6)
	out = np.zeros(n)
	place(out, t_click(rng, rng.uniform(1800, 2400), 0.8, 0.004), 0.0, 0.8)
	place(out, t_crunch(rng, 0.03, rng.uniform(3600, 5200), 3800), 0.0, 0.5)
	place(out, t_thump(rng.uniform(130, 160), 52, 0.1, 0.014), 0.0, 0.85)
	place(out, clang([hz("D5"), hz("F5"), hz("C5")][v % 3], ns(0.45), rng, 0.11), 0.002, 0.3)
	gn = ns(0.3)
	grunt = goo(gn, glide(rng.uniform(150, 175), 85, gn, 0.6), "ah", "uh", rng, breath=0.6, fshift=0.8) * env_exp(gn, 0.07, a=0.005)
	place(out, grunt, 0.02, 0.5)
	nb = ns(0.3)
	place(out, lpf(noise(nb, rng), glide(3000, 300, nb, 0.5), 1.0) * env_exp(nb, 0.05, a=0.001), 0.0, 0.35)
	return finish(out, rev=0.12, rt=0.4, drive=2.0, loud=-12.5)


def s_boss_attack():
	"""Boss telegraph: dark wind-up (rising filtered growl + riser) then a heavy downward 'whoomp'."""
	rng = np.random.default_rng(980)
	n = ns(0.95)
	out = np.zeros(n)
	wu = 0.5
	place(out, riser(wu, rng, 200, 2600, 0.5, 1.4), 0.0, 0.5)
	gn = ns(wu)
	place(out, goo(gn, glide(60, 120, gn, 1.0), "oo", "ah", rng, breath=0.5, fshift=0.75) * np.linspace(0.2, 1, gn) ** 2, 0.0, 0.4)
	place(out, sub_drop(130, 40, 0.4), wu, 0.8)
	place(out, whoosh_noise(ns(0.4), rng, 3200, 500, None, 1.0, 0.1, 1.0), wu, 0.5)
	place(out, t_click(rng, 1800, 0.8, 0.003), wu, 0.4)
	return finish(out, rev=0.12, rt=0.5, drive=1.6, loud=-13)


def s_boss_defeat():
	"""Boss defeated: goo explosion (burst + sub drop + bubble storm), a falling wail, then a bright victory bloom."""
	rng = np.random.default_rng(990)
	n = ns(2.6)
	t = tv(n)
	out = np.zeros(n)
	place(out, t_thump(140, 32, 0.3, 0.02), 0.0, 1.0)
	place(out, t_crunch(rng, 0.06, 4200, 3200), 0.0, 0.5)
	bn = ns(1.0)
	place(out, lpf(noise(bn, rng), glide(5000, 200, bn, 0.5), 0.9) * env_exp(bn, 0.18, a=0.002), 0.0, 0.6)
	place(out, sub_drop(90, 30, 1.0, 0.3), 0.0, 0.6)
	out += bubbles(n, rng, 24, 0.03, 1.0, 180, 800, 0.22, 0.04, 0.1)
	wn = ns(1.0)
	wail = goo(wn, glide(240, 70, wn, 1.2) * (1 + 0.05 * np.sin(TAU * 7 * tv(wn))), "oh", "oo", rng, breath=0.4, fshift=0.85)
	place(out, wail * env_adsr(wn, 0.05, 0.4, 0.6, 0.3, 0.7), 0.12, 0.35)
	vb = 1.15
	place(out, stab([hz(x) for x in ("C4", "G4", "C5", "E5", "G5")], 1.4, 0.8, 1.15), vb, 0.45)
	for i, nm in enumerate(("C6", "E6", "G6", "C7")):
		place(out, chime(hz(nm), 1.0, 0.45), vb + 0.06 * i, 0.22)
	cn = ns(1.3)
	place(out, lpf(hpf(noise(cn, rng), 4500), 7800) * env_exp(cn, 0.45, a=0.002), vb, 0.1)
	out += sparkle(n, rng, 22, vb, vb + 1.2, 2800, 6800, 0.12)
	return finish(out, rev=0.22, rt=1.0, drive=1.6, loud=-11.5, fo=0.3, max_len=2.6)


# ------------------------------------------------------------------------------------- v1.2 meta / UI

def s_chest_open():
	"""Chest opens: woody creak, latch clack, lid thump, then a rising magical glow."""
	rng = np.random.default_rng(1000)
	n = ns(1.25)
	t = tv(n)
	out = np.zeros(n)
	place(out, t_click(rng, 1800, 1.2, 0.004), 0.0, 0.55)
	place(out, clang(hz("A4"), ns(0.15), rng, 0.03), 0.0, 0.2)
	place(out, t_click(rng, 2200, 1.4, 0.003), 0.06, 0.45)
	cn = ns(0.45)
	jit = 1.0 + 0.35 * svf(rng.standard_normal(cn), 30.0, 0.7)
	creak = goo(cn, glide(85, 140, cn, 0.8) * jit, "oh", "ah", rng, breath=0.1, q=(9, 11, 12), fshift=0.9)
	slip = 1.0 + 0.5 * np.maximum(0, np.sin(TAU * phase(glide(18, 30, cn), cn))) ** 3
	place(out, creak * slip * env_hump(cn, 0.5, 1.0), 0.1, 0.45)
	place(out, t_thump(150, 60, 0.06, 0.01), 0.52, 0.65)
	place(out, t_smack(rng, 1200, 0.012), 0.52, 0.3)
	place(out, swell_pad([hz(x) for x in ("C5", "G5", "E6")], 0.75, 0.75, 700, 3600, rng=rng), 0.5, 0.35)
	out += sparkle(n, rng, 12, 0.55, 1.15, 3000, 6500, 0.1)
	return finish(out, rev=0.16, rt=0.55, drive=1.3, loud=-13.5, fo=0.1, max_len=1.25)


def s_chest_reveal():
	"""Item revealed from a chest: whoosh up into a big bright major hit with bells and a sparkle shower."""
	rng = np.random.default_rng(1010)
	n = ns(1.55)
	out = np.zeros(n)
	wn = ns(0.3)
	place(out, whoosh_noise(wn, rng, 500, 4200, None, 1.1, 0.9, 1.4), 0.0, 0.35)
	h = 0.24
	place(out, t_thump(150, 45, 0.12, 0.014), h, 0.85)
	place(out, stab([hz(x) for x in ("C4", "G4", "C5", "E5", "G5", "D6")], 1.1, 0.5, 1.2), h, 0.5)
	for i, nm in enumerate(("C6", "E6", "G6", "C7", "E7")):
		place(out, chime(hz(nm), 0.9, 0.4), h + 0.04 * i, 0.24)
	place(out, bubble(300, 0.07, 3.0, 0.025), h, 0.5)
	cn = ns(1.1)
	place(out, lpf(hpf(noise(cn, rng), 4500), 7800) * env_exp(cn, 0.4, a=0.002), h, 0.1)
	out += sparkle(n, rng, 24, h, h + 1.1, 2800, 6800, 0.13)
	return finish(out, rev=0.22, rt=0.8, loud=-12, fo=0.25, max_len=1.55)


def s_pass_tier():
	"""Goo Pass tier up: meter 'zip' climbing, then a ding-DING and a lifted IV -> I stab."""
	rng = np.random.default_rng(1020)
	n = ns(1.3)
	t = tv(n)
	out = np.zeros(n)
	zn = ns(0.3)
	zf = glide(400, 1600, zn, 0.9)
	zip_ = (wt("pulse", zf, zn, 3500) * 0.4 + osc(zf, zn) * 0.4) * env_adsr(zn, 0.01, 0.2, 0.7, 0.03, 0.27)
	zip_ *= 1 + 0.4 * np.sign(np.sin(TAU * 32 * tv(zn)))
	place(out, zip_ * 0.6, 0.0, 0.35)
	place(out, stab([hz(x) for x in ("F4", "A4", "C5")], 0.25, 0.08, 1.1), 0.3, 0.35)
	place(out, stab([hz(x) for x in ("C4", "G4", "C5", "E5")], 0.9, 0.35, 1.15), 0.42, 0.45)
	place(out, t_thump(150, 55, 0.06, 0.01), 0.42, 0.6)
	place(out, chime(hz("G6"), 0.4, 0.15), 0.3, 0.3)
	place(out, chime(hz("C7"), 0.8, 0.38), 0.42, 0.4)
	out += sparkle(n, rng, 14, 0.42, 1.0, 3000, 6800, 0.11)
	return finish(out, rev=0.18, rt=0.6, loud=-12.5, fo=0.15)


def s_item_unlock():
	"""New cosmetic unlocked: soft magic swell into a C-maj7 bell bloom with a bubbly pop (warm, not brassy)."""
	rng = np.random.default_rng(1030)
	n = ns(1.5)
	out = np.zeros(n)
	place(out, swell_pad([hz(x) for x in ("C4", "G4", "E5")], 0.5, 0.9, 400, 3000, rng=rng), 0.0, 0.4)
	place(out, riser(0.35, rng, 800, 5000, 0.0, 1.5, 2.0), 0.0, 0.2)
	h = 0.34
	place(out, bubble(280, 0.08, 3.0, 0.03), h, 0.7)
	place(out, t_click(rng, 2800, 1.0, 0.0015), h, 0.35)
	place(out, t_thump(170, 70, 0.05, 0.01), h, 0.5)
	for i, nm in enumerate(("C5", "E5", "G5", "B5", "E6", "G6")):
		place(out, i_bell(hz(nm), 0.5, 0.8, rng, ratio=2.0, index=1.2, tau=0.55, oct_amt=0.1), h + 0.035 * i, 0.22)
	place(out, swell_pad([hz(x) for x in ("C5", "E5", "G5", "B5")], 1.0, 0.2, 1200, 3000, rng=rng), h, 0.3)
	out += sparkle(n, rng, 20, h, h + 1.0, 2800, 6800, 0.12)
	return finish(out, rev=0.22, rt=0.8, loud=-12.5, fo=0.2, max_len=1.5)


def s_coin_fly(v):
	"""One coin flying into the counter: tiny bright ping (3 pitches so a stream sparkles instead of buzzing)."""
	rng = np.random.default_rng(1040 + v)
	n = ns(0.32)
	out = np.zeros(n)
	f = hz(("E6", "G6", "C7")[v % 3])
	place(out, coin(f, ns(0.3), 0.07), 0.0, 0.7)
	place(out, t_click(rng, 3800, 1.5, 0.0008), 0.0, 0.25)
	place(out, chime(f * 2, 0.2, 0.04, 0.5), 0.0, 0.08)
	return finish(out, rev=0.06, rt=0.3, drive=1.1, loud=-15, fo=0.03)


def s_map_step(v):
	"""Blob token hops along the map path: soft jelly 'plip' + small woody tap (3 takes)."""
	rng = np.random.default_rng(1050 + v)
	n = ns(0.24)
	out = np.zeros(n)
	place(out, bubble(rng.uniform(300, 420) * (1.0, 1.12, 0.92)[v % 3], 0.05, 2.0, 0.018), 0.0, 0.8)
	place(out, t_smack(rng, rng.uniform(1100, 1500), 0.006), 0.0, 0.4)
	place(out, d_wood(0.8, rng, f=(820, 900, 760)[v % 3]), 0.0, 0.35)
	gn = ns(0.1)
	place(out, goo(gn, glide(220, 150, gn, 0.5), "oo", "uh", rng, breath=0.3) * env_exp(gn, 0.025, a=0.002), 0.0, 0.35)
	return finish(out, rev=0.05, rt=0.25, drive=1.2, loud=-16)


def s_ui_tab():
	"""Tab switch: soft rounded tick with a little 'tock' body (between click and toggle in brightness)."""
	rng = np.random.default_rng(1060)
	n = ns(0.11)
	out = np.zeros(n)
	place(out, tick(1050, rng, 0.08, 0.014), 0.0, 0.9)
	place(out, d_wood(0.7, rng, f=1400), 0.0, 0.35)
	place(out, bubble(650, 0.03, 1.6, 0.01), 0.004, 0.25)
	return finish(out, rev=0.0, drive=1.1, loud=-15)


# ----------------------------------------------------------------------------------- v1.2 jingles

def s_level_complete():
	"""Level cleared: short drum pickup, I - IV - V - I brass-and-bell fanfare, held C chord with sparkle."""
	rng = np.random.default_rng(1100)
	n = ns(2.9)
	out = np.zeros(n)
	b = 0.13   # 8th notes at ~115 bpm
	for i, at in enumerate((0.0, b * 0.5, b)):
		place(out, t_thump(150, 55, 0.04, 0.008), at, 0.3 + 0.12 * i)
	seq = [(0.26, ("C4", "E4", "G4", "C5"), 0.1), (0.26 + b, ("C4", "F4", "A4", "C5"), 0.1),
		(0.26 + 2 * b, ("D4", "G4", "B4", "D5"), 0.18), (0.26 + 4 * b, ("C4", "G4", "C5", "E5", "G5"), 1.2)]
	for k, (at, notes, gate) in enumerate(seq):
		fanfare_hit(out, rng, at, notes, gate, 0.5 if k < 3 else 0.6)
	mel = [("G5", 0.26), ("A5", 0.26 + b), ("B5", 0.26 + 2 * b), ("C6", 0.26 + 4 * b), ("E6", 0.26 + 5 * b), ("G6", 0.26 + 6 * b)]
	for nm, at in mel:
		place(out, chime(hz(nm), 0.9, 0.3), at, 0.3)
		place(out, mallet(hz(nm), ns(0.5), 0.7, 0.25), at, 0.2)
	h = 0.26 + 4 * b
	cn = ns(1.6)
	place(out, lpf(hpf(noise(cn, rng), 4500), 7800) * env_exp(cn, 0.55, a=0.002), h, 0.13)
	place(out, t_thump(110, 40, 0.2, 0.02), h, 0.6)
	out += sparkle(n, rng, 26, h, h + 1.6, 2800, 6800, 0.12)
	return finish(out, rev=0.22, rt=1.0, loud=-12, fo=0.35, max_len=2.9)


def s_level_fail():
	"""Level failed: friendly 'wah-wah-wah-waaah' (goo voice + mallet), soft minor pad - sympathetic, not harsh."""
	rng = np.random.default_rng(1110)
	n = ns(2.3)
	out = np.zeros(n)
	seq = [("E5", 0.0, 0.2), ("D#5", 0.26, 0.2), ("D5", 0.52, 0.2), ("C#5", 0.78, 0.95)]
	for nm, at, d in seq:
		k = ns(d + 0.5)
		tt = tv(k)
		vib = 0.03 if d > 0.5 else 0.0
		f = hz(nm) * (1 + vib * np.sin(TAU * 5.0 * tt) * np.clip((tt - 0.2) / 0.3, 0, 1)) * glide(1.0, 0.985 if d > 0.5 else 1.0, k)
		mute = 0.5 + 0.5 * np.clip(tt / 0.08, 0, 1)
		v = goo(k, f * 0.5, "oo", "ah", rng, breath=0.08, shape=0.4, q=(6, 8, 9)) * env_adsr(k, 0.02, 0.25, 0.75, 0.18, d) * mute
		place(out, v, at, 0.45)
		place(out, mallet(hz(nm), ns(0.8), 0.6, 0.3), at, 0.28)
	pad = swell_pad([hz(x) for x in ("A3", "C4", "E4")], 1.4, 0.3, 400, 1500, rng=rng)
	place(out, pad, 0.78, 0.35)
	place(out, bubble(220, 0.1, 1.6, 0.04), 1.7, 0.2)
	return finish(out, rev=0.2, rt=0.8, drive=1.2, loud=-13.5, fo=0.25, max_len=2.3)


def s_world_complete():
	"""World complete: snare roll riser, big hit with crash, triumphant C - F - G - C fanfare, choir and bells."""
	rng = np.random.default_rng(1120)
	n = ns(3.7)
	out = np.zeros(n)
	rl = 0.75
	place(out, drum_roll(rl, rng), 0.0, 0.5)
	place(out, riser(rl, rng, 300, 3600, 0.4, 1.5), 0.0, 0.3)
	h = rl
	place(out, t_thump(130, 36, 0.3, 0.02), h, 1.0)
	cn = ns(2.2)
	place(out, lpf(hpf(noise(cn, rng), 4200), 7800) * env_exp(cn, 0.8, a=0.002), h, 0.15)
	b = 0.2
	seq = [(h, ("C4", "G4", "C5", "E5"), 0.14), (h + b, ("C4", "F4", "A4", "C5"), 0.14),
		(h + 2 * b, ("D4", "G4", "B4", "D5"), 0.3), (h + 4 * b, ("C4", "G4", "C5", "E5", "G5", "C6"), 1.5)]
	for k, (at, notes, gate) in enumerate(seq):
		fanfare_hit(out, rng, at, notes, gate, 0.45 if k < 3 else 0.55, drums=k > 0)
	place(out, choir([hz(x) for x in ("C4", "G4", "E5")], 2.2, "ah", rng, a=0.2, r=0.6), h + 4 * b, 0.35)
	mel = [("G5", h), ("A5", h + b), ("B5", h + 2 * b), ("C6", h + 4 * b), ("E6", h + 4.5 * b), ("G6", h + 5 * b), ("C7", h + 5.5 * b)]
	for nm, at in mel:
		place(out, chime(hz(nm), 1.0, 0.38), at, 0.28)
	place(out, t_thump(110, 38, 0.25, 0.02), h + 4 * b, 0.7)
	cn2 = ns(1.8)
	place(out, lpf(hpf(noise(cn2, rng), 4200), 7800) * env_exp(cn2, 0.7, a=0.002), h + 4 * b, 0.13)
	out += sparkle(n, rng, 40, h, h + 2.6, 2800, 6800, 0.12)
	return finish(out, rev=0.24, rt=1.2, loud=-11.5, fo=0.45, max_len=3.7)


# ------------------------------------------------------------------------------------ remakes (v1.2)

def s_ui_back():
	"""Back: two soft ticks falling (1100 -> 760 Hz) with a tiny descending pop - reads as 'out'."""
	rng = np.random.default_rng(171)
	n = ns(0.16)
	out = np.zeros(n)
	place(out, tick(1100, rng, 0.07, 0.012), 0.0, 0.85)
	place(out, tick(760, rng, 0.08, 0.016), 0.05, 0.8)
	pn = ns(0.06)
	place(out, osc(glide(700, 420, pn, 0.6), pn) * env_exp(pn, 0.015, a=0.001), 0.05, 0.25)
	return finish(out, rev=0.0, drive=1.1, loud=-15)


def s_purchase():
	"""Buy: coin cascade into a register 'ka-CHING' (two bright coins + bell) over a little major lift."""
	rng = np.random.default_rng(180)
	n = ns(1.05)
	out = np.zeros(n)
	for k in range(5):
		place(out, coin(hz(("C6", "E6", "D6", "G6", "E6")[k]) * rng.uniform(0.995, 1.005), ns(0.2), 0.04), 0.03 * k, 0.18)
	place(out, t_click(rng, 2400, 1.4, 0.003), 0.15, 0.4)
	place(out, t_thump(180, 70, 0.03), 0.15, 0.45)
	place(out, coin(hz("B5"), ns(0.5), 0.08), 0.16, 0.45)
	place(out, coin(hz("E6"), ns(0.9), 0.3), 0.24, 0.55)
	place(out, chime(hz("B6"), 0.7, 0.28, 0.7), 0.24, 0.16)
	place(out, stab([hz(x) for x in ("E4", "G#4", "B4")], 0.5, 0.18, 1.0), 0.24, 0.22)
	out += sparkle(n, rng, 12, 0.24, 0.75, 3000, 6800, 0.12)
	return finish(out, rev=0.14, rt=0.5, loud=-12.5)


# name -> builder. Variants are <name>_2, <name>_3 ... (AudioManager.VARIANTS must match).
SFX_VARIANTS = {"squish": 4, "collect": 4, "bounce": 3, "hit": 3, "near_miss": 3, "wall": 3, "whoosh": 3,
	"smash": 3, "dash": 2, "boing": 2}
_SFX_FN = {
	"squish": s_squish, "stretch": s_stretch, "bounce": s_bounce, "boing": s_boing, "wall": s_wall,
	"collect": s_collect, "collect_rare": s_collect_rare, "collect_multi": s_collect_multi,
	"collect_heart": s_collect_heart, "combo": s_combo, "combo_big": s_combo_big, "split": s_split, "merge": s_merge,
	"squeeze": s_squeeze, "unsqueeze": s_unsqueeze, "hit": s_hit, "death": s_death, "game_over": s_game_over,
	"milestone": s_milestone, "new_best": s_new_best, "warning": s_warning, "whoosh": s_whoosh,
	"safe_zone": s_safe_zone, "spawn": s_spawn, "ui_click": s_ui_click, "ui_back": s_ui_back,
	"ui_toggle": s_ui_toggle, "purchase": s_purchase, "unlock": s_unlock, "error": s_error, "reward": s_reward,
	"countdown": s_countdown, "go": s_go,
	# v1.1 additions
	"near_miss": s_near_miss, "dash": s_dash, "charge": s_charge, "smash": s_smash, "perfect": s_perfect,
	"fever_start": s_fever_start, "fever_end": s_fever_end, "zone_change": s_zone_change,
	"event_start": s_event_start, "chaser": s_chaser, "level_up": s_level_up, "capsule": s_capsule,
}
_SFX_FN.update({
	# v1.2 additions
	"powerup_spawn": s_powerup_spawn, "powerup_pickup": s_powerup_pickup, "powerup_end": s_powerup_end,
	"shield_up": s_shield_up, "shield_break": s_shield_break, "magnet_on": s_magnet_on, "giant_on": s_giant_on,
	"ghost_on": s_ghost_on, "slowtime_on": s_slowtime_on,
	"star_1": lambda v=0: s_star(1, v), "star_2": lambda v=0: s_star(2, v), "star_3": lambda v=0: s_star(3, v),
	"checkpoint": s_checkpoint, "finish": s_finish, "boss_roar": s_boss_roar, "boss_hit": s_boss_hit,
	"boss_attack": s_boss_attack, "boss_defeat": s_boss_defeat, "chest_open": s_chest_open,
	"chest_reveal": s_chest_reveal, "pass_tier": s_pass_tier, "item_unlock": s_item_unlock, "coin_fly": s_coin_fly,
	"map_step": s_map_step, "ui_tab": s_ui_tab,
	"level_complete": s_level_complete, "level_fail": s_level_fail, "world_complete": s_world_complete,
})
SFX_VARIANTS.update({"powerup_pickup": 3, "star_1": 3, "star_2": 3, "star_3": 3, "coin_fly": 3, "map_step": 3,
	"boss_hit": 3})
SFX = {}
for _name, _fn in _SFX_FN.items():
	_nv = SFX_VARIANTS.get(_name, 0)
	if _nv:
		for _v in range(_nv):
			SFX[_name if _v == 0 else "%s_%d" % (_name, _v + 1)] = (lambda f=_fn, v=_v: f(v))
	else:
		SFX[_name] = _fn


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


def build_sfx(names=None):
	os.makedirs(SFX_DIR, exist_ok=True)
	print("sfx  %-17s %6s %8s %9s %8s %6s %6s" % ("name", "len", "peak", "wloud", "centroid", ">8k", "<100"))
	for name, fn in SFX.items():
		if names and name not in names and re.sub(r"_\d+$", "", name) not in names:
			continue
		x = fn()
		write_wav(os.path.join(SFX_DIR, name + ".wav"), x)
		loud, cen, hi, lo = sfx_stats(x)
		print("sfx  %-17s %5.2fs %6.2fdB %7.1fdB %7.0fHz %5.1f%% %5.1f%%" % (
			name, len(x) / SR, 20 * math.log10(np.max(np.abs(x))), loud, cen, hi * 100, lo * 100))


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


_SSAW = (-1.0, -0.62, -0.31, 0.0, 0.29, 0.6, 0.97)   # JP-style uneven supersaw detune spread


def i_pad(f, dur, vel, rng, kind="saw", cut=1600, voices=4, cents=14, a=0.5, r=0.9, s=0.85):
	"""Supersaw-style pad: `voices` (>= 5) unevenly detuned oscillators spread across the stereo field (constant
	power), slow per-voice drift, centre voice + soft sub-octave for body. Band-limited at `cut`."""
	n = ns(dur + r * 4)
	t = tv(n)
	nv = max(5, voices)
	L = np.zeros(n)
	R = np.zeros(n)
	for v in range(nv):
		d = _SSAW[int(round(v * (len(_SSAW) - 1) / (nv - 1)))]
		drift = 1 + 0.0009 * np.sin(TAU * rng.uniform(0.07, 0.23) * t + rng.uniform(0, 6))
		sig = wt(kind, f * 2 ** (cents * d / 1200.0) * drift, n, cut, rng.random())
		pan = d * 0.85
		a_ = (pan + 1.0) * np.pi / 4.0
		gain = 1.0 if abs(d) > 0.01 else 1.25
		L += sig * math.cos(a_) * gain
		R += sig * math.sin(a_) * gain
	sub = osc(f * 0.5, n, rng.random()) * 0.35 if f > 110 else 0.0
	env = env_adsr(n, a, 1.2, s, r, dur)
	g = 1.0 / math.sqrt(nv)
	return np.stack([(L * g + sub) * env, (R * g + sub) * env]) * vel * 0.92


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
	"""Layered kick: click (short band-passed noise + 'tick' partial) + saturated pitch-swept body (harmonics so
	it reads on phone speakers) + clean sub tail (weight on headphones)."""
	n = ns(tau * 3 + 0.05)
	t = tv(n)
	f = f1 + (f0 - f1) * np.exp(-t / punch)
	ph = TAU * phase(f, n)
	sine = np.sin(ph)
	body = rounded(sine * env_exp(n, tau * 0.55, a=0.0008), drive + 0.6)
	sub = sine * env_exp(n, tau, a=0.0008)
	x = 0.62 * body + 0.5 * sub
	nz = svf(rng.standard_normal(n), 4200, 0.9, "bp") * np.exp(-t / 0.0018)
	tk = np.sin(TAU * 1650 * t) * np.exp(-t / 0.004) * np.clip(t / 0.0004, 0, 1)
	x += (0.8 * nz + 0.35 * tk) * click
	x = svf(x, 25.0, 0.7, "hp")
	return x / max(1e-9, np.max(np.abs(x))) * vel * 1.3


def d_snare(vel, rng, tone=190, tau=0.13, bright=1.0):
	"""Layered snare: stick crack (band-passed noise, 3 ms) + two-mode drum body + band-limited wire noise with
	its own longer tail (kept under ~8 kHz so it is crisp, not fizzy)."""
	n = ns(0.45)
	t = tv(n)
	body = (osc(tone * (1 + 0.3 * np.exp(-t / 0.01)), n) + 0.45 * osc(tone * 1.59, n, 0.3)) * env_exp(n, 0.055, 0.0008)
	crack = svf(rng.standard_normal(n), 2600, 1.1, "bp") * np.exp(-t / 0.003) * np.clip(t / 0.0003, 0, 1)
	wires = svf(rng.standard_normal(n), 1900, 0.6, "hp")
	wires = svf(wires, 7800 * bright, 0.55)
	wires = wires * (0.6 * env_exp(n, tau * 0.35, 0.0008) + 0.4 * env_exp(n, tau, 0.0015))
	return (body * 0.6 + crack * 0.7 + wires * 0.95) * vel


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
	def stem(self, name, db=0.0, rev=0.0, dly=0.0, duck=0.0, hp=0.0, lp=0.0, layer="base", ref=None):
		"""layer: "base" (always playing) or "hi" (intensity layer, <id>_hi.ogg, faded in by gameplay).
		ref=(stem, offset_db): level this stem relative to another stem's RMS instead of using `db` (mix balance
		that survives instrument changes - used by the hi layer)."""
		self.stems[name] = np.zeros((2, self.N))
		self.cfg[name] = dict(db=db, rev=rev, dly=dly, duck=duck, hp=hp, lp=lp, layer=layer, ref=ref)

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
	def _process_stems(self):
		if getattr(self, "_proc", None) is not None:
			return self._proc
		tt = tv(self.N)
		proc = {}
		rms = {}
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
			proc[name] = buf
			rms[name] = math.sqrt(float(np.mean(buf[:, :self.L] ** 2))) + 1e-12
		for name in proc:
			c = self.cfg[name]
			ref = c["ref"]
			if ref and ref[0] in proc:
				target = rms[ref[0]] * 10 ** (self.cfg[ref[0]]["db"] / 20.0) * 10 ** (ref[1] / 20.0)
				c["db"] = 20 * math.log10(target / rms[name])
			proc[name] = proc[name] * 10 ** (c["db"] / 20.0)
			if os.environ.get("SQUISH_AUDIO_DEBUG"):
				print("   %-4s stem %-8s rms %6.1f dB  (gain %+.1f)" % (c["layer"], name, 20 * math.log10(rms[name]) + c["db"], c["db"]))
		self._proc = proc
		return proc

	def _render_layer(self, layer):
		mix = np.zeros((2, self.N))
		rev = np.zeros(self.N)
		dly = np.zeros(self.N)
		for name, buf in self._process_stems().items():
			c = self.cfg[name]
			if c["layer"] != layer:
				continue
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
		mix = svf2(mix, 32.0, 0.7, "hp")
		if self.master_lp:
			mix = svf2(mix, self.master_lp, 0.7)
		# fold the tail back onto the start -> seamless loop
		out = mix[:, :self.L].copy()
		out[:, :self.N - self.L] += mix[:, self.L:]
		if layer == "base":
			out += self.texture
		return out

	def render(self):
		"""-> (base, hi): two loops of identical length, mastered with one shared gain so base + hi = full mix."""
		base = self._render_layer("base")
		hi = self._render_layer("hi")
		return master_layers(base, hi)


def limiter_env(x, ceiling_db=-1.0):
	"""Circular look-ahead peak limiter gain envelope (block based, smoothed, wraps around the loop)."""
	thr = 10 ** ((ceiling_db - 0.6) / 20.0)
	blk = 256
	n = x.shape[1]
	nb = int(math.ceil(n / blk))
	pad = nb * blk - n
	a = np.abs(np.concatenate([x, x[:, :pad]], axis=1)).max(axis=0).reshape(nb, blk).max(axis=1)
	g = np.minimum(1.0, thr / np.maximum(a, 1e-9))
	for _ in range(3):
		g = np.minimum(g, np.minimum(np.roll(g, 1), np.roll(g, -1)))
	k = 5
	gs = sum(np.roll(g, s) for s in range(-(k // 2), k // 2 + 1)) / k
	g = np.minimum(g, gs)
	centers = (np.arange(nb) + 0.5) * blk
	pos = np.arange(n)
	return np.interp(pos, np.concatenate([[centers[-1] - nb * blk], centers, [centers[0] + nb * blk]]),
		np.concatenate([[g[-1]], g, [g[0]]]))


def soft_ceiling(x, ceiling_db=-1.0):
	c = 10 ** (ceiling_db / 20.0)
	over = np.abs(x) > c * 0.9
	x[over] = np.sign(x[over]) * (c * 0.9 + c * 0.1 * np.tanh((np.abs(x[over]) - c * 0.9) / (c * 0.1)))
	return x


def glue(x, thr_db=-17.0, ratio=1.8, blk=441):
	"""Gentle circular RMS bus compressor (10 ms blocks, ~60 ms smoothing) - glues the mix, loop-safe."""
	n = x.shape[1]
	nb = int(math.ceil(n / blk))
	pad = nb * blk - n
	p = np.concatenate([x, x[:, :pad]], axis=1)
	r = np.sqrt(np.mean((p ** 2).mean(axis=0).reshape(nb, blk), axis=1) + 1e-12)
	k = 7
	r = np.sqrt(sum(np.roll(r ** 2, s) for s in range(-(k // 2), k // 2 + 1)) / k)
	lvl = 20 * np.log10(r)
	gr = np.where(lvl > thr_db, (lvl - thr_db) * (1.0 - 1.0 / ratio), 0.0)
	g = 10 ** (-gr / 20.0)
	centers = (np.arange(nb) + 0.5) * blk
	ge = np.interp(np.arange(n), np.concatenate([[centers[-1] - nb * blk], centers, [centers[0] + nb * blk]]),
		np.concatenate([[g[-1]], g, [g[0]]]))
	return x * ge


def mono_low(x, fc=140.0):
	"""Mid/side: high-pass the side channel so everything below ~fc is mono (tight low end, phone-safe,
	no phase cancellation when the device sums to mono). Circular filtering keeps the loop seamless."""
	if x.ndim != 2 or not np.any(x):
		return x
	m = (x[0] + x[1]) * 0.5
	sd = (x[0] - x[1]) * 0.5
	sd = svf_circ(sd, fc, 0.6, "hp", pad=min(len(sd), 44100))
	return np.stack([m + sd, m - sd])


def master(x, target_rms_db=-15.5, ceiling_db=-1.0):
	rms = math.sqrt(float(np.mean(x ** 2)))
	x = x * (10 ** (target_rms_db / 20.0) / max(rms, 1e-9))
	x = x * limiter_env(x, ceiling_db)
	return soft_ceiling(x, ceiling_db)


MUSIC_PW_TARGET = -19.5    # phone-weighted RMS of every base loop (dBFS): equal loudness on a phone speaker
MUSIC_RMS_CAP = -13.5      # ...but never hotter than this plain RMS (protects bass-heavy tracks from over-limiting)


def master_layers(base, hi, target_rms_db=MUSIC_PW_TARGET, ceiling_db=-1.0):
	"""Mono-ise the lows, glue, then level both layers with the SAME gain (so they sum like the full arrangement)
	by phone-weighted loudness (see pw()), limit the sum, then safety-limit each layer on its own."""
	base = glue(mono_low(base))
	if np.any(hi):
		hi = glue(mono_low(hi), thr_db=-19.0)
	wl = math.sqrt(float(np.mean(pw(base.mean(axis=0)) ** 2)))
	raw = math.sqrt(float(np.mean(base ** 2)))
	g = min(10 ** (target_rms_db / 20.0) / max(1e-9, wl), 10 ** (MUSIC_RMS_CAP / 20.0) / max(1e-9, raw))
	base = base * g
	hi = hi * g
	env = limiter_env(base + hi, ceiling_db)
	master_layers.gr_db = float(-20 * math.log10(max(1e-9, float(np.min(env)))))
	master_layers.gr3 = float(np.mean(env < 10 ** (-3 / 20.0)))
	base = base * env
	hi = hi * env
	base = soft_ceiling(base * limiter_env(base, ceiling_db), ceiling_db)
	if np.any(hi):
		hi = soft_ceiling(hi * limiter_env(hi, ceiling_db), ceiling_db)
	return base, hi


# ------------------------------------------------------------------------------------- arrangement

def section_of(spec, bar):
	for a, b, name in spec["sections"]:
		if a <= bar < b:
			return name, bar - a
	return spec["sections"][-1][2], 0


def add_drums(song, spec, key="drums", kit_key="kit"):
	kit = spec[kit_key]
	fills = spec.get("fill_bars", [])
	for bar in range(song.bars):
		sec, _ = section_of(spec, bar)
		pats = dict(spec[key].get(sec, spec[key].get("*", {})))
		if bar in fills and "fill" in spec[key]:
			pats.update(spec[key]["fill"])
		for inst, pat in pats.items():
			if inst not in kit:
				continue
			fn, pan, stem, hum = kit[inst]
			for st, ln, vel in parse_rhythm(pat):
				v = vel * float(song.rng.uniform(0.9, 1.05))
				song.put(stem, fn(v, song.rng), song.t(bar, st) + song.human(hum), pan)
	for bar in (spec.get("crash_bars", []) if key == "drums" else []):
		if "crash" in kit:
			fn, pan, stem, _ = kit["crash"]
			song.put(stem, fn(0.9, song.rng), song.t(bar, 0), pan)


def chord_degs(spec, bar):
	return spec["chords"][bar % len(spec["chords"])]


def add_bass(song, spec, key="bass"):
	b = spec[key]
	for bar in range(song.bars):
		sec, _ = section_of(spec, bar)
		pat = b["pattern"].get(sec, b["pattern"].get("*"))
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


def answer_motif(src, end=None):
	"""Repeat a phrase (rhythm + first half of the contour) but change its cadence: a question ending on an open
	tone gets an answer resolving home and vice versa. Repetition with a twist = a hook people remember."""
	out = list(src)
	if not out:
		return out
	st, ln, r, vel = out[-1]
	home = end if end is not None else (4 if r % 7 == 0 else 0)
	out[-1] = (st, ln, home, vel)
	if len(out) >= 3:
		st2, ln2, r2, vel2 = out[-2]
		step = 1 if r2 < home else -1
		out[-2] = (st2, ln2, home - step * 2 if abs(r2 - home) > 3 else r2, vel2)
	return out


def add_lead(song, spec, key="lead"):
	ld = spec[key]
	rng = np.random.default_rng(ld.get("seed", 1))
	motifs = {}
	for letter, rh in ld["motifs"].items():
		end = ld.get("ends", {}).get(letter)
		if rh.startswith("="):
			motifs[letter] = answer_motif(motifs[rh[1:]], end)
			continue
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
	if "hi_kit" in spec:
		add_drums(song, spec, "hi_drums", "hi_kit")
	if "bass" in spec:
		add_bass(song, spec)
	if "hi_bass" in spec:
		add_bass(song, spec, "hi_bass")
	if "pad" in spec:
		add_pad(song, spec)
	for key in ("lead", "lead2", "hi_lead"):
		if key in spec:
			add_lead(song, spec, key)
	for key in ("arp", "arp2", "hi_arp"):
		if key in spec:
			add_arp(song, spec, key)


def P(fn, **kw):
	return lambda *a: fn(*a, **kw)


# ---------------------------------------------------------------------------------- intensity layer
# Every song gets a second loop (<id>_hi.ogg): extra drums (hats/claps/percussion, fills), a pumping mid-bass
# an octave above the sub, a 16th/8th arpeggio and a bright octave doubling of the hook. Same song object,
# same length/tempo/key; gameplay crossfades it in with AudioManager.set_intensity(). Levels are set relative to
# the base stems (ref=) so the layer always sits "on top" of its own song.

HI_STYLES = {
	"pop": dict(
		kit={"hh": (P(d_hat, tau=0.022), 0.3), "oh": (P(d_hat, tau=0.1), -0.3), "clap": (P(d_clap, tau=0.1), 0.0),
			"shk": (d_shaker, -0.45), "tom": (P(d_tom, f=150), -0.3), "tom2": (P(d_tom, f=110), 0.3)},
		drums={"hh": "xgxgXgxgxgxgXgxg", "oh": "..x...x...x...x.", "clap": "....x.......x...", "shk": "gxgxgxgxgxgxgxgx"},
		fill={"tom": "........x.x.....", "tom2": "............x.x.", "clap": "....x.......x.xx"},
		bass="R.O.R.O.R.O.R.OL", bass_inst=P(i_bass_pluck, c_hi=2600, tau=0.07), bass_gate=0.6,
		arp="xxxxxxxxxxxxxxxx", arp_pat=[0, 1, 2, 3, 2, 1, 2, 4],
		arp_inst=P(i_arp, kind="saw", c_lo=900, c_hi=5000, tau=0.06), arp_gate=0.5, hook_inst=i_celesta,
	),
	"chill": dict(
		kit={"shk": (d_shaker, 0.4), "rim": (d_rim, -0.25), "cga": (P(d_conga, f=360), 0.35),
			"cgl": (P(d_conga, f=250), -0.35), "hh": (P(d_hat, tau=0.02), 0.2), "snap": (d_snap, 0.0)},
		drums={"shk": "xgxgxgxgxgxgxgxg", "rim": "...x..x....x..x.", "cga": "..x..x.x..x...x.", "cgl": "x.....x...x.....",
			"hh": "x.x.x.x.x.x.x.x.", "snap": "....x.......x..."},
		fill={"cga": "..x.xxx.x.xxx.xx", "cgl": "x...x...x.x.x.x."},
		bass="R.R.O.R.R.5.O.R.", bass_inst=i_bass_round, bass_gate=0.6,
		arp="x.xxx.xxx.xxx.xx", arp_pat=[0, 2, 1, 3, 2, 4], arp_inst=P(i_marimba, bright=0.9), arp_gate=0.6,
		hook_inst=P(i_bell, ratio=2.0, index=1.0, tau=0.5),
	),
	"drive": dict(
		kit={"hh": (P(d_hat, tau=0.02), 0.25), "ride": (P(d_hat, tau=0.22, tone=0.7), -0.3), "clap": (P(d_clap, tau=0.12), 0.0),
			"tom": (P(d_tom, f=140), -0.35), "tom2": (P(d_tom, f=100), 0.35), "snr": (P(d_snare, tone=210, tau=0.08), 0.0)},
		drums={"hh": "xxXxxxXxxxXxxxXx", "ride": "x...x...x...x...", "clap": "....x.......x...", "snr": "..........g...g."},
		fill={"snr": "........xgxgxxxx", "tom": "x..x..x.........", "tom2": ".x..x..x........"},
		bass="RRORRRORRRORRROL", bass_inst=i_bass_drive, bass_gate=0.55,
		arp="xxxxxxxxxxxxxxxx", arp_pat=[0, 2, 4, 2, 1, 3, 2, 4],
		arp_inst=P(i_arp, kind="square", c_lo=700, c_hi=4500, tau=0.07), arp_gate=0.5,
		hook_inst=P(i_lead, kind="square", cut=3500, vib=0.006),
	),
	"float": dict(
		kit={"shk": (d_shaker, 0.35), "hh": (P(d_hat, tau=0.03), -0.25), "snap": (d_snap, 0.0),
			"wood": (P(d_wood, f=1500), 0.45), "brush": (d_brush, -0.1)},
		drums={"shk": "xgxgxgxgxgxgxgxg", "hh": "..x...x...x...x.", "snap": "........x.......", "wood": "x..x..x...x..x..",
			"brush": "....x.......x..."},
		fill={"wood": "x..x..x.x.x.xxxx"},
		bass="R..R..R.R..R..O.", bass_inst=P(i_bass_sub, rel=0.08), bass_gate=0.8,
		arp="xxxxxxxxxxxxxxxx", arp_pat=[0, 2, 4, 2, 1, 3], arp_inst=P(i_pluck, t60=0.7, bright=0.7), arp_gate=0.6,
		hook_inst=P(i_bell, ratio=3.5, index=1.0, tau=0.7),
	),
}


def hi_layer(s, spec, style, bass_oct=-1, bass_hp=90.0, arp_oct=1, hook=True, rel=None, **over):
	"""Declare the hi stems and add their parts to `spec` (arrange() renders them)."""
	st = dict(HI_STYLES[style])
	st.update(over)
	r = dict(drums=1.0, bass=-3.0, arp=-8.0, hook=-10.0)
	r.update(rel or {})
	s.stem("h_drums", rev=0.1, layer="hi", ref=("drums", r["drums"]))
	s.stem("h_bass", duck=0.5, hp=bass_hp, layer="hi", ref=("bass", r["bass"]))
	s.stem("h_arp", rev=0.18, dly=0.15, duck=0.35, hp=180, layer="hi", ref=("lead", r["arp"]))
	secs = sorted({sec for _, _, sec in spec["sections"]})
	spec["hi_kit"] = {k: (fn, pan, "h_drums", 0.002) for k, (fn, pan) in st["kit"].items()}
	spec["hi_drums"] = {"*": st["drums"], "fill": st["fill"]}
	spec["hi_bass"] = dict(inst=st["bass_inst"], pattern={"*": st["bass"]}, octave=bass_oct, gate=st["bass_gate"], stem="h_bass")
	spec["hi_arp"] = dict(inst=st["arp_inst"], pattern=st["arp_pat"], sections={x: st["arp"] for x in secs},
		octave=arp_oct, vel=0.5, pan=0.45, gate=st["arp_gate"], stem="h_arp", human=0.002)
	if hook and "lead" in spec:
		s.stem("h_lead", rev=0.25, dly=0.2, hp=250, layer="hi", ref=("lead", r["hook"]))
		ld = dict(spec["lead"])
		ld.update(inst=st["hook_inst"], stem="h_lead", center=ld.get("center", 76) + 12, double=0.0, pan=-0.3)
		spec["hi_lead"] = ld


# --------------------------------------------------------------------------------------- the songs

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
			"a": "x.x.x.xxx...x.x.", "b": "x.x.x.x.x---....", "c": "xx.xx.x.xx.xx...", "d": "x.xxx.x.x-------", "e": "=a", "f": "=c"},
			form={"A": "aeab", "B": "cfcd"}, double=0.3, gate=0.8),
		lead2=dict(inst=P(i_bell, ratio=2.0, index=1.0, tau=0.5), center=86, seed=19, stem="lead2", pan=0.3, motifs={
			"a": "x.......x.......", "b": "x...x...x......."}, form={"B": "abab"}),
		arp=dict(inst=P(i_celesta), pattern=[0, 1, 2, 3], sections={"A": "........x.x.x.x."}, octave=1, vel=0.5, pan=0.5),
	)
	hi_layer(s, spec, "pop")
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
			"a": "x.x...x.x.x.....", "b": "x.x.x...x-------", "c": "x...x.x.x...x.x.", "d": "x.x.x.x.x-------", "e": "=a", "f": "=c"},
			form={"A": "aeab", "B": "cfcd"}, double=0.25),
		arp=dict(inst=P(i_pluck, t60=0.5, bright=0.8), pattern=[0, 2, 4, 2, 1, 3], sections={"B": "x.x.x.x.x.x.x.x."}, octave=1, vel=0.45, pan=0.5),
	)
	hi_layer(s, spec, "chill", rel=dict(drums=0.0))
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
	hi_layer(s, spec, "drive", bass_hp=70.0, arp="x.x.x.x.x.x.x.x.", arp_oct=2, arp_inst=P(i_pluck, t60=0.5, bright=0.8), hook_inst=P(i_bell, ratio=2.0, index=1.2, tau=0.5))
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
	hi_layer(s, spec, "float")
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
	hi_layer(s, spec, "float", arp_inst=P(i_pluck, t60=0.9, bright=0.6))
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
			"a": "x.x.xx..x.x.x...", "b": "x.xx.x.xx---....", "c": "xx.x.xx.x.x.xx..", "d": "x.x.x.x.x-------", "e": "=a", "f": "=c"},
			form={"A": "aeab", "B": "cfcd"}, double=0.2, human=0.006),
		arp=dict(inst=P(i_marimba, bright=0.7), pattern=[0, 2, 1, 2], sections={"B": "..x...x...x...x."}, octave=0, vel=0.5, pan=0.4),
		pad=dict(inst=i_air, sections={"B": "hold"}, center=62, vel=0.5),
	)
	hi_layer(s, spec, "chill", arp_inst=i_kalimba, rel=dict(drums=-1.0))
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
			"a": "x.x.x...x.xx....", "b": "x.x.x.x.x-------", "c": "..x.x.x.x.x.x...", "d": "x...x...x-------", "e": "=a", "f": "=c"},
			form={"A": "aeab", "B": "cfcd"}, double=0.2),
		arp=dict(inst=P(i_bell, ratio=3.5, index=1.2, tau=0.45), pattern=[0, 1, 2, 3, 4, 3, 2, 1], sections={"A": "x.x.x.x.x.x.x.x.", "B": "xxxxxxxxxxxxxxxx"}, octave=1, vel=0.3, pan=0.5, gate=0.6),
	)
	hi_layer(s, spec, "pop", arp="..x...x...x...x.", arp_inst=P(i_pluck, t60=0.6, bright=0.8), hook_inst=P(i_bell, ratio=2.0, index=1.0, tau=0.6))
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
	hi_layer(s, spec, "chill", arp_inst=P(i_pluck, t60=0.6, bright=0.6), hook_inst=i_celesta)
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
	hi_layer(s, spec, "float", arp_inst=P(i_bell, ratio=2.0, index=0.9, tau=0.35, oct_amt=0.1))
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
			"a": "x-x-x.x-x---x.x.", "b": "x-x-x-x-x-------", "c": "x.xx.xx.x-x-x---", "d": "x---x---x-x-x---", "e": "=a", "f": "=c"},
			form={"A": "aeab", "B": "cfcd", "C": "aeab"}, double=0.25, gate=0.9),
		arp=dict(inst=P(i_arp, kind="square", c_lo=800, c_hi=4500, tau=0.08), pattern=[0, 2, 1, 3, 2, 4, 3, 2], sections={"B": "xxxxxxxxxxxxxxxx", "C": "xxxxxxxxxxxxxxxx"}, octave=1, vel=0.45, pan=0.4, gate=0.5),
	)
	hi_layer(s, spec, "drive", bass_hp=55.0, bass_oct=-1, arp="x.x.x.x.x.x.x.x.", arp_oct=2, arp_inst=P(i_arp, kind="saw", c_lo=900, c_hi=5200, tau=0.05))
	arrange(s, spec)
	return s


def i_fmpluck(f, dur, vel, rng, ratio=2.0, index=2.2, tau=0.28, det=0.0025):
	"""FM pluck: bright decaying-index attack over a sine body; slightly detuned L/R pair for width."""
	n = ns(dur + tau * 3 + 0.05)
	t = tv(n)
	idx = index * (0.6 + 0.5 * vel) * np.exp(-t / 0.045) + 0.12
	body = 0.45 * osc(f, n)
	L = fm(f * (1 - det), n, ratio, idx) + body
	R = fm(f * (1 + det), n, ratio, idx, 0.3) + body
	env = env_exp(n, tau, a=0.0012) * env_adsr(n, 0.001, 10.0, 1.0, 0.07, dur)
	return np.stack([L * env, R * env]) * vel * 0.75


def i_saw_lead(f, dur, vel, rng, cut=3000, a=0.006, rel=0.09, voices=5, cents=11, vib=0.007, sub=0.3):
	"""Supersaw lead: detuned saw stack spread L/R, plucky filter envelope, delayed vibrato, sub sine."""
	n = ns(dur + rel * 5)
	t = tv(n)
	vb = 1 + vib * np.sin(TAU * 5.6 * t + rng.uniform(0, 6)) * np.clip((t - 0.15) / 0.25, 0, 1)
	fe = np.exp(-t / 0.12)
	L = np.zeros(n)
	R = np.zeros(n)
	for v in range(voices):
		d = (v / (voices - 1)) * 2 - 1
		sig = wt_env("saw", f * vb * 2 ** (cents * d / 1200.0), n, cut * 0.45, cut * (0.8 + 0.4 * vel), fe, rng.random())
		L += sig * (0.5 - 0.4 * d)
		R += sig * (0.5 + 0.4 * d)
	s = osc(f * vb, n) * sub
	env = env_adsr(n, a, 0.35, 0.75, rel, dur)
	g = 1.6 / voices
	return np.stack([(L * g + s) * env, (R * g + s) * env]) * vel


def song_menu():
	"""Main menu (refresh): warm, friendly and modern - FM-pluck hook, e-piano comping, soft supersaw bed,
	snappy lo-fi pop groove. F major, 100 bpm."""
	s = Song("menu", 100, 16, midi_of("F4"), "major", 13, swing=0.1, rt60=1.9, damp=5200)
	s.delay_beats = 0.75
	s.stem("drums", -6, rev=0.12)
	s.stem("kick", -6.5)
	s.stem("bass", -10, duck=0.3)
	s.stem("pad", -13, rev=0.25, duck=0.3)
	s.stem("lead", -7.5, rev=0.2, dly=0.2)
	s.stem("lead2", -19, rev=0.4, duck=0.45, hp=200)
	s.stem("arp", -12, rev=0.28, dly=0.18)
	kit = {
		"kick": (P(d_kick, f0=140, tau=0.22, click=0.2, drive=1.4), 0.0, "kick", 0.0),
		"snap": (d_snap, 0.1, "drums", 0.003),
		"snare": (P(d_snare, tone=220, tau=0.09, bright=0.9), 0.0, "drums", 0.002),
		"shaker": (d_shaker, -0.35, "drums", 0.004),
		"hat": (P(d_hat, tau=0.025), 0.3, "drums", 0.003),
		"rim": (d_rim, -0.25, "drums", 0.003),
	}
	spec = dict(
		chords=[0, 4, 5, 3] * 2 + [3, 4, 2, 5, 3, 4, 0, 4],
		sections=[(0, 8, "A"), (8, 16, "B")], fill_bars=[7, 15], kit=kit,
		drums={
			"A": {"kick": "x.....x...x.....", "snap": "....x.......x...", "shaker": "x.g.x.g.x.g.x.g.", "rim": "..........x....."},
			"B": {"kick": "x.....x...x...x.", "snare": "....x.......x...", "snap": "....x.......x...", "shaker": "xgxgxgxgxgxgxgxg", "hat": "..x...x...x...x."},
			"fill": {"snare": "....x.......x.xg", "kick": "x.....x...x....."},
		},
		bass=dict(inst=i_bass_round, pattern={"A": "R-....R-..5-..O.", "B": "R-..R-..5-..O-L."}, gate=0.8),
		pad=dict(inst=i_epiano, sections={"A": "x-....x-..x-....", "B": "x-..x-..x-..x-.."}, center=64, vel=0.5, sevenths=True),
		lead=dict(inst=P(i_fmpluck, index=2.0, tau=0.3), center=76, seed=7, motifs={
			"a": "x.x.x-..x.x-x...", "b": "x-x-x-..x-----..", "c": "..x.x.x-x...x-x.", "d": "x---x---x-------", "e": "=a", "f": "=c"},
			form={"A": "aeab", "B": "cfcd"}, double=0.0, gate=0.85),
		lead2=dict(inst=P(i_pad, cut=1500, voices=5, cents=16, a=0.4, r=0.8), center=72, seed=17, stem="lead2", motifs={
			"a": "x---------------", "b": "x-------x-------"}, form={"B": "abab"}),
		arp=dict(inst=i_kalimba, pattern=[0, 2, 1, 3, 2, 1], sections={"B": "x.x.x.x.x.x.x.x."}, octave=1, vel=0.5, pan=0.4),
	)
	hi_layer(s, spec, "chill", arp_inst=P(i_marimba, bright=0.9), arp="x.x.x.xxx.x.x.xx", hook_inst=P(i_bell, ratio=2.0, index=1.0, tau=0.6))
	arrange(s, spec)
	return s


def song_map():
	"""Adventure map: bright, curious, 'setting off on a journey' - G mixolydian (the flat-7 lift), kalimba +
	FM-pluck melody, marimba ostinato, airy pad, hand percussion. 98 bpm, 12 bars."""
	s = Song("map", 98, 12, midi_of("G4"), "mixolydian", 131, swing=0.14, rt60=2.2, damp=5600)
	s.delay_beats = 0.75
	s.stem("drums", -7, rev=0.15)
	s.stem("kick", -7.5)
	s.stem("bass", -11, duck=0.25)
	s.stem("pad", -15, rev=0.35, hp=220)
	s.stem("lead", -8, rev=0.22, dly=0.2)
	s.stem("lead2", -12, rev=0.3, dly=0.15)
	s.stem("arp", -13, rev=0.25, dly=0.15, hp=200)
	kit = {
		"kick": (P(d_kick, f0=125, tau=0.25, click=0.12, drive=1.3), 0.0, "kick", 0.0),
		"shaker": (d_shaker, 0.35, "drums", 0.004),
		"cga": (P(d_conga, f=340), -0.35, "drums", 0.004),
		"cgl": (P(d_conga, f=240), 0.35, "drums", 0.004),
		"snap": (d_snap, 0.0, "drums", 0.003),
		"wood": (P(d_wood, f=1200), 0.45, "drums", 0.003),
		"tom": (P(d_tom, f=140), -0.3, "drums", 0.0),
		"tom2": (P(d_tom, f=105), 0.3, "drums", 0.0),
	}
	spec = dict(
		chords=[0, 6, 3, 0, 0, 6, 3, 4, 3, 6, 0, 4],
		sections=[(0, 4, "A"), (4, 8, "B"), (8, 12, "C")], fill_bars=[7, 11], kit=kit,
		drums={
			"A": {"kick": "x.......x.......", "shaker": "x.g.x.g.x.g.x.g.", "cga": "......x.......x.", "wood": "x..x..x........."},
			"B": {"kick": "x.....x.x.......", "shaker": "xgxgxgxgxgxgxgxg", "cga": "..x...x...x...x.", "cgl": "x.....x...x.....", "snap": "....x.......x..."},
			"C": {"kick": "x.....x.x...x...", "shaker": "xgxgxgxgxgxgxgxg", "cga": "..x.x.x...x.x.x.", "cgl": "x.....x...x.....", "snap": "....x.......x..."},
			"fill": {"tom": "........x.x.....", "tom2": "............x.x."},
		},
		bass=dict(inst=P(i_bass_pluck, c_hi=1600, tau=0.08), pattern={"A": "R-......R-....5.", "B": "R-....R-5-....O.", "C": "R-..R-..5-..O-L."}, gate=0.8),
		pad=dict(inst=P(i_air, a=0.8, r=1.2), sections={"A": "hold", "B": "hold", "C": "hold"}, center=62, vel=0.5, add9=True),
		lead=dict(inst=P(i_fmpluck, index=2.4, tau=0.3), center=79, seed=137, motifs={
			"a": "x.x.x-x.x---....", "b": "x.x.x.x.x-x-x---", "c": "x-x-x.x.x-......", "d": "x.x.x.x.x-------", "e": "=a", "f": "=c"},
			form={"A": "....", "B": "aeab", "C": "cfcd"}, double=0.0, gate=0.9),
		lead2=dict(inst=i_kalimba, center=79, seed=139, stem="lead2", pan=-0.25, motifs={
			"a": "x...x.x.x...x...", "b": "x.......x.x.x..."}, form={"A": "abab", "C": "abab"}),
		arp=dict(inst=P(i_marimba, bright=0.8), pattern=[0, 2, 4, 2, 1, 3], sections={"A": "x.x.x.x.x.x.x.x.", "B": "x.x.x.x.x.x.x.x.", "C": "x.xxx.xxx.xxx.xx"}, octave=1, vel=0.5, pan=0.4),
	)
	hi_layer(s, spec, "chill", arp_inst=P(i_pluck, t60=0.6, bright=0.75), hook_inst=P(i_bell, ratio=2.0, index=1.1, tau=0.55))
	arrange(s, spec)
	return s


def song_boss():
	"""Boss fight: urgent, heroic and heavy but still bouncy-cute - C minor, 144 bpm, layered big kick + snare/clap,
	sidechained driving bass, gated supersaw stabs, supersaw lead hook, taiko-ish toms. 18 bars (8 + 8 + 2 build)."""
	s = Song("boss", 144, 18, midi_of("C4"), "minor", 151, rt60=1.5, damp=5000)
	s.delay_beats = 0.75
	s.duck_tau = 0.09
	s.stem("drums", -8.5, rev=0.1)
	s.stem("kick", -7.5)
	s.stem("bass", -14.5, duck=0.55)
	s.stem("pad", -9.5, rev=0.18, duck=0.6, hp=150)
	s.stem("lead", -7, rev=0.16, dly=0.18)
	s.stem("arp", -11, rev=0.15, dly=0.15, duck=0.35)
	kit = {
		"kick": (P(d_kick, f0=185, f1=48, tau=0.22, click=0.45, drive=2.2), 0.0, "kick", 0.0),
		"snare": (P(d_snare, tone=205, tau=0.14, bright=1.0), 0.0, "drums", 0.0),
		"clap": (P(d_clap, tau=0.12), 0.0, "drums", 0.0),
		"hat": (P(d_hat, tau=0.022), 0.3, "drums", 0.0),
		"ohat": (P(d_hat, tau=0.11), -0.3, "drums", 0.0),
		"taiko": (P(d_tom, f=78), 0.0, "drums", 0.0),
		"tom": (P(d_tom, f=135), -0.35, "drums", 0.0),
		"tom2": (P(d_tom, f=100), 0.35, "drums", 0.0),
		"crash": (P(d_crash, tau=1.1), 0.0, "drums", 0.0),
	}
	spec = dict(
		chords=[0, 5, 2, 6, 0, 5, 3, 4, 5, 6, 0, 0, 5, 6, 4, 4, 5, 6],
		sections=[(0, 8, "A"), (8, 16, "B"), (16, 18, "C")], fill_bars=[7, 15, 17], crash_bars=[0, 8], kit=kit,
		drums={
			"A": {"kick": "x...x...x...x...", "snare": "....x.......x...", "hat": "xgxgxgxgxgxgxgxg", "taiko": "x.........x....."},
			"B": {"kick": "x...x...x...x.x.", "snare": "....x.......x...", "clap": "....x.......x...", "hat": "xgxgxgxgxgxgxgxg", "ohat": "..x...x...x...x."},
			"C": {"kick": "x.......x.......", "taiko": "x..x..x...x..x..", "snare": "........x.x.xxxx"},
			"fill": {"tom": "........x.x.x...", "tom2": ".........x.x.xx.", "snare": "....x.......x.xx"},
		},
		bass=dict(inst=i_bass_drive, pattern={"A": "R.RRR.RRR.RRO.RR", "B": "R.RRR.RRR.RRO.RL", "C": "R.R.R.R.RRRRRRRR"}, gate=0.7),
		pad=dict(inst=P(i_pad, cut=2600, voices=7, cents=22, a=0.004, r=0.12, s=0.7), sections={"A": "x..x..x...x..x..", "B": "x-..x-..x-..x-..", "C": "x..x..x.x.x.x.x."}, center=63, vel=0.5),
		lead=dict(inst=P(i_saw_lead, cut=3400, vib=0.008), center=72, seed=157, motifs={
			"a": "x-x-x.x-x---x.x.", "b": "x-x-x-x-x-------", "c": "x.xx.xx.x-x-x---", "d": "x---x---x-x-x---", "e": "=a", "f": "=c"},
			form={"A": "....", "B": "aeab", "C": "cd"}, double=0.3, gate=0.88),
		arp=dict(inst=P(i_arp, kind="square", c_lo=700, c_hi=4200, tau=0.07), pattern=[0, 2, 1, 3, 2, 4, 3, 2], sections={"A": "xxxxxxxxxxxxxxxx", "C": "xxxxxxxxxxxxxxxx"}, octave=1, vel=0.45, pan=0.4, gate=0.5),
	)
	hi_layer(s, spec, "drive", bass_hp=60.0, arp="x.x.x.x.x.x.x.x.", arp_oct=1, rel=dict(drums=-1.5),
		drums={"hh": "x.X.x.X.x.X.x.X.", "ride": "x...x...x...x...", "clap": "....x.......x...", "snr": "..........g...g."},
		arp_inst=P(i_arp, kind="saw", c_lo=800, c_hi=3800, tau=0.05), hook_inst=P(i_saw_lead, cut=3200, voices=3, sub=0.0))
	s.cfg["h_drums"]["lp"] = 8500.0   # keep the 16th-note energy crisp but not fizzy
	arrange(s, spec)
	return s


SONGS = {
	"menu": song_menu, "candy": song_candy, "bubble": song_bubble, "neon": song_neon, "ocean": song_ocean,
	"galaxy": song_galaxy, "jungle": song_jungle, "crystal": song_crystal, "sunset": song_sunset,
	"aurora": song_aurora, "lava": song_lava, "map": song_map, "boss": song_boss,
}


def encode_ogg(x, out, kbps):
	with tempfile.TemporaryDirectory() as td:
		wav = os.path.join(td, "x.wav")
		write_wav(wav, x, channels=2)
		subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", wav, "-c:a", "libvorbis", "-b:a", "%dk" % kbps,
			"-ac", "2", "-ar", str(SR), out], check=True)


def _db(v):
	return 20 * math.log10(max(1e-9, v))


def build_music(names=None):
	"""Each track -> <id>.ogg (base) + <id>_hi.ogg (intensity layer), identical length, seamless loops."""
	os.makedirs(MUSIC_DIR, exist_ok=True)
	for name in (names or list(SONGS.keys())):
		song = SONGS[name]()
		base, hi = song.render()
		out = os.path.join(MUSIC_DIR, name + ".ogg")
		out_hi = os.path.join(MUSIC_DIR, name + "_hi.ogg")
		encode_ogg(base, out, 96)
		encode_ogg(hi, out_hi, 80)
		full = base + hi
		rms = lambda x: math.sqrt(float(np.mean(x ** 2)))
		print("music %-8s %5.2fs %3d bpm %2d bars  base %5.0f KB rms %5.1f pw %5.1f | hi %5.0f KB rms %5.1f | full rms %5.1f peak %5.2f dBFS | limiter max %.1f dB, >3 dB %.1f%%" % (
			name, base.shape[1] / SR, song.bpm, song.bars, os.path.getsize(out) / 1024, _db(rms(base)),
			_db(rms(pw(base.mean(axis=0)))), os.path.getsize(out_hi) / 1024, _db(rms(hi)), _db(rms(full)),
			_db(float(np.max(np.abs(full)))), master_layers.gr_db, master_layers.gr3 * 100))
		root_name = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"][song.root % 12]
		print("      TRACK %-8s bpm=%d root=%s(%d) scale=%s" % (name, song.bpm, root_name, song.root, song.scale))


# ============================================================================================= QA check

def _read_audio(path):
	"""-> float array (channels, n). WAV via the wave module, OGG decoded with ffmpeg."""
	if path.endswith(".wav"):
		with wave.open(path) as w:
			ch = w.getnchannels()
			x = np.frombuffer(w.readframes(w.getnframes()), "<i2").astype(np.float64) / 32768.0
		return x.reshape(-1, ch).T
	raw = subprocess.run(["ffmpeg", "-loglevel", "error", "-i", path, "-f", "s16le", "-ac", "2", "-ar", str(SR), "-"],
		capture_output=True, check=True).stdout
	return (np.frombuffer(raw, "<i2").astype(np.float64) / 32768.0).reshape(-1, 2).T


def check(max_mb=18.0):
	"""Objective report for every asset: length, peak, RMS, phone-weighted loudness, >8 kHz share, DC, edge/seam
	steps (clicks), stereo width; music: base/_hi equal length = bars*4*60/bpm, seamless seam. Exit 1 on failure.
	Limits: peak < -0.3 dBFS, |DC| < 0.002, >8 kHz share < 12 %, SFX first/last sample < 0.02 (no edge click),
	loop seam step <= 1.5x the largest step in the 4000 samples around it, total size <= max_mb."""
	fails = []
	print("%-20s %6s %7s %6s %7s %6s %7s %6s %6s %6s" % ("file", "len_s", "peak", "rms", "wloud", ">8k%", "dc", "edge", "seam", "width"))
	rows = {}
	for d in (SFX_DIR, MUSIC_DIR):
		for f in sorted(os.listdir(d)):
			if not f.endswith((".wav", ".ogg")):
				continue
			x = _read_audio(os.path.join(d, f))
			m = x.mean(axis=0)
			n = x.shape[1]
			peak = float(np.max(np.abs(x)))
			rms = math.sqrt(float(np.mean(x ** 2)))
			spec = np.abs(np.fft.rfft(m * np.hanning(n))) ** 2
			fr = np.fft.rfftfreq(n, 1.0 / SR)
			hi8 = float(np.sum(spec[fr > 8000]) / max(1e-12, float(np.sum(spec))))
			dc = float(np.max(np.abs(x.mean(axis=1))))
			loop = f.endswith(".ogg")
			if loop:
				wl = _db(math.sqrt(float(np.mean(pw(m) ** 2))))
				dif = np.abs(np.diff(np.concatenate([x[:, -2000:], x[:, :2000]], axis=1), axis=1)).max(axis=0)
				seam = float(np.max(np.abs(x[:, 0] - x[:, -1])) / max(1e-9, float(np.max(np.delete(dif, 1999)))))
				edge = 0.0
			else:
				wl = st_loud(m, 0.1)
				seam = 0.0
				edge = float(max(np.max(np.abs(x[:, 0])), np.max(np.abs(x[:, -1]))))
			sd = (x[0] - x[-1]) * 0.5
			width = math.sqrt(float(np.mean(sd ** 2))) / max(1e-12, math.sqrt(float(np.mean(m ** 2))))
			rows[f] = n
			print("%-20s %6.2f %7.2f %6.1f %7.1f %6.2f %7.4f %6.3f %6.2f %6.2f" % (f, n / SR, _db(peak), _db(rms), wl,
				hi8 * 100, dc, edge, seam, width))
			if _db(peak) >= -0.3:
				fails.append("%s: peak %.2f dBFS" % (f, _db(peak)))
			if dc >= 0.002:
				fails.append("%s: DC offset %.4f" % (f, dc))
			if hi8 >= 0.12:
				fails.append("%s: harsh, %.1f %% energy above 8 kHz" % (f, hi8 * 100))
			if edge >= 0.02:
				fails.append("%s: edge click (first/last sample %.3f)" % (f, edge))
			if seam > 1.5:
				fails.append("%s: loop seam step %.2fx" % (f, seam))
	for name in SONGS:
		a, b = rows.get(name + ".ogg"), rows.get(name + "_hi.ogg")
		if a is None or b is None or a != b:
			fails.append("%s: base/hi length mismatch (%s vs %s samples)" % (name, a, b))
	total = sum(os.path.getsize(os.path.join(d, f)) for d in (SFX_DIR, MUSIC_DIR) for f in os.listdir(d)
		if f.endswith((".wav", ".ogg"))) / 1048576.0
	print("total audio size: %.2f MB (budget %.0f MB)" % (total, max_mb))
	if total > max_mb:
		fails.append("total size %.2f MB > %.0f MB" % (total, max_mb))
	for f in fails:
		print("FAIL", f)
	print("AUDIO CHECK: %s (%d issues)" % ("PASS" if not fails else "FAIL", len(fails)))
	return 0 if not fails else 1


def main(argv):
	what = argv[1] if len(argv) > 1 else "all"
	if what == "check":
		sys.exit(check())
	if what in ("all", "sfx"):
		build_sfx(argv[2:] if what == "sfx" else None)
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
