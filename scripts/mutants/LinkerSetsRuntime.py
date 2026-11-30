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
#   an image that holds Swift code, so a dlclose'd library with records stays in the list either
#   way, and the images dyld does unmap hold no records. Checked by hand under Bazel:
#   UnloadingLibraryTests passes with it, and the library's 2 records are still found after the
#   last dlclose. LinkerSetChangesTests pins what a removed image means on lists built by hand.
#
# The ELF, Wasm and COFF readers aren't compiled on the Mac, so they take no mutants here; their
# walks over hand-built bytes are tested on every platform they build for.
#
# Most of this module is the record's layout: stored properties and a tuple typealias, which a
# mutant schema (a run-time switch around an expression or statement) cannot change. The layout
# tests in LinkerSetsTests pin each field's size, stride, alignment and offset instead.

TESTS = ["LinkerSetsTests", "LinkerSetsDynamicTests"]

K = "LinkerSetKind.swift"
S = "LinkerSet.swift"
R = "LinkerSetRecord.swift"
B = "LinkerSetSection.swift"
M = "LinkerSetSection+MachO.swift"
N = "LinkerSetSnapshot.swift"
C = "LinkerSet+Snapshot.swift"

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
    Mutant("knownread", M, "known.contains(identity) ? nil : records", "false ? nil : records"),
    Mutant("loadsuncounted", M, "loads: observed.generation.loads &+ 1", "loads: observed.generation.loads"),

    # Snapshots and changes: an unchanged generation is no change, a foreign kind's snapshot holds
    # nothing, known images keep their records, and gone images' records are removed.
    Mutant("generationignored", C, "if let generation = previous.generation, generation == LinkerSetSection.generation { return nil }", "", mode="stmt"),
    Mutant("generationalwaysequal", C, "generation == LinkerSetSection.generation", "true"),
    Mutant("foreignkept", C, "snapshot.kind == kind ? snapshot :", "true ? snapshot :"),
    Mutant("nothingskipped", C, "skipping: previous.identities", "skipping: []"),
    Mutant("sameimageschanged", N, "guard loaded.generation != nil || !lists(sameImagesAs: loaded) else { return nil }", "", mode="stmt"),
    Mutant("generationnil", N, "guard loaded.generation != nil ||", "guard false ||"),
    Mutant("keptdropped", N, "?? previous[image.identity]", "?? nil"),
    Mutant("addedkept", N, "filter { $0.0.records != nil }", "filter { _ in true }"),
    Mutant("removednone", N, "images.filter { !mapped.contains($0.identity) }", "images.filter { _ in false }"),
    Mutant("removedall", N, "images.filter { !mapped.contains($0.identity) }", "images"),
    Mutant("oldgeneration", N, "snapshot: LinkerSetSnapshot(kind: kind, generation: loaded.generation", "snapshot: LinkerSetSnapshot(kind: kind, generation: generation"),
    Mutant("kindunfiltered", N, "let records = records.filter { $0.belongs(to: kind) }", "let records = records", mode="stmt"),
]
