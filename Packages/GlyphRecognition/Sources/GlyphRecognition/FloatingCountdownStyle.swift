/// How the floating window shows the next hack countdown, as the player
/// chooses it in Settings. Whatever the style, nothing of it is drawn while
/// no countdown runs, and the window redraws at most once a second for it.
public enum FloatingCountdownStyle: String, CaseIterable, Sendable {
    /// A bar under the top of the status edge carries the time left on the
    /// five minute scale: bright for the time left, dim for the rest.
    case border
    /// Five one-minute blocks under the top of the status edge.
    case blocks
    /// A pill with a large clock at the bottom right; the tiles' row
    /// narrows to make room for it.
    case badge
    /// The status edge's colour alone: calm while a countdown runs between
    /// hacks, the alert colour in the last ten seconds, a flash when ready.
    case colour
    /// The border and the badge together.
    case borderAndBadge

    /// The style a player has before choosing one.
    public static let standard: Self = .borderAndBadge

    public var drawsBorder: Bool { self == .border || self == .borderAndBadge }
    public var drawsBadge: Bool { self == .badge || self == .borderAndBadge }
}
