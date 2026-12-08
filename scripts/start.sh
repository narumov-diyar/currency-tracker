#!/usr/bin/env bash
# Разворачивает систему одной командой на машине, где есть только Docker,
# Docker Compose и bash: база, миграции, сервер, сборщик, веб-клиент,
# затем изолированные модульные и интеграционные тесты с отчётом.
#
#   bash scripts/start.sh             всё, включая тесты
#   bash scripts/start.sh --no-tests  только запуск системы
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
export MSYS_NO_PATHCONV=1

run_tests=1
case "${1:-}" in
    '') ;;
    --no-tests) run_tests=0 ;;
    *) echo 'Использование: bash scripts/start.sh [--no-tests]' >&2; exit 2 ;;
esac

step() { printf '\n=== %s ===\n' "$1"; }

if ! command -v docker >/dev/null 2>&1; then
    echo 'Не найден Docker. Установите Docker Engine или Docker Desktop.' >&2
    exit 1
fi
if docker compose version >/dev/null 2>&1; then
    compose=(docker compose)
elif command -v docker-compose >/dev/null 2>&1; then
    compose=(docker-compose)
else
    echo 'Нужен Docker Compose v2 или новее.' >&2
    exit 1
fi
if ! docker info >/dev/null 2>&1; then
    echo 'Docker не отвечает: запустите службу Docker и повторите.' >&2
    exit 1
fi
compose+=(-f compose.yaml)

step 'Настройки'
if [ -f .env ]; then
    echo 'Используется существующий .env.'
else
    # Секреты генерируются на месте: в репозитории их нет, а пароль базы
    # фиксируется в её томе при первом запуске.
    secret() { LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom 2>/dev/null | head -c "$1" || true; }
    sed -e "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=$(secret 32)|" \
        -e "s|^AUTH_SECRET=.*|AUTH_SECRET=$(secret 48)|" .env.example > .env
    echo 'Создан .env из .env.example со случайными POSTGRES_PASSWORD и AUTH_SECRET.'
fi
setting() { sed -n "s/^$1=//p" .env | tail -n 1 | tr -d '\r'; }

step 'Сборка образов сервера, сборщика и веб-клиента'
"${compose[@]}" build

step 'База данных PostgreSQL'
"${compose[@]}" up --detach --wait --wait-timeout 120 db

step 'Сервер и миграции'
# Сервер накатывает миграции при старте и отвечает на /health только после них.
"${compose[@]}" up --detach --wait --wait-timeout 120 api
"${compose[@]}" exec -T db psql -U tracker -d tracker -Atc \
    "SELECT 'Применено миграций: ' || count(*) || ' (' || string_agg(version, ', ' ORDER BY version) || ')' FROM schema_migrations"

step 'Сборщик котировок и веб-клиент'
"${compose[@]}" up --detach --wait --wait-timeout 120 collector web
"${compose[@]}" ps --format 'table {{.Service}}\t{{.Status}}'

web_port=$(setting WEB_PORT)
api_port=$(setting API_PORT)
web="http://localhost:${web_port:-3000}"
api="http://localhost:${api_port:-8080}"
result=0
if [ "$run_tests" -eq 1 ]; then
    step 'Модульные и интеграционные тесты в изолированном окружении'
    bash scripts/test.sh || result=$?
fi

cat <<EOF

=== Система запущена ===

  Веб-клиент   $web
  API          $api/health

  Журналы      bash scripts/dev.sh logs
  Демо-история bash scripts/dev.sh seed
  Остановка    bash scripts/dev.sh down
EOF
exit "$result"
