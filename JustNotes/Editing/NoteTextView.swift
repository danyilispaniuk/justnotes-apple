import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// A multi-line text field that grows with its text (the note field scrolls as a whole), on
/// `UITextView` / `NSTextView` because SwiftUI's text fields can't report the cursor before
/// iOS 18 / macOS 15. The cursor tells the editor where to insert a drawing, photo or code.
///
/// `.prose` styles its Markdown as you type (`MarkdownStyling`: headings, lists, strikethrough,
/// underline, with the marks dimmed) and continues lists on Return (`MarkdownEditing`).
/// `.code` is monospaced, without autocorrection or smart quotes, with the typing help in
/// `CodeEditing` (auto-closing brackets and quotes, indentation).
struct NoteTextView {
    enum Style { case prose, code }

    /// An edit for the text view to make (a Format menu command), with an id so it's made once.
    struct EditRequest: Equatable {
        var id = UUID()
        var edit: CodeEdit
    }

    @Binding var text: String
    var style: Style = .prose
    /// A new value moves the keyboard focus here (an id, so the same request isn't repeated).
    var focusRequest: UUID? = nil
    var editRequest: EditRequest? = nil
    /// The selection (UTF-16), reported while this field is being edited.
    var onSelectionChange: (NSRange) -> Void = { _ in }
    var onEditingChange: (Bool) -> Void = { _ in }

    /// The edit for typing `replacement` over `range`, or nil to type as usual.
    fileprivate func typingEdit(in text: String, range: NSRange, replacement: String) -> CodeEdit? {
        switch style {
        case .code:
            CodeEditing.edit(in: text, range: range, replacement: replacement)
        case .prose:
            replacement == "\n" && range.length == 0 ? MarkdownEditing.newLine(in: text, range: range) : nil
        }
    }

    final class Coordinator: NSObject {
        var parent: NoteTextView
        /// Set while applying a `CodeEdit`, so the delegate lets that change through.
        var isApplyingEdit = false
        /// Set while SwiftUI updates the view, so no state is changed during the update.
        var isUpdating = false
        var handledFocusRequest: UUID?
        var handledEditRequest: UUID?

        init(parent: NoteTextView) {
            self.parent = parent
        }

        func reportSelection(_ range: NSRange) {
            guard !isUpdating else { return }
            parent.onSelectionChange(range)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }
}

#if os(macOS)
extension NoteTextView: NSViewRepresentable {
    private var font: NSFont {
        switch style {
        case .prose: .preferredFont(forTextStyle: .body)
        case .code: .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        }
    }

    func makeNSView(context: Context) -> NSTextView {
        let view = NSTextView(usingTextLayoutManager: false)
        view.delegate = context.coordinator
        view.isRichText = false
        view.importsGraphics = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.font = font
        view.textColor = .labelColor
        view.string = text
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.textContainer?.widthTracksTextView = true
        view.textContainerInset = style == .code ? NSSize(width: 4, height: 8) : .zero
        if style == .code {
            view.isAutomaticQuoteSubstitutionEnabled = false
            view.isAutomaticDashSubstitutionEnabled = false
            view.isAutomaticTextReplacementEnabled = false
            view.isAutomaticSpellingCorrectionEnabled = false
            view.isContinuousSpellCheckingEnabled = false
            view.isGrammarCheckingEnabled = false
        }
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        restyle(view)
        return view
    }

    /// Applies the Markdown styles (prose only). Skipped while an input method is composing.
    fileprivate func restyle(_ view: NSTextView) {
        guard style == .prose, !view.hasMarkedText(), let storage = view.textStorage else { return }
        let base: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor]
        storage.beginEditing()
        storage.setAttributes(base, range: NSRange(location: 0, length: storage.length))
        for run in MarkdownStyling.runs(in: storage.string) {
            switch run.style {
            case .heading(let level):
                storage.addAttribute(.font, value: Self.headingFont(level), range: run.range)
            case .listMarker:
                storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: run.range)
            case .marker:
                storage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: run.range)
            case .strikethrough:
                storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: run.range)
            case .underline:
                storage.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: run.range)
            case .highlight(let color):
                storage.addAttribute(.backgroundColor, value: NSColor(color.color), range: run.range)
            }
        }
        storage.endEditing()
        view.typingAttributes = base
    }

    /// h1–h6: title sizes down to footnote, all bold, like HTML headings.
    private static func headingFont(_ level: Int) -> NSFont {
        let styles: [NSFont.TextStyle] = [.title1, .title2, .title3, .headline, .subheadline, .footnote]
        let font = NSFont.preferredFont(forTextStyle: styles[min(max(level, 1), 6) - 1])
        return NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(.bold), size: 0) ?? font
    }

    fileprivate static func apply(_ edit: CodeEdit, to view: NSTextView, coordinator: Coordinator) {
        coordinator.isApplyingEdit = true
        if edit.range.length > 0 || !edit.replacement.isEmpty {
            view.insertText(edit.replacement, replacementRange: edit.range)
        }
        coordinator.isApplyingEdit = false
        view.setSelectedRange(edit.selection)
        coordinator.parent.text = view.string
        coordinator.parent.restyle(view)
    }

    func updateNSView(_ view: NSTextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        coordinator.isUpdating = true
        if view.string != text {
            view.string = text
            restyle(view)
        }
        coordinator.isUpdating = false
        if let focusRequest, focusRequest != coordinator.handledFocusRequest {
            coordinator.handledFocusRequest = focusRequest
            DispatchQueue.main.async {
                view.window?.makeFirstResponder(view)
            }
        }
        if let editRequest, editRequest.id != coordinator.handledEditRequest {
            coordinator.handledEditRequest = editRequest.id
            DispatchQueue.main.async {
                Self.apply(editRequest.edit, to: view, coordinator: coordinator)
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: NSTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0,
              let container = view.textContainer, let layoutManager = view.layoutManager else { return nil }
        let inset = view.textContainerInset
        container.containerSize = NSSize(width: max(width - inset.width * 2, 1), height: .greatestFiniteMagnitude)
        layoutManager.ensureLayout(for: container)
        let used = layoutManager.usedRect(for: container).height
        let line = layoutManager.defaultLineHeight(for: view.font ?? font)
        return CGSize(width: width, height: ceil(max(used, line) + inset.height * 2))
    }
}

extension NoteTextView.Coordinator: NSTextViewDelegate {
    func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?) -> Bool {
        guard !isApplyingEdit, let replacementString,
              let edit = parent.typingEdit(in: textView.string, range: range, replacement: replacementString)
        else { return true }
        NoteTextView.apply(edit, to: textView, coordinator: self)
        return false
    }

    func textDidChange(_ notification: Notification) {
        guard let textView = notification.object as? NSTextView else { return }
        parent.text = textView.string
        parent.restyle(textView)
        textView.invalidateIntrinsicContentSize()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        guard let textView = notification.object as? NSTextView,
              textView.window?.firstResponder === textView else { return }
        reportSelection(textView.selectedRange())
    }

    func textDidBeginEditing(_ notification: Notification) {
        parent.onEditingChange(true)
    }

    func textDidEndEditing(_ notification: Notification) {
        parent.onEditingChange(false)
    }
}
#else
extension NoteTextView: UIViewRepresentable {
    private var font: UIFont {
        switch style {
        case .prose:
            .preferredFont(forTextStyle: .body)
        case .code:
            UIFontMetrics(forTextStyle: .body).scaledFont(for: .monospacedSystemFont(ofSize: 15, weight: .regular))
        }
    }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.font = font
        view.adjustsFontForContentSizeCategory = true
        view.textColor = .label
        view.text = text
        view.textContainer.lineFragmentPadding = 0
        view.textContainerInset = style == .code ? UIEdgeInsets(top: 8, left: 10, bottom: 10, right: 10) : .zero
        if style == .code {
            view.autocorrectionType = .no
            view.autocapitalizationType = .none
            view.spellCheckingType = .no
            view.smartQuotesType = .no
            view.smartDashesType = .no
            view.smartInsertDeleteType = .no
        }
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        restyle(view)
        return view
    }

    /// Applies the Markdown styles (prose only). Skipped while an input method is composing
    /// (Japanese, Chinese…), which restyling would break.
    fileprivate func restyle(_ view: UITextView) {
        guard style == .prose, view.markedTextRange == nil else { return }
        let storage = view.textStorage
        let selection = view.selectedRange
        let base: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.label]
        storage.beginEditing()
        storage.setAttributes(base, range: NSRange(location: 0, length: storage.length))
        for run in MarkdownStyling.runs(in: storage.string) {
            switch run.style {
            case .heading(let level):
                storage.addAttribute(.font, value: Self.headingFont(level), range: run.range)
            case .listMarker:
                storage.addAttribute(.foregroundColor, value: UIColor.secondaryLabel, range: run.range)
            case .marker:
                storage.addAttribute(.foregroundColor, value: UIColor.tertiaryLabel, range: run.range)
            case .strikethrough:
                storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: run.range)
            case .underline:
                storage.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: run.range)
            case .highlight(let color):
                storage.addAttribute(.backgroundColor, value: UIColor(color.color), range: run.range)
            }
        }
        storage.endEditing()
        if view.selectedRange != selection {
            view.selectedRange = selection
        }
        view.typingAttributes = base
    }

    /// h1–h6: title sizes down to footnote, all bold, like HTML headings.
    private static func headingFont(_ level: Int) -> UIFont {
        let styles: [UIFont.TextStyle] = [.title1, .title2, .title3, .headline, .subheadline, .footnote]
        let font = UIFont.preferredFont(forTextStyle: styles[min(max(level, 1), 6) - 1])
        guard let bold = font.fontDescriptor.withSymbolicTraits(.traitBold) else { return font }
        return UIFont(descriptor: bold, size: 0)
    }

    /// Makes the edit through `UITextInput`, so it can be undone like typing.
    fileprivate static func apply(_ edit: CodeEdit, to view: UITextView, coordinator: Coordinator) {
        coordinator.isApplyingEdit = true
        if let start = view.position(from: view.beginningOfDocument, offset: edit.range.location),
           let end = view.position(from: start, offset: edit.range.length),
           let textRange = view.textRange(from: start, to: end),
           edit.range.length > 0 || !edit.replacement.isEmpty {
            view.replace(textRange, withText: edit.replacement)
        }
        coordinator.isApplyingEdit = false
        view.selectedRange = edit.selection
        coordinator.parent.text = view.text
        coordinator.parent.restyle(view)
        view.invalidateIntrinsicContentSize()
    }

    func updateUIView(_ view: UITextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        coordinator.isUpdating = true
        if view.text != text {
            view.text = text
            restyle(view)
        }
        coordinator.isUpdating = false
        if let focusRequest, focusRequest != coordinator.handledFocusRequest {
            coordinator.handledFocusRequest = focusRequest
            DispatchQueue.main.async {
                view.becomeFirstResponder()
            }
        }
        if let editRequest, editRequest.id != coordinator.handledEditRequest {
            coordinator.handledEditRequest = editRequest.id
            DispatchQueue.main.async {
                Self.apply(editRequest.edit, to: view, coordinator: coordinator)
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        let height = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        return CGSize(width: width, height: ceil(height))
    }
}

extension NoteTextView.Coordinator: UITextViewDelegate {
    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText: String) -> Bool {
        guard !isApplyingEdit,
              let edit = parent.typingEdit(in: textView.text, range: range, replacement: replacementText)
        else { return true }
        NoteTextView.apply(edit, to: textView, coordinator: self)
        return false
    }

    func textViewDidChange(_ textView: UITextView) {
        parent.text = textView.text
        parent.restyle(textView)
        textView.invalidateIntrinsicContentSize()
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        guard textView.isFirstResponder else { return }
        reportSelection(textView.selectedRange)
    }

    func textViewDidBeginEditing(_ textView: UITextView) {
        parent.onEditingChange(true)
        reportSelection(textView.selectedRange)
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        parent.onEditingChange(false)
    }
}
#endif
