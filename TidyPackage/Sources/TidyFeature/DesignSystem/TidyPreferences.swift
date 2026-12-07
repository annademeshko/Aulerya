import Foundation
import SwiftUI

enum TidyPreferences {
    static let appearanceKey = "tidy.appearance"
    static let hapticsKey = "tidy.haptics"
    static let videosKey = "tidy.includeVideos"
    static var hapticsEnabled: Bool { UserDefaults.standard.object(forKey: hapticsKey) as? Bool ?? true }
}
