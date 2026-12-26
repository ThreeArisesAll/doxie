# fxmqs · Doxie anime packs

Open [the darkroom](review_all_characters.html) alongside the repository's Characters directory. Select a cell to pause, use arrow keys to step, and choose 1:1 to inspect original pixels. Playback controls apply across the roster. QA passed means the automated file tests passed. The white edge is a canvas simulation.

## Rebuild locally

Use Python 3.11, Pillow, NumPy, SciPy and OpenCV. Generation additionally uses google-genai with local Vertex authentication. The optional opaque fallback uses rembg and cached u2net weights. Run from this directory.

```
python gen_sounds.py
python manifests.py
python pack_atlas.py
python validate_packs.py
python review.py
```

Packing reads the cached raw PNGs and the two official V6 crash images in the sibling design repository. No API calls are needed for rebuilding. Run proof.py to regenerate the dark contact sheets. audit.json records frame coverage, centers, bounds, audio peaks and onsets. Calls are counted by lines in calls.txt, including failed requests.

## Generation history

Use generate.py master first, inspect the image, then sheets.py pilot and inspect the alpha and gutters before sheets.py batch. These commands skip valid cached artwork. Retakes were generated using retake.py with the three IDs in each stride filename, in order, from first-pass atlases. To reconstruct first-pass atlases before requesting a missing retake, bypass corrections with the --base option to pack_atlas.py. Preserve the original raw sheets.

The selected walk replacements use a passing step to make the two-frame cycle legible. Grok uses a replacement rear pose. DeepSeek, Doubao, GPT and Claude use horizontal flips of their second rear pose to separate the leading legs. This can swap asymmetric details. DeepSeek and Kimi use extracted official crash artwork. Claude's scroll is a custom cursor under v1. The visual inspection covers the art and browser preview, not engine playback.
