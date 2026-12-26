use crate::{character::Character, settings::Settings, Result};
use windows::{
    core::{w, HSTRING},
    Win32::{
        Foundation::*,
        System::Registry::*,
        UI::{Shell::*, WindowsAndMessaging::*},
    },
};
pub const TRAY: u32 = WM_APP + 1;
pub struct Tray(HWND);
impl Tray {
    pub fn new(h: HWND) -> Self {
        Self(h)
    }
    pub fn refresh(&self, s: &Settings) -> Result<()> {
        unsafe {
            // Borrow the DPI-sized small icon from the host class.
            let icon = HICON(GetClassLongPtrW(self.0, GCLP_HICONSM) as _);
            let mut data = NOTIFYICONDATAW {
                cbSize: size_of::<NOTIFYICONDATAW>() as u32,
                hWnd: self.0,
                uID: 1,
                uFlags: NIF_ICON | NIF_TIP | NIF_MESSAGE,
                uCallbackMessage: TRAY,
                hIcon: icon,
                ..Default::default()
            };
            let tip = match (s.paused, s.language.as_str()) {
                (true, "zh-Hans") => "Doxie (已暂停)",
                (true, _) => "Doxie (Paused)",
                _ => "Doxie",
            };
            for (a, v) in data.szTip.iter_mut().zip(tip.encode_utf16()) {
                *a = v
            }
            let ok = Shell_NotifyIconW(NIM_MODIFY, &data).as_bool()
                || Shell_NotifyIconW(NIM_ADD, &data).as_bool();
            if !ok {
                return Err("tray unavailable".into());
            }
            Ok(())
        }
    }
}
impl Drop for Tray {
    fn drop(&mut self) {
        unsafe {
            let _ = Shell_NotifyIconW(
                NIM_DELETE,
                &NOTIFYICONDATAW {
                    cbSize: size_of::<NOTIFYICONDATAW>() as u32,
                    hWnd: self.0,
                    uID: 1,
                    ..Default::default()
                },
            );
        }
    }
}
const RUN: windows::core::PCWSTR = w!("Software\\Microsoft\\Windows\\CurrentVersion\\Run");
unsafe fn login() -> bool {
    RegGetValueW(
        HKEY_CURRENT_USER,
        RUN,
        w!("Doxie"),
        RRF_RT_REG_SZ,
        None,
        None,
        None,
    ) == ERROR_SUCCESS
}
unsafe fn toggle_login() -> Result<()> {
    if login() {
        RegDeleteKeyValueW(HKEY_CURRENT_USER, RUN, w!("Doxie")).ok()?
    } else {
        let path = std::env::current_exe()?;
        let value = HSTRING::from(format!("\"{}\"", path.display()));
        RegSetKeyValueW(
            HKEY_CURRENT_USER,
            RUN,
            w!("Doxie"),
            REG_SZ.0,
            Some(value.as_ptr().cast()),
            ((value.len() + 1) * 2) as u32,
        )
        .ok()?
    }
    Ok(())
}
struct Menu(HMENU, bool);
impl Drop for Menu {
    fn drop(&mut self) {
        unsafe {
            let _ = DestroyMenu(self.0);
        }
    }
}
impl Menu {
    fn new(zh: bool) -> Result<Self> {
        Ok(Self(unsafe { CreatePopupMenu()? }, zh))
    }
    fn add(&self, id: usize, en: &str, zh: &str, on: bool) -> Result<()> {
        unsafe {
            let name = if self.1 { zh } else { en };
            AppendMenuW(
                self.0,
                if id == 0 {
                    MF_SEPARATOR
                } else if on {
                    MF_CHECKED
                } else {
                    MF_STRING
                },
                id,
                &HSTRING::from(name.replace('&', "&&")),
            )?;
            Ok(())
        }
    }
    fn sub(&self, en: &str, zh: &str) -> Result<HMENU> {
        unsafe {
            let m = CreatePopupMenu()?;
            AppendMenuW(
                self.0,
                MF_POPUP,
                m.0 as usize,
                &HSTRING::from(if self.1 { zh } else { en }),
            )?;
            Ok(m)
        }
    }
    fn choices(
        &self,
        title: (&str, &str),
        base: usize,
        items: &[(&str, &str)],
        selected: usize,
    ) -> Result<()> {
        let sub = std::mem::ManuallyDrop::new(Self(self.sub(title.0, title.1)?, self.1));
        for (i, (en, zh)) in items.iter().enumerate() {
            sub.add(i + base, en, zh, i == selected)?
        }
        Ok(())
    }
}
pub fn menu(h: HWND, s: &mut Settings, list: &[Character], system_only: bool) -> Result<bool> {
    unsafe {
        let zh = s.language == "zh-Hans";
        let m = Menu::new(zh)?;
        if s.paused {
            m.add(1, "Enable Doxie", "启用 Doxie", false)?
        } else {
            m.add(1, "Pause Doxie", "暂停 Doxie", false)?
        }
        m.add(0, "", "", false)?;
        let chars = std::mem::ManuallyDrop::new(Menu(m.sub("Character", "角色")?, zh));
        let mut groups = std::collections::HashMap::new();
        for (i, c) in list.iter().enumerate() {
            let sub = match groups.get(&c.group) {
                Some(&v) => v,
                None => {
                    let v = chars.sub(&c.group_label.en, &c.group_label.zh)?;
                    groups.insert(&c.group, v);
                    v
                }
            };
            std::mem::ManuallyDrop::new(Menu(sub, zh)).add(
                100 + i,
                &c.name.en,
                &c.name.zh,
                c.id == s.character_id,
            )?
        }
        m.choices(
            ("Size", "尺寸"),
            10,
            &[
                ("Small", "小"),
                ("Standard", "标准"),
                ("Large", "大"),
                ("Extra Large", "特大"),
            ],
            s.size_index,
        )?;
        let props = std::mem::ManuallyDrop::new(Menu(m.sub("Cursor Target", "指针目标")?, zh));
        props.choices(
            ("Prop Size", "道具尺寸"),
            20,
            &[("10 pt", "10 pt"), ("13 pt", "13 pt"), ("17 pt", "17 pt")],
            s.ball_size_index,
        )?;
        let styles = ["auto", "tennis_ball", "badge", "onigiri", "star"];
        let idx = if system_only || s.cursor_mode == "system" {
            5
        } else {
            styles
                .iter()
                .position(|&v| v == s.prop_override)
                .unwrap_or(0)
        };
        let label = list
            .iter()
            .find(|c| c.id == s.character_id)
            .and_then(|c| c.cursor_prop.label.as_ref());
        let auto = label.map_or_else(
            || ("Character Default".to_owned(), "角色默认".to_owned()),
            |l| {
                (
                    format!("Character Default ({})", l.en),
                    format!("角色默认（{}）", l.zh),
                )
            },
        );
        props.choices(
            ("Prop Style", "道具样式"),
            30,
            &[
                (&auto.0, &auto.1),
                ("Tennis Ball", "网球"),
                ("Badge", "工牌"),
                ("Onigiri", "饭团"),
                ("Star", "星星"),
                ("Hide Prop", "隐藏道具"),
            ],
            idx,
        )?;
        m.choices(
            ("Follow Speed", "跟随速度"),
            40,
            &[("Relaxed", "悠闲"), ("Natural", "自然"), ("Quick", "敏捷")],
            s.speed_index,
        )?;
        m.add(0, "", "", false)?;
        m.add(2, "Paw Tap Sounds", "拍击音效", !s.mute_paw)?;
        m.add(3, "Sprint & Bark Sounds", "冲刺与叫声音效", !s.mute_bark)?;
        m.add(0, "", "", false)?;
        m.add(4, "Open Studio Inspector", "打开角色检查器", false)?;
        m.choices(
            ("Language", "语言"),
            50,
            &[("English", "English"), ("简体中文", "简体中文")],
            zh as usize,
        )?;
        m.add(5, "Launch at Login", "登录时启动", login())?;
        m.add(6, "Quit Doxie", "退出 Doxie", false)?;
        let mut p = POINT::default();
        // A keyboard invocation can arrive without an accessible pointer.
        let _ = GetCursorPos(&mut p);
        // Never promote the hidden owner over the editor or an IME window.
        let id = TrackPopupMenu(
            m.0,
            TPM_RETURNCMD | TPM_RIGHTBUTTON,
            p.x,
            p.y,
            None,
            h,
            None,
        )
        .0 as usize;
        let _ = PostMessageW(Some(h), WM_NULL, WPARAM(0), LPARAM(0));
        match id {
            0 => return Ok(false),
            1 => s.paused = !s.paused,
            2 => s.mute_paw = !s.mute_paw,
            3 => s.mute_bark = !s.mute_bark,
            4 => {
                std::process::Command::new(std::env::current_exe()?)
                    .args(["--studio", "--character", &s.character_id])
                    .spawn()?;
            }
            5 => toggle_login()?,
            6 => return Ok(true),
            10..=13 => s.size_index = id - 10,
            20..=22 => s.ball_size_index = id - 20,
            30..=34 if !system_only => {
                s.prop_override = styles[id - 30].into();
                s.cursor_mode = "prop".into()
            }
            35 => s.cursor_mode = "system".into(),
            40..=42 => s.speed_index = id - 40,
            50 | 51 => s.language = if id == 50 { "en" } else { "zh-Hans" }.into(),
            100.. => {
                if let Some(c) = list.get(id - 100) {
                    s.character_id = c.id.clone()
                }
            }
            _ => {}
        }
        s.save()?;
        Ok(false)
    }
}
