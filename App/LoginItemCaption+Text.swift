import EMinorAppCore

extension LoginItemModel.Caption {
    var text: String {
        switch self {
        case .requiresApproval:
            String(localized: "Allow E Minor under Login Items in System Settings to start it at login.")
        case .failed:
            String(localized: "The login item could not be changed. Try again.")
        }
    }
}
