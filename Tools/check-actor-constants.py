#!/usr/bin/env python3
"""Fails on a plain constant kept on a main-actor type without `nonisolated`.

`static let key = "…"` on a `@MainActor` class or enum is main-actor isolated too, so reading it from a background
closure, a detached task or a delegate callback is a warning (an error in Swift 6), and the iOS build stops on any
warning in the app's own code — after ten minutes of building. Such a constant (a string, a number, a URL, a
`Notification.Name`, a set of strings) is safe anywhere: `nonisolated static let` says so, and this check, which runs
in seconds on Linux, asks for it before the build does.

Usage: Tools/check-actor-constants.py [folder]   (default: ReadiLeaf)
"""
import glob
import re
import sys

TYPE = re.compile(
    r'^\s*(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|private|fileprivate|internal|final|open|indirect)\s+)*'
    r'(class|struct|enum|actor|extension)\s+[A-Za-z_][\w.]*[^{]*\{')
STATIC_LET = re.compile(
    r'^\s*(?:(?:public|private|fileprivate|internal)\s+)?static\s+let\s+(\w+)\s*(?::\s*([^=]+?))?\s*=\s*(.+)$')
# what is plainly a Sendable value: a literal, literals joined, or one of these made from literals
PLAIN = re.compile(
    r'^(?:'
    r'"[^"]*"(?:\s*\+\s*(?:"[^"]*"|\w+))*'           # "a", "a" + b
    r'|\w+\s*\+\s*"[^"]*"'                            # prefix + "a"
    r'|"""'                                           # a multi-line string
    r'|-?\d[\d_.]*(?:\s*[-+*/]\s*-?\d[\d_.]*)*'       # 12, 6.0 * 60, 1.0 / 16
    r'|true|false'
    r'|Notification\.Name\("[^"]*"\)'
    r'|URL\(string:\s*"[^"]*"\)!'
    r'|\[\s*(?:-?\d[\d_.]*|"[^"]*")(?:\s*,\s*(?:-?\d[\d_.]*|"[^"]*"))*\s*\]'
    r'|Set\(\[[^\]]*\]\)(?:\.union\([\w.]+\))?'
    r')\s*$')


def strip(line):
    """The line's code: comments and the insides of one-line strings taken out (braces in them are not code)."""
    line = re.sub(r'"(?:\\.|[^"\\])*"', '""', line)
    return re.sub(r'//.*$', '', line)


def check(path):
    problems = []
    lines = open(path, encoding='utf-8').read().split('\n')
    stack = []          # (depth outside the type, main actor)
    depth = 0
    main_actor_next = False
    in_block_string = False
    for number, line in enumerate(lines, 1):
        if in_block_string:
            if '"""' in line:
                in_block_string = False
            continue
        code = strip(line)
        stripped = code.strip()
        if stripped == '@MainActor':
            main_actor_next = True
            continue
        opened = TYPE.match(code)
        if opened:
            stack.append((depth, main_actor_next or '@MainActor' in code))
            main_actor_next = False
        elif stripped and not stripped.startswith('@'):
            main_actor_next = False
        constant = STATIC_LET.match(line)
        if (constant and stack and stack[-1][1] and depth == stack[-1][0] + 1
                and 'nonisolated' not in line and PLAIN.match(constant.group(3).strip())):
            problems.append(f'{path}:{number}: `static let {constant.group(1)}` is a plain value on a @MainActor '
                            f'type: make it `nonisolated static let`, or reading it off the main actor stops '
                            f'the iOS build')
        if code.count('"""') % 2 == 1:
            in_block_string = True
        depth += code.count('{') - code.count('}')
        while stack and depth <= stack[-1][0]:
            stack.pop()
    return problems


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else 'ReadiLeaf'
    problems = [p for path in sorted(glob.glob(f'{root}/**/*.swift', recursive=True)) for p in check(path)]
    for problem in problems:
        print(problem)
    if problems:
        print(f'{len(problems)} main-actor constant(s) to make nonisolated', file=sys.stderr)
        return 1
    print('main-actor constants: all nonisolated')
    return 0


if __name__ == '__main__':
    sys.exit(main())
