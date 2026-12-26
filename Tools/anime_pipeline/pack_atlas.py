import json
import sys
import numpy as np
import cv2
from PIL import Image
from roster import HERE, ROOT, RAW_V2, IDS
from manifests import manifest

FIX_DIR = RAW_V2 / "fixes"

# Manually verified exact strike contact_uv (in 512x512 normalized tile space)
CONTACT_OVERRIDES = {
    "workercat": {
        9: [0.765, 0.575],   # lazy left paw slap tip
        10: [0.498, 0.859],  # heavy desk-slam paw impact on floor!
    },
    "claude": {
        9: [0.815, 0.355],   # scabbard-tip block impact (tight to tip)
        10: [0.805, 0.370],  # katana quick-draw blade tip (tight to tip)
    },
    "qwen": {
        9: [0.805, 0.420],   # opened iron fan edge (inside safe margin)
        10: [0.830, 0.388],  # closed iron fan tip thrust
    },
    "glm": {
        9: [0.430, 0.557],   # thumb-push hilt blade glint at waist!
        10: [0.835, 0.365],  # curved saber slash tip
    },
    "grok": {
        10: [0.95, 0.501],   # exact rapier thrust tip (x=506, y=256)
    },
}


def clean(a, minimum=40):
    mask = (a[:, :, 3] > 18).astype("uint8")
    n, labels, stats, _ = cv2.connectedComponentsWithStats(mask)
    keep = stats[:, 4] >= minimum
    keep[0] = False
    a[~keep[labels]] = 0
    return a


def load_rgba(path):
    im = Image.open(path).convert("RGBA")
    if im.getchannel("A").getextrema()[0] > 10:
        from rembg import remove, new_session
        im = remove(im, session=new_session("u2net"))
    return clean(np.array(im))


def slice_single(path):
    a = load_rgba(path)
    im = Image.fromarray(a)
    bbox = im.getbbox()
    assert bbox, f"empty image {path}"
    return im.crop(bbox)


def slice_pair(path):
    a = load_rgba(path)
    mask = a[:, :, 3] > 0
    proj = mask.sum(axis=0)
    w = len(proj)
    dist = np.abs(np.arange(w) - w / 2.0)
    cut = int(np.argmin(np.where(dist < w * 0.22, proj + dist / w, 1e8)))
    cells = []
    for l, r in [(0, cut), (cut, w)]:
        im = Image.fromarray(a[:, l:r].copy())
        bbox = im.getbbox()
        assert bbox, f"empty half in {path.name}"
        cells.append(im.crop(bbox))
    return cells


def slice_row_by_components(row_rgba, expected=3):
    """Split a row of 3 characters by connected components so protruding weapons (like Grok's rapier) never get clipped!"""
    mask = (row_rgba[:, :, 3] > 18).astype("uint8")
    n, labels, stats, centroids = cv2.connectedComponentsWithStats(mask)
    w = row_rgba.shape[1]
    # Find the 3 largest main bodies sorted left-to-right
    comps = [(i, stats[i, cv2.CC_STAT_AREA], centroids[i][0]) for i in range(1, n) if stats[i, cv2.CC_STAT_AREA] >= 40]
    mains = sorted(sorted(comps, key=lambda c: -c[1])[:expected], key=lambda c: c[2])
    main_xs = [c[2] for c in mains]
    buckets = [np.zeros_like(row_rgba) for _ in range(expected)]
    # Assign each component to nearest main body by nearest pixel distance or x-centroid
    for cid, area, cx_val in comps:
        if cid in [m[0] for m in mains]:
            idx = [m[0] for m in mains].index(cid)
        else:
            # Check horizontal proximity to main body bounding boxes
            best = min(range(expected), key=lambda b: abs(cx_val - main_xs[b]))
            idx = best
        buckets[idx][labels == cid] = row_rgba[labels == cid]
    cells = []
    for b in buckets:
        im = Image.fromarray(b)
        bbox = im.getbbox()
        assert bbox, "empty component bucket"
        cells.append(im.crop(bbox))
    return cells


def slice_sheet(path, use_cc_bottom=False):
    a = load_rgba(path)
    mask = a[:, :, 3] > 0

    def cuts(proj, m):
        size = len(proj)
        out = [0]
        for j in range(1, m):
            dist = np.abs(np.arange(size) - size * j / m)
            out.append(int(np.argmin(np.where(dist < size / m * 0.24, proj + dist / size, 1e8))))
        return out + [size]

    ys = cuts(mask.sum(axis=1), 2)
    cells = []
    for r_idx, (top, end) in enumerate(zip(ys, ys[1:])):
        if use_cc_bottom and r_idx == 1:
            cells.extend(slice_row_by_components(a[top:end, :], 3))
        else:
            xs = cuts(mask[top:end].sum(axis=0), 3)
            for left, right in zip(xs, xs[1:]):
                region = a[top:end, left:right].copy()
                cell = Image.fromarray(region)
                bbox = cell.getbbox()
                if not bbox:
                    raise ValueError(f"empty cell in {path.name} at {left},{top}")
                cells.append(cell.crop(bbox))
    assert len(cells) == 6, f"expected 6 cells in {path.name}, got {len(cells)}"
    return cells


def cx(im):
    weights = np.asarray(im)[:, :, 3].sum(axis=0)
    return float(np.average(np.arange(len(weights)), weights=weights))


def tile(im, k, wide_ok=False):
    size = 128 if k < 0 else 512
    heights = [408, 408, 408, 390, 385, 400, 400, 392, 345, 405, 405, 345]
    h = 112 if k < 0 else heights[k]
    x = cx(im)
    max_half = size / 2 - 8
    if wide_ok:
        # Allow asymmetric long-reach weapon thrust (e.g. Grok rapier lunge) to keep full body height
        scale = min(h / im.height, (size - 12) / im.width, (size - 16) / im.height)
    else:
        scale = min(h / im.height, max_half / max(x + 1, im.width - x), (size - 16) / max(im.width, im.height))
    im = im.resize((max(1, round(im.width * scale)), max(1, round(im.height * scale))), Image.Resampling.LANCZOS)
    im = Image.fromarray(clean(np.array(im), 8))
    im = im.crop(im.getbbox())
    dst = Image.new("RGBA", (size, size))
    px = round(size / 2 - cx(im))
    px = max(4, min(size - im.width - 4, px))
    py = (size - im.height) // 2 if k < 0 else 462 - im.height
    py = max(2, min(size - im.height - 2, py))
    dst.paste(im, (px, py))
    return dst


def estimate_contact_uv(cid: str, k: int, tile_im: Image.Image) -> list[float]:
    if cid in CONTACT_OVERRIDES and k in CONTACT_OVERRIDES[cid]:
        return CONTACT_OVERRIDES[cid][k]
    a = np.asarray(tile_im)[:, :, 3]
    ys, xs = np.nonzero(a > 128)
    if xs.size == 0:
        return [0.74, 0.56]
    hi_mask = ys < 430
    if hi_mask.any():
        xs, ys = xs[hi_mask], ys[hi_mask]
    x_max = int(xs.max())
    band = xs >= max(260, x_max - 24)
    if band.any():
        u = float(np.percentile(xs[band], 76)) / 512.0
        v = float(np.median(ys[band])) / 512.0
    else:
        u = float(x_max) / 512.0
        v = 0.54
    u = float(np.clip(u, 0.54, 0.88))
    v = float(np.clip(v, 0.25, 0.86))
    return [round(u, 4), round(v, 4)]


def load_surgical_fixes(cid: str) -> dict[int, Image.Image]:
    fixes = {}
    if not FIX_DIR.exists():
        return fixes
    if cid == "kimi" and (FIX_DIR / "kimi_fix6.png").exists():
        c = slice_sheet(FIX_DIR / "kimi_fix6.png")
        for idx, slot in enumerate([1, 2, 3, 4, 7, 10]):
            fixes[slot] = c[idx]
    elif cid == "glm" and (FIX_DIR / "glm_walkb2.png").exists():
        fixes[2] = slice_single(FIX_DIR / "glm_walkb2.png")
    elif cid in ("workercat", "doubao", "grok") and (FIX_DIR / f"{cid}_walkb.png").exists():
        fixes[2] = slice_single(FIX_DIR / f"{cid}_walkb.png")
    elif cid == "claude":
        if (FIX_DIR / "claude_pair.png").exists():
            c = slice_pair(FIX_DIR / "claude_pair.png")
            fixes[2], fixes[4] = c[0], c[1]
        if (FIX_DIR / "claude_walkb2.png").exists():
            fixes[2] = slice_single(FIX_DIR / "claude_walkb2.png")
    elif cid == "qwen" and (FIX_DIR / "qwen_pair2.png").exists():
        c = slice_pair(FIX_DIR / "qwen_pair2.png")
        fixes[2], fixes[6] = c[0], c[1]
    elif cid == "gpt" and (FIX_DIR / "gpt_pair2.png").exists():
        c = slice_pair(FIX_DIR / "gpt_pair2.png")
        fixes[2], fixes[6] = c[0], c[1]
    elif cid == "gemini" and (FIX_DIR / "gemini_pair.png").exists():
        c = slice_pair(FIX_DIR / "gemini_pair.png")
        fixes[4], fixes[6] = c[0], c[1]
    elif cid == "dafeiyu":
        if (FIX_DIR / "dafeiyu_pair.png").exists():
            c = slice_pair(FIX_DIR / "dafeiyu_pair.png")
            fixes[6], fixes[9] = c[0], c[1]
        if (FIX_DIR / "dafeiyu_backb2.png").exists():
            fixes[6] = slice_single(FIX_DIR / "dafeiyu_backb2.png")
    return fixes


def pack_char(cid):
    atlas = Image.new("RGBA", (2048, 1536))
    frame_meta = {}
    fixes = load_surgical_fixes(cid)
    for j, key in enumerate("AB"):
        use_cc = (cid == "grok" and key == "B")
        cells = slice_sheet(RAW_V2 / f"{cid}_{key}.png", use_cc_bottom=use_cc)
        for n, im in enumerate(cells):
            k = 6 * j + n
            t = tile(fixes.get(k, im), k, wide_ok=(cid == "grok" and k == 10))
            atlas.paste(t, (512 * (k % 4), 512 * (k // 4)))
            if k in (9, 10):
                frame_meta[str(k)] = {"contact_uv": estimate_contact_uv(cid, k, t)}
    out_dir = ROOT / cid
    out_dir.mkdir(exist_ok=True, parents=True)
    atlas.save(out_dir / "atlas.png")
    atlas.crop((0, 0, 512, 512)).save(out_dir / "preview.png")
    (out_dir / "frame_meta.json").write_text(json.dumps(frame_meta, indent=2) + "\n", encoding="utf8")
    idx = IDS.index(cid)
    (out_dir / "character.json").write_text(
        json.dumps(manifest(idx, frame_meta=frame_meta), ensure_ascii=False, indent=2) + "\n",
        encoding="utf8",
    )
    print(f"Packed {cid} (fixes={sorted(fixes.keys())}): contact_uv={frame_meta}")


def pack_props():
    cells1 = slice_sheet(RAW_V2 / "props_v2_1.png")
    cells2 = slice_sheet(RAW_V2 / "props_v2_2.png")
    mapping = [
        ("workercat", cells1[0]),
        ("dafeiyu", cells1[1]),
        ("doubao", cells1[2]),
        ("claude", cells1[3]),
        ("qwen", cells1[4]),
        ("gpt", cells1[5]),
        ("gemini", cells2[0]),
        ("grok", cells2[1]),
        ("kimi", cells2[2]),
        ("glm", cells2[3]),
    ]
    for cid, im in mapping:
        t = tile(im, -1)
        t.save(ROOT / cid / "cursor_prop.png")
    print("Packed 10 distinct cursor_prop.png icons.")


if __name__ == "__main__":
    args = sys.argv[1:]
    if not args:
        for cid in IDS:
            pack_char(cid)
        pack_props()
    else:
        for a in args:
            if a == "props":
                pack_props()
            else:
                pack_char(a)
