//
//  MeadowFields.swift
//  MeadowHub
//
//  "Web input medium" from Figma: 56pt rounded field on neutral/50.
//

import SwiftUI

private struct MeadowFieldChrome: ViewModifier {
    var trailingPadding: CGFloat = 8

    func body(content: Content) -> some View {
        content
            .meadowFont(.bodyRegular)
            .foregroundStyle(Color.Meadow.textPrimary)
            .padding(.leading, 16)
            .padding(.trailing, trailingPadding)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(Color.Meadow.surface, in: .rect(cornerRadius: 12))
    }
}

struct MeadowTextField: View {
    let placeholder: String
    @Binding var text: String
    var contentType: UITextContentType?
    var keyboard: UIKeyboardType = .default
    var autocapitalization: TextInputAutocapitalization = .sentences

    var body: some View {
        TextField(
            "",
            text: $text,
            prompt: Text(placeholder).foregroundStyle(Color.Meadow.textSecondary)
        )
        .textContentType(contentType)
        .keyboardType(keyboard)
        .textInputAutocapitalization(autocapitalization)
        .autocorrectionDisabled(contentType != nil)
        .modifier(MeadowFieldChrome())
    }
}

extension MeadowTextField {
    static func email(_ text: Binding<String>) -> MeadowTextField {
        MeadowTextField(
            placeholder: "Email",
            text: text,
            contentType: .emailAddress,
            keyboard: .emailAddress,
            autocapitalization: .never
        )
    }

    static func oneTimeCode(_ text: Binding<String>) -> MeadowTextField {
        MeadowTextField(
            placeholder: "Verification code",
            text: text,
            contentType: .oneTimeCode,
            keyboard: .numberPad,
            autocapitalization: .never
        )
    }
}

/// A dropdown field (State, Country).
struct MeadowPickerField<Value: Hashable>: View {
    let placeholder: String
    @Binding var selection: Value?
    let options: [(label: String, value: Value)]

    var body: some View {
        Menu {
            Picker(placeholder, selection: $selection) {
                ForEach(options, id: \.value) { option in
                    Text(option.label).tag(Optional(option.value))
                }
            }
        } label: {
            HStack(spacing: 12) {
                Text(selectedLabel ?? placeholder)
                    .foregroundStyle(selectedLabel == nil ? Color.Meadow.textSecondary : Color.Meadow.neutral900)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.down")
                    .font(.system(size: 16))
                    .foregroundStyle(Color.Meadow.textPrimary)
            }
            .modifier(MeadowFieldChrome(trailingPadding: 16))
        }
        .accessibilityLabel(placeholder)
        .accessibilityValue(selectedLabel ?? "None")
    }

    private var selectedLabel: String? {
        options.first { $0.value == selection }?.label
    }
}

#Preview {
    @Previewable @State var email = ""
    @Previewable @State var state: String?
    VStack(spacing: 8) {
        MeadowTextField.email($email)
        MeadowPickerField(placeholder: "State", selection: $state, options: USState.all.map { ($0.name, $0.code) })
    }
    .padding()
    .background(Color.Meadow.background)
}
