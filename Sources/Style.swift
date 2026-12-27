import SwiftUI

/// Noir, blanc, et leurs transparences. Aucune autre couleur dans l'appli.
enum Theme {
    static let ink = dynamic(light: .black, dark: .white)
    static let paper = dynamic(light: .white, dark: .black)
    static let soft = ink.opacity(0.55)
    static let line = ink.opacity(0.12)
    static let fill = ink.opacity(0.05)

    private static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light })
    }
}

struct SolidButton: ButtonStyle {
    var filled = true
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium)).lineLimit(1).fixedSize()
            .padding(.horizontal, 12).frame(height: 28)
            .foregroundStyle(filled ? Theme.paper : Theme.ink)
            .background(filled ? Theme.ink : .clear, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(filled ? .clear : Theme.ink.opacity(0.25)))
            .opacity(!enabled ? 0.3 : configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

struct IconButton: View {
    var title: String, symbol: String
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12)).frame(width: 26, height: 26)
                .background(hover ? Theme.line : .clear, in: RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).foregroundStyle(hover ? Theme.ink : Theme.soft).onHover { hover = $0 }.help(title).accessibilityLabel(title)
    }
}

struct InkToggle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            Capsule().fill(configuration.isOn ? Theme.ink : Theme.ink.opacity(0.18)).frame(width: 36, height: 21)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle().fill(Theme.paper).padding(2.5)
                }
        }
        .buttonStyle(.plain).animation(.easeOut(duration: 0.12), value: configuration.isOn)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

/// Choix entre deux ou trois options courtes.
struct Segments<T: Hashable>: View {
    var options: [(T, String)]
    @Binding var selection: T
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, label in
                Button { selection = value } label: {
                    Text(label).font(.system(size: 12, weight: .medium)).padding(.horizontal, 12).frame(height: 24)
                        .foregroundStyle(selection == value ? Theme.paper : Theme.ink)
                        .background(selection == value ? Theme.ink : .clear, in: RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(selection == value ? .isSelected : [])
            }
        }.padding(2).background(Theme.fill, in: RoundedRectangle(cornerRadius: 8))
    }
}

struct Row<Control: View>: View {
    var title: String
    var detail: String?
    @ViewBuilder var control: Control
    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium))
                if let detail { Text(detail).font(.system(size: 12)).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 0)
            control
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
    }
}

struct SectionTitle: View {
    var text: String
    var body: some View { Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.soft).padding(.top, 26).padding(.bottom, 4) }
}

struct Page<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 26, weight: .bold)).padding(.bottom, 14)
                content
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 36).padding(.top, 40).padding(.bottom, 32)
        }
    }
}

struct Field: View {
    var prompt: String
    @Binding var text: String
    var body: some View {
        TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(Theme.soft)).textFieldStyle(.plain).font(.system(size: 13)).padding(.horizontal, 10).frame(height: 30)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.ink.opacity(0.25)))
    }
}

struct LogoView: View {
    @ObservedObject var store: Store
    var size: CGFloat
    var body: some View {
        Image(nsImage: store.logoImage(size: size)).resizable().frame(width: size, height: size).accessibilityHidden(true)
    }
}
