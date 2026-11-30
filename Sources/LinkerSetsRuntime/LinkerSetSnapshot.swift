#if objectFormat(MachO) || objectFormat(ELF) || objectFormat(Wasm) || objectFormat(COFF)
/// The records of one kind that a full read of a ``LinkerSet`` found, and the values they
/// produce, remembered image by image so a later read can take only what changed.
///
/// Take one with ``LinkerSet/snapshot``, keep it, and pass it to ``LinkerSet/changes(since:)``
/// when images may have been loaded or unloaded:
///
/// ```swift
/// let listeners = LinkerSet<Listener>(kind: .listeners)
/// var snapshot = listeners.snapshot
/// register(snapshot.values)
///
/// // On each lifecycle event:
/// if let changes = listeners.changes(since: snapshot) {
///     register(changes.addedValues)
///     snapshot = changes.snapshot
/// }
/// ```
///
/// A snapshot holds the identity of every image the loader had mapped when it was taken, with
/// that image's records of the set's kind, and the loader's count of loads and unloads, which
/// tells a later read in O(1) whether anything changed. A snapshot of any age gives the changes
/// since it was taken.
public struct LinkerSetSnapshot<Value> {
    /// The kind of record the snapshot holds.
    public let kind: LinkerSetKind
    /// The loader's count of loads and unloads when the snapshot was taken, or `nil` where the
    /// loader keeps none (Windows).
    let generation: LinkerSetSection.LoadedImages.Generation?
    /// Every image mapped when the snapshot was taken, in the loader's order, with its records of
    /// `kind`.
    let images: [Image]

    /// One mapped image's records of the snapshot's kind, and those that produce a `Value` with
    /// their values.
    struct Image {
        let identity: LinkerSetSection.LoadedImages.Image.Identity
        let records: [LinkerSetRecord]
        let members: [LinkerSetMember<Value>]
    }

    /// Every record of the snapshot's kind, in the order ``LinkerSet/records`` gives them: image
    /// by image in the loader's order, and within an image in the order the linker laid them out.
    ///
    /// - Complexity: O(*n*) in the snapshot's records.
    public var records: [LinkerSetRecord] {
        images.flatMap(\.records)
    }

    /// Each record that produces a `Value`, with its value, in the order of ``records``.
    ///
    /// The values were read when the snapshot was taken, one accessor call per record; reading
    /// them here calls no accessor. A record whose accessor declines `Value` is left out.
    ///
    /// - Complexity: O(*n*) in the snapshot's records.
    public var members: [LinkerSetMember<Value>] {
        images.flatMap(\.members)
    }

    /// The value of each record that produces a `Value`, in the order of ``records``: the values
    /// of ``members``.
    ///
    /// - Complexity: O(*n*) in the snapshot's records.
    public var values: [Value] {
        images.flatMap { $0.members.map(\.value) }
    }
}

extension LinkerSetSnapshot: Sendable where Value: Sendable {}

extension LinkerSetSnapshot.Image: Sendable where Value: Sendable {}

extension LinkerSetSnapshot {
    /// The snapshot of `kind` that `loaded` gives, reading every image's records.
    init(kind: LinkerSetKind, loaded: LinkerSetSection.LoadedImages) {
        self.init(kind: kind, generation: loaded.generation, images: loaded.images.map { image in
            Image(identity: image.identity, kind: kind, records: image.records ?? [])
        })
    }

    /// The identities of the snapshot's images.
    var identities: Set<LinkerSetSection.LoadedImages.Image.Identity> {
        Set(images.map(\.identity))
    }

    /// What changed between this snapshot and `loaded`, the images mapped now, read with this
    /// snapshot's identities skipped: the records of images `loaded` read, the records of this
    /// snapshot's images that `loaded` no longer lists, and the snapshot to take next. `nil` when
    /// the loader keeps no generation and lists the same images as this snapshot.
    ///
    /// - Complexity: O(*m* + *n*), *m* the images and *n* the records of the snapshot's kind.
    func changes(to loaded: LinkerSetSection.LoadedImages) -> LinkerSetChanges<Value>? {
        guard loaded.generation != nil || !lists(sameImagesAs: loaded) else { return nil }
        let previous = Dictionary(images.map { ($0.identity, $0) }, uniquingKeysWith: { first, _ in first })
        let current = loaded.images.map { image in
            image.records.map { Image(identity: image.identity, kind: kind, records: $0) }
                ?? previous[image.identity]
                ?? Image(identity: image.identity, kind: kind, records: [])
        }
        let added = zip(loaded.images, current).filter { $0.0.records != nil }.map(\.1)
        let mapped = Set(loaded.images.map(\.identity))
        return LinkerSetChanges(
            added: added.flatMap(\.records),
            addedMembers: added.flatMap(\.members),
            removed: images.filter { !mapped.contains($0.identity) }.flatMap(\.records),
            snapshot: LinkerSetSnapshot(kind: kind, generation: loaded.generation, images: current)
        )
    }
}

extension LinkerSetSnapshot {
    /// Whether `loaded` lists the images this snapshot holds, in the same order.
    fileprivate func lists(sameImagesAs loaded: LinkerSetSection.LoadedImages) -> Bool {
        images.map(\.identity) == loaded.images.map(\.identity)
    }
}

extension LinkerSetSnapshot.Image {
    /// The image `identity`'s records of `kind`, from `records`, its records of every kind, with
    /// the value of each that produces a `Value`, read by one accessor call per record.
    fileprivate init(identity: LinkerSetSection.LoadedImages.Image.Identity, kind: LinkerSetKind, records: [LinkerSetRecord]) {
        let records = records.filter { $0.belongs(to: kind) }
        self.init(identity: identity, records: records, members: records.compactMap { record in
            (try? record.value(as: Value.self)).map { LinkerSetMember(record: record, value: $0) }
        })
    }
}
#endif
