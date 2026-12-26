use crate::{character::*, chase::ChaseCue};
use std::{
    mem::size_of,
    path::Path,
    sync::mpsc::{self, SyncSender},
    time::Duration,
};
use windows::Win32::Media::Audio::*;
pub fn wav(path: &Path) -> Option<Vec<f32>> {
    let bytes = std::fs::read(path).ok()?;
    if bytes.get(..4)? != b"RIFF" || bytes.get(8..12)? != b"WAVE" {
        return None;
    }
    let mut p = 12;
    let mut ok = false;
    while p + 8 <= bytes.len() {
        let tag = &bytes[p..p + 4];
        let len = u32::from_le_bytes(bytes[p + 4..p + 8].try_into().ok()?) as usize;
        p += 8;
        let data = bytes.get(p..p + len)?;
        if tag == b"fmt " {
            ok = data.get(..8)? == [1, 0, 1, 0, 128, 187, 0, 0] && data.get(14..16)? == [16, 0]
        }
        if tag == b"data" && ok && len > 0 && len % 2 == 0 {
            return Some(
                data.chunks_exact(2)
                    .map(|x| i16::from_le_bytes([x[0], x[1]]) as f32 / 32768.)
                    .collect(),
            );
        }
        p += len + (len & 1)
    }
    None
}
pub struct Audio(SyncSender<Option<ChaseCue>>);
impl Audio {
    pub fn new(ch: Character) -> Self {
        let (tx, rx) = mpsc::sync_channel(32);
        std::thread::spawn(move || unsafe {
            let root = resources().join("Sounds");
            let is_biscuit = ch.id == "biscuit";
            let clips = [
                ("tap_left", "PawLeft"),
                ("tap_right", "PawRight"),
                ("sprint", "Woof"),
                ("sprint_alt", "WoofLight"),
                ("crash", "WoofLight"),
            ]
            .map(|(k, name)| {
                ch.sounds
                    .get(k)
                    .and_then(|p| wav(&ch.root.join(p)))
                    .or_else(|| {
                        if is_biscuit {
                            wav(&root.join(format!("{name}.wav")))
                        } else {
                            None
                        }
                    })
                    .unwrap_or_default()
            });
            let fmt = WAVEFORMATEX {
                wFormatTag: 1,
                nChannels: 1,
                nSamplesPerSec: 48000,
                nAvgBytesPerSec: 96000,
                nBlockAlign: 2,
                wBitsPerSample: 16,
                cbSize: 0,
            };
            let mut h = HWAVEOUT::default();
            if waveOutOpen(
                Some(&mut h),
                u32::MAX,
                &fmt,
                None,
                None,
                MIDI_WAVE_OPEN_TYPE(0),
            ) != 0
            {
                return;
            }
            let len = size_of::<WAVEHDR>() as u32;
            let mut data = Box::new([[0i16; 384]; 3]);
            let mut headers = Box::new([WAVEHDR::default(); 3]);
            let mut busy = [false; 3];
            let mut voices: Vec<(usize, usize)> = vec![];
            let mut alt = false;
            loop {
                let msg = if voices.is_empty() {
                    match rx.recv() {
                        Ok(v) => Some(v),
                        Err(_) => break,
                    }
                } else {
                    match rx.recv_timeout(Duration::from_millis(2)) {
                        Ok(v) => Some(v),
                        Err(mpsc::RecvTimeoutError::Timeout) => None,
                        _ => break,
                    }
                };
                match msg {
                    Some(None) => {
                        voices.clear();
                        waveOutReset(h);
                    }
                    Some(Some(c)) => {
                        let i = match c {
                            ChaseCue::Tap(l) => (!l) as usize,
                            ChaseCue::Bark => {
                                alt = !alt;
                                if alt {
                                    2
                                } else {
                                    3
                                }
                            }
                            ChaseCue::Crash => 4,
                        };
                        voices.push((i, 0))
                    }
                    None => {}
                }
                for i in 0..3 {
                    let hdr = std::ptr::addr_of_mut!(headers[i]);
                    if busy[i] {
                        if waveOutUnprepareHeader(h, hdr, len) != 0 {
                            continue;
                        }
                        busy[i] = false
                    }
                    if voices.is_empty() {
                        break;
                    }
                    for out in &mut data[i] {
                        let mut sum = 0.;
                        for (k, p) in &mut voices {
                            sum += clips[*k].get(*p).copied().unwrap_or(0.)
                                * if *k < 2 { 0.56 } else { 0.26 };
                            *p += 1
                        }
                        *out = (32767. * sum / (1. + sum.abs().powi(4)).sqrt().sqrt()) as i16
                    }
                    voices.retain(|&(k, p)| p < clips[k].len());
                    *hdr = WAVEHDR {
                        lpData: windows::core::PSTR(data[i].as_mut_ptr().cast()),
                        dwBufferLength: 768,
                        ..Default::default()
                    };
                    if waveOutPrepareHeader(h, hdr, len) == 0 {
                        busy[i] = true;
                        waveOutWrite(h, hdr, len);
                    }
                }
            }
            waveOutReset(h);
            for (i, b) in busy.iter().enumerate() {
                if *b {
                    waveOutUnprepareHeader(h, &mut headers[i], len);
                }
            }
            waveOutClose(h);
        });
        Self(tx)
    }
    pub fn send(&self, c: Option<ChaseCue>) {
        let _ = self.0.try_send(c);
    }
}
