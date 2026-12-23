import XCTest

extension XCTestCase {
    /// Whether the audit should let `issue` pass. Each case is a named, reasoned exception
    /// matched on the audit type and the element it reports, never on the type alone,
    /// and is reviewed like a lint disable: matching a whole audit type would switch that
    /// check off for every view the app adds (`AGENTS.md` › Security and human approval).
    /// An issue with no element is never accepted.
    @MainActor
    private static func isAcceptedAuditIssue(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
        guard let element = issue.element else {
            return false
        }
        switch issue.auditType {
        case .contrast:
            // The add bar's Add button while it is disabled (the field is empty): the
            // system's prominent button style draws its dimmed disabled state, and WCAG
            // 1.4.3 exempts an inactive control from the contrast minimum.
            if element.identifier == "addButton", !element.isEnabled {
                return true
            }
            // The detail screen's created date: `LabeledContent` in a `Form` draws its
            // value in the system's secondary label color, which the audit reports as
            // "nearly passed" at body size. Recoloring it would depart from the system
            // style (`designing-ui`'s `references/views.md` › System first).
            return element.identifier == "createdDate"

        case .textClipped:
            // The add bar's `newItemField`: a single-line `TextField` is a UIKit text
            // field that scrolls its text sideways instead of wrapping, and the audit
            // reports every one as "may be clipped at larger Dynamic Type sizes" — an
            // unstyled default field included. A multi-line field would clear it, but
            // there Return inserts a newline instead of submitting.
            return element.identifier == "newItemField"

        default:
            return false
        }
    }

    /// Runs Xcode's accessibility audit on whatever `app` shows now, and fails the test for
    /// every issue it finds — an element with no label, a hit region under 44 pt, text
    /// that clips at a large Dynamic Type size, low contrast, a trait that misdescribes a
    /// control — except one ``isAcceptedAuditIssue(_:)`` names.
    ///
    /// The audit sees the rendered screen, which SwiftLint's accessibility rules cannot: a
    /// control whose label ends up empty, a contrast pair, a control drawn smaller than its
    /// token. A label that is present but meaningless, such as a `+`, passes it.
    @MainActor
    func auditAccessibility(of app: XCUIApplication) throws {
        try app.performAccessibilityAudit { issue in
            Self.isAcceptedAuditIssue(issue)
        }
    }
}
