fn main() {
    println!("cargo:rerun-if-changed=doxie.manifest");
    println!("cargo:rustc-link-arg-bin=doxie=/MANIFEST:EMBED");
    println!(
        "cargo:rustc-link-arg-bin=doxie=/MANIFESTINPUT:{}\\doxie.manifest",
        std::env::var("CARGO_MANIFEST_DIR").unwrap()
    );
}
