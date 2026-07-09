import Foundation

/// A group is not catalog state — it's a fact about the filesystem: a
/// first-level subdirectory of the library folder. `id` is the folder name,
/// which is also how membership is determined (see `SoundStore.sounds(in:)`).
struct SoundGroup: Identifiable, Equatable {
    let name: String
    var id: String { name }
}
