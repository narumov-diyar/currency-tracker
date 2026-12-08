#!/bin/sh
# Тесты веб-клиента внутри его тестового образа. Логика данных вынесена
# в parse.js и stream.js, поэтому их покрытие выводится отдельно.
set -u

mkdir -p /reports
npx vitest run --reporter=default --reporter=junit --outputFile.junit=/reports/junit.xml \
    --coverage --coverage.include='{main,parse,plot,stream,toast,ui}.js' \
    --coverage.reportsDirectory=/reports/coverage \
    --coverage.reporter=text --coverage.reporter=html --coverage.reporter=json-summary
status=$?

node - <<'JS'
const fs = require('node:fs');
const junit = fs.existsSync('/reports/junit.xml') ? fs.readFileSync('/reports/junit.xml', 'utf8') : '';
const attr = (name) => Number((junit.match(new RegExp(String.raw`<testsuites[^>]*\s${name}="(\d+)"`)) || [])[1] || 0);
const total = attr('tests');
const failed = attr('failures') + attr('errors');
const skipped = attr('skipped');
const pct = (value) => `${value.toFixed(1).replace('.', ',')} %`;
let coverage = '-';
let note = '';
const summaryFile = '/reports/coverage/coverage-summary.json';
if (fs.existsSync(summaryFile)) {
  const summary = JSON.parse(fs.readFileSync(summaryFile, 'utf8'));
  coverage = pct(summary.total.statements.pct);
  const logic = Object.entries(summary).filter(([file]) => /\/(parse|stream)\.js$/.test(file));
  const covered = logic.reduce((sum, [, v]) => sum + v.statements.covered, 0);
  const all = logic.reduce((sum, [, v]) => sum + v.statements.total, 0);
  if (all) note = `логика данных (parse.js, stream.js) — ${pct((100 * covered) / all)}`;
}
console.log(['REPORT', 'web', total, total - failed - skipped, failed, skipped, coverage, note].join('\t'));
JS
exit "$status"
