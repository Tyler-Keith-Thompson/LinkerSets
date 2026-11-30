# Planted bugs for LinkerSetsRuntime; run with `just mutate LinkerSetsRuntime`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/LinkerSetsRuntime/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design), left out of the list:
# - Dropping LinkerSet.records' `guard kind != .emptySlot`: on Mach-O, where `just mutate` runs, no
#   image holds a kind-0 record (the ELF and Wasm readers' empty-slot markers don't exist there),
#   and LinkerSetRecord.belongs(to:) refuses kind 0 anyway, so the filter returns nothing for it.
#   belongs(to:)'s own empty-slot and accessor tests are pinned by LinkerSetChangesTests' records
#   built by hand.
# - Dropping the Mach-O remove-image callback's removal, or its count of unloads: dyld doesn't unmap
#   an image that holds Swift code, so only the C library in Tests/UnmappedLibrary, which the
#   mutation workspace's SwiftPM build doesn't build, shows it. Under Bazel,
#   LinkerSetsDynamicTests' UnmappedLibraryTests would catch it (removed would come back empty);
#   not run with the mutant. LinkerSetChangesTests pins what a
#   removed image means on lists built by hand.
# - Dropping a field from LinkerSetRecord's hash(into:): a hash that combines fewer fields is still
#   consistent with ==, so every Set and Dictionary still behaves; only collisions grow.
# - Not counting a load in the Mach-O add-image callback: only an image loaded after a snapshot
#   shows it, and the mutation workspace's `swift build --build-tests` doesn't build the shared
#   libraries LinkerSetsDynamicTests opens, so that target can't be in TESTS. Checked by hand under
#   Bazel: FollowingLoadsTests fails with it (changes(since:) gives nil after the dlopen).
#
# The ELF, Wasm and COFF readers aren't compiled on the Mac, so they take no mutants here; their
# walks over hand-built bytes are tested on every platform they build for.
#
# Most of this module is the record's layout: stored properties and a tuple typealias, which a
# mutant schema (a run-time switch around an expression or statement) cannot change. The layout
# tests in LinkerSetsTests pin each field's size, stride, alignment and offset instead.

TESTS = ["LinkerSetsTests"]

K = "LinkerSetKind.swift"
S = "LinkerSet.swift"
R = "LinkerSetRecord.swift"
B = "LinkerSetSection.swift"
M = "LinkerSetSection+MachO.swift"
N = "LinkerSetSnapshot.swift"
C = "LinkerSet+Snapshot.swift"
H = "LinkerSetRecord+Hashable.swift"

MUTANTS = [
    Mutant("kindignored", K, "self.rawValue = rawValue", "self.rawValue = 0", mode="stmt"),
    Mutant("kindoffbyone", K, "self.rawValue = rawValue", "self.rawValue = rawValue &+ 1", mode="stmt"),

    # Kind filtering: which records a set holds.
    Mutant("anykind", R, "self.kind == kind", "true"),
    Mutant("otherkinds", R, "self.kind == kind", "self.kind != kind"),
    Mutant("anyversion", R, "accessor != nil && isSupportedVersion", "accessor != nil"),
    Mutant("emptyslotkept", R, "kind != .emptySlot", "true"),
    Mutant("nilaccessorkept", R, "accessor != nil && isSupportedVersion", "isSupportedVersion"),
    Mutant("reserved1ignored", R, "reserved1 == 0 && reserved2 == 0", "reserved2 == 0"),
    Mutant("reserved2ignored", R, "reserved1 == 0 && reserved2 == 0", "reserved1 == 0"),

    # The accessor's type check: a record produces a value only of its own type.
    Mutant("anytype", R, "type.load(as: Any.Type.self) == Value.self", "true"),
    Mutant("othertypes", R, "type.load(as: Any.Type.self) == Value.self", "type.load(as: Any.Type.self) != Value.self"),
    Mutant("neverproduced", R, "produced ? outValue.move() : nil", "nil"),
    Mutant("versionnotthrown", R, "guard isSupportedVersion else { throw .unsupportedVersion }", "", mode="stmt"),

    # Section bounds: every whole record in every image, and nothing past the section.
    Mutant("lastrecorddropped", B, "bytes.count / stride", "max(0, bytes.count / stride - 1)"),
    Mutant("misalignedoffset", B, "index * stride", "index * (stride / 2)"),
    Mutant("halfsection", M, "Int(size)", "Int(size) / 2"),
    Mutant("mainimageonly", M, 'observed.identities.append(.init(address: address, instance: observed.generation.loads, name: ""))',
           'if observed.identities.isEmpty { observed.identities.append(.init(address: address, instance: observed.generation.loads, name: "")) }', mode="stmt"),
    Mutant("knownread", M, "known.contains(identity)", "false"),

    # Snapshots and changes: an unchanged generation is no change, a foreign kind's snapshot holds
    # nothing, known images keep their records, and gone images' records are removed.
    Mutant("generationignored", C, "if let generation = previous.generation, generation == LinkerSetSection.generation { return nil }", "", mode="stmt"),
    Mutant("generationalwaysequal", C, "generation == LinkerSetSection.generation", "true"),
    Mutant("foreignkept", C, "snapshot.kind == kind", "true"),
    Mutant("nothingskipped", C, "previous.identities", "[]"),
    Mutant("sameimageschanged", N, "guard loaded.generation != nil || !lists(sameImagesAs: loaded) else { return nil }", "", mode="stmt"),
    Mutant("generationnil", N, "loaded.generation != nil", "false"),
    Mutant("keptdropped", N, "previous[image.identity]", "nil"),
    Mutant("addedkept", N, "$0.0.records != nil", "true"),
    Mutant("removednone", N, "!mapped.contains($0.identity)", "false"),
    Mutant("removedall", N, "!mapped.contains($0.identity)", "true"),
    Mutant("oldgeneration", N, "loaded.generation", "generation", nth=2),
    Mutant("kindunfiltered", N, "records.filter { $0.belongs(to: kind) }", "records"),
    Mutant("addedmembersall", N, "added.flatMap(\\.members)", "current.flatMap(\\.members)"),
    Mutant("membersfirstimage", N, "images.flatMap(\\.members)", "Array(images.prefix(1)).flatMap(\\.members)"),

    # Equality: every field counts, the accessor by its address, and equal records hash the same.
    Mutant("equalignoreskind", H, "lhs.kind == rhs.kind", "true"),
    Mutant("equalignoresaccessor", H, "lhs.accessorAddress == rhs.accessorAddress", "true"),
    Mutant("equalignorescontext", H, "lhs.context == rhs.context", "true"),
    Mutant("equalignoresreserved1", H, "lhs.reserved1 == rhs.reserved1", "true"),
    Mutant("equalignoresreserved2", H, "lhs.reserved2 == rhs.reserved2", "true"),
]
