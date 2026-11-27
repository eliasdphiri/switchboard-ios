"""Writes the alert tones into Resources. Run: python3 Tools/tones.py"""
import wave, numpy as np

RATE = 44100

def note(freq, length, decay, partials=((1, 1.0),), attack=0.004):
    t = np.arange(int(RATE * length)) / RATE
    body = sum(gain * np.sin(2 * np.pi * freq * mult * t) * np.exp(-t / (decay / mult ** 0.5)) for mult, gain in partials)
    return body * np.minimum(1, t / attack)

def mix(length, *parts):
    out = np.zeros(int(RATE * length))
    for start, sound in parts:
        i = int(RATE * start)
        out[i:i + len(sound)] += sound[:len(out) - i]
    return out

def thump(length=0.14):
    t = np.arange(int(RATE * length)) / RATE
    return np.sin(2 * np.pi * (90 * t + 60 * 0.03 * (1 - np.exp(-t / 0.03)))) * np.exp(-t / 0.035)

TONES = {
    'ping': mix(0.7, (0, note(1568, 0.7, 0.13, ((1, 1), (2, 0.25))))),
    'chime': mix(1.0, (0, note(1318.5, 0.8, 0.22)), (0.15, note(1975.5, 0.85, 0.26, ((1, 0.9), (2, 0.15))))),
    'pulse': mix(0.45, (0, note(660, 0.11, 0.05, attack=0.01)), (0.17, note(660, 0.25, 0.07, attack=0.01))),
    'relay': mix(0.6, (0, note(880, 0.07, 0.2, ((1, 1), (3, 0.2)))), (0.09, note(1174.7, 0.07, 0.2, ((1, 1), (3, 0.2)))), (0.18, note(1760, 0.4, 0.1, ((1, 1), (3, 0.15))))),
    'knock': mix(0.5, (0, thump()), (0.17, thump())),
    'glass': mix(1.4, (0, note(880, 1.4, 0.45, ((1, 1), (2.76, 0.5), (5.4, 0.3), (8.93, 0.15))))),
    'sonar': mix(1.5, (0, note(740, 1.0, 0.3, attack=0.03)), (0.38, 0.35 * note(740, 1.0, 0.3, attack=0.03))),
}

for name, sound in TONES.items():
    sound = sound / np.abs(sound).max() * 0.7
    sound[-441:] *= np.linspace(1, 0, 441)
    with wave.open(f'Resources/{name}.wav', 'wb') as f:
        f.setnchannels(1); f.setsampwidth(2); f.setframerate(RATE)
        f.writeframes((sound * 32767).astype('<i2').tobytes())
