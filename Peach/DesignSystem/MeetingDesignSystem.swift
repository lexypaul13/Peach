import SwiftUI
import Observation

// MARK: - Design System

enum MeetingPalette {
    static let black = Color(red: 0, green: 0, blue: 0)
    static let white = Color(red: 1, green: 1, blue: 1)
    static let brown = Color(red: 179 / 255, green: 143 / 255, blue: 113 / 255)
    static let darkBrown = Color(red: 102 / 255, green: 73 / 255, blue: 52 / 255)
    static let beige = Color(red: 231 / 255, green: 219 / 255, blue: 209 / 255)
    static let inkSoft = Color(red: 0.20, green: 0.20, blue: 0.20)
}

extension FolderAccent {
    var color: Color {
        switch self {
        case .brown: MeetingPalette.brown
        case .beige: MeetingPalette.beige
        case .black: MeetingPalette.black
        }
    }
}

extension Font {
    static func meetingDisplay(_ size: CGFloat, relativeTo style: TextStyle = .largeTitle) -> Font {
        .custom("Helvetica Neue", size: size, relativeTo: style)
    }

    static func meetingLabel(_ size: CGFloat = 12, relativeTo style: TextStyle = .caption) -> Font {
        .custom("Helvetica Neue", size: size, relativeTo: style)
    }
}
