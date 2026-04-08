#!/usr/bin/env python3
from __future__ import annotations

import argparse
import re
from pathlib import Path

from env_utils import load_env_files


TOKEN_RE = re.compile(r"\$\{([A-Za-z_][A-Za-z0-9_]*)\}")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Render a strict ${VAR} template from env files.")
    parser.add_argument("--env-file", action="append", default=[], help="Shell-style KEY=VALUE file")
    parser.add_argument("--set", action="append", default=[], help="Inline KEY=VALUE override")
    parser.add_argument("--template", required=True, help="Template file path")
    parser.add_argument("--output", required=True, help="Rendered output path")
    return parser.parse_args()


def parse_inline_overrides(values: list[str]) -> dict[str, str]:
    overrides: dict[str, str] = {}
    for item in values:
        if "=" not in item:
            raise ValueError(f"Invalid --set entry: {item}")
        key, value = item.split("=", 1)
        overrides[key] = value
    return overrides


def render_template(template_text: str, variables: dict[str, str]) -> str:
    missing = sorted({name for name in TOKEN_RE.findall(template_text) if name not in variables})
    if missing:
        raise KeyError(f"Missing template variables: {', '.join(missing)}")

    return TOKEN_RE.sub(lambda match: variables[match.group(1)], template_text)


def main() -> None:
    args = parse_args()
    variables = load_env_files(args.env_file)
    variables.update(parse_inline_overrides(args.set))

    template_path = Path(args.template)
    output_path = Path(args.output)
    rendered = render_template(template_path.read_text(encoding="utf-8"), variables)

    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_text(rendered, encoding="utf-8")


if __name__ == "__main__":
    main()
