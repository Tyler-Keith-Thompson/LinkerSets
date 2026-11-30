// Snapshots and changes(since:) over the records this test program links, with nothing loaded or
// unloaded. Kinds "lss1" and "lss2" belong to this file alone; "lss9" has no records. Each test
// takes its own snapshots.

#if objectFormat(MachO) || objectFormat(ELF) || objectFormat(Wasm) || objectFormat(COFF)
import LinkerSets
import Testing

private enum SnapshotFixtures {
    @LinkerSetEntry(kind: 0x6C73_7331)
    static let first = 1

    @LinkerSetEntry(kind: 0x6C73_7331)
    static let second = 2

    // Of kind "lss1" but a String, so a set of Ints holds its record but not its value.
    @LinkerSetEntry(kind: 0x6C73_7331)
    static let label = "not an Int"

    @LinkerSetEntry(kind: 0x6C73_7332)
    static let other = 100
}

@Suite("LinkerSet: snapshots")
struct LinkerSetSnapshotTests {
    @Test("A snapshot holds the records and values a full read gives, in the same order")
    func snapshotMatchesFullRead() {
        let sut = LinkerSet<Int>(kind: LinkerSetKind(rawValue: 0x6C73_7331))
        let expectedValues = sut.values
        let expectedContexts = sut.records.map(\.context)
        let expectedSortedValues = [1, 2]
        let expectedRecordCount = 3

        let actual = sut.snapshot

        #expect(actual.values == expectedValues)
        #expect(actual.records.map(\.context) == expectedContexts)
        #expect(actual.values.sorted() == expectedSortedValues)
        #expect(actual.records.count == expectedRecordCount)
        #expect(actual.kind == sut.kind)
    }

    @Test("Changes since a snapshot with no load or unload after it are nil")
    func unchangedIsNil() {
        let sut = LinkerSet<Int>(kind: LinkerSetKind(rawValue: 0x6C73_7331))
        let snapshot = sut.snapshot

        let actual = sut.changes(since: snapshot)

        #expect(actual == nil)
    }

    @Test("A kind with no records gives an empty snapshot, and changes since it are nil")
    func emptyKind() {
        let sut = LinkerSet<Int>(kind: LinkerSetKind(rawValue: 0x6C73_7339))

        let actual = sut.snapshot

        #expect(actual.records.isEmpty)
        #expect(actual.values.isEmpty)
        #expect(sut.changes(since: actual) == nil)
    }

    @Test("The empty-slot kind gives an empty snapshot, and changes since it are nil")
    func emptySlotKind() {
        let sut = LinkerSet<Int>(kind: LinkerSetKind(rawValue: 0))

        let actual = sut.snapshot

        #expect(actual.records.isEmpty)
        #expect(actual.values.isEmpty)
        #expect(sut.changes(since: actual) == nil)
    }

    @Test("Changes from another kind's snapshot hold every record of the set's own kind and none of the other's")
    func otherKindsSnapshot() throws {
        let sut = LinkerSet<Int>(kind: LinkerSetKind(rawValue: 0x6C73_7331))
        let other = LinkerSet<Int>(kind: LinkerSetKind(rawValue: 0x6C73_7332)).snapshot
        let expected = [1, 2]
        let expectedOther = [100]
        let expectedRecordCount = 3

        let actual = try #require(sut.changes(since: other))

        #expect(other.values == expectedOther)
        #expect(actual.addedValues.sorted() == expected)
        #expect(actual.added.count == expectedRecordCount)
        #expect(actual.added.allSatisfy { $0.kind.rawValue == 0x6C73_7331 })
        #expect(actual.removed.isEmpty)
        #expect(actual.snapshot.kind == sut.kind)
        #expect(actual.snapshot.values.sorted() == expected)
        #expect(actual.snapshot.records.allSatisfy { $0.kind.rawValue == 0x6C73_7331 })
    }

    @Test("The snapshot changes give is itself unchanged, so changes since it are nil")
    func changesSnapshotIsCurrent() throws {
        let sut = LinkerSet<Int>(kind: LinkerSetKind(rawValue: 0x6C73_7331))
        let other = LinkerSet<Int>(kind: LinkerSetKind(rawValue: 0x6C73_7332)).snapshot
        let changes = try #require(sut.changes(since: other))

        let actual = sut.changes(since: changes.snapshot)

        #expect(actual == nil)
    }
}
#endif
