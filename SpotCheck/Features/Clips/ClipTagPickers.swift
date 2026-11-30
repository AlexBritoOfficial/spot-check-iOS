import SwiftUI

/// Post Clip's "Tag a spot": the spots the app has already loaded (the map's
/// nearby spots), filtered by name. Only spots the poster can see are
/// loaded, which is also what the clips table allows
/// (`enforce_clip_spot_visible`).
struct ClipSpotPicker: View {
    let onPick: (Spot) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(SpotsStore.self) private var spotsStore
    @State private var query = ""

    private var spots: [Spot] {
        let all = spotsStore.allCachedSpots.sorted { $0.name < $1.name }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return all }
        return all.filter { $0.name.localizedCaseInsensitiveContains(trimmed) || $0.city.localizedCaseInsensitiveContains(trimmed) }
    }

    var body: some View {
        NavigationStack {
            List(spots) { spot in
                Button {
                    onPick(spot)
                    dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(spot.name).foregroundStyle(SCColor.textPrimary)
                        if !spot.city.isEmpty {
                            Text(spot.city)
                                .font(.system(size: 12.5))
                                .foregroundStyle(SCColor.textSecondary)
                        }
                    }
                }
            }
            .overlay {
                if spots.isEmpty {
                    Text(query.isEmpty ? "Open the map to load spots near you." : "No spots match.")
                        .font(.system(size: 14))
                        .foregroundStyle(SCColor.textSecondary)
                }
            }
            .searchable(text: $query, prompt: "Search spots")
            .navigationTitle("Tag a spot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}

/// Post Clip's "Add filmer": active filmers matching a name or username.
/// Only active filmers can be credited (`enforce_clip_credit`).
struct FilmerCreditPicker: View {
    var search = FilmerSearch()
    let onPick: (CreditedFilmer) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [CreditedFilmer] = []
    @State private var message: String?

    var body: some View {
        NavigationStack {
            List(results) { filmer in
                Button {
                    onPick(filmer)
                    dismiss()
                } label: {
                    HStack(spacing: 10) {
                        Avatar(
                            initial: filmer.name,
                            size: 32,
                            backgroundColor: SCColor.border,
                            foregroundColor: SCColor.textPrimary
                        )
                        Text(filmer.name).foregroundStyle(SCColor.textPrimary)
                    }
                }
            }
            .overlay {
                if results.isEmpty {
                    Text(message ?? (query.isEmpty ? "Search for the filmer who shot it." : "No filmers match."))
                        .font(.system(size: 14))
                        .foregroundStyle(SCColor.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding()
                }
            }
            .searchable(text: $query, prompt: "Name or username")
            .task(id: query) { await runSearch() }
            .navigationTitle("Credit a filmer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    /// Restarts on every keystroke; the short wait lets typing settle so
    /// each word doesn't send a request.
    private func runSearch() async {
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        do {
            results = try await search.filmers(matching: query)
            message = nil
        } catch {
            guard !Task.isCancelled else { return }
            results = []
            message = error.edgeFunctionUserMessage
        }
    }
}
