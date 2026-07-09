import os

enum Log {
    static let audio = Logger(subsystem: "com.funnietech.soundboard", category: "audio")
    static let playback = Logger(subsystem: "com.funnietech.soundboard", category: "playback")
    static let persistence = Logger(subsystem: "com.funnietech.soundboard", category: "persistence")
}
