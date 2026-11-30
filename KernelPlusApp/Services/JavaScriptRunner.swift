import Foundation
import JavaScriptCore

/// Runs a JavaScript snippet in a JavaScriptCore sandbox (no network,
/// no file access) and returns what it printed plus its final value.
/// This gives the local models a Codex-style tool: write code, see it
/// run, continue with the result. A wall-clock timeout reports back
/// instead of hanging the chat; a runaway script can leak its worker
/// thread, so the persona instructs short, self-contained scripts.
enum JavaScriptRunner {
    static func run(_ source: String, timeout: TimeInterval = 5) async -> String {
        await withCheckedContinuation { cont in
            let lock = NSLock()
            var resumed = false
            func resume(_ s: String) {
                lock.lock(); defer { lock.unlock() }
                if !resumed { resumed = true; cont.resume(returning: s) }
            }
            DispatchQueue.global(qos: .userInitiated).async { resume(runSync(source)) }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                resume("（タイムアウト：\(Int(timeout))秒を超えたため中断しました）")
            }
        }
    }

    private static func runSync(_ source: String) -> String {
        guard let ctx = JSContext() else { return "（実行環境を作れませんでした）" }
        var logs: [String] = []
        var errorText: String?
        ctx.exceptionHandler = { _, exc in if let exc { errorText = exc.toString() } }
        let logBlock: @convention(block) (JSValue) -> Void = { v in logs.append(v.toString() ?? "") }
        ctx.setObject(logBlock, forKeyedSubscript: "__kpLog" as NSString)
        ctx.evaluateScript("""
            var console = { log: function(){ __kpLog(Array.prototype.map.call(arguments, function(a){ try { return typeof a === 'object' ? JSON.stringify(a) : String(a); } catch(e) { return String(a); } }).join(' ')); },
                            error: function(){ console.log.apply(null, arguments); },
                            warn: function(){ console.log.apply(null, arguments); } };
            """)
        let result = ctx.evaluateScript(source)
        var out = logs
        if let errorText {
            out.append("エラー: " + errorText)
        } else if let result, !result.isUndefined, !result.isNull {
            out.append("=> " + (result.toString() ?? ""))
        }
        let text = out.joined(separator: "\n")
        return text.isEmpty ? "（出力なし）" : String(text.prefix(4000))
    }
}
