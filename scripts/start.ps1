param(
    [switch]$Build,
    [switch]$Dev,
    [switch]$NoBrowser
)

$ErrorActionPreference = "Stop"
$Root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
Set-Location $Root

$PropsFile = Join-Path $Root "localis.properties"
$ExampleProps = Join-Path $Root "localis.properties.example"
if (-not (Test-Path $PropsFile)) {
    Copy-Item $ExampleProps $PropsFile
    Write-Host "[LOCALIS] Creado localis.properties desde localis.properties.example"
}

# Leer puerto desde localis.properties (por defecto 8080)
$Port = 8080
Get-Content $PropsFile | ForEach-Object {
    if ($_ -match '^\s*server\.port\s*=\s*(\d+)') { $Port = [int]$Matches[1] }
}
$BackendUrl = "http://127.0.0.1:$Port"

# 1. Comprobar / despertar Ollama
function Test-HttpReady([string]$Url) {
    try {
        $null = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 2
        return $true
    } catch {
        return $false
    }
}

if (-not (Test-HttpReady "http://127.0.0.1:11434/api/tags")) {
    $OllamaExe = Join-Path $env:LOCALAPPDATA "Programs\Ollama\ollama.exe"
    if (Test-Path $OllamaExe) {
        Write-Host "[LOCALIS] Iniciando servidor Ollama (ollama.exe serve)..."
        Start-Process $OllamaExe -ArgumentList "serve" -WindowStyle Hidden
    } elseif (Get-Command ollama -ErrorAction SilentlyContinue) {
        Write-Host "[LOCALIS] Iniciando 'ollama serve'..."
        Start-Process ollama -ArgumentList "serve" -WindowStyle Hidden
    } else {
        Write-Warning "[LOCALIS] No se encontro Ollama en marcha. Inicielo manualmente si aun no esta corriendo."
    }
    for ($i = 0; $i -lt 20; $i++) {
        if (Test-HttpReady "http://127.0.0.1:11434/api/tags") { break }
        Start-Sleep -Milliseconds 500
    }
}

# 2. Compilar si falta el JAR o si se pidio -Build
$JarPath = Join-Path $Root "target\localis.jar"
$WebDir = Join-Path $Root "src\main\resources\web"

if ($Build -or -not (Test-Path $JarPath) -or (-not $Dev -and -not (Test-Path $WebDir))) {
    if (-not $Dev) {
        Write-Host "[LOCALIS] Compilando frontend..."
        if (-not (Test-Path (Join-Path $Root "frontend\node_modules"))) {
            npm --prefix frontend install
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
        npm --prefix frontend run build
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
    Write-Host "[LOCALIS] Empaquetando backend (target/localis.jar)..."
    mvn -B -q package -DskipTests
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

# 3. Arrancar backend (y frontend Vite en modo -Dev)
Write-Host "[LOCALIS] Iniciando backend en $BackendUrl ..."
$JavaArgs = @("--enable-native-access=ALL-UNNAMED", "-jar", $JarPath, $PropsFile)
$BackendProc = Start-Process java -ArgumentList $JavaArgs -NoNewWindow -PassThru

try {
    # Esperar a que el backend responda
    $Ready = $false
    for ($i = 0; $i -lt 40; $i++) {
        if ($BackendProc.HasExited) {
            throw "El backend se detuvo inesperadamente (codigo $($BackendProc.ExitCode))."
        }
        if (Test-HttpReady "$BackendUrl/api/health") {
            $Ready = $true
            break
        }
        Start-Sleep -Milliseconds 500
    }
    if (-not $Ready) {
        Write-Warning "[LOCALIS] El backend tarda en responder en $BackendUrl/api/health"
    }

    if ($Dev) {
        if (-not (Test-Path (Join-Path $Root "frontend\node_modules"))) {
            npm --prefix frontend install
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
        $DevUrl = "http://localhost:5173"
        Write-Host "[LOCALIS] Iniciando frontend en modo desarrollo ($DevUrl)..."
        if (-not $NoBrowser) {
            Start-Job -ScriptBlock { Start-Sleep -Seconds 2; Start-Process $using:DevUrl } | Out-Null
        }
        npm --prefix frontend run dev
    } else {
        Write-Host "[LOCALIS] Listo en $BackendUrl (Ctrl+C para detener)"
        if (-not $NoBrowser) {
            Start-Process $BackendUrl
        }
        Wait-Process -Id $BackendProc.Id
    }
} finally {
    if ($BackendProc -and -not $BackendProc.HasExited) {
        Write-Host "`n[LOCALIS] Deteniendo backend..."
        Stop-Process -Id $BackendProc.Id -Force -ErrorAction SilentlyContinue
    }
}
