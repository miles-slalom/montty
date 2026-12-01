// ABOUTME: The identity of the build that is running, read from its bundle. Everything in the app that
// ABOUTME: names itself or owns a shared file asks this instead of hardcoding "Montty".

import Foundation

extension AppIdentity {
    /// This bundle's name. A build that sets a different `CFBundleName` runs beside the stock app
    /// with its own session and socket.
    static let current = AppIdentity(
        displayName: Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String
    )
}
