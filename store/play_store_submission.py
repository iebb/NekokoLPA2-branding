#!/usr/bin/env python3
"""Compatibility entry point; the uploader is maintained in NekokoLPA2."""
from pathlib import Path
import runpy
runpy.run_path(str(Path(__file__).resolve().parents[1] / "NekokoLPA2/scripts/play_store_submission.py"), run_name="__main__")
