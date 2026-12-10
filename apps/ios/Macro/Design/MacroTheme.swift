import SwiftUI

enum MacroTheme {
    static let background = Color("EmeraldBackground")
    static let backgroundEnd = Color("EmeraldDepth")
    static let primary = Color("TextPrimary")
    static let secondary = Color("TextSecondary")
    static let muted = Color("TextMuted")
    static let accent = Color("AccentColor")
    static let panel = Color("PanelBackground")
    static let track = Color("ProgressTrack")
    static let actionInk = Color("ActionInk")
    static let actionStart = Color("ActionStart")
    static let actionEnd = Color("ActionEnd")
    static let separator = Color.white.opacity(0.07)
}

struct EmeraldBackground: View {
    var body: some View {
        LinearGradient(colors: [Color("EmeraldTop"), MacroTheme.background, MacroTheme.backgroundEnd], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
    }
}

struct GlassSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var radius: CGFloat = 24
    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(MacroTheme.panel, in: .rect(cornerRadius: radius))
                .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(.white.opacity(0.12)))
        } else {
            content
                .background(MacroTheme.background.opacity(0.45), in: .rect(cornerRadius: radius))
                .glassEffect(.clear.tint(MacroTheme.background.opacity(0.65)), in: .rect(cornerRadius: radius))
        }
    }
}

extension View {
    func macroGlass(radius: CGFloat = 24) -> some View { modifier(GlassSurface(radius: radius)) }
    func macroPage() -> some View {
        background(EmeraldBackground())
            .font(MacroTypography.text(16))
            .foregroundStyle(MacroTheme.primary)
            .tint(MacroTheme.accent)
            .toolbarBackground(.hidden, for: .navigationBar)
    }
    func macroPanel(radius: CGFloat = 16) -> some View {
        background(LinearGradient(colors: [MacroTheme.panel, MacroTheme.panel.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(.white.opacity(0.12)))
    }
    func macroForm() -> some View {
        scrollContentBackground(.hidden)
            .listSectionSpacing(20)
            .macroPage()
    }
}

struct MacroWordmark: View {
    var body: some View {
        Text("MACRO")
            .font(MacroTypography.text(12, weight: .semibold, relativeTo: .caption))
            .foregroundStyle(MacroTheme.primary.opacity(0.8))
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }
}

struct MacroNumbers: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var nutrition: Nutrition
    var stacked = true
    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            nutrient(nutrition.proteinG, label: "P")
            nutrient(nutrition.fatG, label: "F")
            nutrient(nutrition.carbsG, label: "C")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Protein \(nutrition.proteinG.nutrientText) grams, fat \(nutrition.fatG.nutrientText) grams, carbs \(nutrition.carbsG.nutrientText) grams")
    }

    private func nutrient(_ value: Double, label: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(Text(value.nutrientText).foregroundStyle(MacroTheme.accent))\(Text(stacked ? " g" : " g \(label)").foregroundStyle(MacroTheme.secondary))")
                .font(MacroTypography.mono(12, weight: .medium))
                .fixedSize(horizontal: true, vertical: false)
            if stacked {
                Text(label).font(MacroTypography.mono(11)).foregroundStyle(MacroTheme.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ErrorLabel: View {
    var message: String
    var body: some View {
        Label(message, systemImage: "exclamationmark.circle")
            .font(MacroTypography.text(14))
            .foregroundStyle(MacroTheme.primary)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.08), in: .rect(cornerRadius: 8))
            .accessibilityIdentifier("errorMessage")
    }
}

struct MacroHeader: View {
    var previousLabel: String
    var nextLabel: String
    var nextDisabled = false
    var previous: () -> Void
    var next: () -> Void

    var body: some View {
        HStack {
            Button(action: previous) { Image("ChevronLeft").frame(width: 44, height: 44).contentShape(Rectangle()) }
                .accessibilityLabel(previousLabel)
            MacroWordmark()
            Button(action: next) { Image("ChevronRight").frame(width: 44, height: 44).contentShape(Rectangle()) }
                .accessibilityLabel(nextLabel)
                .disabled(nextDisabled)
                .opacity(nextDisabled ? 0.3 : 1)
        }
        .buttonStyle(.plain)
        .foregroundStyle(MacroTheme.secondary)
    }
}

struct SectionCaption: View {
    var title: String
    var body: some View {
        Text(title.uppercased())
            .font(MacroTypography.text(11, weight: .semibold, relativeTo: .caption2))
            .foregroundStyle(MacroTheme.muted)
    }
}

struct PrimaryActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(MacroTypography.text(16, weight: .semibold))
            .foregroundStyle(MacroTheme.actionInk)
            .frame(minHeight: 56)
            .contentShape(.capsule)
            .background(LinearGradient(colors: [MacroTheme.actionStart, MacroTheme.actionEnd], startPoint: .leading, endPoint: .trailing), in: .capsule)
            .overlay(Capsule().strokeBorder(MacroTheme.accent.opacity(0.35)))
            .opacity(configuration.isPressed ? 0.78 : 1)
            .shadow(color: MacroTheme.actionStart.opacity(0.18), radius: 14, y: 5)
    }
}

struct DecimalInput: View {
    var title: String
    @Binding var value: Double
    @State private var text = ""
    @State private var selection: TextSelection?
    @FocusState private var focused: Bool

    var body: some View {
        TextField(title, text: $text, selection: $selection, prompt: Text("0"))
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .focused($focused)
            .onAppear { synchronize() }
            .onChange(of: value) { _, _ in if !focused { synchronize() } }
            .onChange(of: focused) { _, focused in
                if focused { selection = TextSelection(range: text.startIndex..<text.endIndex) }
                else if value >= 0 { synchronize() }
            }
            .onChange(of: text) { _, text in
                guard focused else { return }
                let strategy = FloatingPointParseStrategy(format: FloatingPointFormatStyle<Double>.number.locale(.current), lenient: false)
                let parsed = text.isEmpty ? 0 : (try? strategy.parse(text)) ?? -1
                value = parsed.isFinite ? parsed : -1
            }
    }

    private func synchronize() {
        text = value == 0 ? "" : value.formatted(.number.grouping(.never).precision(.fractionLength(0...2)))
    }
}
