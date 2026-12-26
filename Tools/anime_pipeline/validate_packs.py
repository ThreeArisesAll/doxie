import hashlib
import json
import wave
import numpy as np
from PIL import Image
from roster import HERE, ROOT, IDS
from manifests import manifest


def check(ok, msg):
    if not ok:
        raise ValueError(msg)


def sound(path):
    with wave.open(str(path), "rb") as f:
        check(f.getparams()[:3] == (1, 2, 48000) and f.getcomptype() == "NONE", "PCM format")
        x = np.frombuffer(f.readframes(f.getnframes()), "<i2").astype(float) / 32768.0
    peak = float(np.abs(x).max())
    rms = float(np.sqrt(np.mean(x ** 2)))
    onset = float(np.flatnonzero(np.abs(x) > 0.008)[0] / 48000.0)
    check(0.20 <= peak <= 0.75 and 0.025 <= rms <= 0.28 and onset < 0.05 and x[0] == 0.0 and x[-1] == 0.0,
          f"wave levels/edges peak={peak:.3f} rms={rms:.3f} onset={onset:.4f}")
    return dict(peak=round(peak, 4), rms=round(rms, 4), onset=round(onset, 4))


def png(path, size):
    with Image.open(path) as im:
        check(im.mode == "RGBA" and im.format == "PNG" and im.size == size, "PNG dimensions or mode")
        return im.copy()


def alpha(im):
    a = np.asarray(im)[:, :, 3]
    op = float((a == 255).mean())
    clear = float((a == 0).mean())
    check(op > 0.03 and clear > 0.20, "alpha coverage")
    check(not (a[[0, -1]].any() or a[:, [0, -1]].any()), "border touch")
    return dict(opaque=round(op * 100, 2), clear=round(clear * 100, 2))


def frame(im, wide_ok=False):
    out = alpha(im)
    a = np.asarray(im)[:, :, 3]
    x = float(np.average(np.arange(512), weights=a.sum(axis=0)))
    y = int(np.flatnonzero(a.max(axis=1))[-1])
    check((abs(x - 256) < (100 if wide_ok else 6)) and 459 <= y <= 462, f"anchor x={x:.1f} y={y}")
    out.update(x=round(x, 2), y=y, bbox=im.getbbox())
    return out


def iou(im1, im2):
    a1 = np.asarray(im1)[:, :, 3] > 128
    a2 = np.asarray(im2)[:, :, 3] > 128
    inter = int(np.logical_and(a1, a2).sum())
    union = int(np.logical_or(a1, a2).sum())
    return inter / max(1, union)


def cursor(path):
    im = png(path, (128, 128))
    info = alpha(im)
    for s in (54, 32):
        small = im.resize((s, s), Image.Resampling.LANCZOS)
        a = np.asarray(small)[:, :, 3]
        check((a > 230).mean() > 0.06 and (a < 10).mean() > 0.2, f"cursor visibility@{s}")
        info[str(s)] = round(float((a > 230).mean()), 3)
    info["sha256"] = hashlib.sha256(path.read_bytes()).hexdigest()[:12]
    return info


def audit(j):
    i = IDS[j]
    d = ROOT / i
    m = manifest(j)
    errors = []

    def test(key, fn, *args):
        try:
            return fn(*args)
        except Exception as e:
            errors.append(f"{key} {e}")
            return None

    def read():
        actual = json.loads((d / "character.json").read_text(encoding="utf8"))
        check(actual == m, "manifest mismatch")
        fm = actual["anime2d"].get("frame_meta", {})
        check("9" in fm and "10" in fm, "missing tap contact_uv")
        return True

    report = dict(errors=errors, manifest=test("json", read), sounds={}, frames=[])
    for key, path in m["sounds"].items():
        report["sounds"][key] = test(key, sound, d / path)
    report["cursor"] = test("cursor", cursor, d / m["cursor_prop"]["icon"])
    atlas = test("atlas", png, d / m["anime2d"]["atlas"], (2048, 1536))
    preview = test("preview", png, d / "preview.png", (512, 512))
    tiles = []
    if atlas:
        for k in range(12):
            x, y = k % 4 * 512, k // 4 * 512
            im = atlas.crop((x, y, x + 512, y + 512))
            tiles.append(im)
            if k == 0 and preview and im.tobytes() != preview.tobytes():
                errors.append("preview mismatch")
            report["frames"].append(test(k, frame, im, i == "grok" and k == 10))
        walk_iou = round(iou(tiles[1], tiles[2]), 4)
        back_iou = round(iou(tiles[5], tiles[6]), 4)
        report["walk_iou"] = walk_iou
        report["back_iou"] = back_iou
        if walk_iou > 0.94:
            errors.append(f"walk_a/b too similar iou={walk_iou}")
    return report


if __name__ == "__main__":
    result = {i: audit(j) for j, i in enumerate(IDS)}
    cursor_hashes = {r["cursor"]["sha256"] for r in result.values() if r.get("cursor")}
    (HERE / "audit.json").write_text(json.dumps(result, indent=2), encoding="utf8")
    for i, r in result.items():
        print(f"{i:10s} walk_iou={r.get('walk_iou')} back_iou={r.get('back_iou')} {r['errors'] or 'PASS'}")
    print("unique_cursors", len(cursor_hashes), "frames",
          sum(bool(f) for r in result.values() for f in r["frames"]),
          "sounds", sum(bool(s) for r in result.values() for s in r["sounds"].values()))
    fail = any(r["errors"] for r in result.values()) or len(cursor_hashes) != len(IDS)
    if len(cursor_hashes) != len(IDS):
        print("FAIL: duplicate cursor props detected!")
    raise SystemExit(int(fail))
