#!/usr/bin/env bash
# Модульные и интеграционные тесты всех трёх частей в изолированном окружении:
# отдельный проект Compose, временная PostgreSQL в памяти, контейнеры и образы
# проекта удаляются после прогона. Отчёты сохраняются в reports/, итог выводится таблицей.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
# Git Bash на Windows иначе переписывает пути вида /reports в аргументах docker.
export MSYS_NO_PATHCONV=1

if docker compose version >/dev/null 2>&1; then
    compose=(docker compose)
elif command -v docker-compose >/dev/null 2>&1; then
    compose=(docker-compose)
else
    echo 'Нужен Docker Compose v2 или новее.' >&2
    exit 1
fi

# Уникальный проект отделяет прогон от разработки и от параллельных прогонов.
project="currency-tracker-test-$(date +%s)-$$"
compose+=(--project-name "$project" -f compose.test.yaml --profile test)
log=$(mktemp)
cleanup() {
    local status=$?
    trap - EXIT
    for service in server-tests collector-tests web-tests; do
        docker rm -f "$project-$service" >/dev/null 2>&1 || true
    done
    if ! "${compose[@]}" down --volumes --rmi local >/dev/null 2>&1; then
        echo "Не удалось удалить тестовые контейнеры и образы проекта $project." >&2
        if [ "$status" -eq 0 ]; then status=1; fi
    fi
    rm -f "$log"
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

title() {
    case $1 in
        server) echo 'Сервер (Go)' ;;
        collector) echo 'Сборщик (Python)' ;;
        web) echo 'Клиент (JavaScript)' ;;
    esac
}
rm -rf reports/server reports/collector reports/web reports/summary.md
mkdir -p reports

echo '=== Сборка тестовых образов ==='
"${compose[@]}" build server-tests collector-tests web-tests
echo '=== Временная PostgreSQL ==='
"${compose[@]}" up --detach --wait --wait-timeout 120 test-db

result=0
for service in server-tests collector-tests web-tests; do
    name=${service%-tests}
    printf '\n=== %s ===\n' "$(title "$name")"
    if "${compose[@]}" run --name "$project-$service" --no-deps "$service" | tee -a "$log"; then
        printf 'Результат %s: успешно\n' "$service"
    else
        printf 'Результат %s: ошибка\n' "$service" >&2
        result=1
    fi
    docker cp "$project-$service:/reports/." "reports/$name" >/dev/null 2>&1 || true
    docker rm "$project-$service" >/dev/null 2>&1 || true
done

# Строки REPORT печатают сами тестовые скрипты:
# часть, всего, прошли, упали, пропущены, покрытие, примечание.
{
    echo '| Часть | Тестов | Прошли | Упали | Пропущены | Покрытие | Примечание |'
    echo '|---|---|---|---|---|---|---|'
    grep -a $'^REPORT\t' "$log" | tr -d '\r' | while IFS=$'\t' read -r _ name total passed failed skipped coverage note; do
        printf '| %s | %s | %s | %s | %s | %s | %s |\n' "$(title "$name")" "$total" "$passed" "$failed" "$skipped" "$coverage" "${note:-}"
    done
} > reports/summary.md

printf '\n=== Отчёт о тестах ===\n\n'
# Заголовок выровнен вручную: printf в C-локали считает кириллицу по байтам.
echo '  Тестов  Прошли  Упали  Пропущены  Покрытие   Часть'
grep -a $'^REPORT\t' "$log" | tr -d '\r' | while IFS=$'\t' read -r _ name total passed failed skipped coverage note; do
    printf '%8s%8s%7s%11s%10s   %s%s\n' "$total" "$passed" "$failed" "$skipped" "$coverage" "$(title "$name")" "${note:+; $note}"
done
cat <<'EOF'

Подробные отчёты:
  reports/server/coverage.html            покрытие сервера по строкам
  reports/server/test.log                 вывод go test
  reports/collector/coverage/index.html   покрытие сборщика
  reports/collector/junit.xml             результаты тестов сборщика
  reports/web/coverage/index.html         покрытие клиента
  reports/web/junit.xml                   результаты тестов клиента
  reports/summary.md                      итог в виде таблицы Markdown
EOF
if [ "$result" -eq 0 ]; then
    printf '\nВсе тесты пройдены.\n'
else
    printf '\nЕсть упавшие тесты, подробности выше и в reports/.\n' >&2
fi
exit "$result"
