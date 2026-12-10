"""Pytest configuration ensuring backend package and .deps are importable."""

from pathlib import Path
import sys

_BACKEND_DIR = Path(__file__).resolve().parent.parent
_DEPS_DIR = _BACKEND_DIR / ".deps"

for _path in (str(_DEPS_DIR), str(_BACKEND_DIR)):
    if _path not in sys.path:
        sys.path.insert(0, _path)
