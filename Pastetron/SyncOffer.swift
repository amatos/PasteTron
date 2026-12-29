/// The limits to choose from when this Mac starts to sync, and what each choice means.
struct SyncOffer: Equatable {
    let local: HistoryLimits
    /// Nil if no other Mac syncs yet.
    let cloud: HistoryLimits?
    var chosen: HistoryLimits

    /// The larger value of each limit is preselected, because it deletes nothing.
    init(local: HistoryLimits, cloud: HistoryLimits?) {
        self.local = local
        self.cloud = cloud
        chosen = HistoryLimits(
            days: max(local.days, cloud?.days ?? 0),
            size: max(local.size, cloud?.size ?? 0)
        )
    }

    /// Whether the user's other devices will delete items.
    var lowersCloudLimits: Bool {
        guard let cloud else { return false }
        return chosen.days < cloud.days || chosen.size < cloud.size
    }

    /// Whether the user's other devices will keep more history.
    var raisesCloudLimits: Bool {
        guard let cloud else { return false }
        return chosen.days > cloud.days || chosen.size > cloud.size
    }
}
