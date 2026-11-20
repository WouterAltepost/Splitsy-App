import Foundation

/// User-facing text for scan results. The direction message mirrors `displayFor` in
/// `supabase/functions/score-scan/score.ts`, so history rows read like the live result.
nonisolated enum ScanCopy {
    static func message(for scan: Scan) -> String? {
        guard scan.status == .scored, let direction = scan.direction else { return nil }
        let percent = Int((abs(scan.offsetRatio ?? 0) * 100).rounded())
        switch direction {
        case .on: return "Spot on: the line sits right in the middle of the G"
        case .below: return "Overshot: the line is \(percent)% of a G below the split"
        case .above: return "Not there yet: the line is \(percent)% of a G above the split"
        }
    }

    struct Rejection: Equatable {
        let title: String
        let message: String
    }

    static func rejection(for scan: Scan) -> Rejection {
        switch scan.rejectReason {
        case .notARealPhoto:
            Rejection(title: "That's a photo of a photo",
                      message: "Screenshots and pictures of screens or prints don't count. Snap your own pint.")
        case .oldPhoto:
            Rejection(title: "That photo is too old", message: "Use a photo taken in the last 12 hours, or snap your pint now.")
        case .notAStout:
            Rejection(title: "That's not a stout", message: "Point the camera at a pint of stout and try again.")
        case .lowConfidence where scan.measurements?.isBlurryOrDark == true:
            Rejection(title: "Too blurry or dark", message: "Hold steady and find a bit more light, then retake.")
        case .lowConfidence:
            Rejection(title: "Couldn't measure that one", message: "Get the whole glass in frame, straight on, and retake.")
        case .lineNotVisible:
            Rejection(title: "Can't see the line", message: "Make sure the line between the stout and the head is in view.")
        case .gNotFound:
            Rejection(title: "Can't find the G", message: "Get the G in frame, or the whole glass from rim to base.")
        case .badMeasurements, .other, nil:
            Rejection(title: "Something looked off", message: "Retake the photo straight on, with the whole glass in frame.")
        }
    }

    /// Note for scans away from a bar: since phase 11 they count for crew rounds, not for bar crowns.
    static let notAtBar = "Not at a bar: counts for rounds, not for bar crowns"
}
