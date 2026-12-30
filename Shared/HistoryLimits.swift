/// How much history is kept.
struct HistoryLimits: Equatable {
    var days: Int
    /// The total size in bytes.
    var size: Int
}
