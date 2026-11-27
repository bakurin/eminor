#if os(macOS)
    /// Decides how opaque the notes panel is.
    public enum PanelOpacity {
        /// The panel's alpha: opaque while it is the key window or when transparency is reduced, otherwise
        /// `inactiveOpacity` percent.
        public static func alphaValue(isKey: Bool, inactiveOpacity: Int, reducesTransparency: Bool) -> Double {
            if isKey || reducesTransparency {
                return 1
            }
            return Double(inactiveOpacity) / 100
        }
    }
#endif
