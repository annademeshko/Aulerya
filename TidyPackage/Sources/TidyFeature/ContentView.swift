import SwiftUI

public struct ContentView: View {
    @State private var model: LibraryModel
    @State private var initialRefreshFinished = false
    private let returningLaunch: Bool
    @Environment(\.scenePhase) private var phase

    public init() {
        TidyFonts.register()
        // Demo assets are restricted to simulator QA; device builds always use PhotoKit.
        #if DEBUG && targetEnvironment(simulator)
        let fixture = ProcessInfo.processInfo.arguments.contains("--tidy-fixture")
        #else
        let fixture = false
        #endif
        let model = LibraryModel(fixture: fixture)
        _model = State(initialValue: model)
        returningLaunch = fixture || model.service.access.canRead
    }

    public var body: some View {
        BrandIntroHost(ready: initialRefreshFinished, hasOnboardingHeader: !model.access.canRead,
                       returning: returningLaunch) { revealed, headerVisible in
            if model.access.canRead {
                LibraryView(model: model)
            } else {
                PermissionView(access: model.access, busy: model.requesting, request: {
                    Task { await model.request() }
                }, introRevealed: revealed, introHeaderVisible: headerVisible)
            }
        }
        .tint(TidyTheme.accentInk)
        .preferredColorScheme(.light)
        .background(TidyTheme.canvas.ignoresSafeArea())
        .task {
            guard !initialRefreshFinished else { return }
            await model.refresh()
            guard !Task.isCancelled else { return }
            initialRefreshFinished = true
        }
        .task(id: model.access) {
            guard model.access.canRead, !model.fixture else { return }
            for await _ in model.service.changes() {
                guard !Task.isCancelled else { return }
                await model.refresh(libraryChanged: true)
            }
        }
        .onChange(of: phase) { _, value in
            if value == .active && initialRefreshFinished { Task { await model.refresh() } }
        }
    }
}
