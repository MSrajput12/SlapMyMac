import SwiftUI

struct AboutView: View {
    var body: some View {
        Page(title: "About", subtitle: "Slap My Mac for macOS") {
            Card {
                VStack(spacing: 10) {
                    Image("Logo").resizable().scaledToFit().frame(width: 160, height: 160)
                        .accessibilityLabel("Slap My Mac logo")
                    Text("Slap My Mac").font(.title.bold())
                    Text("Version \(SystemInfo.appVersion)").foregroundStyle(.secondary)
                    Text("Plays your chosen voice when you tap your Mac.")
                }
                .frame(maxWidth: .infinity)
            }
            Card("Privacy") {
                Text("Everything stays on this Mac. Slap My Mac makes no network connections. Sensor readings and microphone audio are analysed in memory and discarded. Imported audio is copied to ~/Library/Application Support/Slap My Mac.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            Card("Limitations") {
                Text("Detection cannot guarantee that every tap is caught or that other bumps are ignored. The motion sensor relies on an undocumented Apple interface. Tap gently on the body, never the screen.")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
