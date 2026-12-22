import Foundation

typealias Status = WidgetCheck.Status
let target = WidgetCheck(name: "Test", appID: "test.app", widgetID: "test.app.widget",
                         directory: URL(fileURLWithPath: "/Test User/Applications"))
let record = "    test.app.widget(1.0)\tUUID\tDATE\t\(target.widget.path)\n (1 plug-in)\n"
precondition(target.parse(record) == .present && target.parse("+" + record) == .present)
precondition(target.parse("-" + record) == .disabled)
for mark in ["!", "=", "?"] { precondition(target.parse(mark + record) == .otherSelection) }
precondition(target.parse(record.replacingOccurrences(of: "/Test User", with: "/Other")) == .otherSelection)
precondition(target.parse("  (no matches)\n") == .missing)
for reply in [nil, "", "error", "test.app.widget", "failure: (no matches)"] {
    precondition(target.parse(reply) == .unavailable)
}

func expect(_ replies: [Status], _ result: Status, _ events: [String], valid: Bool = true) {
    var pending = replies, calls: [String] = []
    let status = WidgetCheck.repair(
        query: { pending.removeFirst() },
        validate: { calls.append("verify"); return valid },
        registerApp: { calls.append("host") },
        registerWidget: { calls.append("widget") }
    )
    precondition(status == result && pending.isEmpty && calls == events)
}
for state in [Status.disabled, .otherSelection, .present, .unavailable] {
    expect([state], state, [])
    expect([.missing, state], state, ["verify"])
    expect([.missing, .missing, state], state, ["verify", "host"])
}
expect([.missing], .invalidBundle, ["verify"], valid: false)
for state in [Status.present, .missing, .unavailable] {
    expect([.missing, .missing, .missing, state], state, ["verify", "host", "widget"])
}
func schedule(_ replies: [Status], _ delays: [TimeInterval]) {
    var pending = replies, waits: [TimeInterval] = []
    let status = WidgetCheck.atLogin(check: { pending.removeFirst() }, wait: { waits.append($0) })
    precondition(status == replies.last && pending.isEmpty && waits == delays)
}
schedule([.present, .present], [6])
schedule([.present, .missing, .present], [6, 12])
schedule([.unavailable, .unavailable, .unavailable], [6, 12])
schedule([.disabled], [])
schedule([.invalidBundle], [])
print("PASS login discovery, user choices, registration races and bounded retries")
