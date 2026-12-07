import SwiftUI

struct LibraryPeriodPicker: View {
    let months: [PhotoMonth]
    let onApply: (LibraryPeriod) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var year: String?
    @State private var monthID: String?
    @State private var choosingYear = false

    init(months: [PhotoMonth], selection: LibraryPeriod, onApply: @escaping (LibraryPeriod) -> Void) {
        self.months = months
        self.onApply = onApply
        switch selection {
        case .all: _year = State(initialValue: nil); _monthID = State(initialValue: nil)
        case .year(let value): _year = State(initialValue: value); _monthID = State(initialValue: nil)
        case .month(let id):
            _year = State(initialValue: months.first(where: { $0.id == id })?.year)
            _monthID = State(initialValue: id)
        }
    }

    private var years: [String] {
        months.reduce(into: []) { if !$0.contains($1.year) { $0.append($1.year) } }
    }
    private var selected: LibraryPeriod {
        if let monthID { return .month(monthID) }
        if let year { return .year(year) }
        return .all
    }

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                Text("Choose period").font(TidyFonts.display(24)).accessibilityAddTraits(.isHeader)
                HStack {
                    Spacer()
                    GlassIconButton(glyph: "xmark", label: "Close") { dismiss() }
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Year").font(TidyFonts.ui(15, weight: 600)).foregroundStyle(TidyTheme.muted)
                    Button {
                        choosingYear.toggle()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "calendar").font(.system(size: 19, weight: .medium))
                            Text(year ?? "All years").font(TidyFonts.ui(17, weight: 600))
                            Spacer()
                            Image(systemName: choosingYear ? "chevron.up" : "chevron.down")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(TidyTheme.ink)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 52)
                        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 18))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Year")
                    .accessibilityValue(year ?? "All years")
                    .accessibilityIdentifier("tidy.period.year")
                    if choosingYear {
                        VStack(spacing: 0) {
                            yearOption(nil)
                            ForEach(years, id: \.self) { value in
                                Divider().padding(.horizontal, 16)
                                yearOption(value)
                            }
                        }
                        .background(TidyTheme.card, in: .rect(cornerRadius: 18))
                    }
                    if let year {
                        Text("Month").font(TidyFonts.ui(15, weight: 600)).foregroundStyle(TidyTheme.muted)
                        choice("All months", active: monthID == nil, identifier: "tidy.period.allMonths") { monthID = nil }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                            ForEach(months.filter { $0.year == year }.reversed()) { month in
                                choice(month.date?.formatted(.dateTime.month(.abbreviated)) ?? "Undated", active: monthID == month.id, identifier: "tidy.period.month.\(month.id)") {
                                    monthID = month.id
                                }
                            }
                        }
                    } else {
                        Text("Show photos from every year in your library.")
                            .font(TidyFonts.ui(15)).foregroundStyle(TidyTheme.muted)
                    }
                    Text("\(selected.filter(months).reduce(0) { $0 + $1.photos.count }) photos in this period")
                        .font(TidyFonts.ui(14)).foregroundStyle(TidyTheme.muted)
                        .accessibilityIdentifier("tidy.period.count")
                }
                .padding(.vertical, 4)
            }
            PrimaryAction(title: "Show photos") { onApply(selected) }
                .accessibilityIdentifier("tidy.period.apply")
            Button("Reset filter") { year = nil; monthID = nil; choosingYear = false }
                .font(TidyFonts.ui(16, weight: 600))
                .frame(minHeight: 44)
                .buttonStyle(.plain)
                .accessibilityIdentifier("tidy.period.reset")
        }
        .padding(20)
        .foregroundStyle(TidyTheme.ink)
        .presentationDetents([.large])
        .presentationBackground(TidyTheme.canvas)
        .presentationDragIndicator(.visible)
    }

    private func yearOption(_ value: String?) -> some View {
        Button {
            year = value
            monthID = nil
            choosingYear = false
        } label: {
            HStack {
                Text(value ?? "All years").font(TidyFonts.ui(16, weight: 600))
                Spacer()
                if year == value { Image(systemName: "checkmark").foregroundStyle(TidyTheme.accentInk) }
            }
            .foregroundStyle(TidyTheme.ink)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(year == value ? .isSelected : [])
    }

    private func choice(_ title: String, active: Bool, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(TidyFonts.ui(15, weight: 600))
                .foregroundStyle(active ? .white : TidyTheme.ink)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(active ? TidyTheme.primaryTint : TidyTheme.card, in: .rect(cornerRadius: 14))
                .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }
}
