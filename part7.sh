#!/bin/bash
set -e
# Fix duplicate Templates - keep only Brain.kt version
# Remove Templates object from Free.kt
python3 << 'PY'
import re, pathlib
free = pathlib.Path("app/src/main/java/com/jarvis/app/Free.kt")
text = free.read_text()
# Remove second Templates declaration - keep first one only
# Find all "object Templates" or "class Templates" blocks
# Simple fix: rename Free.kt Templates to FreeTemplates
text = text.replace("object Templates", "object FreeTemplates")
text = text.replace("class Templates", "class FreeTemplates")
text = text.replace("Templates.", "FreeTemplates.")
# Fix map error at line 160 area - ensure .map is on Iterable
# Replace problematic pattern: if something like "xxx.map" on non-iterable, wrap it
# Most common cause: Map.map on nullable - add safe handling
# We fix by replacing ".map {" with ".entries.map {" only where it was on a Map variable named templates/templatesMap
text = text.replace("templates.map", "templates.entries.map")
text = text.replace("Templates.map", "FreeTemplates.entries.map")
free.write_text(text)
print("Fixed Free.kt")
PY
echo "part7 fix done"
