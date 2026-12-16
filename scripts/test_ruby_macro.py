# -*- coding: utf-8 -*-
"""Smoke-test embedded Ruby via pya.Macro (IHP DRC/LVS tech macros need this)."""
from __future__ import print_function

import io
import sys
import traceback

import pya

# GUI/batch hosts sometimes leave stdio without encoding (Windows).
for _name in ("stdin", "stdout", "stderr"):
    _s = getattr(sys, _name, None)
    if _s is None or not getattr(_s, "encoding", None):
        setattr(sys, _name, io.TextIOWrapper(io.BytesIO(), encoding="utf-8", write_through=True))

print("pya_ok")

try:
    m = pya.Macro()
    m.interpreter = pya.Macro.Ruby
    m.text = 'puts "ruby-ok"'
    m.run()
except Exception as ex:
    print("ruby_FAIL:", type(ex).__name__, ex)
    traceback.print_exc()
    sys.exit(1)

print("ruby_Macro_run_OK")
print("OK")
