#if objectFormat(MachO) || objectFormat(ELF) || objectFormat(Wasm) || objectFormat(COFF)
extension LinkerSet {
    /// Every record of this set's kind and their values, as ``records`` and ``values`` give them,
    /// remembered image by image for ``changes(since:)``.
    ///
    /// - Complexity: O(*n*) in the number of records of every kind in every loaded image.
    public var snapshot: LinkerSetSnapshot<Value> {
        LinkerSetSnapshot(kind: kind, loaded: LinkerSetSection.images(skipping: []))
    }

    /// The records images loaded and unloaded since `snapshot` added and took away, or `nil` when
    /// the loader's images haven't changed since it was taken.
    ///
    /// Only images the snapshot doesn't hold are read: the result's
    /// ``LinkerSetChanges/snapshot`` keeps the records of every image still mapped from
    /// `snapshot`. A snapshot of another kind holds none of this set's records, so it is taken
    /// as holding no images: every record of this set's kind comes back in
    /// ``LinkerSetChanges/added``, and none of the other kind's in any part of the result.
    ///
    /// Telling whether anything changed is O(1) on Apple platforms, Linux, Android 11 and later,
    /// and WebAssembly, whose loaders count their loads and unloads. Windows keeps no such count,
    /// and neither does Android before 11, so there it compares the loader's list of images with
    /// the snapshot's, O(*m*) in the images.
    ///
    /// - Parameter snapshot: A snapshot from ``snapshot`` or an earlier change's
    ///   ``LinkerSetChanges/snapshot``.
    /// - Returns: The changes, or `nil` when no image was loaded or unloaded.
    /// - Complexity: O(1) when nothing changed and the loader counts; otherwise O(*m* + *n*), *m*
    ///   the loaded images and *n* the records of every kind in the images loaded since `snapshot`.
    public func changes(since snapshot: LinkerSetSnapshot<Value>) -> LinkerSetChanges<Value>? {
        // Keeping any image of another kind's snapshot would keep that kind's records.
        let previous = snapshot.kind == kind ? snapshot : LinkerSetSnapshot(kind: kind, generation: nil, images: [])
        if let generation = previous.generation, generation == LinkerSetSection.generation { return nil }
        return previous.changes(to: LinkerSetSection.images(skipping: previous.identities))
    }
}
#endif
