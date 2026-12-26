"""Final 5 passing-stride & rear-step fixes (fed ONLY 0:idle so NB3 never copies walk_a/back_a)."""
from pathlib import Path
from PIL import Image
from generate import generate, style
from roster import ROOT, RAW_V2

FIX_DIR = RAW_V2 / "fixes"
FIX_DIR.mkdir(exist_ok=True, parents=True)

SINGLE = (
    "Draw ONE single centered full-body chibi anime character filling ~76% of the square frame, "
    "with generous empty transparent margin all around. NO lines, borders, labels, text, logos, or ground shadow. "
)
PAIR = (
    "Make ONE sprite sheet of EXACTLY TWO isolated drawings side by side in an invisible uniform "
    "TWO columns by ONE row grid (LEFT half and RIGHT half), wide clear empty transparent gutter between them, "
    "each filling ~76% height, zero overlap, NO borders, grid lines, labels, or shadows. "
)


def ref0(cid: str) -> Path:
    p = FIX_DIR / f"_ref_{cid}_0.png"
    if not p.exists():
        Image.open(ROOT / cid / "atlas.png").convert("RGBA").crop((0, 0, 512, 512)).save(p)
    return p


if __name__ == "__main__":
    # 1. GLM walk_b (passing step: near thigh-ring leg pushed back/lifted, far leg planted upright, facing RIGHT)
    generate(
        FIX_DIR / "glm_walkb2.png",
        SINGLE + style
        + " Exact same GLM fennec-fox blade hunter from the front reference: huge black white-tipped ears, dark forehead eye-mask, "
        + "black-gold tunic, thigh strap on near leg, curved saber at hip, massive fluffy white-tipped fox tail. "
        + "Draw a SIDE VIEW WALK PASSING STRIDE facing STRICTLY RIGHT: her LEFT/far boot is planted straight underneath her hip supporting weight, "
        + "while her RIGHT/near leg (with thigh strap) is BENT HIGH AT THE KNEE swinging forward mid-air! "
        + "Torso slightly higher and upright, arms relaxed near sides, huge fox tail sweeping low behind.",
        [ref0("glm")],
        ratio="1:1",
    )

    # 2. Claude walk_b (passing step facing RIGHT)
    generate(
        FIX_DIR / "claude_walkb2.png",
        SINGLE + style
        + " Exact same Claude Fable blade-master from the front reference: NO glasses, burnt-orange wavy hair, amber eyes, "
        + "orange chrysanthemum on own left temple, black-orange cloak, black katana on own left hip, glowing jade gourd on own right hip. "
        + "Draw a SIDE VIEW WALK PASSING STRIDE facing STRICTLY RIGHT: her LEFT/far boot is planted straight underneath her center, "
        + "while her RIGHT/near knee is clearly lifted forward in a crisp mid-step passing pose! Cloak swaying gently, hands steadying hilt and gourd.",
        [ref0("claude")],
        ratio="1:1",
    )

    # 3. Qwen pair (walk_b passing step + back_b opposite foot lifted, hat viewer-left, fan viewer-right)
    generate(
        FIX_DIR / "qwen_pair2.png",
        PAIR + style
        + " Exact same Qwen scholar from the front reference: lavender hair with side braid, navy gold mini top hat strictly on own left crown, "
        + "navy-gold ginkgo swallowtail tunic, navy safety shorts, gold thigh ring on own left leg, folding iron fan in own right hand. "
        + "LEFT half (walk_b): Facing STRICTLY RIGHT in a passing walk stride — the leg WITHOUT the gold thigh ring is planted straight underneath her, "
        + "while the gold-thigh-ring leg is bent at the knee lifted mid-step! Holding closed iron fan low near waist. "
        + "RIGHT half (back_b): Rear 3/4 view walking away up-screen — mini top hat STRICTLY on viewer-LEFT crown, folding iron fan STRICTLY in viewer-RIGHT hand, "
        + "LEFT boot planted firmly on ground and RIGHT boot lifted high behind showing sole!",
        [ref0("qwen")],
        ratio="3:2",
    )

    # 4. GPT pair (walk_b passing step + back_b opposite foot lifted, symmetrical stable head)
    generate(
        FIX_DIR / "gpt_pair2.png",
        PAIR + style
        + " Exact same GPT White Dragon Maiden from the front reference: silver-white hair, curved white dragon horns, white dragon wings, "
        + "white-gold gown with chest six-petal knot, white dragon tail, white-sheathed sword on own left hip. "
        + "LEFT half (walk_b): Facing STRICTLY RIGHT in a gentle passing walk stride — far white boot planted straight underneath her, "
        + "near knee clearly lifted mid-step, white wings half-folded calmly. "
        + "RIGHT half (back_b): Rear 3/4 view walking away up-screen — symmetrical white dragon wings, white dragon tail curving right, "
        + "LEFT white boot planted firmly on ground and RIGHT white boot lifted high behind showing sole!",
        [ref0("gpt")],
        ratio="3:2",
    )

    # 5. Dafeiyu back_b (rear 3/4 view, sword+riceball BOTH on viewer-RIGHT hip, LEFT foot planted, RIGHT heel lifted high!)
    generate(
        FIX_DIR / "dafeiyu_backb2.png",
        SINGLE + style
        + " Exact same DeepSeek Dafeiyu from the front reference: starry-blue to ice-cyan high ponytail, curved ahoge, WHITE whale-fin ears, "
        + "ONE single blue whale tail, white-and-blue wave martial tunic with narrow sleeves. "
        + "Draw a REAR 3/4 VIEW running away up-screen: BOTH the white-sheathed straight sword AND green bamboo-leaf rice ball hang TOGETHER strictly on viewer-RIGHT hip, "
        + "deep blue tassel on viewer-left hip. LEFT foot planted straight on ground, RIGHT knee bent with right foot lifted HIGH showing sole, blue whale tail sweeping to the RIGHT!",
        [ref0("dafeiyu")],
        ratio="1:1",
    )
    print("FINAL_5_STRIDE_FIXES_DONE", flush=True)
