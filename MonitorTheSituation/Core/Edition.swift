import Foundation

/// The App Store edition includes only sources that allow it, and leaves outlets and stock prices to the user's own
/// feeds and key. Built with EDITION_FLAGS=STORE_EDITION, which also leaves the other clients out of the app.
enum Edition {
    #if STORE_EDITION
    static let isStore = true
    #else
    static let isStore = false
    #endif
}
