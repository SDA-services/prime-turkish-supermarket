"""Rebuilds this click prototype.

Run from this folder:  python3 build.py

page.src.html holds the layout and the logic. This script puts the sample data
(data.json: icons, categories, products) into the page and writes the finished
page to ../prototype/index.html.
"""
import json
import re
from pathlib import Path

HERE = Path(__file__).resolve().parent
OUT = HERE.parent / 'prototype' / 'index.html'

page = (HERE / 'page.src.html').read_text(encoding='utf-8')
data = json.loads((HERE / 'data.json').read_text(encoding='utf-8'))
start, end = '<script>\nconst DATA = /*DATA*/;', "render('all');\n</script>"
assert page.count(start) == 1 and page.count(end) == 1, 'page.src.html lost its data marker or its last line'
packed = json.dumps(data, ensure_ascii=False, separators=(',', ':')).replace('</', '<\\/')
# The whole script runs inside one function, so nothing leaks into the page's global names.
page = page.replace(start, '<script>\n(() => {\nconst DATA = ' + packed + ';')
page = page.replace(end, "render('all');\n})();\n</script>")
# "top" is a built-in name of the browser window; the page uses "here" instead.
page = page.replace('const top = () => S.stack[S.stack.length - 1];', 'const here = () => S.stack[S.stack.length - 1];')
page = re.sub(r'\btop\(\)', 'here()', page)
OUT.write_text(page, encoding='utf-8')
print(f'{OUT.parent.parent.name}: prototype/index.html ({len(page)} bytes)')
