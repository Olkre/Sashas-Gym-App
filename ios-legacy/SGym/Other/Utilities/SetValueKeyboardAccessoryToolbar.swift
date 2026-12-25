import SwiftUI
import UIKit

struct SetValueKeyboardAccessoryToolbar: ToolbarContent {
    let isPresented: Bool
    let options: [String]
    let unit: String
    let behavior: SetValueAccessoryBehavior
    let onSelect: (String) -> Void
    let onDone: () -> Void

    init(
        isPresented: Bool,
        options: [String],
        unit: String,
        behavior: SetValueAccessoryBehavior,
        onSelect: @escaping (String) -> Void,
        onDone: @escaping () -> Void
    ) {
        self.isPresented = isPresented
        self.options = options
        self.unit = unit
        self.behavior = behavior
        self.onSelect = onSelect
        self.onDone = onDone

        // Configure global UIToolbar appearance to be completely transparent
        let toolbarAppearance = UIToolbarAppearance()
        toolbarAppearance.configureWithTransparentBackground()
        toolbarAppearance.shadowColor = .clear
        toolbarAppearance.backgroundColor = .clear

        UIToolbar.appearance().standardAppearance = toolbarAppearance
        UIToolbar.appearance().scrollEdgeAppearance = toolbarAppearance
        UIToolbar.appearance().compactAppearance = toolbarAppearance
    }

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .keyboard) {
            if isPresented {
                HStack(spacing: 8) {
                    ForEach(options, id: \.self) { option in
                        SetValueAccessoryButton(
                            title: option,
                            accessibilityLabel: accessibilityLabel(for: option),
                            width: width(for: option),
                            action: {
                                onSelect(option)
                            }
                        )
                    }

                    Spacer()

                    SetValueAccessoryDoneButton(action: onDone)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 4)
                .padding(.bottom, 12)
                .background(KeyboardAccessoryBackgroundRemover())
            }
        }
    }

    private func accessibilityLabel(for option: String) -> String {
        switch behavior {
        case .replace:
            "\(option) \(unit)"
        case .increment:
            "Add \(option.replacingOccurrences(of: "+", with: "")) \(unit)"
        }
    }

    private func width(for option: String) -> CGFloat {
        option.count > 3 ? 58 : 52
    }
}

private struct SetValueAccessoryButton: View {
    let title: String
    let accessibilityLabel: String
    let width: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .frame(width: width, height: 40)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}

private struct SetValueAccessoryDoneButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "checkmark")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .modifier(SetValueAccessoryDoneButtonModifier())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Done")
    }
}

private struct SetValueAccessoryDoneButtonModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(
                    .regular
                        .tint(Color(red: 0.20, green: 0.78, blue: 0.35))
                        .interactive(),
                    in: Circle()
                )
        } else {
            content
                .background(
                    Color(red: 0.20, green: 0.78, blue: 0.35),
                    in: Circle()
                )
        }
    }
}

/// A helper that traverses the keyboard accessory view hierarchy and hides all system backgrounds, shadows, and backdrop effects.
private struct KeyboardAccessoryBackgroundRemover: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        
        let cleaner = {
            let windows = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap { $0.windows }
                
            for window in windows {
                let windowName = String(describing: type(of: window))
                if windowName.contains("Keyboard") || windowName.contains("TextEffects") {
                    cleanView(window)
                }
            }
        }
        
        // Execute multiple times during keyboard presentation stages to catch system transitions
        DispatchQueue.main.async { cleaner() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { cleaner() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { cleaner() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) { cleaner() }
        
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}

    private func cleanView(_ view: UIView) {
        let className = String(describing: type(of: view))
        
        // Clear background of assistant and prediction layouts
        if className.contains("Assistant") || 
           className.contains("Prediction") || 
           className.contains("Accessory") || 
           className.contains("Toolbar") || 
           className.contains("Bar") {
            view.backgroundColor = .clear
            view.layer.backgroundColor = UIColor.clear.cgColor
            view.layer.shadowColor = UIColor.clear.cgColor
        }
        
        // Hide standard background layers, blur backdrops, shadows, or borders
        if className.contains("VisualEffect") || 
           className.contains("Backdrop") || 
           className.contains("Background") || 
           className.contains("Shadow") || 
           className.contains("Border") ||
           className.contains("Divider") {
            view.isHidden = true
            view.alpha = 0
        }
        
        for subview in view.subviews {
            cleanView(subview)
        }
    }
}
