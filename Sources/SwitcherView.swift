import AppKit
import SwiftUI

// The switcher list. scripts/make-demo.swift draws SwitcherList as well, so the
// README animation always shows the real rows.

final class SwitcherModel: ObservableObject {
    @Published var items: [WinItem] = []
    @Published var selected = 0
}

let rowHeight: CGFloat = 36
let listPadding: CGFloat = 8

struct SwitcherView: View {
    @ObservedObject var model: SwitcherModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                SwitcherList(items: model.items, selected: model.selected)
            }
            .onChange(of: model.selected) { _, i in proxy.scrollTo(i) }
            .onChange(of: model.items.map(\.wid)) { _, _ in proxy.scrollTo(model.selected) }
        }
    }
}

struct SwitcherList: View {
    let items: [WinItem]
    let selected: Int

    var body: some View {
        VStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { i in
                SwitcherRow(item: items[i], selected: i == selected).id(i)
            }
        }
        .padding(listPadding)
    }
}

struct SwitcherRow: View {
    let item: WinItem
    let selected: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: item.icon).resizable().frame(width: 24, height: 24)
            Text(item.title).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 12)
            if item.minimized { Image(systemName: "minus.circle").opacity(0.6) }
            Text(item.tab != nil ? "Tab · \(item.appName)" : item.appName).lineLimit(1).opacity(0.6)
        }
        .font(.system(size: 13))
        .foregroundStyle(selected ? Color.white : Color.primary)
        .padding(.horizontal, 10)
        .frame(height: rowHeight)
        .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.accentColor : Color.clear))
    }
}
