// Records as values a client keeps: equal when every field is, the accessor by its address, so a
// record found again (in a later read, or in LinkerSetChanges.removed) looks up what was made from
// it. Records are built from literals by hand; each test is self-contained, apart from the
// program's own records of kind "lse1", declared below.

#if objectFormat(MachO) || objectFormat(ELF) || objectFormat(Wasm) || objectFormat(COFF)
import Generators
import LinkerSets
@testable import LinkerSetsRuntime
import PropertyBased
import Sampling
import Testing

/// Two records of kind "lse1" with a zero context, read back by the equality tests.
enum EqualityFixtures {
    @LinkerSetEntry(kind: 0x6C73_6531)
    static let first = 1

    @LinkerSetEntry(kind: 0x6C73_6531)
    static let second = 2
}

@Suite("LinkerSetRecord: equality and hashing")
struct LinkerSetRecordEqualityTests {
    @Test("A record read twice from the same bytes is equal to itself and hashes the same")
    func sameBytes() {
        let literal: LinkerSetRecord.Literal = (0x6C73_6531, 0, { outValue, type, _, _ in LinkerSetRecord.__store(1, into: outValue, ifAsked: type) }, 7, 0)
        let expected: Set<LinkerSetRecord> = [withUnsafeBytes(of: literal) { $0.load(as: LinkerSetRecord.self) }]

        let actual = withUnsafeBytes(of: literal) { $0.load(as: LinkerSetRecord.self) }

        #expect(expected.contains(actual))
        #expect(expected.first == actual)
        #expect(expected.first?.hashValue == actual.hashValue)
    }

    @Test("Records that differ only in their accessor are not equal, even with the same kind and a zero context")
    func differentAccessors() {
        let literals: [LinkerSetRecord.Literal] = [
            (0x6C73_6531, 0, { outValue, type, _, _ in LinkerSetRecord.__store(1, into: outValue, ifAsked: type) }, 0, 0),
            (0x6C73_6531, 0, { outValue, type, _, _ in LinkerSetRecord.__store(2, into: outValue, ifAsked: type) }, 0, 0),
        ]
        let records = literals.withUnsafeBytes { LinkerSetSection.records(in: $0) }
        let expectedCount = 2

        let actual = Set(records)

        #expect(records[0] != records[1])
        #expect(actual.count == expectedCount)
    }

    @Test("Records that differ only in their kind, their context or a reserved field are not equal")
    func differentFields() {
        let accessor: LinkerSetRecord.Accessor = { _, _, _, _ in false }
        let base: LinkerSetRecord.Literal = (0x6C73_6531, 0, accessor, 5, 0)
        let others: [LinkerSetRecord.Literal] = [
            (0x6C73_6532, 0, accessor, 5, 0),
            (0x6C73_6531, 1, accessor, 5, 0),
            (0x6C73_6531, 0, accessor, 6, 0),
            (0x6C73_6531, 0, accessor, 5, 1),
        ]
        let record = withUnsafeBytes(of: base) { $0.load(as: LinkerSetRecord.self) }
        let expectedCount = 5

        let actual = others.map { other in withUnsafeBytes(of: other) { $0.load(as: LinkerSetRecord.self) } }

        #expect(actual.allSatisfy { $0 != record })
        #expect(Set(actual + [record]).count == expectedCount)
    }

    @Test("Two empty slots are equal")
    func emptySlots() {
        let bytes = [UInt8](repeating: 0, count: 2 * MemoryLayout<LinkerSetRecord>.stride)

        let actual = bytes.withUnsafeBytes { bytes in
            (0 ..< 2).map { bytes.load(fromByteOffset: $0 * MemoryLayout<LinkerSetRecord>.stride, as: LinkerSetRecord.self) }
        }

        #expect(actual[0] == actual[1])
        #expect(actual[0].accessor == nil)
    }

    @Test("A value kept beside its record is found again from the record a later read gives")
    func valueFoundAgain() throws {
        let sut = LinkerSet<Int>(kind: LinkerSetKind(rawValue: 0x6C73_6531))
        let kept = try Dictionary(uniqueKeysWithValues: sut.records.map { ($0, try $0.value(as: Int.self)) })
        let expected = [1, 2]

        let actual = sut.snapshot.records.compactMap { kept[$0] }

        #expect(actual.sorted() == expected)
        #expect(Set(sut.records).count == expected.count)
    }

    @Test("Records sharing an accessor are equal exactly when their kind, context and reserved fields are", .tags(.randomized))
    func equalityMatchesFields() async {
        // Small ranges, so that equal pairs come up often.
        let kind = Gen<UInt32>.value(in: 0 ... 2)
        let reserved = Gen<UInt32>.value(in: 0 ... 1)
        let context = Gen<UInt>.value(in: 0 ... 2)
        await propertyCheck(count: 500, input: kind, reserved, context, kind, reserved, context) { lhsKind, lhsReserved, lhsContext, rhsKind, rhsReserved, rhsContext in
            let accessor: LinkerSetRecord.Accessor = { _, _, _, _ in false }
            let lhsLiteral: LinkerSetRecord.Literal = (lhsKind, lhsReserved, accessor, lhsContext, UInt(lhsReserved))
            let rhsLiteral: LinkerSetRecord.Literal = (rhsKind, rhsReserved, accessor, rhsContext, UInt(rhsReserved))
            let lhs = withUnsafeBytes(of: lhsLiteral) { $0.load(as: LinkerSetRecord.self) }
            let expected = lhsKind == rhsKind && lhsReserved == rhsReserved && lhsContext == rhsContext

            let actual = withUnsafeBytes(of: rhsLiteral) { $0.load(as: LinkerSetRecord.self) }

            #expect((lhs == actual) == expected)
            #expect(Set([lhs, actual]).count == (expected ? 1 : 2))
        }
    }
}
#endif
