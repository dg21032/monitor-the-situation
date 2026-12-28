#!/usr/bin/env python3
"""Syntax check for Swift files with tree-sitter. Finds parse errors only, not type errors."""
import sys, pathlib
import tree_sitter_swift as ts
from tree_sitter import Language, Parser
parser = Parser(Language(ts.language()))
bad = 0
def walk(n):
    if n.is_missing or n.type == "ERROR":
        yield n; return
    for c in n.children: yield from walk(c)
for p in sorted(q for a in sys.argv[1:] for q in ([pathlib.Path(a)] if a.endswith(".swift") else pathlib.Path(a).rglob("*.swift"))):
    src = p.read_bytes(); tree = parser.parse(src)
    if tree.root_node.has_error:
        for n in walk(tree.root_node):
            bad += 1
            print(f"{p}:{n.start_point[0]+1}:{n.start_point[1]+1}: {src[n.start_byte:n.end_byte][:80]!r}")
print("errors:", bad); sys.exit(bool(bad))
