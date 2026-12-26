"""Surgical Round-2 retake generator: fixes every blocking frame flagged by Astra 6.3."""
import sys
from pathlib import Path
from PIL import Image
from generate import generate, style
from roster import ROOT, RAW_V2

FIX_DIR = RAW_V2 / "fixes"
FIX_DIR.mkdir(exist_ok=True, parents=True)

SINGLE = (
    "Draw ONE single centered full-body chibi anime character filling ~76% of the square frame, "
    "with generous empty transparent margin all around. "
    "NO lines, borders, labels, text, logos, ground shadow, or cast shadow. "
)
PAIR = (
    "Make ONE sprite sheet of EXACTLY TWO isolated drawings side by side in an invisible uniform "
    "TWO columns by ONE row grid (LEFT half and RIGHT half), with a wide clear empty transparent gutter between them "
    "and generous outer margins. Each drawing fills ~76% of height, zero overlap, NO borders, grid lines, labels, or shadows. "
)
GRID6 = (
    "Make ONE sprite sheet of EXACTLY SIX isolated drawings in an invisible uniform THREE columns by TWO rows grid. "
    "Each square cell has ONE entire character centered filling ~76% height, clear empty transparent gutters, "
    "NO borders, grid lines, labels, text, logos, or ground shadows. "
)


def extract_tile(cid: str, idx: int) -> Path:
    out = FIX_DIR / f"_ref_{cid}_{idx}.png"
    atlas = Image.open(ROOT / cid / "atlas.png").convert("RGBA")
    col, row = idx % 4, idx // 4
    atlas.crop((col * 512, row * 512, (col + 1) * 512, (row + 1) * 512)).save(out)
    return out


def run_all():
    # 1. Kimi (6 frames: 1,2,3,4 all strictly facing RIGHT with alternating legs + 7,10 bamboo-slip segmented scroll)
    kimi_ref0 = extract_tile("kimi", 0)
    generate(
        FIX_DIR / "kimi_fix6.png",
        GRID6 + style
        + " Match the exact character design, silver hair, pale-cyan forehead crescent, PAIR OF LONG WHITE-JADE RABBIT EARS, "
        + "moon-white & indigo wide-sleeve robe, indigo safety shorts, and moon-prism scroll from the reference image. "
        + "Scroll MUST show distinct vertical bamboo-slip segments bound with thin cord (ZERO text/writing!). "
        + "Row 1 Col 1 (1 walk_a): Facing STRICTLY TO THE RIGHT, RIGHT foot stepping clearly forward, LEFT foot back, cradling bamboo scroll. "
        + "Row 1 Col 2 (2 walk_b): Facing STRICTLY TO THE RIGHT, OPPOSITE stride — LEFT foot stepping clearly forward past right foot, right foot back! "
        + "Row 1 Col 3 (3 run_a): Facing STRICTLY TO THE RIGHT, brisk forward dash leaning right, RIGHT knee driven forward, unrolled bamboo-slip scroll streaming back to left. "
        + "Row 2 Col 1 (4 run_b): Facing STRICTLY TO THE RIGHT, OPPOSITE dash stride — LEFT leg extended forward, RIGHT leg trailing back, bamboo-slip scroll rippling behind to left! "
        + "Row 2 Col 2 (7 brake): Facing RIGHT, braking stop as segmented bamboo-slip scroll loops cleanly forward halting momentum, rabbit ears perked. "
        + "Row 2 Col 3 (10 tap_r): Front 3/4 turned right, whipping a crisp segmented blank bamboo-slip scroll arc outward toward viewer-right!",
        [kimi_ref0],
        ratio="3:2",
    )

    # 2. GLM walk_b (1:1 opposite leg from walk_a!)
    glm_ref1 = extract_tile("glm", 1)
    generate(
        FIX_DIR / "glm_walkb.png",
        SINGLE + style
        + " Exact same GLM fennec-fox character, hair, huge black white-tipped ears, dark forehead eye-mask, black-gold tunic, thigh strap, curved saber, and massive white-tipped fox tail as the reference. "
        + "This is the OPPOSITE walk stride facing RIGHT: the leg WITHOUT thigh strap (far/left leg) steps FAR FORWARD to the right, while the near leg WITH the thigh strap is clearly pushed BACK behind with heel lifted! "
        + "Arms and hips clearly counter-rotated compared to the reference frame.",
        [glm_ref1],
        ratio="1:1",
    )

    # 3. Workercat walk_b (1:1 opposite leg from walk_a!)
    cat_ref1 = extract_tile("workercat", 1)
    generate(
        FIX_DIR / "workercat_walkb.png",
        SINGLE + style
        + " Exact same bare mackerel tabby cat with 360-degree explosive dandelion bedhead, dead-inside heavy half-shut eyes, ZERO clothes, only navy lanyard and blank white vertical ID badge, huge fluffy striped tail. "
        + "OPPOSITE walk stride facing RIGHT from reference: swap legs clearly — the OTHER paw (left/far leg) is planted forward to the right, while the near/right leg pushes off behind with paw pad lifting; shoulders and badge sway slightly.",
        [cat_ref1],
        ratio="1:1",
    )

    # 4. Doubao walk_b (1:1 opposite leg from walk_a!)
    db_ref1 = extract_tile("doubao", 1)
    generate(
        FIX_DIR / "doubao_walkb.png",
        SINGLE + style
        + " Exact same Doubao martial girl with short chestnut bob, crimson scarf, cream bamboo-cloud robe, dark crimson waist sash and brown boots as reference. "
        + "OPPOSITE lively walk stride facing RIGHT: clearly swap boots from reference — LEFT/far boot stepping forward to the right, RIGHT/near boot stepping back behind with heel lifted, opposite arm swinging forward.",
        [db_ref1],
        ratio="1:1",
    )

    # 5. Grok walk_b (1:1 opposite leg from walk_a!)
    gr_ref1 = extract_tile("grok", 1)
    generate(
        FIX_DIR / "grok_walkb.png",
        SINGLE + style
        + " Exact same Grok night-bat fencer with CRIMSON-RED eyes, small fang, blonde spiral twin-tails with black bat-wing ruby clips at roots, black-crimson gothic dress, opaque dark shorts/tights, dark crimson rapier held low. "
        + "OPPOSITE fencing walk stride facing RIGHT: clearly swap legs from reference — LEFT/far boot stepping clearly forward to the right, RIGHT/near boot trailing behind, twin-tails bouncing in opposite phase.",
        [gr_ref1],
        ratio="1:1",
    )

    # 6. Claude pair (walk_b + run_b opposite legs)
    cl_ref1 = extract_tile("claude", 1)
    cl_ref3 = extract_tile("claude", 3)
    generate(
        FIX_DIR / "claude_pair.png",
        PAIR + style
        + " Exact same Claude Fable blade-master: NO glasses, burnt-orange wavy hair, amber eyes, orange chrysanthemum on own left temple, black-orange cloak, black katana on own left hip, glowing jade gourd on own right hip. "
        + "LEFT half (2 walk_b): Facing RIGHT, clearly OPPOSITE walk stride from ref 1 — LEFT/far boot planted forward to the right, RIGHT/near boot trailing behind with heel lifted! "
        + "RIGHT half (4 run_b): Facing RIGHT, clearly OPPOSITE iai-dash stride from ref 2 — LEFT/far leg extended far forward, RIGHT/near leg bent kicking back behind, hand ready on katana hilt!",
        [cl_ref1, cl_ref3],
        ratio="3:2",
    )

    # 7. Qwen pair (walk_b non-thigh-ring leg forward + back_b fan strictly in viewer-RIGHT hand)
    qw_ref1 = extract_tile("qwen", 1)
    qw_ref5 = extract_tile("qwen", 5)
    generate(
        FIX_DIR / "qwen_pair.png",
        PAIR + style
        + " Exact same Qwen scholar: lavender hair with side braid, navy gold mini top hat strictly on own left crown, navy-gold ginkgo swallowtail tunic, navy safety shorts, gold thigh ring on own left leg, folding iron fan in own right hand. "
        + "LEFT half (2 walk_b): Facing RIGHT, clearly OPPOSITE walk stride from ref 1 — the RIGHT leg (WITHOUT the gold thigh ring) steps clearly forward, while the thigh-ring leg trails behind! "
        + "RIGHT half (6 back_b): Rear 3/4 view running up-screen matching ref 2's landmarks — mini top hat STRICTLY on viewer-LEFT crown, folding iron fan STRICTLY in viewer-RIGHT hand (NEVER viewer-left!), but swap legs so LEFT boot is planted and RIGHT boot is lifted!",
        [qw_ref1, qw_ref5],
        ratio="3:2",
    )

    # 8. GPT pair (walk_b opposite white boot + back_b stable head flower/back axis)
    gp_ref1 = extract_tile("gpt", 1)
    gp_ref5 = extract_tile("gpt", 5)
    generate(
        FIX_DIR / "gpt_pair.png",
        PAIR + style
        + " Exact same GPT White Dragon Maiden: silver-white hair, curved white dragon horns, white dragon wings, white-gold gown with chest six-petal knot, white dragon tail. "
        + "LEFT half (2 walk_b): Facing RIGHT, clearly OPPOSITE serene walk stride from ref 1 — LEFT/far white boot stepping clearly forward, RIGHT/near white boot stepping back behind! "
        + "RIGHT half (6 back_b): Rear 3/4 view running up-screen keeping the EXACT SAME head orientation and ornament side as ref 2 (do NOT jump ornament to opposite side!), simply swapping feet (LEFT boot planted, RIGHT boot lifted) and swinging white tail slightly right.",
        [gp_ref1, gp_ref5],
        ratio="3:2",
    )

    # 9. Gemini pair (run_b extended push-off stride + back_b 4-star clip strictly on viewer-LEFT ear)
    gm_ref3 = extract_tile("gemini", 3)
    gm_ref5 = extract_tile("gemini", 5)
    generate(
        FIX_DIR / "gemini_pair.png",
        PAIR + style
        + " Exact same Gemini Star-Cat Maiden: purple starry hair, purple-black cat ears, glowing CONCAVE 4-POINTED STAR clip strictly on own LEFT ear, dark carbon dress, black safety shorts, fluffy purple cat tail, black 4-star shuriken (ZERO sword!). "
        + "LEFT half (4 run_b): Facing RIGHT, full springy airborne cat-leap push-off stride OPPOSITE from ref 1 — front leg stretched forward reaching out, rear leg extended pushing straight back! "
        + "RIGHT half (6 back_b): Rear 3/4 view running up-screen matching ref 2 — glowing 4-pointed star clip STRICTLY on viewer-LEFT ear (NEVER viewer-right!), swapping legs so LEFT boot is planted and RIGHT boot is lifted, tail swinging left.",
        [gm_ref3, gm_ref5],
        ratio="3:2",
    )

    # 10. Dafeiyu pair (back_b sword+riceball BOTH on viewer-RIGHT hip + tap_l sleek martial cuffs)
    df_ref0 = extract_tile("dafeiyu", 0)
    df_ref5 = extract_tile("dafeiyu", 5)
    generate(
        FIX_DIR / "dafeiyu_pair.png",
        PAIR + style
        + " Exact same DeepSeek Dafeiyu: starry-blue to ice-cyan high ponytail, curved ahoge, WHITE whale-fin ears, ONE blue whale tail, sleek white-and-blue wave-patterned martial tunic with fitted narrow cuffs (NO oversized wide bell sleeves!). "
        + "LEFT half (6 back_b): Rear 3/4 view running up-screen matching ref 2 — BOTH the white-sheathed straight sword AND green bamboo-leaf rice ball hang TOGETHER strictly on viewer-RIGHT hip (character's own right hip!), only blue tassel on viewer-left hip; swap legs so LEFT foot is planted and RIGHT heel is lifted! "
        + "RIGHT half (9 tap_l): Front 3/4 turned right, fitted sleek martial sleeves (NOT wide bell sleeves!), breath-control finger gesture with LEFT hand pointing forward toward viewer-right, ahoge standing straight up!",
        [df_ref0, df_ref5],
        ratio="3:2",
    )
    print("ALL_SURGICAL_RETAKES_DONE", flush=True)


if __name__ == "__main__":
    run_all()
