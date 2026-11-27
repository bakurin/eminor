#if os(macOS)
    import Observation

    /// State of the "Launch at login" setting.
    @MainActor
    @Observable
    public final class LoginItemModel {
        /// What the Settings window explains under the checkbox.
        public enum Caption: Sendable, Equatable {
            /// The user has to allow the login item in System Settings.
            case requiresApproval
            /// The last change was refused by the system.
            case failed
        }

        public private(set) var status: LoginItemStatus
        public private(set) var caption: Caption?

        @ObservationIgnored private let service: any LoginItemService

        public init(service: any LoginItemService) {
            self.service = service
            status = service.status
            caption = Self.caption(for: service.status)
        }

        /// Whether the checkbox is on; an item waiting for approval counts as on because the user already asked for it.
        public var isEnabled: Bool {
            status == .enabled || status == .requiresApproval
        }

        /// Reads the status again, for changes made in System Settings.
        public func refresh() {
            status = service.status
            caption = Self.caption(for: status)
        }

        public func setEnabled(_ isEnabled: Bool) {
            do {
                if isEnabled {
                    try service.register()
                } else {
                    try service.unregister()
                }
                refresh()
                if isEnabled, !self.isEnabled {
                    caption = .failed
                }
            } catch {
                status = service.status
                caption = .failed
            }
        }

        public func openSystemSettings() {
            service.openSystemSettings()
        }

        private static func caption(for status: LoginItemStatus) -> Caption? {
            status == .requiresApproval ? .requiresApproval : nil
        }
    }
#endif
