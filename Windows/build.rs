use std::{env, fs, path::PathBuf, process::Command};

// A normal Cargo shell need not have the Windows SDK tools on PATH.
fn resource_compiler() -> PathBuf {
    if let Some(rc) = env::var_os("RC") {
        return rc.into();
    }
    let bin = PathBuf::from(env::var_os("ProgramFiles(x86)").unwrap_or_default())
        .join("Windows Kits/10/bin");
    fs::read_dir(bin)
        .into_iter()
        .flatten()
        .flatten()
        .map(|entry| entry.path().join("x64/rc.exe"))
        .filter(|p| p.is_file())
        .max()
        .unwrap_or_else(|| "rc.exe".into())
}

fn main() {
    println!("cargo:rerun-if-env-changed=RC");
    println!("cargo:rerun-if-changed=doxie.rc");
    println!("cargo:rerun-if-changed=icon_13/icon_13.ico");
    let res = PathBuf::from(env::var_os("OUT_DIR").unwrap()).join("doxie.res");
    let status = Command::new(resource_compiler())
        .args(["/nologo", "/fo"])
        .arg(&res)
        .arg("doxie.rc")
        .status()
        .expect("Windows SDK resource compiler required (set RC to rc.exe)");
    assert!(status.success(), "failed to compile doxie.rc");
    println!("cargo:rustc-link-arg-bin=doxie={}", res.display());

    println!("cargo:rerun-if-changed=doxie.manifest");
    println!("cargo:rustc-link-arg-bin=doxie=/MANIFEST:EMBED");
    println!(
        "cargo:rustc-link-arg-bin=doxie=/MANIFESTINPUT:{}\\doxie.manifest",
        std::env::var("CARGO_MANIFEST_DIR").unwrap()
    );
}
