# No SendInput or desktop switching. Pass a trusted release executable.
param([string]$ExePath = "$PSScriptRoot/build/windows/Doxie/doxie.exe")
$ErrorActionPreference = "Stop"
$exe = (Resolve-Path -LiteralPath $ExePath).Path
if (Get-Process -Name doxie -ErrorAction SilentlyContinue) { throw "Close Doxie before verification" }
cargo test --locked --manifest-path "$PSScriptRoot/Cargo.toml"
if ($LASTEXITCODE) { throw "Rust regression failed" }
python -X utf8 "$PSScriptRoot/verify_core.py" $exe
if ($LASTEXITCODE) { throw "Desktop regression failed" }
if (Get-Process -Name doxie -ErrorAction SilentlyContinue) { throw "Doxie still running" }
"PASS no remaining Doxie process"
