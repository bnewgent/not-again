"""DSP building blocks and instruments. All mono instruments return float64 arrays at SR."""
import numpy as np
from numba import njit

SR = 44100
_rng = np.random.default_rng(1234)


def mtof(m):
    return 440.0 * 2.0 ** ((np.asarray(m, dtype=float) - 69.0) / 12.0)


def secs(n):
    return int(round(n * SR))


# ---------------------------------------------------------------- envelopes
def adsr(n_gate, a, d, s, r):
    A, D, R = max(1, secs(a)), max(1, secs(d)), max(1, secs(r))
    t = np.arange(n_gate, dtype=float)
    g = np.where(t < A, t / A, s + (1 - s) * np.exp(-(t - A) / D))
    last = g[-1] if n_gate else 0.0
    rel = last * np.exp(-np.arange(R) / (R / 5.0))
    return np.concatenate([g, rel])


def exp_env(n, tau):
    return np.exp(-np.arange(n) / max(1.0, tau * SR))


# ---------------------------------------------------------------- oscillators
def _phase(freq, phase0=0.0):
    return (np.cumsum(freq / SR) + phase0) % 1.0


def _blep_saw(ph, dt):
    y = 2.0 * ph - 1.0
    m = ph < dt
    x = ph[m] / dt[m]
    y[m] -= x + x - x * x - 1.0
    m = ph > 1.0 - dt
    x = (ph[m] - 1.0) / dt[m]
    y[m] -= x * x + x + x + 1.0
    return y


def saw(freq, phase0=0.0):
    freq = np.asarray(freq, dtype=float)
    ph = _phase(freq, phase0)
    return _blep_saw(ph, np.clip(freq / SR, 1e-6, 0.5))


def pulse(freq, pw=0.5, phase0=0.0):
    freq = np.asarray(freq, dtype=float)
    dt = np.clip(freq / SR, 1e-6, 0.5)
    ph = _phase(freq, phase0)
    return 0.5 * (_blep_saw(ph, dt) - _blep_saw((ph + pw) % 1.0, dt))


def sine(freq, phase0=0.0):
    return np.sin(2 * np.pi * _phase(np.asarray(freq, dtype=float), phase0))


def noise(n):
    return _rng.uniform(-1, 1, n)


# ---------------------------------------------------------------- filters
@njit(cache=True)
def _svf(x, cutoff, res, mode):
    out = np.empty_like(x)
    ic1 = 0.0
    ic2 = 0.0
    k = 2.0 - 2.0 * res
    for i in range(x.shape[0]):
        c = cutoff[i]
        if c > 19000.0:
            c = 19000.0
        if c < 20.0:
            c = 20.0
        g = np.tan(np.pi * c / 44100.0)
        a1 = 1.0 / (1.0 + g * (g + k))
        a2 = g * a1
        a3 = g * a2
        v3 = x[i] - ic2
        v1 = a1 * ic1 + a2 * v3
        v2 = ic2 + a2 * ic1 + a3 * v3
        ic1 = 2.0 * v1 - ic1
        ic2 = 2.0 * v2 - ic2
        if mode == 0:
            out[i] = v2
        elif mode == 1:
            out[i] = v1
        else:
            out[i] = x[i] - k * v1 - v2
    return out


def svf(x, cutoff, res=0.0, mode="lp"):
    cutoff = np.broadcast_to(np.asarray(cutoff, dtype=float), x.shape).copy()
    return _svf(np.ascontiguousarray(x, dtype=float), cutoff, float(res), {"lp": 0, "bp": 1, "hp": 2}[mode])


def svf_stereo(x, cutoff, res=0.0, mode="lp"):
    return np.stack([svf(x[0], cutoff, res, mode), svf(x[1], cutoff, res, mode)])


def softclip(x, drive=1.0):
    return np.tanh(x * drive) / np.tanh(drive)


def knee_clip(x, knee=0.7):
    """Linear below knee, smooth saturation to a ceiling of 1.0 above it. No release, so no pumping."""
    a = np.abs(x)
    over = a > knee
    y = x.copy()
    y[over] = np.sign(x[over]) * (knee + (1 - knee) * np.tanh((a[over] - knee) / (1 - knee)))
    return y


# ---------------------------------------------------------------- drums
def kick(vel=1.0, length=0.42, tune=47.0):
    n = secs(length)
    t = np.arange(n) / SR
    f = tune + 170 * np.exp(-t / 0.028) + 500 * np.exp(-t / 0.0025)
    body = np.sin(2 * np.pi * np.cumsum(f) / SR)
    amp = np.where(t < 0.06, 1.0, np.exp(-(t - 0.06) / 0.16))
    click = svf(noise(n), 2500, 0.2, "hp") * np.exp(-t / 0.006) * 0.9
    y = softclip(body * amp * 1.3 + click, 2.2)
    y[-secs(0.01):] *= np.linspace(1, 0, secs(0.01))
    return y * vel


def snare(vel=1.0, length=0.32):
    n = secs(length)
    t = np.arange(n) / SR
    f = 190 + 60 * np.exp(-t / 0.01)
    tone = (np.sin(2 * np.pi * np.cumsum(f) / SR) + 0.5 * np.sin(2 * np.pi * np.cumsum(f * 1.72) / SR))
    tone *= np.exp(-t / 0.055)
    nz = noise(n)
    rattle = svf(nz, 1800, 0.1, "hp") * np.exp(-t / 0.045)
    crisp = svf(nz, 7000, 0.0, "hp") * np.exp(-t / 0.025)
    y = softclip(0.9 * tone + 0.8 * rattle + 0.5 * crisp, 2.0)
    return y * vel


def clap(vel=1.0, length=0.3):
    n = secs(length)
    t = np.arange(n) / SR
    env = np.zeros(n)
    for k, off in enumerate((0.0, 0.009, 0.018)):
        i = secs(off)
        env[i:] += np.exp(-(t[: n - i]) / 0.006) * (0.8 + 0.1 * k)
    env += np.where(t > 0.02, np.exp(-(t - 0.02) / 0.035), 0) * 0.6
    y = svf(noise(n), 1300, 0.45, "bp") * env
    return softclip(y * 2.0, 1.5) * vel


def hat(vel=1.0, open_=False):
    length = 0.32 if open_ else 0.07
    n = secs(length)
    t = np.arange(n) / SR
    metal = sum(pulse(np.full(n, f)) for f in (205.3, 304.4, 369.6, 522.7, 540.0, 800.0))
    y = svf(0.4 * metal / 6 + 0.6 * noise(n), 7500, 0.2, "hp")
    y = svf(y, 14000, 0.0, "lp")
    y *= np.exp(-t / (0.09 if open_ else 0.018))
    return y * vel * 1.6


def crash(vel=1.0, length=2.2):
    n = secs(length)
    t = np.arange(n) / SR
    metal = sum(pulse(np.full(n, f)) for f in (311, 427, 583, 712, 931, 1201))
    y = svf(0.5 * metal / 6 + noise(n), 4500, 0.1, "hp") * np.exp(-t / 0.7)
    return y * vel * 0.8


# ---------------------------------------------------------------- tonal
def bass_note(midi, dur, vel=1.0, cutoff=320.0, env_amt=2600.0, decay=0.09, res=0.55, drive=2.2):
    """Gritty filtered saw/square bass (mid layer, no sub)."""
    ng = max(1, secs(dur))
    n = ng + secs(0.025)
    t = np.arange(n) / SR
    f = np.full(n, float(mtof(midi)))
    osc = 0.65 * saw(f) + 0.45 * pulse(f, 0.35) + 0.25 * saw(f * 1.006)
    cut = cutoff + env_amt * vel * np.exp(-t / decay)
    y = svf(softclip(osc, 1.5), cut, res, "lp")
    y = softclip(y * drive, drive)
    return y * adsr(ng, 0.002, 0.2, 0.75, 0.025)[:n] * vel


def sub_note(midi, dur, vel=1.0):
    ng = max(1, secs(dur))
    n = ng + secs(0.02)
    y = sine(np.full(n, float(mtof(midi))))
    y = softclip(y * 1.3, 1.3)
    return y * adsr(ng, 0.003, 0.3, 0.9, 0.02)[:n] * vel


def supersaw(midi, dur, voices=7, detune_cents=14.0, cutoff=2200.0, a=0.04, r=0.45):
    """Returns stereo (2, n)."""
    ng = max(1, secs(dur))
    n = ng + secs(r)
    out = np.zeros((2, n))
    base = float(mtof(midi))
    for v in range(voices):
        sp = (v / (voices - 1)) * 2 - 1 if voices > 1 else 0
        f = np.full(n, base * 2 ** (sp * detune_cents / 1200))
        s = saw(f, _rng.random())
        pan = 0.5 + 0.45 * sp
        out[0] += s * np.cos(pan * np.pi / 2)
        out[1] += s * np.sin(pan * np.pi / 2)
    out /= np.sqrt(voices)
    env = adsr(ng, a, 0.6, 0.8, r)[:n]
    cut = cutoff * (0.6 + 0.4 * (1 - np.exp(-np.arange(n) / (0.3 * SR))))
    return svf_stereo(out, cut, 0.15, "lp") * env


def lead_note(midi, dur, vel=1.0, prev_midi=None, glide=0.035, cutoff=3800.0):
    ng = max(1, secs(dur))
    n = ng + secs(0.09)
    t = np.arange(n) / SR
    m = np.full(n, float(midi))
    if prev_midi is not None and prev_midi != midi:
        g = secs(glide)
        m[:g] = np.linspace(prev_midi, midi, g)
    vib = np.where(t > 0.16, 0.16 * np.sin(2 * np.pi * 5.6 * t) * np.minimum(1, (t - 0.16) / 0.2), 0)
    f = mtof(m + vib)
    osc = 0.6 * pulse(f, 0.3) + 0.45 * saw(f * 1.004) + 0.3 * pulse(f * 0.5, 0.5)
    cut = cutoff + 3000 * np.exp(-t / 0.12)
    y = softclip(svf(osc, cut, 0.25, "lp"), 1.6)
    return y * adsr(ng, 0.004, 0.25, 0.8, 0.09)[:n] * vel


def pluck(midi, dur, vel=1.0):
    ng = max(1, secs(dur))
    n = ng + secs(0.2)
    t = np.arange(n) / SR
    f = np.full(n, float(mtof(midi)))
    osc = saw(f) + 0.6 * pulse(f * 2.0, 0.25)
    y = svf(osc, 350 + 3500 * np.exp(-t / 0.05), 0.35, "lp")
    return y * np.exp(-t / 0.16) * np.minimum(1, t / 0.006) * vel


def mute_pluck(midi, dur, vel=1.0):
    """A palm-muted, dull pluck: a pulse you feel more than a tune you hear."""
    ng = max(1, secs(dur))
    n = ng + secs(0.15)
    t = np.arange(n) / SR
    f = np.full(n, float(mtof(midi)))
    osc = saw(f) * 0.7 + 0.3 * pulse(f, 0.5)
    y = svf(osc, 220 + 900 * np.exp(-t / 0.03), 0.2, "lp")
    return y * np.exp(-t / 0.1) * np.minimum(1, t / 0.004) * vel


FORMANTS = {"a": ((800, 1.0), (1150, 0.5), (2900, 0.25)),
            "o": ((450, 1.0), (800, 0.45), (2830, 0.1)),
            "e": ((400, 1.0), (1700, 0.4), (2600, 0.3)),
            "u": ((325, 1.0), (700, 0.25), (2530, 0.05))}


def vox(midi, dur, vel=1.0, vowel="a", vowel_to=None):
    """Formant-synth vocal chop ('ah', 'oh' stab)."""
    ng = max(1, secs(dur))
    n = ng + secs(0.06)
    t = np.arange(n) / SR
    vib = 0.12 * np.sin(2 * np.pi * 5.0 * t)
    src = saw(mtof(np.full(n, float(midi)) + vib)) + 0.05 * noise(n)
    fa = FORMANTS[vowel]
    fb = FORMANTS[vowel_to or vowel]
    mix = np.linspace(0, 1, n)
    y = np.zeros(n)
    for (f1, g1), (f2, g2) in zip(fa, fb):
        y += svf(src, f1 + (f2 - f1) * mix, 0.9, "bp") * (g1 + (g2 - g1) * mix)
    return softclip(y * 1.5, 1.2) * adsr(ng, 0.01, 0.15, 0.7, 0.06)[:n] * vel


def riser(dur):
    n = secs(dur)
    t = np.linspace(0, 1, n)
    y = svf(noise(n), 300 * (30 ** t), 0.6, "bp") * t ** 2
    y += 0.25 * saw(mtof(48 + 24 * t ** 1.5)) * t ** 3
    return y


def impact(length=2.5):
    n = secs(length)
    t = np.arange(n) / SR
    boom = np.sin(2 * np.pi * np.cumsum(35 + 80 * np.exp(-t / 0.08)) / SR) * np.exp(-t / 0.6)
    return softclip(boom * 1.5, 1.5) + 0.6 * crash(1.0, length)[:n]


# ---------------------------------------------------------------- v2: 808 / synthwave set
def blown(x, drive=3.0, asym=0.25):
    """Asymmetric waveshaper: blown speaker / overdriven amp. Output roughly in [-1, 1]."""
    y = np.tanh(drive * (x + asym)) - np.tanh(drive * asym)
    return y / (1 - np.tanh(drive * asym) + 1e-9)


def kick_punch(vel=1.0, length=0.22, tune=58.0):
    n = secs(length)
    t = np.arange(n) / SR
    f = tune + 220 * np.exp(-t / 0.018) + 900 * np.exp(-t / 0.002)
    body = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / 0.07)
    click = svf(noise(n), 2000, 0.3, "bp") * np.exp(-t / 0.004) * 0.7
    y = softclip((body + click) * 2.0, 2.5)
    y[-secs(0.008):] *= np.linspace(1, 0, secs(0.008))
    return y * vel


def bass808(midi, dur, vel=1.0, glide_from=None, glide_time=0.09, drive=6.0, decay=1.6):
    """Distorted 808: sine with pitch punch, optional glide, long decay, heavy tanh drive."""
    ng = max(1, secs(dur))
    n = ng + secs(0.06)
    t = np.arange(n) / SR
    m = np.full(n, float(midi))
    if glide_from is not None and glide_from != midi:
        g = min(n, secs(glide_time))
        m[:g] = glide_from + (midi - glide_from) * (1 - (1 - np.linspace(0, 1, g)) ** 2)
    f = mtof(m) * (1 + 0.5 * np.exp(-t / 0.018))
    y = np.sin(2 * np.pi * np.cumsum(f) / SR)
    amp = np.exp(-t / decay) * np.minimum(1, t / 0.001)
    rel = np.ones(n)
    rel[ng:] = np.linspace(1, 0, n - ng)
    y = y * amp * rel
    y = np.tanh(drive * y) / np.tanh(drive) * (0.35 + 0.65 * amp)  # gets cleaner as it decays
    return y * vel


def juno_pad(midi, dur, voices=3, detune_cents=9.0, a=0.35, r=1.2):
    """Chorus-ready saw + square sub pad, stereo."""
    ng = max(1, secs(dur))
    n = ng + secs(r)
    out = np.zeros((2, n))
    base = float(mtof(midi))
    for v in range(voices):
        sp = (v / (voices - 1)) * 2 - 1 if voices > 1 else 0
        f = np.full(n, base * 2 ** (sp * detune_cents / 1200))
        s = saw(f, _rng.random()) + 0.35 * pulse(f * 0.5, 0.5, _rng.random())
        pan = 0.5 + 0.4 * sp
        out[0] += s * np.cos(pan * np.pi / 2)
        out[1] += s * np.sin(pan * np.pi / 2)
    out /= np.sqrt(voices)
    return out * adsr(ng, a, 1.0, 0.85, r)[:n]


def wave_lead(midi, dur, vel=1.0, prev_midi=None, glide=0.06, cutoff=2400.0):
    """Darker synthwave lead: two detuned saws, slow attack, slow subtle vibrato."""
    ng = max(1, secs(dur))
    n = ng + secs(0.35)
    t = np.arange(n) / SR
    m = np.full(n, float(midi))
    if prev_midi is not None and prev_midi != midi:
        g = min(n, secs(glide))
        m[:g] = np.linspace(prev_midi, midi, g)
    vib = np.where(t > 0.35, 0.09 * np.sin(2 * np.pi * 4.6 * t) * np.minimum(1, (t - 0.35) / 0.5), 0)
    f = mtof(m + vib)
    osc = saw(f) + saw(f * 1.007) + 0.4 * saw(f * 0.5)
    y = svf(osc, cutoff * (0.7 + 0.3 * np.exp(-t / 0.4)), 0.2, "lp")
    return softclip(y * 0.6, 1.4) * adsr(ng, 0.03, 0.6, 0.8, 0.35)[:n] * vel


def shadow_lead(midi, dur, vel=1.0, cutoff=1100.0):
    """Restrained lead: a dark filtered sine with a little saw under it, slow swell, long tail.
    No vibrato, no glide: it sits behind the track instead of singing over it."""
    ng = max(1, secs(dur))
    n = ng + secs(0.7)
    t = np.arange(n) / SR
    f = np.full(n, float(mtof(midi)))
    osc = sine(f) * 0.7 + saw(f * 1.003) * 0.25 + sine(f * 2.0) * 0.12
    y = svf(osc, cutoff * (0.75 + 0.25 * np.exp(-t / 0.8)), 0.05, "lp")
    return softclip(y * 0.7, 1.1) * adsr(ng, 0.25, 0.8, 0.8, 0.7)[:n] * vel


def dark_pluck(midi, dur, vel=1.0):
    ng = max(1, secs(dur))
    n = ng + secs(0.3)
    t = np.arange(n) / SR
    f = np.full(n, float(mtof(midi)))
    osc = saw(f) + saw(f * 1.005)
    y = svf(osc, 300 + 1800 * np.exp(-t / 0.08), 0.3, "lp")
    return y * np.exp(-t / 0.25) * np.minimum(1, t / 0.004) * vel


def vox_pad(midi, dur, vel=1.0, vowel="o", vowel_to="a"):
    """Slow 'ooh/aah' choir-ish voice made from a few detuned formant voices."""
    out = np.zeros(max(1, secs(dur)) + secs(0.6))
    for d in (-0.08, 0.0, 0.09):
        v = vox(midi + d, dur, vel, vowel, vowel_to)
        L = min(len(out), len(v))
        out[:L] += v[:L]
    env = adsr(max(1, secs(dur)), 0.4, 1.0, 0.9, 0.6)[: len(out)]
    return out[: len(env)] * env / 3
