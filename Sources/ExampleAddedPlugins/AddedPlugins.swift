import LinkerSets

// Records in a shared library no program links: the test that follows loads with
// LinkerSet.changes(since:) opens it with `dlopen` (SHARED_LIBRARIES in scripts/modules.py) after
// taking its snapshots, and nothing else opens it. The kinds are "dyn5" and "dyn6".

/// The library's records.
enum AddedPlugins {
    /// The first record of kind "dyn5".
    @LinkerSetEntry(kind: 0x6479_6E35)
    static let first = 50

    /// The second record of kind "dyn5".
    @LinkerSetEntry(kind: 0x6479_6E35)
    static let second = 60

    /// The record of kind "dyn6".
    @LinkerSetEntry(kind: 0x6479_6E36)
    static let other = 70
}
