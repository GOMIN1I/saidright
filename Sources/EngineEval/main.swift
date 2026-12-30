// Runs the app's own speech engine over a list of recordings and writes what it heard.
//
//   swift run -c release EngineEval <model.gguf> <items.json> <results.json> [language,language]
//
// items.json: [{"id", "lang", "path", "ref", …}], 16 kHz mono WAV files. Every item is written
// back with "hyp" (the text), "t" (seconds after a stop) and "live" (seconds after a stop when
// the earlier pieces were recognised while speaking). Score with scripts/compare-asr.py's rules.
//
//   swift run -c release EngineEval --guard <rows.json> <results.json>
//
// rows.json comes from scripts/eval-editing.py. Every edit is replaced by what the app would
// deliver after its own checks (a rejected edit leaves the transcript); "rejected" says so.
import Foundation
import SaidrightCore
import SaidrightSpeech

let arguments = CommandLine.arguments
// Hidden helper: how many ordinary sentences would be sent to the layout model.
if arguments.count == 3, arguments[1] == "--lists" {
    let items = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: arguments[2]))) as? [[String: Any]] ?? []
    let texts = items.compactMap { ($0["hyp"] ?? $0["text"]) as? String }
    let asked = texts.filter(SmartStructure.worthAsking)
    print("\(asked.count) of \(texts.count) texts ask for a layout")
    asked.prefix(12).forEach { print("  ", $0.prefix(170)) }
    exit(0)
}
if arguments.count == 4, arguments[1] == "--guard" {
    guard let data = FileManager.default.contents(atPath: arguments[2]), var rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { print("cannot read rows"); exit(2) }
    let levels: [String: CleanupLevel] = ["Как сказано": .light, "Сообщение": .correct, "Промпт": .rewrite]
    var rejected = 0
    for index in rows.indices {
        guard let text = rows[index]["text"] as? String else { continue }
        let (output, refused) = TextPipeline.afterChecks(answer: rows[index]["edited"] as? String ?? "", raw: text, level: levels[rows[index]["mode"] as? String ?? ""] ?? .correct)
        rejected += refused ? 1 : 0
        rows[index]["edited"] = output
        rows[index]["rejected"] = refused
    }
    try JSONSerialization.data(withJSONObject: rows).write(to: URL(fileURLWithPath: arguments[3]))
    print("\(rejected) of \(rows.count) edits rejected")
    exit(0)
}
guard arguments.count >= 4 else { print("usage: EngineEval <model.gguf> <items.json> <results.json> [languages]"); exit(2) }
let model = URL(fileURLWithPath: arguments[1])
let forced = arguments.count > 4 ? arguments[4].split(separator: ",").map(String.init) : nil
guard let data = FileManager.default.contents(atPath: arguments[2]), var items = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { print("cannot read items"); exit(2) }

let engine = NativeEngine(speechDetector: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources/silero-vad.bin").standardizedFileURL)
var started = Date()
try await engine.prepare(model: model)
print(String(format: "model ready in %.2f s", Date().timeIntervalSince(started)))
var different = 0
for index in items.indices {
    guard let path = items[index]["path"] as? String else { continue }
    let url = URL(fileURLWithPath: path)
    let language = items[index]["lang"] as? String ?? "mixed"
    let languages = forced ?? (["mixed", "ru", "en"].contains(language) ? ["ru", "en"] : [language])
    let whole = try await engine.transcribe(url, languages: languages, model: model)
    try await engine.recognizeAhead(url, languages: languages, model: model)
    let rest = try await engine.transcribe(url, languages: languages, model: model)
    if rest.text != whole.text { different += 1 }
    items[index]["hyp"] = whole.text
    items[index]["t"] = whole.seconds
    items[index]["live"] = rest.seconds
}
try JSONSerialization.data(withJSONObject: items).write(to: URL(fileURLWithPath: arguments[3]))
let live = items.compactMap { $0["live"] as? Double }.sorted()
if !live.isEmpty { print(String(format: "%d recordings; wait after the stop: median %.2f s, 90%% under %.2f s, longest %.2f s; %d differ when recognised while speaking", live.count, live[live.count / 2], live[live.count * 9 / 10], live[live.count - 1], different)) }
var usage = rusage_info_v4()
let result = withUnsafeMutablePointer(to: &usage) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) } }
if result == 0 { print("memory with the model file \(usage.ri_resident_size / 1_000_000) MB; without it \(usage.ri_phys_footprint / 1_000_000) MB, highest \(usage.ri_lifetime_max_phys_footprint / 1_000_000) MB") }
