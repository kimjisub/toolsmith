import SwiftUI
import ToolsmithKit

/// The charge limit, whoever enforces it: what the battery is doing now (charging, held, discharging
/// or topping up), the level against the limit, the limits to pick from, and the two one-offs
/// (discharge to the limit, charge to 100% once). Shown in the settings, the menu bar panel and the
/// monitor's battery details.
struct ChargeControls: View {
    @ObservedObject var charge: ChargeController
    var tint: Color = Brand.lavender
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? Space.s : Space.m) {
            if let snapshot = charge.snapshot {
                ChargeStateView(snapshot: snapshot, tint: tint, compact: compact,
                                error: charge.error,
                                onLimit: { charge.setLimit($0 >= 100 ? nil : $0) },
                                onDischarge: { charge.setDischarging($0) },
                                onTopUp: { charge.setToppingUp($0) })
            }
        }
        .task {
            // macOS's limit can also change in System Settings, and a top-up ends by itself.
            while !Task.isCancelled {
                charge.refresh()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }
}

/// The charge state drawn from a snapshot alone, so a development build can draw any state.
struct ChargeStateView: View {
    let snapshot: ChargeSnapshot
    var tint: Color = Brand.lavender
    var compact = false
    var error: String?
    let onLimit: (Int) -> Void
    let onDischarge: (Bool) -> Void
    let onTopUp: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? Space.s : Space.m) {
            if let conflict = ChargeSummary.conflict(snapshot.conflicts) {
                Notice(text: conflict)
            }
            header
            ChargeGauge(level: snapshot.level, limit: snapshot.activity == .toppingUp ? nil : snapshot.limit,
                        resume: snapshot.activity == .toppingUp ? nil : snapshot.resumeLevel, tint: color)
            if snapshot.abilities.canHold || snapshot.abilities.canDischarge {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Limit").font(.role(.detail)).foregroundStyle(Ink.tertiary)
                    LimitEditor(limit: snapshot.limit, tint: tint, onSet: onLimit)
                }
            }
            actions
            if snapshot.conflicts.isEmpty {
                Text(ChargeSummary.explanation(snapshot)).font(.role(.detail)).foregroundStyle(Ink.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let error {
                Text(error).font(.role(.detail)).foregroundStyle(Status.warning).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: Space.m) {
            IconTile(symbol: Self.symbol(snapshot.activity), color: color, size: compact ? IconSize.tile : IconSize.tileLarge)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(ChargeSummary.headline(snapshot)).font(.role(compact ? .body : .emphasis, weight: .semibold)).lineLimit(1)
                Text(subline).font(.role(.detail)).foregroundStyle(Ink.tertiary).lineLimit(1)
            }
            Spacer(minLength: Space.s)
            if let percent = snapshot.percent {
                VStack(alignment: .trailing, spacing: Space.xs) {
                    Text(verbatim: "\(percent)%").font(.role(compact ? .heading : .title, weight: .semibold, design: .rounded)).monospacedDigit()
                    if let watts = flowText {
                        Text(watts).font(.role(.caption, design: .rounded)).foregroundStyle(Ink.tertiary).monospacedDigit()
                    }
                }
            }
        }
    }

    /// The limit and the adapter, in one sentence per case so each language orders its words.
    private var subline: String {
        switch (snapshot.limit, snapshot.onAdapter) {
        case (let limit?, true): return String(localized: "Limit \(limit)% · Adapter connected")
        case (let limit?, false): return String(localized: "Limit \(limit)% · Adapter not connected")
        case (nil, true): return String(localized: "No limit · Adapter connected")
        case (nil, false): return String(localized: "No limit · Adapter not connected")
        }
    }

    /// Watts in or out of the battery: what tells holding (about 0) from charging and discharging.
    private var flowText: String? {
        guard let watts = snapshot.batteryWatts, watts.isFinite else { return nil }
        let size = MonitorText.watts(abs(watts))
        if watts > 0.3 { return String(localized: "Battery +\(size)") }
        if watts < -0.3 { return String(localized: "Battery −\(size)") }
        return String(localized: "Battery idle")
    }

    @ViewBuilder private var actions: some View {
        if snapshot.onAdapter && snapshot.limit != nil && snapshot.conflicts.isEmpty {
            ChargeModeBar(snapshot: snapshot, onDischarge: onDischarge, onTopUp: onTopUp)
        }
    }

    private var color: Color {
        switch snapshot.activity {
        case .charging, .toppingUp: return Status.success
        case .holding: return tint
        case .discharging: return Status.warning
        case .onBattery: return Tile.gray
        }
    }

    static func symbol(_ activity: ChargeActivity) -> String {
        switch activity {
        case .charging: return "battery.100.bolt"
        case .holding: return "powerplug.fill"
        case .discharging: return "arrow.down.to.line"
        case .toppingUp: return "bolt.fill"
        case .onBattery: return "battery.75"
        }
    }
}

/// The battery as a bar, with the limit marked, the sailing range below it and the part above it set apart.
struct ChargeGauge: View {
    let level: Double?
    let limit: Int?
    /// Where charging starts again: the sailing range is drawn between it and the limit.
    var resume: Int?
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let shape = RoundedRectangle(cornerRadius: Radius.xs, style: .continuous)
            ZStack(alignment: .leading) {
                shape.fill(Fill.control)
                if let limit {
                    // Above the limit: the room the battery is kept out of.
                    Rectangle().fill(Fill.control)
                        .frame(width: width * CGFloat(100 - limit) / 100)
                        .offset(x: width * CGFloat(limit) / 100)
                }
                if let limit, let resume, resume < limit {
                    // The sailing range: the battery may sit anywhere here without charging.
                    Rectangle().fill(Tint.wash(tint))
                        .frame(width: width * CGFloat(limit - resume) / 100)
                        .offset(x: width * CGFloat(resume) / 100)
                }
                if let level {
                    shape.fill(LinearGradient(colors: [Tint.strong(tint), tint], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(4, width * CGFloat(min(max(level, 0), 100)) / 100))
                }
                if let limit {
                    Capsule().fill(Ink.secondary)
                        .frame(width: 2, height: proxy.size.height + 6)
                        .offset(x: width * CGFloat(limit) / 100 - 1)
                }
            }
            .clipShape(Rectangle().inset(by: -4))
        }
        .frame(height: 10)
        .padding(.vertical, Space.xs)
    }
}

/// The limits as a row of choices; 100 reads as "None".
/// The limit, set by dragging or by typing a number. 100 means no limit. The helper hears only the
/// value the drag ends on, not every step on the way.
struct LimitEditor: View {
    let limit: Int?
    let tint: Color
    let onSet: (Int) -> Void

    @State private var draft: Int?
    @State private var text = ""
    @FocusState private var typing: Bool

    private var shown: Int { draft ?? limit ?? 100 }

    var body: some View {
        HStack(spacing: Space.m) {
            TrackSlider(value: Double(shown), range: Double(ChargeLimit.range.lowerBound)...Double(ChargeLimit.range.upperBound), fill: tint,
                        onChange: { draft = Int($0.rounded()) },
                        onCommit: { if let draft { commit(draft) } })
            HStack(spacing: Space.xs) {
                TextField(String(localized: "Limit"), text: $text)
                    .textFieldStyle(.roundedBorder)
                    .font(.role(.secondary).monospacedDigit())
                    .multilineTextAlignment(.trailing)
                    .frame(width: Space.huge)
                    .focused($typing)
                    .onSubmit { typed() }
                Text(verbatim: "%").font(.role(.detail)).foregroundStyle(Ink.tertiary)
            }
            .fixedSize()
        }
        .onAppear {
            text = "\(shown)"
            // The window would otherwise put the cursor here as it opens; typing starts with a click.
            DispatchQueue.main.async { typing = false }
        }
        .onChange(of: shown) { if !typing { text = "\(shown)" } }
        .onChange(of: typing) { if !typing { typed() } }
        .onChange(of: limit) { draft = nil }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Limit"))
        .help(Text("Charging stops at this level. 100 means no limit."))
    }

    private func typed() {
        guard let value = Int(text.trimmingCharacters(in: .whitespaces)) else { text = "\(shown)"; return }
        let clamped = min(max(value, ChargeLimit.range.lowerBound), ChargeLimit.range.upperBound)
        text = "\(clamped)"
        if clamped != (limit ?? 100) { commit(clamped) }
    }

    private func commit(_ value: Int) {
        draft = value
        onSet(value)
    }
}

/// What the battery does right now, one tap away: charge to 100% once, follow the limit, or run
/// down to the limit on the adapter. A choice that would end at once (discharging at or below the
/// limit, charging a full battery) is greyed out.
struct ChargeModeBar: View {
    let snapshot: ChargeSnapshot
    let onDischarge: (Bool) -> Void
    let onTopUp: (Bool) -> Void

    private enum Mode: CaseIterable { case charge, limit, discharge }

    private var current: Mode {
        switch snapshot.activity {
        case .toppingUp: return .charge
        case .discharging: return .discharge
        default: return .limit
        }
    }

    var body: some View {
        HStack(spacing: Space.s) {
            ForEach(Mode.allCases, id: \.self) { mode in
                ActionChip(title: title(mode), symbol: symbol(mode), on: mode == current, tint: tint(mode)) { pick(mode) }
                    .disabled(!enabled(mode))
                    .opacity(enabled(mode) ? 1 : 0.4)
                    .help(Text(hint(mode)))
            }
        }
    }

    private func title(_ mode: Mode) -> String {
        switch mode {
        case .charge: return String(localized: "Charge to 100%")
        case .limit: return String(localized: "Hold \(snapshot.limit ?? 100)%")
        case .discharge: return String(localized: "Discharge")
        }
    }

    private func symbol(_ mode: Mode) -> String {
        switch mode {
        case .charge: return "bolt.fill"
        case .limit: return "pause.fill"
        case .discharge: return "arrow.down.to.line"
        }
    }

    private func tint(_ mode: Mode) -> Color {
        switch mode {
        case .charge: return Status.success
        case .limit: return Brand.lavender
        case .discharge: return Status.warning
        }
    }

    private func hint(_ mode: Mode) -> String {
        let limit = snapshot.limit ?? 100
        switch mode {
        case .charge: return String(localized: "Charge to 100% now; the limit comes back when the adapter comes off.")
        case .limit: return String(localized: "Follow the limit: charge up to \(limit)% and keep it there.")
        case .discharge:
            guard snapshot.abilities.canDischarge else { return String(localized: "This Mac can’t run from the battery while plugged in.") }
            return snapshot.heldAboveLimit || current == .discharge
                ? String(localized: "Run the Mac from the battery down to \(limit)%, then hold there.")
                : String(localized: "The battery is already at or below \(limit)%.")
        }
    }

    private func enabled(_ mode: Mode) -> Bool {
        if mode == current { return true }
        switch mode {
        case .charge: return snapshot.canTopUp
        case .limit: return true
        case .discharge: return snapshot.canDischarge
        }
    }

    private func pick(_ mode: Mode) {
        guard mode != current else { return }
        switch mode {
        case .charge: onTopUp(true)
        case .discharge: onDischarge(true)
        case .limit: current == .charge ? onTopUp(false) : onDischarge(false)
        }
    }
}
