from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1] / "Characters"
RAW = HERE / "raw"
RAW_V2 = HERE / "raw_v2"
RAW_V2.mkdir(exist_ok=True, parents=True)

WORKS = Path(r"C:\code\42-dongman-design\works")
CAT = WORKS / "series/ip-打工崩溃猫/05-角色"
大会 = WORKS / "series/07-天下第一模型大会/05-角色"
EP71 = WORKS / "2026-Q4/71-豆包大肥鱼巧克力棒整蛊与ClaudeGPT分食/05-角色"
EP69 = WORKS / "2026-Q4/69-豆姐大肥鱼搞笑游戏坑队友/05-角色"
V6 = 大会 / "v6_unified_roster"

IDS = "workercat dafeiyu doubao claude qwen gpt gemini grok kimi glm".split()


def refs(i: str):
    """Canonical front-clean references per 42-dongman-design SSOT."""
    table = {
        "workercat": [
            CAT / "refs/workercat_v2_front_clean.png",
            CAT / "actions/S1_03_action_vault_desk.png",
            CAT / "actions/S1_04_action_matrix_dodge.png",
            CAT / "actions/S1_05_action_desk_slam.png",
        ],
        "dafeiyu": [EP71 / "dafeiyu_front_clean.jpg", V6 / "2d_crash/dafeiyu_v6_2d_crash.png"],
        "doubao": [EP71 / "doubao_front_clean.jpg", 大会 / "doubao_persona_B_clean.jpg"],
        "claude": [EP71 / "claude_front_clean.jpg"],
        "qwen": [EP69 / "qwen_front_clean.png"],
        "gpt": [EP71 / "gpt_front_clean.jpg"],
        "gemini": [WORKS / "series/07-天下第一模型大会/ep12/05-角色/gemini_front_clean.png"],
        "grok": [大会 / "grok_sheet_v1.png"],
        "kimi": [V6 / "2d_normal/kimi_v6_2d_normal.png", V6 / "2d_crash/kimi_v6_2d_crash.png"],
        "glm": [大会 / "glm_sheet_v1.png"],
    }
    return table[i]
