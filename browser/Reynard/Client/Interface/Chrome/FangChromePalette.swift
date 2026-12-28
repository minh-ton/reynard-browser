import UIKit

enum FangChromePalette {
    static let surface = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.071, green: 0.094, blue: 0.125, alpha: 1)
            : .secondarySystemBackground
    }

    static let field = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.145, green: 0.173, blue: 0.212, alpha: 1)
            : .systemBackground
    }

    static let accent = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.455, green: 0.663, blue: 0.898, alpha: 1)
            : UIColor(red: 0.173, green: 0.349, blue: 0.580, alpha: 1)
    }

    static let divider = UIColor.separator.withAlphaComponent(0.42)
}
