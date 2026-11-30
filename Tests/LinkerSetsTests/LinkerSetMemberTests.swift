// Records paired with their values: one accessor call per record per read, and pairs that line up
// with the records they came from when a kind stores more than one type. Records and images are
// built by hand, kind "lsm1"; each test counts its own accessor calls in a counter of its own, so
// tests running in parallel don't disturb each other's counts.

#if objectFormat(MachO) || objectFormat(ELF) || objectFormat(Wasm) || objectFormat(COFF)
import LinkerSets
@testable import LinkerSetsRuntime
import Synchronization
import Testing

/// Accessor calls made by the records of "A full read calls each accessor once".
private let fullReadCalls = Atomic<Int>(0)
/// Accessor calls made by the records of "An added image's records call their accessors once".
private let addedImageCalls = Atomic<Int>(0)

@Suite("LinkerSetMember: records with their values")
struct LinkerSetMemberTests {
    @Test("A full read calls each accessor once, and reading its members and values calls none")
    func fullReadCallsOnce() {
        let literals: [LinkerSetRecord.Literal] = [
            (0x6C73_6D31, 0, { outValue, type, _, _ in
                fullReadCalls.add(1, ordering: .relaxed)
                return LinkerSetRecord.__store(1, into: outValue, ifAsked: type)
            }, 10, 0),
            (0x6C73_6D31, 0, { outValue, type, _, _ in
                fullReadCalls.add(1, ordering: .relaxed)
                return LinkerSetRecord.__store(2, into: outValue, ifAsked: type)
            }, 20, 0),
        ]
        let records = literals.withUnsafeBytes { LinkerSetSection.records(in: $0) }
        let image = LinkerSetSection.LoadedImages.Image.Identity(address: 0x1000, instance: 1, name: "")
        let loaded = LinkerSetSection.LoadedImages(generation: .init(loads: 1, unloads: 0), images: [.init(identity: image, records: records)])
        let expectedCalls = 2
        let expectedValues = [1, 2]

        let sut = LinkerSetSnapshot<Int>(kind: LinkerSetKind(rawValue: 0x6C73_6D31), loaded: loaded)
        let members = sut.members
        let values = sut.values

        #expect(fullReadCalls.load(ordering: .relaxed) == expectedCalls)
        #expect(members.map(\.value) == expectedValues)
        #expect(members.map(\.record) == records)
        #expect(values == expectedValues)
    }

    @Test("An added image's records call their accessors once, and a kept image's records none")
    func addedImageCallsOnce() throws {
        let literals: [LinkerSetRecord.Literal] = [
            (0x6C73_6D31, 0, { outValue, type, _, _ in
                addedImageCalls.add(1, ordering: .relaxed)
                return LinkerSetRecord.__store(1, into: outValue, ifAsked: type)
            }, 10, 0),
            (0x6C73_6D31, 0, { outValue, type, _, _ in
                addedImageCalls.add(1, ordering: .relaxed)
                return LinkerSetRecord.__store(2, into: outValue, ifAsked: type)
            }, 20, 0),
        ]
        let records = literals.withUnsafeBytes { LinkerSetSection.records(in: $0) }
        let kept = LinkerSetSection.LoadedImages.Image.Identity(address: 0x1000, instance: 1, name: "")
        let added = LinkerSetSection.LoadedImages.Image.Identity(address: 0x2000, instance: 2, name: "")
        let snapshot = LinkerSetSnapshot<Int>(kind: LinkerSetKind(rawValue: 0x6C73_6D31), loaded: .init(
            generation: .init(loads: 1, unloads: 0), images: [.init(identity: kept, records: [records[0]])]))
        let loaded = LinkerSetSection.LoadedImages(generation: .init(loads: 2, unloads: 0), images: [
            .init(identity: kept, records: nil), .init(identity: added, records: [records[1]]),
        ])
        let expectedCalls = 2
        let expectedAdded = [2]
        let expectedValues = [1, 2]

        let actual = try #require(snapshot.changes(to: loaded))
        let addedMembers = actual.addedMembers
        let addedValues = actual.addedValues
        let members = actual.snapshot.members

        #expect(addedImageCalls.load(ordering: .relaxed) == expectedCalls)
        #expect(addedMembers.map(\.value) == expectedAdded)
        #expect(addedMembers.map(\.record) == [records[1]])
        #expect(addedValues == expectedAdded)
        #expect(members.map(\.value) == expectedValues)
    }

    @Test("Where a kind stores two types, each set's members are its type's records, paired with their own values")
    func twoValueTypes() {
        let literals: [LinkerSetRecord.Literal] = [
            (0x6C73_6D31, 0, { outValue, type, _, _ in LinkerSetRecord.__store(1, into: outValue, ifAsked: type) }, 10, 0),
            (0x6C73_6D31, 0, { outValue, type, _, _ in LinkerSetRecord.__store("two", into: outValue, ifAsked: type) }, 20, 0),
            (0x6C73_6D31, 0, { outValue, type, _, _ in LinkerSetRecord.__store(3, into: outValue, ifAsked: type) }, 30, 0),
            (0x6C73_6D31, 0, { outValue, type, _, _ in LinkerSetRecord.__store("four", into: outValue, ifAsked: type) }, 40, 0),
        ]
        let records = literals.withUnsafeBytes { LinkerSetSection.records(in: $0) }
        let image = LinkerSetSection.LoadedImages.Image.Identity(address: 0x1000, instance: 1, name: "")
        let loaded = LinkerSetSection.LoadedImages(generation: .init(loads: 1, unloads: 0), images: [.init(identity: image, records: records)])
        let expectedIntegers: [UInt: Int] = [10: 1, 30: 3]
        let expectedStrings: [UInt: String] = [20: "two", 40: "four"]

        let integers = LinkerSetSnapshot<Int>(kind: LinkerSetKind(rawValue: 0x6C73_6D31), loaded: loaded).members
        let strings = LinkerSetSnapshot<String>(kind: LinkerSetKind(rawValue: 0x6C73_6D31), loaded: loaded).members

        #expect(Dictionary(uniqueKeysWithValues: integers.map { ($0.record.context, $0.value) }) == expectedIntegers)
        #expect(Dictionary(uniqueKeysWithValues: strings.map { ($0.record.context, $0.value) }) == expectedStrings)
        #expect(integers.map(\.record) == [records[0], records[2]])
        #expect(strings.map(\.record) == [records[1], records[3]])
    }
}
#endif
