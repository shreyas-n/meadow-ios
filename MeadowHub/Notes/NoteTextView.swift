//
//  NoteTextView.swift
//  MeadowHub
//
//  The note body editor. The text stays plain markdown (what the Meadow and
//  the web save), but list markers are drawn like meadow-web's editor: the
//  "- " / "- [ ] " prefix is shrunk to nothing and a dot or a check circle
//  is drawn in its place. Tap a circle to check it off. Enter continues a
//  list, backspace on an empty item outdents or ends it, "[] " makes a
//  checkbox (NoteMarkdown.applyListEditing).
//

import SwiftUI
import UIKit

struct NoteTextView: UIViewRepresentable {
    @Binding var text: String
    var placeholder = "Start typing here."
    /// Set to true to put the cursor in the editor (e.g. Return in the title).
    @Binding var focusRequest: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> NoteUITextView {
        let view = NoteUITextView()
        view.delegate = context.coordinator
        view.onToggle = { [weak coordinator = context.coordinator] lineStart in coordinator?.toggle(lineStart: lineStart) }
        view.placeholder = placeholder
        view.setMarkdown(text, caret: nil)
        context.coordinator.lastText = text
        return view
    }

    func updateUIView(_ view: NoteUITextView, context: Context) {
        context.coordinator.parent = self
        if text != context.coordinator.lastText {
            context.coordinator.lastText = text
            view.setMarkdown(text, caret: nil)
        }
        if focusRequest {
            DispatchQueue.main.async {
                view.becomeFirstResponder()
                focusRequest = false
            }
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: NoteTextView
        var lastText = ""
        private var isApplying = false

        init(_ parent: NoteTextView) { self.parent = parent }

        func textViewDidChange(_ textView: UITextView) {
            guard !isApplying, let view = textView as? NoteUITextView else { return }
            let new = view.text ?? ""
            // Wait for the keyboard to finish composing (e.g. Japanese input).
            guard view.markedTextRange == nil else { return }

            isApplying = true
            if let edit = NoteMarkdown.applyListEditing(old: lastText, new: new, caret: view.selectedRange.location) {
                view.setMarkdown(edit.text, caret: edit.caret)
                publish(edit.text)
            } else {
                view.restyle()
                publish(new)
            }
            isApplying = false
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            guard !isApplying, let view = textView as? NoteUITextView else { return }
            isApplying = true
            view.keepCaretOutOfPrefixes()
            isApplying = false
        }

        func toggle(lineStart: Int) {
            guard let toggled = NoteMarkdown.toggleCheckbox(lastText, lineStart: lineStart) else { return }
            UISelectionFeedbackGenerator().selectionChanged()
            publish(toggled)
            parentView?.setMarkdown(toggled, caret: nil)
        }

        weak var parentView: NoteUITextView?

        private func publish(_ text: String) {
            lastText = text
            parent.text = text
        }
    }
}

extension NSAttributedString.Key {
    /// On the first character of a list line: the `NoteMarkdown.ListLine` to draw a marker for.
    static let noteListMarker = NSAttributedString.Key("MeadowNoteListMarker")
}

/// Wraps a ListLine for an attribute value.
final class NoteMarkerBox: NSObject {
    let line: NoteMarkdown.ListLine
    init(_ line: NoteMarkdown.ListLine) { self.line = line }
}

final class NoteUITextView: UITextView, UIGestureRecognizerDelegate {
    var onToggle: ((Int) -> Void)?
    var placeholder = "" { didSet { placeholderLabel.text = placeholder } }

    private let noteLayoutManager = NoteLayoutManager()
    private let placeholderLabel = UILabel()
    private lazy var checkboxTap = UITapGestureRecognizer(target: self, action: #selector(tappedCheckbox(_:)))

    /// meadow-web: 22px per level, 28px marker gutter, 9.25px between list items.
    static let levelWidth: CGFloat = 22
    static let gutter: CGFloat = 28
    static let itemSpacing: CGFloat = 9.25

    var bodyFont: UIFont { UIFont.preferredFont(forTextStyle: .body) }
    var lineHeight: CGFloat { UIFontMetrics(forTextStyle: .body).scaledValue(for: 22) }

    init() {
        let storage = NSTextStorage()
        let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        storage.addLayoutManager(noteLayoutManager)
        noteLayoutManager.addTextContainer(container)
        super.init(frame: .zero, textContainer: container)
        noteLayoutManager.textView = self

        backgroundColor = .clear
        textContainerInset = UIEdgeInsets(top: 8, left: 16, bottom: 32, right: 16)
        self.textContainer.lineFragmentPadding = 0
        keyboardDismissMode = .interactive
        autocapitalizationType = .sentences
        adjustsFontForContentSizeCategory = true
        alwaysBounceVertical = true

        placeholderLabel.font = bodyFont
        placeholderLabel.adjustsFontForContentSizeCategory = true
        placeholderLabel.textColor = UIColor(Color.Meadow.textSecondary)
        placeholderLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(placeholderLabel)
        NSLayoutConstraint.activate([
            placeholderLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            placeholderLabel.topAnchor.constraint(equalTo: topAnchor, constant: 8),
        ])

        checkboxTap.delegate = self
        addGestureRecognizer(checkboxTap)

        // Larger Text changes the line height the layout uses.
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: NoteUITextView, _) in
            view.restyle()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var delegate: UITextViewDelegate? {
        didSet { (delegate as? NoteTextView.Coordinator)?.parentView = self }
    }

    // MARK: Text and styling

    /// Replaces the text (no-op if unchanged) and restyles; `caret` moves the cursor.
    func setMarkdown(_ markdown: String, caret: Int?) {
        if text != markdown {
            let selection = selectedRange
            textStorage.replaceCharacters(in: NSRange(location: 0, length: textStorage.length), with: markdown)
            let length = (markdown as NSString).length
            selectedRange = NSRange(location: min(caret ?? selection.location, length), length: 0)
        } else if let caret {
            selectedRange = NSRange(location: caret, length: 0)
        }
        restyle()
    }

    func restyle() {
        let ns = textStorage.string as NSString
        let lines = NoteMarkdown.lines(textStorage.string)
        let isList = lines.map { line in line.list.map { !NoteMarkdown.isBrokenChecklist($0, in: ns) } ?? false }
        let textColor = UIColor(Color.Meadow.textPrimary)
        let checkedColor = UIColor(Color.Meadow.orangeDark)
        let hidden = UIFont.systemFont(ofSize: 0.01)

        textStorage.beginEditing()
        for (index, line) in lines.enumerated() {
            let length = (line.text as NSString).length
            // Include the newline so paragraph attributes cover the whole paragraph.
            let paragraphLength = min(length + 1, ns.length - line.start)
            let paragraph = NSMutableParagraphStyle()
            paragraph.minimumLineHeight = lineHeight
            let nextIsList = index + 1 < lines.count && isList[index + 1]
            // The web spaces list items apart (above each item and the line after a list).
            if index + 1 < lines.count && (isList[index] || nextIsList) {
                paragraph.paragraphSpacing = Self.itemSpacing
            }

            if isList[index], let list = line.list {
                let indent = CGFloat(list.level) * Self.levelWidth + Self.gutter
                paragraph.firstLineHeadIndent = indent
                paragraph.headIndent = indent
            }
            if paragraphLength > 0 {
                textStorage.setAttributes(
                    [.font: bodyFont, .foregroundColor: textColor, .paragraphStyle: paragraph],
                    range: NSRange(location: line.start, length: paragraphLength)
                )
            }

            guard isList[index], let list = line.list else { continue }
            let prefix = NSRange(location: list.start, length: list.prefixEnd - list.start)
            textStorage.addAttributes([.font: hidden, .foregroundColor: UIColor.clear], range: prefix)
            textStorage.addAttribute(.noteListMarker, value: NoteMarkerBox(list), range: NSRange(location: list.start, length: 1))
            if list.marker == .checked, list.end > list.prefixEnd {
                textStorage.addAttributes(
                    [.foregroundColor: checkedColor, .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                     .strikethroughColor: checkedColor],
                    range: NSRange(location: list.prefixEnd, length: list.end - list.prefixEnd)
                )
            }
        }
        textStorage.endEditing()

        typingAttributes = [.font: bodyFont, .foregroundColor: textColor]
        placeholderLabel.isHidden = !textStorage.string.isEmpty
        setNeedsDisplay()
    }

    /// The prefix is invisible, so never leave the cursor inside it.
    func keepCaretOutOfPrefixes() {
        guard selectedRange.length == 0 else { return }
        let caret = selectedRange.location
        let ns = textStorage.string as NSString
        guard let line = NoteMarkdown.listLine(ns, at: NoteMarkdown.lineStart(ns, caret)),
              !NoteMarkdown.isBrokenChecklist(line, in: ns),
              caret >= line.start, caret < line.prefixEnd
        else { return }
        selectedRange = NSRange(location: line.prefixEnd, length: 0)
    }

    // MARK: Checkbox taps

    private func checkboxLineStart(at point: CGPoint) -> Int? {
        let location = CGPoint(x: point.x - textContainerInset.left, y: point.y - textContainerInset.top)
        var fraction: CGFloat = 0
        let glyph = layoutManager.glyphIndex(for: location, in: textContainer, fractionOfDistanceThroughGlyph: &fraction)
        let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        guard lineRect.contains(CGPoint(x: lineRect.midX, y: location.y)) else { return nil }
        let character = layoutManager.characterIndexForGlyph(at: glyph)
        let ns = textStorage.string as NSString
        guard character <= ns.length,
              let line = NoteMarkdown.listLine(ns, at: NoteMarkdown.lineStart(ns, min(character, ns.length))),
              line.marker != .bullet
        else { return nil }
        // Only the first line of the item, and only on the circle (plus some slop).
        let firstLineRect = layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: line.start), effectiveRange: nil)
        guard location.y < firstLineRect.minY + lineHeight + 4 else { return nil }
        let markerX = CGFloat(line.level) * Self.levelWidth
        guard location.x >= markerX - 8, location.x <= markerX + Self.gutter + 4 else { return nil }
        return line.start
    }

    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        if recognizer === checkboxTap {
            return checkboxLineStart(at: recognizer.location(in: self)) != nil
        }
        return super.gestureRecognizerShouldBegin(recognizer)
    }

    /// Our tap wins over the text view's own (so tapping a circle doesn't move the cursor).
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        recognizer === checkboxTap
    }

    @objc private func tappedCheckbox(_ recognizer: UITapGestureRecognizer) {
        guard let lineStart = checkboxLineStart(at: recognizer.location(in: self)) else { return }
        onToggle?(lineStart)
    }

}

/// Draws the bullets and check circles where the hidden prefixes are.
final class NoteLayoutManager: NSLayoutManager {
    weak var textView: NoteUITextView?

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: CGPoint) {
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
        guard let storage = textStorage, let textView else { return }
        let characters = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
        let ink = UIColor(Color.Meadow.textPrimary)
        let checked = UIColor(Color.Meadow.orangeDark)
        let lineHeight = textView.lineHeight

        storage.enumerateAttribute(.noteListMarker, in: characters) { value, range, _ in
            guard let box = value as? NoteMarkerBox else { return }
            let line = box.line
            let rect = lineFragmentRect(forGlyphAt: glyphIndexForCharacter(at: range.location), effectiveRange: nil)
            let center = CGPoint(
                x: origin.x + rect.minX + CGFloat(line.level) * NoteUITextView.levelWidth + 10,
                y: origin.y + rect.minY + lineHeight / 2
            )
            switch line.marker {
            case .bullet:
                // Filled on even levels, hollow on odd ones (like the web).
                let dot = UIBezierPath(ovalIn: CGRect(x: center.x - 3, y: center.y - 3, width: 6, height: 6))
                dot.lineWidth = 1.2
                ink.setStroke()
                dot.stroke()
                if line.level % 2 == 0 {
                    ink.setFill()
                    dot.fill()
                }
            case .unchecked:
                let circle = UIBezierPath(ovalIn: CGRect(x: center.x - 9.5, y: center.y - 9.5, width: 19, height: 19))
                circle.lineWidth = 1
                ink.setStroke()
                circle.stroke()
            case .checked:
                let symbol = UIImage(systemName: "checkmark.circle.fill",
                                     withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .regular))?
                    .withTintColor(checked, renderingMode: .alwaysOriginal)
                symbol?.draw(in: CGRect(x: center.x - 10, y: center.y - 10, width: 20, height: 20))
            }
        }
    }
}
