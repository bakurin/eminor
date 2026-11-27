enum ConfigFileMessages {
    static var notEditable: String {
        String(localized: "The config file cannot be changed. Fix it or open it to edit by hand.")
    }

    static var newerVersionReadOnly: String {
        String(localized: "The config file is from a newer version of E Minor and is read-only.")
    }
}
