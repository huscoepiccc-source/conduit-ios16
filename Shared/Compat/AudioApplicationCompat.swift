//  iOS 16 compatibility (fork: conduit-ios16, see docs/fork/iOS16兼容清单.md).
//
//  `AVAudioApplication` (record permission, input mute) is iOS 17+. The
//  codemod points its uses here: iOS 17+ goes to AVAudioApplication, iOS 16
//  to AVAudioSession's record permission. System input mute has no iOS 16
//  equivalent, so there it reads as "not muted" and setting it is a no-op
//  (the call's own mute still works: it stops sending audio).

import AVFoundation

enum AudioApplicationCompat {
    enum RecordPermission: Equatable {
        case undetermined
        case denied
        case granted
    }

    static var recordPermission: RecordPermission {
        if #available(iOS 17.0, macOS 14.0, watchOS 10.0, *) {
            switch AVAudioApplication.shared.recordPermission {
            case .granted: return .granted
            case .denied: return .denied
            default: return .undetermined
            }
        }
        #if os(macOS)
        return .granted
        #else
        switch AVAudioSession.sharedInstance().recordPermission {
        case .granted: return .granted
        case .denied: return .denied
        default: return .undetermined
        }
        #endif
    }

    static func requestRecordPermission() async -> Bool {
        if #available(iOS 17.0, macOS 14.0, watchOS 10.0, *) {
            return await AVAudioApplication.requestRecordPermission()
        }
        #if os(macOS)
        return true
        #else
        return await withCheckedContinuation { continuation in
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
        #endif
    }

    /// `AVSpeechSynthesizer.availableVoicesDidChangeNotification` (iOS 17+);
    /// never posted on iOS 16.
    static var availableVoicesDidChangeNotification: Notification.Name {
        if #available(iOS 17.0, macOS 14.0, watchOS 10.0, *) {
            return AVSpeechSynthesizer.availableVoicesDidChangeNotification
        }
        return Notification.Name("conduit-ios16.availableVoicesDidChange.unavailable")
    }

    // MARK: Input mute (iOS 17+ only)

    /// Never posted on iOS 16.
    static var inputMuteStateChangeNotification: Notification.Name {
        if #available(iOS 17.0, macOS 14.0, watchOS 10.0, *) {
            return AVAudioApplication.inputMuteStateChangeNotification
        }
        return Notification.Name("conduit-ios16.inputMuteStateChange.unavailable")
    }

    static var notificationObject: AnyObject? {
        if #available(iOS 17.0, macOS 14.0, watchOS 10.0, *) {
            return AVAudioApplication.shared
        }
        return nil
    }

    static var isInputMuted: Bool {
        if #available(iOS 17.0, macOS 14.0, watchOS 10.0, *) {
            return AVAudioApplication.shared.isInputMuted
        }
        return false
    }

    static func setInputMuted(_ muted: Bool) throws {
        if #available(iOS 17.0, macOS 14.0, watchOS 10.0, *) {
            try AVAudioApplication.shared.setInputMuted(muted)
        }
    }
}
