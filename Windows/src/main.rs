#![windows_subsystem = "windows"]
type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;
mod application;
mod audio;
mod character;
mod chase;
mod controls;
mod cursor;
mod math;
mod overlay;
mod renderer;
mod settings;
mod skeleton;
mod studio;
#[cfg(test)]
mod tests;
fn main() -> Result<()> {
    let args: Vec<_> = std::env::args().skip(1).collect();
    if let Some(i) = args.iter().position(|a| a == "--cursor-guard") {
        return cursor::guard(
            args.get(i + 1).ok_or("missing pid")?.parse()?,
            args.get(i + 2).map(String::as_str),
        );
    }
    if args.iter().any(|a| a == "--restore-cursors") {
        return cursor::reset();
    }
    let flag = |key: &str| args.iter().any(|v| v == key);
    let value = |key: &str| {
        args.iter()
            .position(|a| a == key)
            .and_then(|i| args.get(i + 1))
            .map(String::as_str)
    };
    let id = value("--character");
    if flag("--render-proof") || flag("--studio") {
        let list = character::discover();
        let name = id.unwrap_or("biscuit");
        if let Some(path) = value("--render-proof") {
            let selected = if name == "all" {
                &list[..]
            } else {
                std::slice::from_ref(
                    list.iter()
                        .find(|c| c.id == name)
                        .ok_or("unknown character")?,
                )
            };
            return studio::proof(path.as_ref(), selected);
        }
        if !flag("--studio") {
            return Err("missing proof directory".into());
        }
        let i = list
            .iter()
            .position(|c| c.id == name)
            .ok_or("unknown character")?;
        return studio::run(&list, i);
    }
    application::run(flag("--public-system-only"), id)
}
