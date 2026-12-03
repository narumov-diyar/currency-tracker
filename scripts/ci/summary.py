"""Сводки заданий CI для страницы прогона GitHub Actions.

Каждая команда читает отчёт инструмента и печатает Markdown в stdout,
задание дописывает его в $GITHUB_STEP_SUMMARY.
"""

import json
import os
import re
import sys
import xml.etree.ElementTree as ET
from collections import defaultdict

MODULE = "github.com/narumov-diyar/currency-tracker/"


def percent(covered, total):
    return f"{100 * covered / total:.1f} %".replace(".", ",") if total else "—"


def seconds(value):
    return f"{value:.1f} с".replace(".", ",")


def go(report, profile):
    tests = defaultdict(int)
    failed = defaultdict(list)
    elapsed = {}
    status = {}
    output = defaultdict(list)
    build = []
    for line in open(report, encoding="utf-8"):
        if not line.startswith("{"):
            continue
        event = json.loads(line)
        package = event.get("Package", "").removeprefix(MODULE)
        test = event.get("Test")
        action = event.get("Action")
        if action == "build-output":
            build.append(event.get("Output", ""))
        elif action == "output":
            output[(package, test)].append(event.get("Output", ""))
        elif action in ("pass", "fail", "skip"):
            if test is None:
                status[package] = action
                elapsed[package] = event.get("Elapsed", 0)
            elif "/" not in test:
                tests[package] += 1
                if action == "fail":
                    failed[package].append(test)

    statements = defaultdict(dict)
    for line in open(profile, encoding="utf-8").read().splitlines()[1:]:
        match = re.match(r"((.+)/[^/]+\.go):(\S+) (\d+) (\d+)", line)
        if match:
            path, package, block, count, hits = match.groups()
            key = (path, block, int(count))
            seen = statements[package.removeprefix(MODULE)]
            seen[key] = max(seen.get(key, 0), int(hits))

    rows, total, covered = [], 0, 0
    for package in sorted(set(status) | set(statements)):
        blocks = statements.get(package, {})
        all_ = sum(key[2] for key in blocks)
        hit = sum(key[2] for key, c in blocks.items() if c)
        total, covered = total + all_, covered + hit
        mark = {"pass": "✅", "fail": "❌"}.get(status.get(package), "—")
        rows.append(f"| {mark} | `{package}` | {tests[package] or '—'} | "
                    f"{seconds(elapsed[package]) if package in elapsed else '—'} | {percent(hit, all_)} |")

    print("### Сервер · тесты\n")
    print(f"Тестовых функций: **{sum(tests.values())}**, пакетов с тестами: **{sum(1 for p in status if tests[p])}**, "
          f"покрытие по операторам: **{percent(covered, total)}**. "
          "Тесты запускаются с детектором гонок и PostgreSQL 18.\n")
    print("| | Пакет | Тестов | Время | Покрытие |\n|---|---|---|---|---|")
    print("\n".join(rows))
    details = [(f"{p} · {n}", output[(p, n)]) for p, names in failed.items() for n in names]
    details += [(p, output[(p, None)]) for p, s in status.items() if s == "fail" and not failed[p]]
    if build:
        details.append(("ошибки сборки", build))
    for title, lines in details:
        print(f"\n<details><summary>❌ {title}</summary>\n\n```")
        print("".join(lines)[-4000:])
        print("```\n</details>")


def pytest(report):
    suite = ET.parse(report).getroot()
    suite = suite if suite.tag == "testsuite" else suite.find("testsuite")
    total = int(suite.get("tests", 0))
    failed = int(suite.get("failures", 0)) + int(suite.get("errors", 0))
    skipped = int(suite.get("skipped", 0))
    by_file = defaultdict(int)
    for case in suite.iter("testcase"):
        by_file[case.get("classname", "").rsplit(".", 1)[-1]] += 1
    print("### Сборщик · тесты\n")
    print(f"Тестов: **{total}**, прошли: **{total - failed - skipped}**, "
          f"упали: **{failed}**, пропущены: **{skipped}**, время: {seconds(float(suite.get('time', 0)))}. "
          "Интеграционные тесты работают с PostgreSQL 18.\n")
    print("| Файл | Тестов |\n|---|---|")
    for name, count in sorted(by_file.items()):
        print(f"| `{name}.py` | {count} |")


def vitest(report, coverage):
    data = json.load(open(report, encoding="utf-8"))
    print("### Клиент · тесты и сборка\n")
    print(f"Тестов: **{data['numTotalTests']}**, прошли: **{data['numPassedTests']}**, "
          f"упали: **{data['numFailedTests']}**.\n")
    print("| Файл тестов | Тестов | Результат |\n|---|---|---|")
    for result in data["testResults"]:
        name = os.path.basename(result["name"])
        mark = "✅" if result["status"] == "passed" else "❌"
        print(f"| `{name}` | {len(result['assertionResults'])} | {mark} |")
    summary = json.load(open(coverage, encoding="utf-8"))
    print("\n| Модуль | Операторы | Ветви | Функции |\n|---|---|---|---|")
    for path, values in sorted(summary.items()):
        name = "Всего" if path == "total" else f"`{os.path.basename(path)}`"
        cells = [f"{values[k]['pct']:.2f} %".replace(".", ",") for k in ("statements", "branches", "functions")]
        print(f"| {name} | " + " | ".join(cells) + " |")
    print("\nМодули с DOM и canvas проверяет браузерный сценарий, логика данных — в `parse.js` и `stream.js`.")


def playwright(report):
    data = json.load(open(report, encoding="utf-8"))
    print("### Система · браузерный сценарий\n")
    for suite in data["suites"]:
        for spec in suite["specs"]:
            for test in spec["tests"]:
                result = test["results"][-1]
                mark = "✅" if result["status"] == "passed" else "❌"
                print(f"{mark} **{spec['title'][:1].upper() + spec['title'][1:]}** — {seconds(result['duration'] / 1000)}\n")
                print("| Шаг | Время |\n|---|---|")
                for step in result.get("steps", []):
                    sign = "❌" if step.get("error") else "✅"
                    print(f"| {sign} {step['title']} | {seconds(step['duration'] / 1000)} |")


BUDGETS = {"watchlist": 150, "history": 400, "login": 300}
NAMES = {"watchlist": "Список пар", "history": "История", "login": "Вход"}
SCENARIOS = {"peak": "пик 7,5 запроса/с", "ceiling": "потолок 20 запросов/с"}


def k6(report):
    metrics = json.load(open(report, encoding="utf-8"))["metrics"]
    thresholds = [ok for m in metrics.values() for ok in (t.get("ok", True) for t in m.get("thresholds", {}).values())]
    print("### Нагрузка · короткий прогон k6\n")
    print(f"Порогов соблюдено: **{sum(thresholds)} из {len(thresholds)}**.\n")
    print("| Метод | Бюджет p95 | p95 | p99 | Запросов |\n|---|---|---|---|---|")
    for scenario, title in SCENARIOS.items():
        for endpoint, budget in BUDGETS.items():
            latency = metrics.get(f"load_latency{{scenario:{scenario},endpoint:{endpoint},phase:steady}}")
            count = metrics.get(f"load_requests{{scenario:{scenario},endpoint:{endpoint},phase:steady}}")
            if latency:
                v = latency["values"]
                print(f"| {NAMES[endpoint]}, {title} | {budget} мс | {v['p(95)']:.0f} мс | "
                      f"{v['p(99)']:.0f} мс | {count['values']['count'] if count else '—'} |")


if __name__ == "__main__":
    commands = {"go": go, "pytest": pytest, "vitest": vitest, "playwright": playwright, "k6": k6}
    commands[sys.argv[1]](*sys.argv[2:])
