import SwiftUI

// Optional replacement if ContentView still matches the earlier conversation.
// If your current transition already works, keep your existing ContentView instead.
struct ContentView: View {
    @State private var isLaunching = true
    var body: some View {
        ZStack {
            if isLaunching {
                SplashView().transition(.opacity)
            } else {
                NavigationStack { ChatView() }.transition(.opacity)
            }
        }
        .task {
            guard isLaunching else { return }
            do { try await Task.sleep(nanoseconds: 3_000_000_000) }
            catch { return }
            withAnimation(.easeInOut(duration: 0.6)) { isLaunching = false }
        }
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            ContentView()
                .previewDisplayName("Splash to main")

            NavigationStack {
                ChatView()
            }
            .previewDisplayName("Main page")
        }
    }
}

