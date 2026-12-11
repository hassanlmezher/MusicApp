import UIKit

/// UIKit chrome that SwiftUI can't style directly.
enum Appearance {
    static func configure() {
        // Condensed heavy large titles to match the display type used in the app.
        let large = UIFont.systemFont(ofSize: 36, weight: .heavy, width: .condensed)
        let title = UIFont.systemFont(ofSize: 17, weight: .bold)

        let top = UINavigationBarAppearance()
        top.configureWithTransparentBackground()
        top.largeTitleTextAttributes = [.font: large, .foregroundColor: UIColor.white]
        top.titleTextAttributes = [.font: title, .foregroundColor: UIColor.white]

        let scrolled = UINavigationBarAppearance()
        scrolled.configureWithDefaultBackground()
        scrolled.backgroundEffect = UIBlurEffect(style: .systemChromeMaterialDark)
        scrolled.largeTitleTextAttributes = top.largeTitleTextAttributes
        scrolled.titleTextAttributes = top.titleTextAttributes

        UINavigationBar.appearance().scrollEdgeAppearance = top
        UINavigationBar.appearance().standardAppearance = scrolled
        UINavigationBar.appearance().compactAppearance = scrolled
    }
}
