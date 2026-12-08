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
/// `.code` is monospaced, without autocorrection or smart quotes, with the typing help in
/// `CodeEditing` (auto-closing brackets and quotes, indentation).
struct NoteTextView {
    enum Style { case prose, code }

    @Binding var text: String
    var style: Style = .prose
    /// A new value moves the keyboard focus here (an id, so the same request isn't repeated).
    var focusRequest: UUID? = nil
    /// The cursor (UTF-16 offset), reported while this field is being edited.
    var onSelectionChange: (Int) -> Void = { _ in }
    var onEditingChange: (Bool) -> Void = { _ in }

    final class Coordinator: NSObject {
        var parent: NoteTextView
        /// Set while applying a `CodeEdit`, so the delegate lets that change through.
        var isApplyingEdit = false
        /// Set while SwiftUI updates the view, so no state is changed during the update.
        var isUpdating = false
        var handledFocusRequest: UUID?

        init(parent: NoteTextView) {
            self.parent = parent
        }

        func reportSelection(_ location: Int) {
            guard !isUpdating else { return }
            parent.onSelectionChange(location)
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
        return view
    }

    func updateNSView(_ view: NSTextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        coordinator.isUpdating = true
        if view.string != text {
            view.string = text
        }
        coordinator.isUpdating = false
        if let focusRequest, focusRequest != coordinator.handledFocusRequest {
            coordinator.handledFocusRequest = focusRequest
            DispatchQueue.main.async {
                view.window?.makeFirstResponder(view)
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
        guard parent.style == .code, !isApplyingEdit, let replacementString,
              let edit = CodeEditing.edit(in: textView.string, range: range, replacement: replacementString)
        else { return true }
        isApplyingEdit = true
        if edit.range.length > 0 || !edit.replacement.isEmpty {
            textView.insertText(edit.replacement, replacementRange: edit.range)
        }
        isApplyingEdit = false
        textView.setSelectedRange(edit.selection)
        parent.text = textView.string
        return false
    }

    func textDidChange(_ notification: Notification) {
        guard let textView = notification.object as? NSTextView else { return }
        parent.text = textView.string
        textView.invalidateIntrinsicContentSize()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        guard let textView = notification.object as? NSTextView,
              textView.window?.firstResponder === textView else { return }
        reportSelection(textView.selectedRange().location)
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
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        coordinator.isUpdating = true
        if view.text != text {
            view.text = text
        }
        coordinator.isUpdating = false
        if let focusRequest, focusRequest != coordinator.handledFocusRequest {
            coordinator.handledFocusRequest = focusRequest
            DispatchQueue.main.async {
                view.becomeFirstResponder()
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
        guard parent.style == .code, !isApplyingEdit,
              let edit = CodeEditing.edit(in: textView.text, range: range, replacement: replacementText)
        else { return true }
        // Through UITextInput, so the change can be undone like typing.
        isApplyingEdit = true
        if let start = textView.position(from: textView.beginningOfDocument, offset: edit.range.location),
           let end = textView.position(from: start, offset: edit.range.length),
           let textRange = textView.textRange(from: start, to: end),
           edit.range.length > 0 || !edit.replacement.isEmpty {
            textView.replace(textRange, withText: edit.replacement)
        }
        isApplyingEdit = false
        textView.selectedRange = edit.selection
        parent.text = textView.text
        textView.invalidateIntrinsicContentSize()
        return false
    }

    func textViewDidChange(_ textView: UITextView) {
        parent.text = textView.text
        textView.invalidateIntrinsicContentSize()
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        guard textView.isFirstResponder else { return }
        reportSelection(textView.selectedRange.location)
    }

    func textViewDidBeginEditing(_ textView: UITextView) {
        parent.onEditingChange(true)
        reportSelection(textView.selectedRange.location)
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        parent.onEditingChange(false)
    }
}
#endif
