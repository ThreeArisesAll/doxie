use crate::{character::appdir, Result};
use serde::{Deserialize, Serialize};
use std::fs;
#[derive(Serialize, Deserialize)]
#[serde(default)]
pub struct Settings {
    pub language: String,
    pub paused: bool,
    pub character_id: String,
    pub size_index: usize,
    pub ball_size_index: usize,
    pub speed_index: usize,
    pub cursor_mode: String,
    pub prop_override: String,
    pub mute_paw: bool,
    pub mute_bark: bool,
}
impl Default for Settings {
    fn default() -> Self {
        Self {
            language: "en".into(),
            paused: false,
            character_id: "biscuit".into(),
            size_index: 1,
            ball_size_index: 1,
            speed_index: 1,
            cursor_mode: "prop".into(),
            prop_override: "auto".into(),
            mute_paw: false,
            mute_bark: false,
        }
    }
}
impl Settings {
    pub fn load() -> Self {
        let mut s: Self = fs::read(appdir().join("settings.json"))
            .ok()
            .and_then(|d| serde_json::from_slice(&d).ok())
            .unwrap_or_default();
        s.size_index = s.size_index.min(3);
        s.speed_index = s.speed_index.min(2);
        s.ball_size_index = s.ball_size_index.min(2);
        s
    }
    pub fn save(&self) -> Result<()> {
        let d = appdir();
        fs::create_dir_all(&d)?;
        let tmp = d.join("settings.tmp");
        fs::write(&tmp, serde_json::to_vec_pretty(self)?)?;
        fs::rename(tmp, d.join("settings.json"))?;
        Ok(())
    }
}
