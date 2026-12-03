import json

from collector import log


def test_log_lines_are_json_with_fields_and_exception(capsys):
    logger = log.setup("INFO")
    logger.debug("hidden")
    logger.info("cycle done", job="crypto", saved=30)
    try:
        raise ValueError("bad rate")
    except ValueError:
        logger.exception("cycle failed", job="fiat")

    lines = [json.loads(line) for line in capsys.readouterr().out.splitlines()]
    assert [(e["level"], e["msg"]) for e in lines] == [
        ("INFO", "cycle done"), ("ERROR", "cycle failed")]
    assert lines[0]["job"] == "crypto" and lines[0]["saved"] == 30
    assert lines[0]["time"].endswith("+00:00")
    assert "ValueError: bad rate" in lines[1]["exception"]
