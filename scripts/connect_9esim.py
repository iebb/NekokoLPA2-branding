#!/usr/bin/env python3
"""Compatibility entry point for the public tool."""
from pathlib import Path
import runpy
runpy.run_path(str(Path(__file__).resolve().parents[1] / "NekokoLPA2/scripts/connect_9esim.py"), run_name="__main__")
