import SwiftUI

/// A tiny iPhone carrier. EmberKoi runs entirely on the Apple Watch; this app exists only so
/// free sideloading tools (which install iPhone apps and push their embedded Watch app) can deliver it.
@main
struct EmberKoiPhoneApp: App {
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 18) {
                Image("Emblem")
                    .resizable()
                    .frame(width: 96, height: 96)
                    .clipShape(Circle())
                    .shadow(color: .pink.opacity(0.5), radius: 24)
                Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "EmberKoi")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                Text("This app lives on your Apple Watch.\nOpen it from the watch's app list.")
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                Image(systemName: "applewatch")
                    .font(.system(size: 40))
                    .foregroundStyle(.tint)
                    .padding(.top, 8)
            }
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
            .preferredColorScheme(.dark)
        }
    }
}
