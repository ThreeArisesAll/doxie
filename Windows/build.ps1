$ErrorActionPreference = 'Stop'
$oldTarget = $env:CARGO_TARGET_DIR
Push-Location $PSScriptRoot
try {
    $env:CARGO_TARGET_DIR = Join-Path $PSScriptRoot 'target'
    cargo build --release --locked --target x86_64-pc-windows-msvc
    if ($LASTEXITCODE) { throw 'MSVC build failed' }
    $out = Join-Path $PSScriptRoot 'build\windows'
    $package = Join-Path $out 'Doxie'
    $stage = Join-Path $out ('stage-' + [guid]::NewGuid().ToString('N'))
    $bundle = Join-Path $stage 'Doxie'
    $resources = Join-Path $bundle 'Resources'
    New-Item -ItemType Directory -Path (Join-Path $resources Sounds) -Force | Out-Null
    Copy-Item -LiteralPath 'target\x86_64-pc-windows-msvc\release\doxie.exe' -Destination $bundle
    Copy-Item -LiteralPath '..\Resources\Doxie.mesh','..\Resources\Doxie.json' -Destination $resources
    Copy-Item -Path '..\Resources\Sounds\*.wav' -Destination (Join-Path $resources Sounds)
    if (Test-Path -LiteralPath '..\Characters') {
        foreach ($pack in Get-ChildItem -LiteralPath '..\Characters' -Directory) {
            $json = Join-Path $pack.FullName 'character.json'
            if (!(Test-Path -LiteralPath $json)) { continue }
            try { $c = Get-Content -LiteralPath $json -Raw -Encoding UTF8 | ConvertFrom-Json }
            catch { Write-Warning "Bad manifest $json"; continue }
            $required = if ($c.kind -eq 'mesh3d') { @($c.mesh3d.mesh, $c.mesh3d.meta) } else { @($c.anime2d.atlas) }
            if (!$required -or @($required | Where-Object { !$_ -or $_ -match '(^[\\/]|:|\.\.)' -or !(Test-Path -LiteralPath (Join-Path $pack.FullName $_) -PathType Leaf) }).Count) {
                Write-Warning "Skipping incomplete pack $($pack.Name)"
                continue
            }
            $files = @('character.json') + @($required) + @($c.cursor_prop.icon) + @($c.sounds.psobject.Properties.Value)
            $dest = Join-Path $bundle ('Characters\' + $pack.Name)
            foreach ($file in $files) {
                if (!$file -or $file -match '(^[\\/]|:|\.\.)' -or $file -notmatch '\.(json|mesh|png|wav)$') { continue }
                $source = Join-Path $pack.FullName $file
                if (!(Test-Path -LiteralPath $source -PathType Leaf)) { Write-Warning "Missing $source"; continue }
                $target = Join-Path $dest $file
                New-Item -ItemType Directory -Path (Split-Path $target) -Force | Out-Null
                Copy-Item -LiteralPath $source -Destination $target
            }
        }
    }
    $zip = Join-Path $out 'Doxie-windows-x64.zip'
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::CreateFromDirectory($bundle, "$stage.zip", [IO.Compression.CompressionLevel]::Optimal, $true)
    if (Test-Path -LiteralPath $package) {
        if ((Resolve-Path -LiteralPath $package).Path -ne "$PSScriptRoot\build\windows\Doxie" -or (Get-Item -LiteralPath $package).LinkType) { throw 'Unexpected output path' }
        Move-Item -LiteralPath $package -Destination (Join-Path $stage 'previous')
    }
    Move-Item -LiteralPath $bundle -Destination $package
    Move-Item -LiteralPath "$stage.zip" -Destination $zip -Force
    $hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
    "$hash  Doxie-windows-x64.zip" | Set-Content -LiteralPath "$zip.sha256" -Encoding ascii
    if ((Resolve-Path -LiteralPath $stage).Path -like "$PSScriptRoot\build\windows\stage-*" -and !(Get-Item -LiteralPath $stage).LinkType) {
        Remove-Item -LiteralPath $stage -Recurse -Force
    }
    Get-Item -LiteralPath "$package\doxie.exe",$zip,"$zip.sha256" | Select-Object FullName,Length
} finally { $env:CARGO_TARGET_DIR = $oldTarget; Pop-Location }