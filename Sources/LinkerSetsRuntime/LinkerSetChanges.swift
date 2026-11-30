#if objectFormat(MachO) || objectFormat(ELF) || objectFormat(Wasm) || objectFormat(COFF)
/// The records of one kind that images loaded or unloaded since a ``LinkerSetSnapshot`` added or
/// took away, and the snapshot to pass next time.
///
/// ``LinkerSet/changes(since:)`` returns one when the loader's images changed. A load and an
/// unload in between can leave the images as they were, and then ``added`` and ``removed`` are
/// both empty; pass ``snapshot`` on anyway, so the next check is O(1) again.
public struct LinkerSetChanges<Value> {
    /// The records of the images loaded since the snapshot, image by image in the loader's order,
    /// and within an image in the order the linker laid them out.
    public let added: [LinkerSetRecord]
    /// Each record in ``added`` that produces a `Value`, with its value, in the same order.
    ///
    /// Each value was read by one call to its record's accessor; a record whose accessor declines
    /// `Value` is left out.
    public let addedMembers: [LinkerSetMember<Value>]
    /// The value of each record in ``added`` that produces a `Value`, in the same order: the
    /// values of ``addedMembers``.
    ///
    /// - Complexity: O(*n*) in ``addedMembers``.
    public var addedValues: [Value] {
        addedMembers.map(\.value)
    }
    /// The snapshot's records whose image the loader has unmapped since, in the snapshot's order.
    ///
    /// Each one equals the record an earlier read or ``added`` gave (``LinkerSetRecord`` is
    /// `Hashable`, by its fields and its accessor's address), so a client that kept each value
    /// beside its record drops exactly the values these records made. Use them to tell which
    /// records are gone, never to ask for a value: each one's accessor was in the image that went
    /// away, so ``LinkerSetRecord/value(as:)`` would call into unmapped memory. Values read from
    /// these records earlier may point into that image too.
    public let removed: [LinkerSetRecord]
    /// The records of the set's kind in the images mapped now: the snapshot's, less ``removed``,
    /// with ``added`` in their images' places. Pass it to the next ``LinkerSet/changes(since:)``.
    public let snapshot: LinkerSetSnapshot<Value>
}

extension LinkerSetChanges: Sendable where Value: Sendable {}
#endif
