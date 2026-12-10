#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

BUILD=0
DEV=0
NO_BROWSER=0

for arg in "$@"; do
  case "$arg" in
    --build) BUILD=1 ;;
    --dev) DEV=1 ;;
    --no-browser) NO_BROWSER=1 ;;
    -h|--help)
      echo "Uso: ./start.sh [--build] [--dev] [--no-browser]"
      echo "  --build       Recompila frontend y target/localis.jar antes de arrancar"
      echo "  --dev         Arranca backend Java + Vite dev server con hot-reload"
      echo "  --no-browser  No abre el navegador automaticamente"
      exit 0
      ;;
    *)
      echo "Opcion desconocida: $arg" >&2
      exit 1
      ;;
  esac
done

PROPS="$ROOT/localis.properties"
if [ ! -f "$PROPS" ]; then
  cp "$ROOT/localis.properties.example" "$PROPS"
  echo "[LOCALIS] Creado localis.properties desde localis.properties.example"
fi

PORT="$(grep -E '^[[:space:]]*server\.port[[:space:]]*=' "$PROPS" | tail -n1 | sed -E 's/.*=[[:space:]]*([0-9]+).*/\1/' || true)"
PORT="${PORT:-8080}"
BACKEND_URL="http://127.0.0.1:${PORT}"

# 1. Despertar Ollama si no responde
if ! curl -fsS --max-time 2 "http://127.0.0.1:11434/api/tags" >/dev/null 2>&1; then
  if command -v ollama >/dev/null 2>&1; then
    echo "[LOCALIS] Iniciando 'ollama serve'..."
    ollama serve >/dev/null 2>&1 &
  else
    echo "[LOCALIS] Aviso: Ollama no esta en marcha o no esta en PATH." >&2
  fi
fi

# 2. Compilar si falta el JAR o si se paso --build
JAR="$ROOT/target/localis.jar"
WEB_DIR="$ROOT/src/main/resources/web"
if [ "$BUILD" -eq 1 ] || [ ! -f "$JAR" ] || { [ "$DEV" -eq 0 ] && [ ! -d "$WEB_DIR" ]; }; then
  if [ "$DEV" -eq 0 ]; then
    echo "[LOCALIS] Compilando frontend..."
    [ -d "$ROOT/frontend/node_modules" ] || npm --prefix frontend install
    npm --prefix frontend run build
  fi
  echo "[LOCALIS] Empaquetando backend (target/localis.jar)..."
  mvn -B -q package -DskipTests
fi

open_browser() {
  local url="$1"
  [ "$NO_BROWSER" -eq 1 ] && return 0
  if command -v open >/dev/null 2>&1; then
    open "$url" >/dev/null 2>&1 || true
  elif command -v xdg-open >/dev/null 2>&1; then
    xdg-open "$url" >/dev/null 2>&1 || true
  elif command -v cmd.exe >/dev/null 2>&1; then
    cmd.exe /c start "" "$url" >/dev/null 2>&1 || true
  fi
}

# 3. Arrancar backend
echo "[LOCALIS] Iniciando backend en $BACKEND_URL ..."
java --enable-native-access=ALL-UNNAMED -jar "$JAR" "$PROPS" &
BACKEND_PID=$!

cleanup() {
  if kill -0 "$BACKEND_PID" >/dev/null 2>&1; then
    echo ""
    echo "[LOCALIS] Deteniendo backend..."
    kill "$BACKEND_PID" >/dev/null 2>&1 || true
    wait "$BACKEND_PID" 2>/dev/null || true
  fi
}
trap cleanup EXIT INT TERM

for _ in $(seq 1 40); do
  if ! kill -0 "$BACKEND_PID" >/dev/null 2>&1; then
    echo "[LOCALIS] El backend se detuvo inesperadamente." >&2
    exit 1
  fi
  if curl -fsS --max-time 2 "$BACKEND_URL/api/health" >/dev/null 2>&1; then
    break
  fi
  sleep 0.5
done

if [ "$DEV" -eq 1 ]; then
  [ -d "$ROOT/frontend/node_modules" ] || npm --prefix frontend install
  echo "[LOCALIS] Iniciando frontend en modo desarrollo (http://localhost:5173)..."
  (sleep 2 && open_browser "http://localhost:5173") &
  npm --prefix frontend run dev
else
  echo "[LOCALIS] Listo en $BACKEND_URL (Ctrl+C para detener)"
  open_browser "$BACKEND_URL"
  wait "$BACKEND_PID"
fi
