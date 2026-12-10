"""Convenience entry point for running Virtual Mum backend with local .deps support."""

from pathlib import Path
import sys

_ROOT = Path(__file__).resolve().parent
_DEPS = _ROOT / ".deps"
if _DEPS.exists() and str(_DEPS) not in sys.path:
    sys.path.insert(0, str(_DEPS))

import uvicorn


if __name__ == "__main__":
    uvicorn.run("app.main:app", host="0.0.0.0", port=8000, reload=False)
