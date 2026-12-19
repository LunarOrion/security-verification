$ErrorActionPreference = "Continue"
$Base = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $Base

$Rev = "79a45b35139313591bdf70ca36b6111057e5e653"
$Repo = Join-Path $Base "repo"
$Logs = Join-Path $Base "logs"
New-Item -ItemType Directory -Force -Path $Logs | Out-Null

Write-Host "=== toolchain ==="
rustc --version
cargo --version
git --version
javac -version
if (-not $env:JAVA_HOME) {
    throw "JAVA_HOME is not set. Set it to the JDK root directory, then rerun."
}
Write-Host "JAVA_HOME=$env:JAVA_HOME"

Write-Host ""
Write-Host "=== clone/checkout repo at $Rev ==="
if (-not (Test-Path (Join-Path $Repo "Cargo.toml"))) {
    git clone https://github.com/TaimWay/java-manager.git $Repo
    if ($LASTEXITCODE -ne 0) { throw "git clone failed" }
}
git -C $Repo fetch --all --tags
git -C $Repo checkout --force $Rev
if ($LASTEXITCODE -ne 0) { throw "git checkout $Rev failed" }
Write-Host "repo HEAD=$(git -C $Repo rev-parse HEAD)"

Write-Host ""
Write-Host "=== compile Java fixtures ==="
javac -d $Base (Join-Path $Base "java\FloodStdout.java") (Join-Path $Base "java\RawBytes.java")
if ($LASTEXITCODE -ne 0) { throw "javac failed" }

Write-Host ""
Write-Host "=== sanity: execute java -version ==="
cargo run --quiet -- sanity "-version" 2>&1 | Tee-Object -FilePath (Join-Path $Logs "sanity.log")
Write-Host "exit=$LASTEXITCODE"

Write-Host ""
Write-Host "=== candidate 1: execute_with_error, 200k lines to stdout (expect watchdog exit 124) ==="
cargo run --quiet -- deadlock "-cp . FloodStdout" 2>&1 | Tee-Object -FilePath (Join-Path $Logs "deadlock.log")
Write-Host "exit=$LASTEXITCODE"

Write-Host ""
Write-Host "=== candidate 3: execute_with_output, invalid UTF-8 then final line ==="
cargo run --quiet -- nonutf8 "-cp . RawBytes" 2>&1 | Tee-Object -FilePath (Join-Path $Logs "nonutf8.log")
Write-Host "exit=$LASTEXITCODE"

Write-Host ""
Write-Host "=== candidate 5 (debug): max_memory(usize::MAX) ==="
cargo run --quiet -- overflow "-cp . RawBytes" 2>&1 | Tee-Object -FilePath (Join-Path $Logs "overflow-debug.log")
Write-Host "exit=$LASTEXITCODE"

Write-Host ""
Write-Host "=== candidate 5 (release): max_memory(usize::MAX) ==="
cargo run --quiet --release -- overflow "-cp . RawBytes" 2>&1 | Tee-Object -FilePath (Join-Path $Logs "overflow-release.log")
Write-Host "exit=$LASTEXITCODE"

Write-Host ""
Write-Host "=== done. Logs are in $Logs ==="
