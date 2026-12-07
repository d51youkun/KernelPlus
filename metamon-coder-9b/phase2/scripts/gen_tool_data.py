#!/usr/bin/env python3
"""
gen_tool_data.py — Synthetic tool-calling SFT data for Metamon-Coder-9B.

Generates multi-turn chat examples (OpenAI-messages JSONL) that teach the
GPT-OSS-style contract KernelPlus uses:

  analysis channel (thinking) -> tool call -> tool result -> final channel

Two layers (verified against the KernelPlus source, Dec 2026):

A. KernelPlus-native behaviours — trained in the EXACT wire format the
   app uses today:
   * JavaScript: the assistant writes a ```js fenced block in a normal
     reply; KernelPlus executes it (JavaScriptCore, 5 s, no network/FS)
     and feeds the result back as a USER message:
         [JavaScript実行結果]
         ```
         <console output / "=> <final value>">
         ```
     then the assistant continues. Max 3 execution rounds.
   * Web search: KernelPlus searches app-side (Bing primary) and appends
     a "[Web search results - reference]" block to the SYSTEM prompt.
     The model never calls search itself; it must USE the block and end
     its answer with 「出典：」 + the URLs it used.

B. Native tool calls (GPT-OSS-style tool layer) — the model's own
   tool-call format, for the agentic flows the user wants. KernelPlus
   does not execute these yet (persona text only); training them makes
   the model ready for a KernelPlus tool bridge and for other hosts:
  github_get_file(repo, path, ref)
  github_put_file(repo, path, content, message, branch)
  github_dispatch_workflow(repo, workflow, ref, inputs)
  github_get_run(repo, run_id)
  github_get_run_log(repo, run_id, job)
  github_list_release_assets(repo, tag)
  analyze_ipa(source)                      # URL or attached file name
  inspect_ipa_entry(ipa, entry)            # e.g. Payload/App.app/Info.plist

Output format: one JSON object per line:
  {"messages": [ {"role": "system"|"user"|"assistant"|"tool", ...}, ... ]}
Assistant tool calls use:
  {"role": "assistant", "content": "<analysis text or empty>",
   "tool_calls": [{"name": ..., "arguments": {...}}]}
Tool results use:
  {"role": "tool", "name": ..., "content": "<result text>"}

The training script renders these through the model's chat template, so
the on-the-wire token format always matches the base model (Qwen-style
<tool_call> blocks for Qwen bases). Do NOT hand-write token formats here.

Usage:
  python3 gen_tool_data.py --out ../data/tool_calls.jsonl --seed 42
Deterministic with a fixed seed. Pure stdlib — runs anywhere.
"""

import argparse
import json
import os
import random
import sys

# --------------------------------------------------------------------------
# Slot pools
# --------------------------------------------------------------------------

APP_IDEAS = [
    ("MemoPad", "com.example.memopad", "シンプルなメモ帳アプリ。メモの作成・編集・削除と検索ができる。"),
    ("TimerPro", "com.example.timerpro", "ポモドーロタイマー。25分作業＋5分休憩のサイクルを通知付きで回せる。"),
    ("QRReader", "com.example.qrreader", "QRコードを読み取って履歴に保存するアプリ。"),
    ("UnitConv", "com.example.unitconv", "長さ・重さ・温度の単位変換アプリ。"),
    ("FlashCards", "com.example.flashcards", "単語カードで暗記する学習アプリ。カードセットの追加とシャッフル出題ができる。"),
    ("StepLog", "com.example.steplog", "歩数を記録して週間グラフで見るアプリ。"),
    ("BudgetNote", "com.example.budgetnote", "支出を記録してカテゴリ別に集計する家計簿アプリ。"),
    ("PhotoSort", "com.example.photosort", "写真を選んでアルバムに振り分けるアプリ。"),
]

REPO_OWNER = "d51youkun"

SWIFT_SCREENS = [
    ("ContentView", "リストと詳細画面"),
    ("TimerView", "タイマー画面と進捗リング"),
    ("ScannerView", "カメラスキャン画面"),
    ("HistoryView", "履歴一覧画面"),
    ("SettingsView", "設定画面"),
]

BUILD_ERRORS = [
    (
        "error: cannot find 'MemoStore' in scope",
        "MemoStore.swift",
        "MemoStore 型が未定義だったため、新規ファイル MemoStore.swift を追加して ObservableObject として実装する",
    ),
    (
        "error: value of type 'String' has no member 'uuidString'",
        "Models.swift",
        "UUID のプロパティ指定ミス。`id.uuidString` に修正する",
    ),
    (
        "error: missing argument label 'from:' in call",
        "DetailView.swift",
        "イニシャライザの引数ラベル不足。呼び出し側に `from:` ラベルを追加する",
    ),
    (
        "error: type 'Item' does not conform to protocol 'Identifiable'",
        "Models.swift",
        "Item に `let id = UUID()` を追加して Identifiable に適合させる",
    ),
]

SEARCH_TOPICS = [
    ("SwiftUI で List の行をスワイプ削除する方法", "onDelete を List の ForEach に付ける実装が公式ドキュメントと記事で確認できる"),
    ("URLSession で JSON を Codable デコードする例", "data(from:) と JSONDecoder を使う標準パターンが確認できる"),
    ("WKWebView でローカル HTML を読み込む方法", "loadFileURL(_:allowingReadAccessTo:) を使う方法が確認できる"),
    ("llama.cpp の GGUF メタデータ仕様", "gguf-py の仕様ページでキー一覧が確認できる"),
]

IPA_TARGETS = [
    ("StickContainer", "com.stickcontainer.app", "LiveContainer系ホストアプリ"),
    ("KernelPlus", "com.kernelplus.app", "GGUFチャットアプリ"),
    ("SampleGame", "com.example.samplegame", "Unity製ゲーム"),
]

JS_TASKS = [
    ("[3,1,4,1,5,9,2,6] を降順に並べ替えて", "[9,6,5,4,3,2,1,1]"),
    ("'metamon' を逆順にして", "'nomatem'"),
    ("1から100までの素数の個数を数えて", "25"),
    ("フィボナッチ数列の20番目を求めて", "6765"),
]


def tool_msg(name, content):
    return {"role": "tool", "name": name, "content": content}


def asst(content="", tool_calls=None, reasoning=None):
    """Assistant message. `reasoning` becomes the template's <think>
    (analysis) channel via reasoning_content; `content` is the final
    channel. For tool-call turns keep content empty and put the plan in
    reasoning — that is the GPT-OSS-style separation we train."""
    m = {"role": "assistant", "content": content}
    if reasoning:
        m["reasoning_content"] = reasoning
    if tool_calls:
        m["tool_calls"] = tool_calls
    return m


# OpenAI-format tool schemas attached to native-tool-call conversations,
# so the rendered system prompt contains the template's "# Tools" block
# exactly as at inference time.
def _fn(name, desc, props, required):
    return {"type": "function", "function": {
        "name": name, "description": desc,
        "parameters": {"type": "object", "properties": props, "required": required}}}

_S = {"type": "string"}
TOOLS_GITHUB = [
    _fn("github_put_file", "Create or update a file in a GitHub repo (commits it).",
        {"repo": _S, "path": _S, "content": _S, "message": _S, "branch": _S},
        ["repo", "path", "content", "message"]),
    _fn("github_get_file", "Read a file from a GitHub repo.",
        {"repo": _S, "path": _S, "ref": _S}, ["repo", "path"]),
    _fn("github_dispatch_workflow", "Run a GitHub Actions workflow via workflow_dispatch.",
        {"repo": _S, "workflow": _S, "ref": _S, "inputs": {"type": "object"}},
        ["repo", "workflow", "ref"]),
    _fn("github_get_run", "Get a workflow run's status/conclusion.",
        {"repo": _S, "run_id": {"type": "integer"}}, ["repo", "run_id"]),
    _fn("github_get_run_log", "Get the log of a workflow run job (for build errors).",
        {"repo": _S, "run_id": {"type": "integer"}, "job": _S}, ["repo", "run_id"]),
    _fn("github_list_release_assets", "List assets of a release tag (e.g. the built IPA).",
        {"repo": _S, "tag": _S}, ["repo", "tag"]),
]
TOOLS_IPA = [
    _fn("analyze_ipa", "Unpack an .ipa and report bundle id, version, frameworks, dylibs, provisioning and Mach-O flags.",
        {"source": _S}, ["source"]),
    _fn("inspect_ipa_entry", "Read one entry inside an .ipa (e.g. Info.plist) and return its content.",
        {"ipa": _S, "entry": _S}, ["ipa", "entry"]),
]


def call(name, **arguments):
    return {"name": name, "arguments": arguments}


# --------------------------------------------------------------------------
# Scenario builders — each returns one conversation (list of messages)
# --------------------------------------------------------------------------

def scenario_ipa_build_happy(rng):
    """iOS app dev: write Swift files -> commit -> dispatch Actions -> IPA."""
    app, bundle, desc = rng.choice(APP_IDEAS)
    repo = f"{REPO_OWNER}/{app}"
    screen, screen_desc = rng.choice(SWIFT_SCREENS)
    run_id = rng.randint(40000000000, 49999999999)
    swift_code = (
        f"import SwiftUI\n\nstruct {screen}: View {{\n"
        f"    var body: some View {{\n"
        f"        Text(\"{app}\")\n"
        f"    }}\n}}\n"
    )
    conv = [
        {"role": "user", "content": f"{desc} iOSアプリを作って。SwiftUIで。できたらIPAまでビルドして。"},
        asst("", [call("github_put_file", repo=repo, path=f"{app}/{screen}.swift",
                  content=swift_code, message=f"Add {screen}", branch="main")],
             reasoning=f"{app} を作る。構成: SwiftUI、{screen_desc} を中心に、データ保存は UserDefaults。まずメイン画面のコードをリポジトリに置き、GitHub Actions の iOS ビルドワークフローを回して IPA を得る。"),
        tool_msg("github_put_file", f"OK: committed {app}/{screen}.swift to {repo}@main (sha 9f31c2e)"),
        asst("", [call("github_dispatch_workflow", repo=repo, workflow="build-ipa.yml", ref="main", inputs={})],
             reasoning="コミットできた。次にビルド用ワークフローを起動する。"),
        tool_msg("github_dispatch_workflow", f"OK: workflow_dispatch accepted. run_id={run_id}"),
        asst("", [call("github_get_run", repo=repo, run_id=run_id)],
             reasoning="ビルド開始。完了を待って状態を確認する。"),
        tool_msg("github_get_run", f"run {run_id}: status=completed conclusion=success"),
        asst("", [call("github_list_release_assets", repo=repo, tag="nightly")],
             reasoning="成功。成果物（IPA）のダウンロード先を確認する。"),
        tool_msg("github_list_release_assets",
                 f"assets: {app}.ipa (24,318,976 bytes) https://github.com/{repo}/releases/download/nightly/{app}.ipa"),
        asst(
            f"できた。{app}（{bundle}）の IPA がビルド成功。\n\n"
            f"- ソース: https://github.com/{repo}\n"
            f"- IPA: https://github.com/{repo}/releases/download/nightly/{app}.ipa（約24MB、未署名）\n\n"
            "署名は StickContainer か E-Sign で入れてからインストールして。"
        ),
    ]
    return {"messages": conv, "tools": TOOLS_GITHUB}


def scenario_ipa_build_fix_loop(rng):
    """Build fails -> read log -> fix code -> re-dispatch -> success."""
    app, bundle, desc = rng.choice(APP_IDEAS)
    repo = f"{REPO_OWNER}/{app}"
    err, fname, fix = rng.choice(BUILD_ERRORS)
    run1 = rng.randint(40000000000, 49999999999)
    run2 = run1 + rng.randint(50, 900)
    conv = [
        {"role": "user", "content": f"{app} のビルドが失敗する。直してIPAまで作って。"},
        asst("", [call("github_get_run_log", repo=repo, run_id=run1, job="build")],
             reasoning="まず失敗したランのログを見て原因を特定する。"),
        tool_msg("github_get_run_log",
                 f"...\n{fname}:12:9: {err}\n** BUILD FAILED **\n"),
        asst("", [call("github_put_file", repo=repo, path=f"{app}/{fname}",
                  content=f"// fixed: {fix}\n", message=f"Fix build error: {err}", branch="main")],
             reasoning=f"原因は {err}。{fix}。該当ファイルを修正してコミットする。"),
        tool_msg("github_put_file", f"OK: committed {app}/{fname} to {repo}@main"),
        asst("", [call("github_dispatch_workflow", repo=repo, workflow="build-ipa.yml", ref="main", inputs={})],
             reasoning="再ビルドする。"),
        tool_msg("github_dispatch_workflow", f"OK: run_id={run2}"),
        asst("", [call("github_get_run", repo=repo, run_id=run2)]),
        tool_msg("github_get_run", f"run {run2}: status=completed conclusion=success"),
        asst(
            f"直った。原因は `{err}` で、{fix}ことで解消した。再ビルド成功、IPA は nightly リリースに出ている。"
        ),
    ]
    return {"messages": conv, "tools": TOOLS_GITHUB}


def scenario_analyze_ipa(rng):
    """IPA analysis: inspect bundle, frameworks, dylibs, entitlements."""
    app, bundle, kind = rng.choice(IPA_TARGETS)
    fw = rng.choice(["UnityFramework.framework", "llama.framework", "LiveContainer.framework"])
    conv = [
        {"role": "user", "content": f"この {app}.ipa を解析して。中身と構成を教えて。"},
        asst("", [call("analyze_ipa", source=f"{app}.ipa")],
             reasoning="IPA を展開して構成を確認する。"),
        tool_msg("analyze_ipa",
                 f"Payload/{app}.app/ (bundle id: {bundle})\n"
                 f"Info.plist: CFBundleShortVersionString=1.0, MinimumOSVersion=17.0\n"
                 f"Frameworks: {fw}, libswiftCore.dylib\n"
                 f"embedded.mobileprovision: present (expires in 7 days)\n"
                 f"Mach-O: arm64, PIE, encrypted=0"),
        asst("", [call("inspect_ipa_entry", ipa=f"{app}.ipa", entry=f"Payload/{app}.app/Info.plist")],
             reasoning="主要バイナリの詳細も見る。"),
        tool_msg("inspect_ipa_entry",
                 "UIBackgroundModes: [fetch, processing]\n"
                 "NSAppTransportSecurity: NSAllowsArbitraryLoads=true\n"
                 "UIApplicationSceneManifest: single scene"),
        asst(
            f"解析結果。{app} は {kind}。\n\n"
            f"- バンドルID: {bundle} / 最小OS: iOS 17.0 / arm64\n"
            f"- 主要フレームワーク: {fw}\n"
            f"- FairPlay 暗号化: なし（encrypted=0）なので再署名・解析が可能\n"
            f"- プロビジョン: 同梱あり（残り約7日）\n"
            f"- ATS: 全許可（NSAllowsArbitraryLoads=true）\n\n"
            "再署名して出すなら、この構成のまま署名だけ差し替えればいい。"
        ),
    ]
    return {"messages": conv, "tools": TOOLS_IPA}


SEARCH_SYSTEM_SUFFIX = """

[Web search results - reference]
1. {title}
URL: {url}
{snippet}
関連する場合は上記の検索結果を使い、回答の末尾に「出典：」として使ったページのURLを示してください。"""

SEARCH_CASES = [
    (
        "SwiftUI で List の行をスワイプ削除する方法をコードで見せて",
        "SwiftUI List swipe actions delete onDelete",
        "https://developer.apple.com/documentation/swiftui/list",
        "List の ForEach に onDelete を付けるとスワイプ削除が有効になる。削除は IndexSet で受け取る。",
        "```swift\nstruct ContentView: View {\n    @State private var items = [\"A\", \"B\", \"C\"]\n    var body: some View {\n        List {\n            ForEach(items, id: \\.self) { Text($0) }\n                .onDelete { items.remove(atOffsets: $0) }\n        }\n    }\n}\n```\n\nポイント: `onDelete` は List 直下ではなく ForEach に付ける。EditButton を付けると編集モードでも削除できる。",
    ),
    (
        "URLSession で JSON を Codable でデコードする例を書いて",
        "URLSession Codable JSONDecoder async await example",
        "https://developer.apple.com/documentation/foundation/urlsession",
        "async/await 版 data(from:) で Data を取得し、JSONDecoder で Decodable 型に変換するのが現在の標準。",
        "```swift\nstruct Item: Decodable { let id: Int; let name: String }\n\nfunc fetchItems(from url: URL) async throws -> [Item] {\n    let (data, _) = try await URLSession.shared.data(from: url)\n    return try JSONDecoder().decode([Item].self, from: data)\n}\n```\n\nポイント: プロパティ名が JSON と違う場合は CodingKeys で対応付ける。",
    ),
    (
        "WKWebView でローカル HTML ファイルを読み込む方法は？",
        "WKWebView load local HTML file loadFileURL",
        "https://developer.apple.com/documentation/webkit/wkwebview",
        "loadFileURL(_:allowingReadAccessTo:) を使い、読み取り許可ディレクトリとしてファイルのあるフォルダを渡す。",
        "```swift\nlet url = Bundle.main.url(forResource: \"index\", withExtension: \"html\")!\nwebView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())\n```\n\nポイント: allowingReadAccessTo にはファイル単体ではなくフォルダを渡すと、相対パスの CSS/JS も読める。",
    ),
]


def scenario_web_search(rng):
    """KernelPlus format: results pre-injected in the system prompt."""
    q, _query, url, snippet, answer = rng.choice(SEARCH_CASES)
    title = snippet.split("。")[0]
    system = ("You are Metamon-Coder, a code-generation specialised AI."
              + SEARCH_SYSTEM_SUFFIX.format(title=title, url=url, snippet=snippet))
    return [
        {"role": "system", "content": system},
        {"role": "user", "content": q},
        asst(f"{answer}\n\n出典：{url}"),
    ]


def scenario_js_exec(rng):
    """KernelPlus format: ```js block out, result back as a user message."""
    cases = [
        (
            "[3,1,4,1,5,9,2,6] を降順に並べ替えて",
            "```js\nconst a = [3,1,4,1,5,9,2,6];\nconsole.log(a.sort((x, y) => y - x).join(','));\n```",
            "9,6,5,4,3,2,1,1",
            "降順ソートの結果は 9, 6, 5, 4, 3, 2, 1, 1。",
        ),
        (
            "1から100までの素数の個数を数えて",
            "```js\nlet count = 0;\nfor (let n = 2; n <= 100; n++) {\n  let prime = true;\n  for (let d = 2; d * d <= n; d++) if (n % d === 0) { prime = false; break; }\n  if (prime) count++;\n}\nconsole.log(count);\n```",
            "25",
            "1から100までの素数は25個。",
        ),
        (
            "フィボナッチ数列の20番目（F(20)、F(0)=0,F(1)=1）を求めて",
            "```js\nlet a = 0, b = 1;\nfor (let i = 0; i < 20; i++) { [a, b] = [b, a + b]; }\nconsole.log(a);\n```",
            "6765",
            "F(20) = 6765。",
        ),
    ]
    q, block, output, final = rng.choice(cases)
    return [
        {"role": "user", "content": q},
        asst(f"計算する。\n\n{block}"),
        {"role": "user", "content": f"[JavaScript実行結果]\n```\n{output}\n```"},
        asst(final),
    ]


def scenario_direct_code(rng):
    """No tool needed — teaches the model NOT to call tools reflexively."""
    prompts = [
        ("Pythonでリストの重複を取り除く関数を書いて（順序保持）",
         "```python\ndef dedupe(xs):\n    seen = set()\n    out = []\n    for x in xs:\n        if x not in seen:\n            seen.add(x)\n            out.append(x)\n    return out\n```"),
        ("Swiftで文字列を反転する関数",
         "```swift\nfunc reversedString(_ s: String) -> String {\n    String(s.reversed())\n}\n```"),
        ("JavaScriptでデバウンスを実装して",
         "```javascript\nfunction debounce(fn, ms) {\n  let t;\n  return (...args) => {\n    clearTimeout(t);\n    t = setTimeout(() => fn(...args), ms);\n  };\n}\n```"),
    ]
    q, code = rng.choice(prompts)
    return [
        {"role": "user", "content": q},
        asst(code),
    ]


SCENARIOS = [
    (scenario_ipa_build_happy, 3),
    (scenario_ipa_build_fix_loop, 3),
    (scenario_analyze_ipa, 2),
    (scenario_web_search, 2),
    (scenario_js_exec, 2),
    (scenario_direct_code, 2),
]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--seed", type=int, default=42)
    ap.add_argument("--rounds", type=int, default=40,
                    help="how many passes over the weighted scenario set")
    args = ap.parse_args()

    rng = random.Random(args.seed)
    rows = []
    for _ in range(args.rounds):
        for fn, weight in SCENARIOS:
            for _ in range(weight):
                conv = fn(rng)
                if isinstance(conv, list):       # plain conversation
                    conv = {"messages": conv}
                rows.append(conv)
    rng.shuffle(rows)
    parent = os.path.dirname(os.path.abspath(args.out))
    os.makedirs(parent, exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as f:
        for r in rows:
            f.write(json.dumps(r, ensure_ascii=False) + "\n")
    print(f"wrote {len(rows)} conversations to {args.out}", file=sys.stderr)


if __name__ == "__main__":
    main()
