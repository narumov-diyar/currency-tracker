#!/bin/sh
# Тесты сборщика внутри его тестового образа: JUnit-отчёт и HTML-покрытие
# остаются в /reports, на экран — краткий итог и строка для общего отчёта.
set -u

: "${TEST_DATABASE_URL:?TEST_DATABASE_URL must be set}"

mkdir -p /reports
python -m pytest collector -q --junitxml=/reports/junit.xml \
    --cov=collector --cov-report=html:/reports/coverage --cov-report=
status=$?

attr() { sed -n "s/.*<testsuite [^>]*$1=\"\([0-9]*\)\".*/\1/p" /reports/junit.xml | head -n 1; }
total=$(attr tests); failures=$(attr failures); errors=$(attr errors); skipped=$(attr skipped)
failed=$(( ${failures:-0} + ${errors:-0} ))
coverage=$(python -m coverage report --omit '*/tests/*' --format=total --precision=1 | tr . ,)
printf 'REPORT\t%s\t%s\t%s\t%s\t%s\t%s\n' collector "${total:-0}" \
    "$(( ${total:-0} - failed - ${skipped:-0} ))" "$failed" "${skipped:-0}" "$coverage %"
exit "$status"
