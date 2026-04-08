from __future__ import annotations

import os
from pathlib import Path


def load_env_file(path: str | os.PathLike[str]) -> dict[str, str]:
    values: dict[str, str] = {}
    env_path = Path(path)

    for raw_line in env_path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("export "):
          line = line[7:].strip()
        if "=" not in line:
            raise ValueError(f"Invalid env line in {env_path}: {raw_line}")
        key, value = line.split("=", 1)
        key = key.strip()
        value = value.strip()
        if value and value[0] == value[-1] and value[0] in {'"', "'"}:
            value = value[1:-1]
        values[key] = value

    return values


def load_env_files(paths: list[str]) -> dict[str, str]:
    merged: dict[str, str] = {}
    for path in paths:
        merged.update(load_env_file(path))
    return merged
