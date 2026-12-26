import json
from roster import ROOT, IDS

NAMES = [
    ("Worker Cat (Anime)", "打工猫 · 极丧侠", "0.1% Battery Parkour", "0.1%电量跑酷社畜"),
    ("DeepSeek", "大肥鱼", "Hydro Genius", "鲸海惜力天才"),
    ("Doubao", "豆姐", "Crimson Scarf", "红巾热心侠女"),
    ("Claude", "菲博 · Claude", "Fable Blade", "菊刀青玉葫芦"),
    ("Qwen", "千问", "Iron Folding Fan", "执扇儒雅宗师"),
    ("GPT", "GPT · 白龙娘", "White Dragon Shield", "白龙翼六角护盾"),
    ("Gemini", "Gemini · 星猫娘", "Star-Cat Shuriken", "星猫四角星镖"),
    ("Grok", "Grok · 夜蝠", "Night-Bat Rapier", "夜蝠西洋细剑"),
    ("Kimi", "Kimi · 望月玉兔", "Endless Bamboo Scroll", "望月棱镜长卷"),
    ("GLM", "智谱 GLM · 阔耳狐", "Fennec Blade Hunter", "阔耳狐弯刀猎手"),
]

CURSORS = {
    "workercat": ("badge", "Blank ID Badge", "空白工牌"),
    "dafeiyu": ("onigiri", "Bamboo Rice Ball", "竹叶饭团"),
    "doubao": ("custom", "Steamed Baozi", "热白包子"),
    "claude": ("custom", "Jade Gourd", "青玉葫芦"),
    "qwen": ("custom", "Iron Folding Fan", "金边铁扇"),
    "gpt": ("custom", "Golden Hex Shield", "金色六角盾"),
    "gemini": ("star", "Carbon 4-Star Shuriken", "碳晶四角镖"),
    "grok": ("custom", "Crimson Rapier Hilt", "暗红细剑"),
    "kimi": ("custom", "Moon Prism Clasp", "望月棱镜扣"),
    "glm": ("custom", "Gold-Trimmed Saber", "黑金弯刀"),
}

# Per-character performance & visual accent profiles designed by Astra 6.3
PERFORMANCE = {
    "workercat": dict(
        response_scale=0.78, sprint_scale=1.24, bounce_amp=0.015, brake_tilt=0.18,
        run_lean=0.11, tap_squash=0.12, sit_delay=0.45,
        accent_color=[0.204, 0.286, 0.416], accent_style="rays",
    ),
    "dafeiyu": dict(
        response_scale=0.88, sprint_scale=1.02, bounce_amp=0.032, brake_tilt=0.15,
        run_lean=0.09, tap_squash=0.07, sit_delay=0.60,
        accent_color=[0.431, 0.875, 0.882], accent_style="ring",
    ),
    "doubao": dict(
        response_scale=1.12, sprint_scale=1.18, bounce_amp=0.048, brake_tilt=0.12,
        run_lean=0.09, tap_squash=0.10, sit_delay=0.85,
        accent_color=[0.678, 0.192, 0.196], accent_style="rays",
    ),
    "claude": dict(
        response_scale=1.02, sprint_scale=1.15, bounce_amp=0.012, brake_tilt=0.08,
        run_lean=0.10, tap_squash=0.06, sit_delay=1.15,
        accent_color=[0.898, 0.545, 0.220], accent_style="arc",
    ),
    "qwen": dict(
        response_scale=0.94, sprint_scale=1.06, bounce_amp=0.020, brake_tilt=0.14,
        run_lean=0.07, tap_squash=0.07, sit_delay=1.35,
        accent_color=[0.843, 0.678, 0.341], accent_style="fan",
    ),
    "gpt": dict(
        response_scale=0.86, sprint_scale=0.98, bounce_amp=0.042, brake_tilt=0.16,
        run_lean=0.06, tap_squash=0.06, sit_delay=1.10,
        accent_color=[0.906, 0.722, 0.306], accent_style="hex",
    ),
    "gemini": dict(
        response_scale=1.23, sprint_scale=1.32, bounce_amp=0.055, brake_tilt=0.11,
        run_lean=0.11, tap_squash=0.09, sit_delay=0.55,
        accent_color=[0.592, 0.455, 0.961], accent_style="star4",
    ),
    "grok": dict(
        response_scale=1.28, sprint_scale=1.38, bounce_amp=0.028, brake_tilt=0.09,
        run_lean=0.12, tap_squash=0.08, sit_delay=0.75,
        accent_color=[0.706, 0.129, 0.263], accent_style="slash",
    ),
    "kimi": dict(
        response_scale=0.81, sprint_scale=0.96, bounce_amp=0.024, brake_tilt=0.15,
        run_lean=0.06, tap_squash=0.06, sit_delay=1.50,
        accent_color=[0.192, 0.180, 0.506], accent_style="moon",
    ),
    "glm": dict(
        response_scale=1.16, sprint_scale=1.30, bounce_amp=0.008, brake_tilt=0.07,
        run_lean=0.12, tap_squash=0.05, sit_delay=0.65,
        accent_color=[0.737, 0.569, 0.290], accent_style="arc",
    ),
}

WALK_RUN_FPS = {
    "workercat": (5, 9, 14),
    "dafeiyu": (5, 7, 9),
    "doubao": (8, 10, 13),
    "claude": (6, 9, 12),
    "qwen": (6, 8, 10),
    "gpt": (5, 7, 8),
    "gemini": (9, 12, 15),
    "grok": (8, 12, 16),
    "kimi": (4, 6, 8),
    "glm": (7, 10, 14),
}


def pair(en, zh):
    return dict(en=en, zh=zh)


def manifest(j, frame_meta=None):
    i = IDS[j]
    en, zh, sub_en, sub_zh = NAMES[j]
    ckind, c_en, c_zh = CURSORS[i]
    w_fps, t_fps, r_fps = WALK_RUN_FPS[i]
    states = {
        "idle": dict(frames=[0], fps=4, loop=True),
        "walk": dict(frames=[1, 2], fps=w_fps, loop=True),
        # Trot uses walk pair at higher cadence (no jarring 1/2/3 view jump!)
        "trot": dict(frames=[1, 2], fps=t_fps, loop=True),
        "run": dict(frames=[3, 4], fps=r_fps, loop=True),
        "back_walk": dict(frames=[5, 6], fps=max(6, t_fps), loop=True),
        "brake": dict(frames=[7], fps=6, loop=False),
        "sit": dict(frames=[8], fps=4, loop=True),
        "tap_l": dict(frames=[9], fps=12, loop=False),
        "tap_r": dict(frames=[10], fps=12, loop=False),
        "crash": dict(frames=[11], fps=6, loop=True),
    }
    anime = dict(
        atlas="atlas.png",
        tile_width=512,
        tile_height=512,
        cols=4,
        rows=3,
        facing_default="right",
        outline_width_scale=1.0,
        states=states,
    )
    if frame_meta is None:
        meta_file = ROOT / i / "frame_meta.json"
        if meta_file.exists():
            frame_meta = json.loads(meta_file.read_text(encoding="utf8"))
    if frame_meta:
        anime["frame_meta"] = frame_meta
    return dict(
        schema_version=1,
        id=i,
        group="llm" if j else i,
        group_label=pair("AI Models", "大模型系列") if j else pair("Worker Cat", "打工猫"),
        group_order=20 if j else 10,
        order=j or 1,
        name=pair(en, zh),
        subtitle=pair(sub_en, sub_zh),
        kind="anime2d",
        scale=1.0,
        ground_anchor_y=0.9,
        cursor_prop=dict(kind=ckind, icon="cursor_prop.png", label=pair(c_en, c_zh)),
        sounds={k: f"sounds/{k}.wav" for k in "tap_left tap_right sprint sprint_alt crash".split()},
        performance=PERFORMANCE[i],
        anime2d=anime,
    )


if __name__ == "__main__":
    for j, i in enumerate(IDS):
        (ROOT / i / "character.json").write_text(
            json.dumps(manifest(j), ensure_ascii=False, indent=2) + "\n", encoding="utf8"
        )
    print("Wrote 10 upgraded v2 character manifests.")
