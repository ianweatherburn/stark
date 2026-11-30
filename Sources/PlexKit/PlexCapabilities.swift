import StarkCore

public enum PlexCapabilities {
    /// What a Plex server offers Stark, given whether the owner account has Plex Pass.
    public static func states(hasPlexPass: Bool) -> [CapabilityState] {
        let pass: CapabilityRequirement? = hasPlexPass ? nil : .plexPass
        return [
            CapabilityState(.activity, available: true),
            CapabilityState(.realtimeEvents, available: true),
            CapabilityState(.history, available: true),
            CapabilityState(.libraryRefresh, available: true),
            CapabilityState(.logs, available: true),
            CapabilityState(.terminateStream, available: hasPlexPass, requirement: pass),
            // Plex shows a message only as the reason when a stream is stopped.
            CapabilityState(.messageStream, available: false, requirement: .notSupported),
            CapabilityState(.resourceStatistics, available: hasPlexPass, requirement: pass),
            CapabilityState(.bandwidthStatistics, available: hasPlexPass, requirement: pass),
            CapabilityState(.pauseResumeStream, available: false, requirement: .notSupported),
        ]
    }
}
