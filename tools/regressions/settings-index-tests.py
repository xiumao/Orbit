#!/usr/bin/env python3
"""Check generated search metadata for ambiguous notch labels."""
import runpy
import subprocess
import tempfile
from pathlib import Path

root = Path(__file__).resolve().parents[2]
index = runpy.run_path(str(root / 'tools/settings_index.py'))
entries = index['entries']
assert not any(entry['page'] in {'spell', 'input'} or 'Tavi' in entry['title'] for entry in entries)
assert 'spellCheck' not in {action['id'] for action in index['actions']}
assert any(action['id'] == 'translate' for action in index['actions'])


def entry(title, kind):
    return next(e for e in entries if e['page'] == 'notch' and e['title'] == title and e['kind'] == kind)


def synonyms(e):
    return set(e['keywords'] + e['related'])


for title, kind, unwanted in [
    ('AI Usage', 'group', {'디스크', '캐시', 'docker', 'cpu', 'gpu', 'ram', 'memory', 'monitor'}),
    ('Home layout', 'group', {'스냅', '분할', 'snap'}),
    ('Limit windows', 'row', {'스냅', '분할', 'snap'}),
]:
    assert not synonyms(entry(title, kind)) & unwanted, title
print('PASS: notch search excludes storage/window synonyms')

# Exercise the app's real ranking, not only the generated keyword lists.
with tempfile.TemporaryDirectory(prefix='orbit-settings-search-') as scratch:
    scratch = Path(scratch)
    subprocess.run(['xcrun', 'xcstringstool', 'compile', '--output-directory', str(scratch),
                    str(root / 'Orbit/Resources/Localizable.xcstrings')], check=True)
    main = scratch / 'main.swift'
    main.write_text(r'''import Foundation
var failures = 0
for (query, page) in [("快捷键", "shortcuts"), ("剪贴板", "clipboard"), ("简体中文", "general"), ("保存到文件夹", "capture"), ("显示截图预览", "capture"), ("待办事项", "todos"), ("看板", "todos")] {
    if SettingsSearch.search(query).first?.entry?.page != page {
        print("FAIL: \(query) must find \(page)")
        failures += 1
    }
}
if SettingsSearch.search("区域截图").first?.target != .action("captureArea") {
    print("FAIL: 区域截图 must find Capture Area")
    failures += 1
}
if SettingsSearch.search("添加待办").first?.target != .action("addTodo") {
    print("FAIL: 添加待办 must find Add To-Do")
    failures += 1
}
for query in ["캘린더", "음악"] {
    if !SettingsSearch.search(query).contains(where: { $0.entry?.page == "notch" && $0.entry?.kind == .row && $0.entry?.title == "Home" }) {
        print("FAIL: \(query) must find the notch Home row")
        failures += 1
    }
}
for query in ["스냅", "분할", "반쪽", "배치"] {
    let results = SettingsSearch.search(query)
    let index = results.firstIndex { $0.entry?.kind == .page && $0.entry?.page == "windows" }
    let score = index.map { results[$0].score } ?? 0
    print("Windows search \(query): rank \(index.map { $0 + 1 } ?? 0), score \(score)")
    if index != 0 || score < 900 { failures += 1 }
}
if !SettingsSearch.search("레이아웃", limit: 5).contains(where: { $0.entry?.kind == .page && $0.entry?.page == "windows" }) {
    print("FAIL: Windows must remain in the top five layout results")
    failures += 1
}
let gap = SettingsIndex.entries.first { $0.page == "windows" && $0.title == "Gap between windows" }
if !(gap?.keywords.contains("스냅") ?? false) {
    print("FAIL: window gap keeps direct window synonyms")
    failures += 1
}
exit(failures == 0 ? 0 : 1)
''')
    binary = scratch / 'settings-search-tests'
    subprocess.run(['xcrun', 'swiftc', '-swift-version', '5',
                    str(root / 'Orbit/App/Search/SearchMatcher.swift'),
                    str(root / 'Orbit/App/Search/SettingsSearch.swift'),
                    str(root / 'Orbit/App/Generated/SettingsIndex.swift'),
                    str(main), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
print('PASS: Simplified Chinese settings and actions, notch Home discovery, Windows ranking and row synonyms')
