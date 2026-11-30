#if objectFormat(MachO) || objectFormat(ELF) || objectFormat(Wasm) || objectFormat(COFF)
/// A record of a set and the value it produced, read together by one call to its accessor.
///
/// ``LinkerSetSnapshot/members`` and ``LinkerSetChanges/addedMembers`` give them. Keep what a
/// program makes from ``value`` keyed by ``record`` (``LinkerSetRecord`` is `Hashable`), and drop
/// it when ``LinkerSetChanges/removed`` names the record.
public struct LinkerSetMember<Value> {
    /// The record the value came from.
    public let record: LinkerSetRecord
    /// The value the record's accessor produced.
    public let value: Value
}

extension LinkerSetMember: Sendable where Value: Sendable {}
#endif
