import SwiftUI

/// One checklist line: a symbol (or a spinner while checking), the title and an optional detail.
/// The words always state the result, so the mark's color is never the only cue.
struct StatusLineView: View {
    let line: AlertsLogic.StatusLine

    @ScaledMetric(relativeTo: .body) private var markWidth: CGFloat = 24
    @ScaledMetric(relativeTo: .body) private var gap: CGFloat = 10

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: gap) {
            mark
                .frame(width: markWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(line.title)
                    .font(.body)
                    .foregroundStyle(Palette.ink)
                if let detail = line.detail {
                    Text(detail)
                        .font(Typo.caption)
                        .foregroundStyle(Palette.ink2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var mark: some View {
        if let symbol = line.mark.symbol {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(line.mark == .ok ? Palette.signal : line.mark == .problem ? Palette.ink : Palette.ink2)
        } else {
            ProgressView()
                .controlSize(.small)
                .tint(Palette.ink2)
        }
    }
}

#Preview {
    List {
        StatusLineView(line: .init(id: "a", mark: .ok, title: "Notifications allowed"))
        StatusLineView(line: .init(id: "b", mark: .checking, title: "Checking registration…"))
        StatusLineView(line: .init(id: "c", mark: .problem, title: "Alerts not delivering", detail: "Apple refused the last alert. Send a test to check."))
        StatusLineView(line: .init(id: "d", mark: .unknown, title: "Delivery not checked yet"))
    }
    .scrollContentBackground(.hidden)
    .background(Palette.paper)
}
