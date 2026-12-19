#!/usr/bin/env python3
"""Render the private artifact manifest with the public implementation."""
from pathlib import Path
import runpy
import sys
root = Path(__file__).resolve().parents[1]
script = root / "NekokoLPA2/scripts/generate_release_table.py"
sys.path.insert(0, str(script.parent))
sys.argv = [str(script), "--config", str(root / "private/release_artifacts.json"), "--root", str(root), *sys.argv[1:]]
runpy.run_path(str(script), run_name="__main__")
