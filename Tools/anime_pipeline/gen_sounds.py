"""
Physical-foley sound synthesizer for Doxie 10 anime characters (50 WAVs, 48 kHz mono 16-bit PCM).
Replaces uniform electronic beeps with distinct material acoustics (paw thud, wood desk slam,
water splash/bubble, bamboo steamer/fabric whoosh, steel katana draw, folding fan snap,
hex shield chime, finger snap + crystal shuriken, rapier metallic scrape, bamboo slips,
saber latch & quiet nap drop).
"""
import wave
import numpy as np
from scipy.signal import butter, sosfilt
from roster import ROOT, IDS

RATE = 48000
EVENTS = "tap_left tap_right sprint sprint_alt crash".split()


def bp(sig, lo, hi, order=2):
    lo = max(20.0, min(lo, RATE * 0.45))
    hi = max(lo + 20.0, min(hi, RATE * 0.48))
    return sosfilt(butter(order, [lo, hi], btype="bandpass", fs=RATE, output="sos"), sig)


def lp(sig, cutoff, order=2):
    cutoff = max(30.0, min(cutoff, RATE * 0.48))
    return sosfilt(butter(order, cutoff, btype="lowpass", fs=RATE, output="sos"), sig)


def hp(sig, cutoff, order=2):
    cutoff = max(20.0, min(cutoff, RATE * 0.45))
    return sosfilt(butter(order, cutoff, btype="highpass", fs=RATE, output="sos"), sig)


def sine_sweep(f_arr):
    return np.sin(2.0 * np.pi * np.cumsum(f_arr) / RATE)


def env_ad(t, attack, decay):
    return np.minimum(t / max(attack, 1e-4), 1.0) * np.exp(-t / max(decay, 1e-4))


def burst(t, center, width):
    return np.exp(-0.5 * ((t - center) / max(width, 1e-4)) ** 2)


def add_at(dst, src, delay_s, gain=1.0):
    i0 = int(round(delay_s * RATE))
    if i0 >= len(dst) or i0 < 0:
        return
    n = min(len(src), len(dst) - i0)
    dst[i0 : i0 + n] += gain * src[:n]


def synth(cid: str, ev: str) -> np.ndarray:
    seed = (IDS.index(cid) + 1) * 997 + (EVENTS.index(ev) + 1) * 31
    rng = np.random.default_rng(seed)

    dur = {"tap_left": 0.19, "tap_right": 0.24, "sprint": 0.34, "sprint_alt": 0.36, "crash": 0.62}[ev]
    n = int(RATE * dur)
    t = np.arange(n, dtype=np.float64) / RATE
    nz = rng.normal(size=n)
    out = np.zeros(n, dtype=np.float64)

    if cid == "workercat":
        if ev == "tap_left":
            # Soft lazy paw pat + subtle fabric brush
            out += 0.9 * sine_sweep(135 + 85 * np.exp(-t * 90)) * env_ad(t, 0.004, 0.028)
            out += 0.45 * bp(nz, 180, 950) * env_ad(t, 0.002, 0.022)
        elif ev == "tap_right":
            # Heavy desk-slam wood thud + tiny metallic badge clip clack rebound!
            out += 1.4 * sine_sweep(98 + 140 * np.exp(-t * 110)) * env_ad(t, 0.002, 0.055)
            out += 0.85 * bp(nz, 220, 1800) * env_ad(t, 0.001, 0.026)
            clip = (0.5 * np.sin(2 * np.pi * 3420 * t) + 0.35 * np.sin(2 * np.pi * 5180 * t) + 0.3 * bp(nz, 2400, 7500)) * np.exp(-t * 95)
            add_at(out, clip, 0.055, 0.42)
            add_at(out, clip, 0.095, 0.18)
        elif ev == "sprint":
            # Lanyard whip whoosh + fast paw scratch
            out += 0.8 * bp(nz, 320, 2100) * burst(t, 0.08, 0.045)
            out += 0.55 * bp(nz, 900, 4200) * burst(t, 0.16, 0.032)
            out += 0.35 * sine_sweep(260 + 210 * burst(t, 0.14, 0.05)) * burst(t, 0.14, 0.045)
        elif ev == "sprint_alt":
            # Double paw desk-vault scratch + brief breathy puff
            for d, g in [(0.03, 0.9), (0.12, 0.75)]:
                sc = (bp(nz, 500, 2800) * 0.7 + sine_sweep(150 + 60 * np.exp(-t * 80)) * 0.5) * np.exp(-t * 55)
                add_at(out, sc, d, g)
            out += 0.4 * bp(nz, 250, 1200) * burst(t, 0.22, 0.05)
        else:  # crash
            # Badge flop-clack twice + comic 0.1%-battery 4-step power-down droop
            card = (bp(nz, 1100, 4800) * 0.7 + np.sin(2 * np.pi * 1650 * t) * 0.3) * np.exp(-t * 85)
            add_at(out, card, 0.02, 0.75)
            add_at(out, card, 0.11, 0.38)
            step_f = 580.0 * (0.71 ** np.floor(np.maximum(t - 0.15, 0) / 0.105))
            out += 0.65 * (sine_sweep(step_f) + 0.22 * sine_sweep(2 * step_f)) * np.where(t > 0.15, np.exp(-(t - 0.15) * 3.8), 0.0)

    elif cid == "dafeiyu":
        if ev == "tap_left":
            # Crisp rising water bubble pop
            f = 420.0 * np.exp(t * 14.5)
            out += 1.1 * sine_sweep(np.minimum(f, 2200.0)) * env_ad(t, 0.003, 0.032)
            out += 0.25 * bp(nz, 1200, 4500) * env_ad(t, 0.002, 0.015)
        elif ev == "tap_right":
            # Wet whale-tail slap on shallow water + bright droplet scatter
            out += 0.9 * sine_sweep(170 + 110 * np.exp(-t * 75)) * env_ad(t, 0.003, 0.04)
            out += 1.0 * bp(nz, 650, 4200) * env_ad(t, 0.004, 0.065)
            drop = sine_sweep(np.minimum(620 * np.exp(t * 16), 2600)) * np.exp(-t * 65)
            add_at(out, drop, 0.06, 0.45)
            add_at(out, drop, 0.11, 0.28)
        elif ev == "sprint":
            # Sleek underwater hydro-glide current
            out += 0.95 * bp(nz, 240, 1400) * burst(t, 0.14, 0.085)
            out += 0.45 * bp(nz, 1200, 3200) * burst(t, 0.19, 0.05)
        elif ev == "sprint_alt":
            # Near-shore crisp splash wave
            out += 0.85 * bp(nz, 400, 2600) * burst(t, 0.11, 0.06)
            out += 0.45 * sine_sweep(np.minimum(340 + 480 * t, 1100)) * burst(t, 0.16, 0.05)
        else:  # crash
            # Bamboo leaf rustle + empty water gurgle bubbles
            out += 0.65 * bp(nz, 1800, 6800) * burst(t, 0.08, 0.045)
            for d, f0, g in [(0.16, 480, 0.8), (0.28, 370, 0.65), (0.41, 290, 0.5)]:
                bub = sine_sweep(np.minimum(f0 * np.exp(t * 9.0), 1400)) * np.exp(-t * 28)
                add_at(out, bub, d, g)

    elif cid == "doubao":
        if ev == "tap_left":
            # Soft doughy palm pat + warm cloth puff
            out += 0.95 * sine_sweep(165 + 70 * np.exp(-t * 65)) * env_ad(t, 0.006, 0.038)
            out += 0.45 * bp(nz, 200, 1100) * env_ad(t, 0.008, 0.045)
        elif ev == "tap_right":
            # Hollow bamboo-steamer lid clap + soft steam puff!
            out += 0.85 * (np.sin(2 * np.pi * 410 * t) + 0.55 * np.sin(2 * np.pi * 780 * t)) * env_ad(t, 0.002, 0.032)
            out += 0.75 * bp(nz, 450, 2800) * env_ad(t, 0.002, 0.025)
            add_at(out, bp(nz, 2200, 7200) * np.exp(-t * 22), 0.035, 0.45)
        elif ev == "sprint":
            # Two crisp martial boot steps + cloth rustle
            for d, f0 in [(0.04, 155), (0.17, 175)]:
                st = (sine_sweep(f0 + 80 * np.exp(-t * 90)) + 0.5 * bp(nz, 300, 1600)) * np.exp(-t * 50)
                add_at(out, st, d, 0.85)
        elif ev == "sprint_alt":
            # Red scarf whip snap through wind
            out += 0.85 * bp(nz, 380, 2200) * burst(t, 0.12, 0.055)
            out += 0.65 * bp(nz, 1400, 5200) * burst(t, 0.19, 0.022)
        else:  # crash
            # Steamer hiss deflation + wobbly bamboo lid settle clatter
            out += 0.85 * bp(nz, 2400, 7800) * env_ad(t, 0.03, 0.16)
            for d, g in [(0.24, 0.8), (0.35, 0.52), (0.44, 0.30)]:
                lid = (np.sin(2 * np.pi * 390 * t) * 0.6 + np.sin(2 * np.pi * 745 * t) * 0.4 + bp(nz, 600, 2200) * 0.35) * np.exp(-t * 48)
                add_at(out, lid, d, g)

    elif cid == "claude":
        if ev == "tap_left":
            # Crisp wooden/lacquer scabbard tsuba knock
            out += 0.85 * (np.sin(2 * np.pi * 620 * t) + 0.5 * np.sin(2 * np.pi * 1380 * t)) * env_ad(t, 0.001, 0.024)
            out += 0.55 * bp(nz, 900, 4200) * env_ad(t, 0.001, 0.015)
        elif ev == "tap_right":
            # Real steel katana quick-draw shing! (metallic inharmonic ring + edge friction)
            fric = bp(nz, 2800, 9500) * env_ad(t, 0.005, 0.048)
            ring = (
                0.55 * np.sin(2 * np.pi * 2460 * t)
                + 0.42 * np.sin(2 * np.pi * 3890 * t)
                + 0.30 * np.sin(2 * np.pi * 5620 * t)
            ) * env_ad(t, 0.004, 0.095)
            out += 0.8 * fric + 0.7 * ring
        elif ev == "sprint":
            # Heavy martial cloak wind sweep
            out += 0.95 * bp(nz, 180, 1300) * burst(t, 0.13, 0.075)
            out += 0.40 * bp(nz, 1400, 3800) * burst(t, 0.17, 0.04)
        elif ev == "sprint_alt":
            # Cloak swoosh + jade gourd gentle liquid slosh
            out += 0.75 * bp(nz, 220, 1500) * burst(t, 0.10, 0.06)
            slosh = bp(nz, 700, 2600) * burst(t, 0.19, 0.035) + sine_sweep(520 + 180 * np.sin(2 * np.pi * 9 * t)) * burst(t, 0.20, 0.038) * 0.35
            out += 0.65 * slosh
        else:  # crash
            # Hollow dry jade gourd rattle + tiny dry steam puff
            for d, g in [(0.04, 0.85), (0.14, 0.55)]:
                gourd = (np.sin(2 * np.pi * 510 * t) * 0.7 + np.sin(2 * np.pi * 1090 * t) * 0.35) * np.exp(-t * 42)
                add_at(out, gourd, d, g)
            add_at(out, bp(nz, 2600, 8200) * env_ad(t, 0.02, 0.12), 0.24, 0.75)

    elif cid == "qwen":
        if ev == "tap_left":
            # Rapid wooden/iron folding fan rib cascade snap open!
            for k in range(5):
                rib = (bp(nz, 1600, 6800) * 0.7 + np.sin(2 * np.pi * (1450 + k * 210) * t) * 0.4) * np.exp(-t * 140)
                add_at(out, rib, 0.008 * k, 0.55 + 0.08 * k)
            out += 0.45 * bp(nz, 800, 3400) * burst(t, 0.045, 0.025)
        elif ev == "tap_right":
            # Single decisive crisp fan-shut clack!
            out += 0.9 * (np.sin(2 * np.pi * 1180 * t) + 0.5 * np.sin(2 * np.pi * 2640 * t)) * env_ad(t, 0.001, 0.022)
            out += 0.9 * bp(nz, 1400, 7200) * env_ad(t, 0.001, 0.016)
        elif ev == "sprint":
            # Fan blade scooping air cleanly
            out += 0.9 * bp(nz, 320, 2400) * burst(t, 0.13, 0.065)
            out += 0.35 * bp(nz, 2400, 5600) * burst(t, 0.16, 0.03)
        elif ev == "sprint_alt":
            # Swallowtail fabric flutter + light boot tap
            out += 0.75 * bp(nz, 500, 2900) * burst(t, 0.11, 0.05)
            add_at(out, (np.sin(2 * np.pi * 920 * t) * 0.4 + bp(nz, 1200, 4800) * 0.5) * np.exp(-t * 95), 0.19, 0.55)
        else:  # crash
            # Misaligned ribs clatter-jam, pause, then awkward click
            for d, f0 in [(0.03, 1320), (0.075, 1180), (0.115, 1490), (0.34, 980)]:
                rib = (bp(nz, 1500, 6200) * 0.75 + np.sin(2 * np.pi * f0 * t) * 0.45) * np.exp(-t * 110)
                add_at(out, rib, d, 0.7)

    elif cid == "gpt":
        if ev == "tap_left":
            # Soft velvet touch + warm single golden harmonic bell
            out += 0.55 * bp(nz, 180, 900) * env_ad(t, 0.008, 0.03)
            out += 0.85 * (np.sin(2 * np.pi * 523.25 * t) + 0.4 * np.sin(2 * np.pi * 1046.5 * t)) * env_ad(t, 0.006, 0.075)
        elif ev == "tap_right":
            # Three-layer golden hexagonal shield lock-in chord (C5-E5-G5 staggered 22ms!)
            for k, freq in enumerate([523.25, 659.25, 783.99]):
                layer = (np.sin(2 * np.pi * freq * t) + 0.35 * np.sin(2 * np.pi * freq * 2.0 * t)) * env_ad(t, 0.005, 0.085)
                add_at(out, layer, k * 0.022, 0.55)
        elif ev == "sprint":
            # Gentle dragon-wing downstroke puff
            out += 0.95 * bp(nz, 130, 820) * burst(t, 0.12, 0.068)
            out += 0.45 * sine_sweep(145 - 45 * t) * burst(t, 0.12, 0.06)
        elif ev == "sprint_alt":
            # Smooth aerial glide breeze
            out += 0.85 * bp(nz, 220, 1350) * burst(t, 0.16, 0.09)
            out += 0.25 * np.sin(2 * np.pi * 587.33 * t) * burst(t, 0.18, 0.06)
        else:  # crash
            # Sword pommel softly bonks inside her own muffled golden shield twice!
            for d, g in [(0.015, 0.85), (0.22, 0.65)]:
                bonk = (
                    0.7 * sine_sweep(290 + 60 * np.exp(-t * 60))
                    + 0.45 * np.sin(2 * np.pi * 580 * t)
                    + 0.25 * np.sin(2 * np.pi * 870 * t)
                ) * env_ad(t, 0.005, 0.095)
                add_at(out, lp(bonk, 1400), d, g)

    elif cid == "gemini":
        if ev == "tap_left":
            # Crisp cheeky finger snap!
            out += 1.0 * bp(nz, 1800, 6200) * env_ad(t, 0.001, 0.014)
            out += 0.7 * sine_sweep(1680 * np.exp(-t * 45) + 420) * env_ad(t, 0.001, 0.018)
            add_at(out, np.sin(2 * np.pi * 2960 * t) * np.exp(-t * 60), 0.012, 0.32)
        elif ev == "tap_right":
            # Carbon-crystal 4-star shuriken zip + crisp crystalline clink
            out += 0.75 * bp(nz, 2200, 8800) * burst(t, 0.03, 0.022)
            clink = (0.6 * np.sin(2 * np.pi * 2790 * t) + 0.45 * np.sin(2 * np.pi * 4186 * t)) * env_ad(t, 0.002, 0.065)
            add_at(out, clink, 0.035, 0.75)
        elif ev == "sprint":
            # Quick triple cat-paw patter
            for d, g in [(0.03, 0.75), (0.10, 0.85), (0.18, 0.7)]:
                paw = (bp(nz, 450, 2200) * 0.7 + sine_sweep(210 + 90 * np.exp(-t * 110)) * 0.5) * np.exp(-t * 70)
                add_at(out, paw, d, g)
        elif ev == "sprint_alt":
            # Star shuriken air-slice zip
            out += 0.8 * bp(nz, 1400, 6400) * burst(t, 0.11, 0.04)
            out += 0.45 * sine_sweep(1300 + 900 * burst(t, 0.13, 0.03)) * burst(t, 0.13, 0.035)
        else:  # crash
            # Tiny crystal star-swarm jostling chimes + soft plush ear-flop
            for k, (d, f0) in enumerate([(0.03, 2349), (0.09, 2637), (0.16, 2093), (0.24, 1760)]):
                ch = np.sin(2 * np.pi * f0 * t) * env_ad(t, 0.002, 0.055)
                add_at(out, ch, d, 0.55)
            add_at(out, (bp(nz, 200, 950) + 0.5 * sine_sweep(140 * np.exp(-t * 25) + 80)) * np.exp(-t * 28), 0.34, 0.8)

    elif cid == "grok":
        if ev == "tap_left":
            # Crisp paper-kite snap feint
            out += 0.95 * bp(nz, 1100, 5800) * env_ad(t, 0.002, 0.025)
            add_at(out, bp(nz, 1800, 7400) * np.exp(-t * 95), 0.035, 0.55)
        elif ev == "tap_right":
            # Sharp European rapier metallic thrust scrape + high steel ping
            out += 0.8 * bp(nz, 3200, 10500) * env_ad(t, 0.002, 0.035)
            steel = (0.55 * np.sin(2 * np.pi * 3120 * t) + 0.45 * np.sin(2 * np.pi * 4890 * t) + 0.3 * np.sin(2 * np.pi * 7210 * t)) * env_ad(t, 0.001, 0.085)
            out += 0.75 * steel
        elif ev == "sprint":
            # Fast fencing heel-toe lunge steps
            for d, g in [(0.03, 0.8), (0.12, 0.95)]:
                boot = (bp(nz, 600, 3200) * 0.75 + sine_sweep(240 + 120 * np.exp(-t * 100)) * 0.55) * np.exp(-t * 65)
                add_at(out, boot, d, g)
        elif ev == "sprint_alt":
            # Narrow rapier blade whip through air
            out += 0.9 * bp(nz, 1600, 7200) * burst(t, 0.11, 0.032)
            out += 0.35 * sine_sweep(980 + 700 * burst(t, 0.11, 0.028)) * burst(t, 0.11, 0.03)
        else:  # crash
            # Paper kite slap onto face + two bouncy twin-tail spring boings!
            out += 0.85 * bp(nz, 900, 4800) * env_ad(t, 0.003, 0.035)
            for d, f0, g in [(0.14, 240, 0.75), (0.31, 290, 0.55)]:
                boing = sine_sweep(f0 + 95 * np.sin(2 * np.pi * 18 * t) * np.exp(-t * 9)) * np.exp(-t * 14)
                add_at(out, boing, d, g)

    elif cid == "kimi":
        if ev == "tap_left":
            # Delicate jade moon-prism clasp tap
            out += 0.85 * (np.sin(2 * np.pi * 1760 * t) + 0.45 * np.sin(2 * np.pi * 3520 * t) + 0.25 * np.sin(2 * np.pi * 5280 * t)) * env_ad(t, 0.002, 0.06)
            out += 0.3 * bp(nz, 2400, 6800) * env_ad(t, 0.001, 0.012)
        elif ev == "tap_right":
            # Bamboo-slip scroll cascading unroll clacks!
            for k in range(6):
                slip = (np.sin(2 * np.pi * (860 + k * 95) * t) * 0.5 + bp(nz, 1100, 4400) * 0.6) * np.exp(-t * 130)
                add_at(out, slip, k * 0.016, 0.65 - 0.05 * k)
        elif ev == "sprint":
            # Bamboo slips lightly clattering together
            for k in range(4):
                slip = (np.sin(2 * np.pi * (920 + (k % 2) * 180) * t) * 0.45 + bp(nz, 1200, 4600) * 0.5) * np.exp(-t * 120)
                add_at(out, slip, 0.03 + k * 0.055, 0.6)
        elif ev == "sprint_alt":
            # Long ribbon scroll trailing in quiet wind
            out += 0.85 * bp(nz, 380, 2200) * burst(t, 0.15, 0.085)
            out += 0.25 * np.sin(2 * np.pi * 1318.5 * t) * burst(t, 0.18, 0.05)
        else:  # crash
            # Scroll coiling tighter + cute rabbit ears pop upright!
            for k in range(5):
                coil = (bp(nz, 900, 3600) * 0.6 + np.sin(2 * np.pi * (720 + k * 70) * t) * 0.4) * np.exp(-t * 90)
                add_at(out, coil, 0.03 + k * 0.055, 0.6)
            pop = sine_sweep(340 + 520 * np.exp(-np.maximum(0.05 - t, 0) * 40)) * env_ad(t, 0.004, 0.045)
            add_at(out, pop, 0.37, 0.85)

    else:  # glm
        if ev == "tap_left":
            # Precision metallic scabbard thumb-latch click!
            out += 0.85 * (np.sin(2 * np.pi * 2150 * t) + 0.5 * np.sin(2 * np.pi * 4320 * t)) * env_ad(t, 0.001, 0.022)
            out += 0.65 * bp(nz, 2200, 8200) * env_ad(t, 0.001, 0.015)
        elif ev == "tap_right":
            # Razor-clean low short curved-saber slice
            out += 0.9 * bp(nz, 1100, 6200) * env_ad(t, 0.003, 0.045)
            out += 0.6 * (np.sin(2 * np.pi * 1880 * t) + 0.35 * np.sin(2 * np.pi * 3140 * t)) * env_ad(t, 0.002, 0.055)
        elif ev == "sprint":
            # Soft stealth boots skimming ground
            for d in [0.04, 0.14]:
                st = bp(nz, 280, 1400) * np.exp(-t * 58)
                add_at(out, st, d, 0.85)
        elif ev == "sprint_alt":
            # Massive fluffy fox tail sweeping low wind
            out += 0.95 * bp(nz, 160, 1100) * burst(t, 0.13, 0.075)
        else:  # crash
            # Saber cleanly clicks home into sheath + soft cloth eye-mask drops silently
            click = (np.sin(2 * np.pi * 1940 * t) * 0.6 + bp(nz, 2000, 7400) * 0.6) * np.exp(-t * 110)
            add_at(out, click, 0.04, 0.85)
            mask = bp(nz, 260, 1300) * env_ad(t, 0.015, 0.075)
            add_at(out, mask, 0.22, 0.65)

    # Zero-click fade-in/out & RMS-balanced soft limiting (target uniform perceived loudness, 0 clipping)
    fade_in = np.minimum(t / 0.0025, 1.0)
    fade_out = np.minimum((dur - t) / 0.018, 1.0)
    out *= fade_in * fade_out
    out -= np.mean(out)
    rms = float(np.sqrt(np.mean(out ** 2))) + 1e-9
    target_rms = 0.16 if ev.startswith("tap") else 0.14
    out *= target_rms / rms
    peak = float(np.max(np.abs(out))) + 1e-9
    if peak > 0.62:
        out = np.tanh(out * (0.62 / peak) * 1.15) * (0.62 / np.tanh(1.15))
    # Guarantee exact 0.0 first/last sample
    out[0] = 0.0
    out[-1] = 0.0
    return np.round(out * 32767.0).astype("<i2")


if __name__ == "__main__":
    for cid in IDS:
        d = ROOT / cid / "sounds"
        d.mkdir(exist_ok=True, parents=True)
        for ev in EVENTS:
            samples = synth(cid, ev)
            with wave.open(str(d / f"{ev}.wav"), "wb") as w:
                w.setparams((1, 2, RATE, 0, "NONE", "NONE"))
                w.writeframes(samples.tobytes())
    print(f"Synthesized {len(IDS) * len(EVENTS)} physical-foley WAVs cleanly.")
