// Equality by every field, the accessor by its address: clients keep a record beside the value made
// from it and find that value again when LinkerSetChanges.removed names the record.
extension LinkerSetRecord: Hashable {
    /// Whether two records are the same record: equal in kind, accessor, context and reserved
    /// words.
    ///
    /// A record's accessor is a function in the record's own image, so records in different images
    /// are never equal, even with the same kind and a zero context, and a record read again from the
    /// same image, by another read or a later snapshot, equals the one read before. Keep a record
    /// beside the value made from it, and look the value up again when the record comes back in
    /// ``LinkerSetChanges/removed``.
    ///
    /// A library unloaded and then loaded again at the same address gives records equal to its old
    /// ones. ``LinkerSetChanges`` lists such a library's old records in ``LinkerSetChanges/removed``
    /// and its new ones in ``LinkerSetChanges/added``: drop what `removed` names before adding what
    /// `added` holds. Within one image, a linker that folds identical functions can give two records
    /// of one kind and context the same accessor; those two records are equal, and produce the same
    /// values.
    ///
    /// - Complexity: O(1).
    public static func == (lhs: LinkerSetRecord, rhs: LinkerSetRecord) -> Bool {
        lhs.kind == rhs.kind
            && lhs.reserved1 == rhs.reserved1
            && lhs.accessorAddress == rhs.accessorAddress
            && lhs.context == rhs.context
            && lhs.reserved2 == rhs.reserved2
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(kind)
        hasher.combine(reserved1)
        hasher.combine(accessorAddress)
        hasher.combine(context)
        hasher.combine(reserved2)
    }
}

extension LinkerSetRecord {
    /// The accessor's address, which tells records apart: C function pointers are neither
    /// `Equatable` nor `Hashable`, and an address is their identity.
    // A C function pointer is one pointer-sized word, nil as zero, on every platform the library
    // supports (a table index on WebAssembly), so the cast reads that word and nothing else.
    fileprivate var accessorAddress: UnsafeRawPointer? {
        unsafeBitCast(accessor, to: UnsafeRawPointer?.self)
    }
}
