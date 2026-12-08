#!/bin/sh
# Тесты сервера внутри образа сборки. Подробный вывод и покрытие остаются
# в /reports, на экран — итог по пакетам и строка для общего отчёта.
set -u

# Без адреса базы интеграционные тесты молча пропускаются, что здесь недопустимо.
: "${TEST_DATABASE_URL:?TEST_DATABASE_URL must be set}"

mkdir -p /reports
go test ./... -count=1 -v -timeout=5m -coverpkg=./... -coverprofile=/reports/cover.out \
    > /reports/test.log 2>&1
status=$?

# С -coverpkg доля в строке пакета считается от всего проекта, общий итог — ниже.
grep -E '^(ok|FAIL|\?) ' /reports/test.log | sed 's/[[:space:]]*coverage: .*//'
if [ "$status" -ne 0 ]; then
    printf '\nПодробности упавших тестов:\n'
    grep -E -A 30 '^\s*--- FAIL' /reports/test.log
fi

passed=$(grep -c '^--- PASS' /reports/test.log)
failed=$(grep -c '^--- FAIL' /reports/test.log)
skipped=$(grep -c '^--- SKIP' /reports/test.log)
coverage=-
if [ -s /reports/cover.out ]; then
    go tool cover -html=/reports/cover.out -o /reports/coverage.html
    coverage="$(go tool cover -func=/reports/cover.out | tail -n 1 | awk '{ print $NF }' | tr -d % | tr . ,) %"
fi
printf 'REPORT\t%s\t%s\t%s\t%s\t%s\t%s\n' server "$((passed + failed + skipped))" "$passed" "$failed" "$skipped" "$coverage"
exit "$status"
