import SwiftUI
import UIKit

// The Settings hierarchy uses native navigation, lists, toggles, and dialogs.
struct SettingsView: View {
    let model: LibraryModel
    let onClose: () -> Void
    @AppStorage(TidyPreferences.hapticsKey) private var haptics = true
    @AppStorage(TidyPreferences.videosKey) private var videos = true
    @Environment(\.openURL) private var openURL
    @State private var resetting = false
    @State private var replayingTutorial = false

    private var accessLabel: String {
        switch model.access {
        case .authorized: "Full access"
        case .limited: "Selected photos"
        case .denied, .restricted: "No access"
        default: "Not available"
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ProfileSummary(model: model)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Deleted media size is not freed storage. Items may remain in Recently Deleted.")
                        if model.measuredDeletedCount < model.confirmedDeleted {
                            Text("Some earlier deletions have no measured file size.")
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                Section {
                    Toggle("Haptic feedback", isOn: $haptics)
                        .accessibilityIdentifier("tidy.settings.haptics")
                    Toggle("Include videos", isOn: $videos)
                        .accessibilityIdentifier("tidy.settings.videos")
                } header: {
                    Text("Preferences")
                } footer: {
                    Text("Videos have their own sorting section. Marked videos remain accessible until reviewed.")
                }
                Section("Photo library") {
                    NavigationLink {
                        photoAccessPage
                    } label: {
                        LabeledContent("Photo access", value: accessLabel)
                    }
                    NavigationLink("Recover deleted photos") { recoveryPage }
                }
                Section("About") {
                    NavigationLink("Privacy & data") { privacyPage }
                    NavigationLink("Help & support") { helpPage }
                    Button("Replay intro & onboarding") { replayingTutorial = true }
                        .accessibilityIdentifier("tidy.settings.tutorial")
                }
                Section {
                    Text("\(AppBrand.name) · Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0")")
                        .foregroundStyle(.secondary)
                }
            }
            .contentMargins(.top, 16, for: .scrollContent)
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: onClose) { Image(systemName: "xmark") }
                        .accessibilityLabel("Close settings")
                        .accessibilityIdentifier("tidy.settings.close")
                }
            }
        }
        .fullScreenCover(isPresented: $replayingTutorial) {
            BrandIntroReplay(access: model.access, onDone: { replayingTutorial = false })
                .background(TidyTheme.canvas.ignoresSafeArea())
        }
        .preferredColorScheme(.light)
    }

    private var photoAccessPage: some View {
        List {
            Section {
                LabeledContent("Photo access", value: accessLabel)
                Text("Your photos stay on your device. You can change or revoke access at any time.")
                    .foregroundStyle(.secondary)
                if model.access == .limited {
                    Button("Manage selected photos") { model.service.manageLimitedAccess() }
                }
                Button("Open iOS Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
        }
        .navigationTitle("Photo access")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var privacyPage: some View {
        List {
            Section("Your photos are yours.") {
                Text("Aulerya processes photos locally. No account or photo upload is required.")
                LabeledContent("Sorting progress", value: "Saved on device")
                NavigationLink("Photo permissions") { photoAccessPage }
            }
            Section {
                Button("Reset sorting history", role: .destructive) { resetting = true }
                    .disabled(model.deleting || model.interrupted || model.storageError)
            } footer: {
                Text("This clears decisions and progress saved by Aulerya. It does not delete or restore photos.")
            }
        }
        .navigationTitle("Privacy & data")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Reset sorting history?", isPresented: $resetting) {
            Button("Reset history", role: .destructive) { model.resetHistory() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This clears local sorting decisions and progress. Your photos will not change.") }
    }

    private var recoveryPage: some View {
        List {
            Section("Where’s the free space?") {
                Text("Photos and videos in Recently Deleted may still occupy storage.")
                Text("1. Open Apple Photos and find Recently Deleted.")
                Text("2. Restore anything you want to keep.")
                Text("3. Permanent removal in Photos cannot be undone.")
            }
        }
        .navigationTitle("Storage")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var helpPage: some View {
        List {
            DisclosureGroup("How does swiping work?") {
                Text("Swipe left to mark an item for deletion, right to keep it. Undo reverses the last sorting decision. Review and iOS confirmation are required to delete.")
            }
            DisclosureGroup("Where do deleted photos go?") {
                Text("Recently Deleted in Apple Photos. iCloud may sync changes to other devices.")
            }
            DisclosureGroup("Why can’t I see all my photos?") {
                Text("Check photo access. Limited access shows only selected items. Live Photos and bursts are excluded from sorting in this build.")
            }
            NavigationLink("Why is storage not freed yet?") { recoveryPage }
        }
        .navigationTitle("Help & support")
        .navigationBarTitleDisplayMode(.inline)
    }
}
