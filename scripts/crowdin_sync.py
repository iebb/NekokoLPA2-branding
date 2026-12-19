#!/usr/bin/env python3
"""Compatibility entry point; localization is owned by NekokoLPA2."""
import runpy
from pathlib import Path

if __name__ == "__main__":
    runpy.run_path(
        str(Path(__file__).resolve().parents[1] / "NekokoLPA2" / "scripts" / "crowdin_sync.py"),
        run_name="__main__",
    )
