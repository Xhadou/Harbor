import HarborKit
import SwiftUI

/// The filters beside the Table: a group for whatever tells the sources apart, each choice with its count.
struct PickerFilters: View {
    let model: AppModel
    let state: PickerState
    /// Over the list: folded until asked for.
    let flat: Bool
    let change: (Bool) -> Void

    var body: some View {
        if !state.all.isEmpty {
            let names = Dictionary(state.all.map { ($0.addonKey, $0.addonName) }) { a, _ in a }
            VStack(alignment: .leading, spacing: 14) {
                if !flat { Rectangle().fill(Theme.ink.opacity(0.06)).frame(height: 1) }
                // Folded, the row that unfolds them stays where it was pressed.
                if flat { row; if state.filtersOpen { groups(names) } } else { groups(names); row }
            }
            .transition(.opacity)
        }
    }

    private func groups(_ names: [String: String]) -> some View {
        ForEach(state.groups.main + (state.moreOpen ? state.groups.more : [])) { g in group(g, names).transition(.opacity) }
    }

    private var row: some View {
        HStack(spacing: flat ? 14 : 6) {
            if flat { fold }
            let can = state.canCachedOnly || state.cachedOnly
            HStack(spacing: 10) {
                WhiteSwitch(on: state.cachedOnly, flip: flip).scaleEffect(0.8).frame(width: 34, height: 20)
                Text(tr("Cached only")).font(Typeface.body.weight(.medium)).foregroundStyle(Theme.inkMuted)
            }
            .contentShape(Rectangle()).onTapGesture(perform: flip)
            .disabled(!can).opacity(can ? 1 : 0.4)
            .spot("cached", on: can, press: flip)
            Spacer(minLength: 8)
            if !state.filters.isEmpty || state.cachedOnly { quiet("clear", tr("Clear"), clear).transition(.opacity) }
            if !flat || state.filtersOpen, !state.groups.more.isEmpty, !state.groups.more.contains(where: { state.filters[$0.key] != nil }) {
                quiet("more", state.moreOpen ? tr("Fewer filters") : tr("More filters")) {
                    withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { state.moreOpen.toggle() }
                }
            }
        }
        .padding(.top, 2)
    }

    private func group(_ g: SourceTable.Group, _ names: [String: String]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(PickerWords.group(g.key)).font(Typeface.caption.weight(.medium)).foregroundStyle(Theme.inkSubtle)
            Flow(spacing: 5) {
                choice(g, nil, g.key == .release || g.key == .addon ? tr("All") : tr("Any"), count: nil)
                ForEach(g.options, id: \.value) { o in choice(g, o.value, PickerWords.choice(g.key, o.value, names: names), count: o.count) }
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel(PickerWords.group(g.key))
    }

    private func choice(_ g: SourceTable.Group, _ value: String?, _ label: String, count: Int?) -> some View {
        let on = state.filters[g.key] == value, dead = count == 0 && !on
        let press = { state.filters[g.key] = value; change(true) }
        return Button(action: press) {
            HStack(spacing: 5) {
                Text(label).lineLimit(1)
                if let count { Text("\(count)").monospacedDigit().foregroundStyle(on ? Theme.canvas.opacity(0.6) : Theme.inkSubtle) }
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(on ? Theme.canvas : Theme.ink)
            .padding(.horizontal, 10).frame(height: 26)
            .background(on ? Theme.ink : Theme.fillWell, in: .rect(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(dead).opacity(dead ? 0.4 : 1)
        .accessibilityAddTraits(on ? .isSelected : [])
        .spot("f:\(g.key.rawValue):\(value ?? "")", on: !dead, radius: 11, press: press)
    }

    private var fold: some View {
        let press = { withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { state.filtersOpen.toggle() } }
        return Button(action: press) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.forward").rotationEffect(.degrees(state.filtersOpen ? 90 : 0)).imageScale(.small)
                Text(state.filtersOpen ? tr("Hide") : tr("Filters"))
                if !state.filters.isEmpty { Text("\(state.filters.count)").monospacedDigit().foregroundStyle(Theme.inkSubtle) }
            }
        }
        .buttonStyle(PillButton()).accessibilityLabel(tr("Filters"))
        .spot("fold", radius: 19, press: press)
    }

    private func quiet(_ id: String, _ label: String, _ press: @escaping () -> Void) -> some View {
        Button(action: press) { Text(label).font(.system(size: 12.5, weight: .medium)).padding(.horizontal, 8).frame(height: 28).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(Theme.inkMuted)
            .spot(id, press: press)
    }

    private func flip() { state.cachedOnly.toggle(); change(true) }
    private func clear() { state.filters = [:]; state.cachedOnly = false; change(true) }
}
