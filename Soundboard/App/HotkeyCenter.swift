import Foundation
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    static func sound(_ id: UUID) -> Self {
        Self("sound-\(id.uuidString)")
    }
}

/// Registers a global key-down handler per sound. KeyboardShortcuts persists
/// the actual key combos in UserDefaults under the per-sound name.
@MainActor
final class HotkeyCenter {
    private let store: SoundStore
    private let player: SoundPlayer

    init(store: SoundStore, player: SoundPlayer) {
        self.store = store
        self.player = player
        store.onImport = { [weak self] sound in self?.register(sound) }
        store.onDelete = { [weak self] sound in self?.unregister(sound) }
    }

    func registerAll() {
        for sound in store.sounds { register(sound) }
    }

    func register(_ sound: Sound) {
        let id = sound.id
        KeyboardShortcuts.onKeyDown(for: .sound(id)) { [weak self] in
            guard let self, let current = self.store.sounds.first(where: { $0.id == id }) else { return }
            self.player.trigger(current)
        }
    }

    func unregister(_ sound: Sound) {
        KeyboardShortcuts.reset(.sound(sound.id)) // clears the persisted combo
    }

    /// Clears the persisted key combos for sounds that no longer exist —
    /// e.g. entries dropped during catalog migration — so orphaned bindings
    /// don't linger in UserDefaults (and keep firing no-op handlers) forever.
    func cleanupBindings(for ids: [UUID]) {
        for id in ids {
            KeyboardShortcuts.reset(.sound(id))
        }
    }
}
