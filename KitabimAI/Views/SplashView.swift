import SwiftUI
import UIKit

struct SplashView: View {
    var body: some View {
        GeometryReader { geometry in
            let badgeWidth = geometry.size.width * 0.13
            let badgeHeight = geometry.size.height * 0.055
            let spinnerSize = min(badgeWidth, badgeHeight) * 0.70

            ZStack(alignment: .topLeading) {
                Image("KitabimLaunch")
                    .resizable()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .accessibilityHidden(true)

                // The original PNG contains a printed spinner at this location.
                // An opaque badge hides it completely; the native indicator above
                // the badge animates independently of the background image.
                RoundedRectangle(cornerRadius: min(badgeWidth, badgeHeight) / 2)
                    .fill(Color(red: 0.24, green: 0.14, blue: 0.23))
                    .frame(width: badgeWidth, height: badgeHeight)
                    .overlay {
                        KitabimSplashSpinner()
                            .frame(width: 37, height: 37)
                            .scaleEffect(spinnerSize / 37)
                    }
                    .position(x: geometry.size.width * 0.5,
                              y: geometry.size.height * 0.844)
            }
        }
        .ignoresSafeArea()
    }
}

private struct KitabimSplashSpinner: UIViewRepresentable {
    func makeUIView(context: Context) -> UIActivityIndicatorView {
        let indicator = UIActivityIndicatorView(style: .large)
        indicator.color = .white
        indicator.hidesWhenStopped = false
        indicator.isAccessibilityElement = true
        indicator.accessibilityLabel = "يۈكلىنىۋاتىدۇ"
        indicator.startAnimating()
        return indicator
    }

    func updateUIView(_ indicator: UIActivityIndicatorView, context: Context) {
        if !indicator.isAnimating { indicator.startAnimating() }
    }

    static func dismantleUIView(_ indicator: UIActivityIndicatorView, coordinator: ()) {
        indicator.stopAnimating()
    }
}

struct SplashView_Previews: PreviewProvider {
    static var previews: some View {
        SplashView()
            .previewDisplayName("Animated splash — use Live Preview")
    }
}
