import SwiftUI

/// PLACEHOLDER — replaced by the Detail screen.
struct QuakeDetailView: View {
    let quake: Quake
    /// The id the person opened when USGS has merged it into `quake` (shown as a note), else nil.
    var mergedFromID: String? = nil
    /// Other network reports folded into this quake in the feed.
    var duplicates: [Quake] = []
    var openedFromAlert = false

    var body: some View {
        Text(quake.displayPlace)
            .reviewPromptOnExit(openedFromAlert: openedFromAlert)
    }
}
