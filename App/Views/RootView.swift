import SwiftUI

enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case today, canCant, map, tools, saved

    var id: Self { self }

    var title: String {
        switch self {
        case .today: "Today"
        case .canCant: "Can & Can't"
        case .map: "Capability Map"
        case .tools: "Tools"
        case .saved: "Saved"
        }
    }

    var symbol: String {
        switch self {
        case .today: "sun.max"
        case .canCant: "checklist"
        case .map: "square.grid.2x2"
        case .tools: "wrench.and.screwdriver"
        case .saved: "bookmark"
        }
    }

    @ViewBuilder var content: some View {
        switch self {
        case .today: TodayView()
        case .canCant: CanCantView()
        case .map: CapabilityMapView()
        case .tools: ToolsView()
        case .saved: SavedView()
        }
    }
}

struct RootView: View {
    #if os(macOS)
    @State private var selection: AppSection? = .today

    var body: some View {
        NavigationSplitView {
            List(AppSection.allCases, selection: $selection) { section in
                Label(section.title, systemImage: section.symbol).tag(section)
            }
            .navigationTitle("BioAI Radar")
            .navigationSplitViewColumnWidth(min: 180, ideal: 210)
        } detail: {
            NavigationStack {
                (selection ?? .today).content
            }
        }
    }
    #else
    @State private var selection: AppSection = .today

    var body: some View {
        TabView(selection: $selection) {
            ForEach(AppSection.allCases) { section in
                NavigationStack { section.content }
                    .tabItem { Label(section.title, systemImage: section.symbol) }
                    .tag(section)
            }
        }
    }
    #endif
}

/// Settings gear for iPhone toolbars (the Mac uses the Settings window, ⌘,).
struct SettingsToolbarItem: ToolbarContent {
    @State private var showing = false

    var body: some ToolbarContent {
        #if os(iOS)
        ToolbarItem(placement: .topBarTrailing) {
            Button { showing = true } label: { Image(systemName: "gearshape") }
                .accessibilityLabel("Settings")
                .sheet(isPresented: $showing) {
                    NavigationStack { SettingsView() }
                }
        }
        #else
        ToolbarItem { EmptyView() }
        #endif
    }
}
