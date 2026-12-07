import AppKit

// The change review's hooks (docs/verify/03 2.10), filled by V3 (04 7.14, 8.1, 8.4, 8.7, 8.8). The bodies call into
// VerifyReview.swift.

extension MainController {
    func reviewKey(_ d: VDecision) { vReviewKey(d) }
    func reviewRail(_ d: CodeDoc) { vReviewRail(d) }
    func revealReviewInNav(_ d: CodeDoc) { vRevealReviewInNav(d) }
    func openReview(_ id: String, item: String? = nil, record: Bool = true) { vOpenReview(id, item: item, record: record) }
    func reviewAnchor(_ d: CodeDoc) -> String? { vReviewAnchor(d) }
    func reviewToggleBoard(_ d: CodeDoc) { vReviewToggleBoard(d) }
    func reviewStatus(_ d: CodeDoc) -> NSAttributedString? { vReviewStatus(d) }
    func reviewLocation() -> (rel: String, line: Int)? { vReviewLocation() }
    func uncommittedChange(_ p: Project, rel: String) -> VChangeRef? { p.uncommittedChange(for: rel) }
}
