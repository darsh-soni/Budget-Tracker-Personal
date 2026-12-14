import SwiftUI
import UserNotifications
import LedgerCore

@main
struct PocketLedgerApp: App {
    @State var store = Store.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .tint(.blue)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: Task { await store.refresh() }
            case .background: Notifier.scheduleRefresh()
            default: break
            }
        }
        .backgroundTask(.appRefresh(Notifier.refreshTaskID)) {
            await Store.shared.backgroundRefresh()
        }
    }
}

struct RootView: View {
    @Environment(Store.self) var store
    @State var tab = 0
    @State var showAdd = false

    var body: some View {
        Group {
            if store.session == nil {
                LoginView()
            } else {
                TabView(selection: $tab) {
                    WalletView(showAdd: $showAdd).tabItem { Label("Wallet", systemImage: "creditcard") }.tag(0)
                    ActivityView(showAdd: $showAdd).tabItem { Label("Activity", systemImage: "list.bullet") }.tag(1)
                    BudgetView(showAdd: $showAdd).tabItem { Label("Budget", systemImage: "chart.pie") }.tag(2)
                    SettingsView().tabItem { Label("Settings", systemImage: "gearshape") }.tag(3)
                }
                .sheet(isPresented: $showAdd) { AddExpenseView() }
                .task { if !store.hasLoaded { await store.refresh() } }
            }
        }
        .overlay(alignment: .top) { ToastView() }
    }
}

struct ToastView: View {
    @Environment(Store.self) var store
    var body: some View {
        if let toast = store.toast {
            HStack(spacing: 10) {
                Image(systemName: toast.kind == .success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(toast.kind == .success ? Color.green : toast.kind == .warning ? Color.orange : Color.red)
                    .font(.title3)
                Text(toast.message).font(.subheadline.weight(.medium)).lineLimit(3)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
            .padding(.horizontal, 16)
            .transition(.move(edge: .top).combined(with: .opacity))
            .id(toast.id)
            .task(id: toast.id) {
                try? await Task.sleep(for: .seconds(toast.kind == .success ? 2.6 : 4.5))
                withAnimation(.spring(duration: 0.4)) { if store.toast?.id == toast.id { store.toast = nil } }
            }
            .onTapGesture { withAnimation { store.toast = nil } }
        }
    }
}

/// Toolbar "+" used on every main tab.
struct AddExpenseButton: ToolbarContent {
    @Binding var showAdd: Bool
    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button { showAdd = true } label: { Image(systemName: "plus") }
                .accessibilityLabel("Add expense")
        }
    }
}
