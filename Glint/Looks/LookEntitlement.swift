/// Whether the person has unlocked importing looks. Imported looks are the paid feature: while this is locked they
/// stay in the library but can't be chosen or developed with. Glint's own looks are never affected.
enum LookEntitlement: Sendable, Equatable {
    case unlocked
    case locked

    /// What the app starts with until the purchase says otherwise. Debug builds are unlocked so imports can be tried
    /// without buying anything.
    static var initial: LookEntitlement {
        #if DEBUG
            .unlocked
        #else
            .locked
        #endif
    }
}
