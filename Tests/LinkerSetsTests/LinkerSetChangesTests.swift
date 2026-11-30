// How a snapshot's changes are worked out from the images the loader lists, on image lists and
// records built by hand, so loads, unloads and an address used again after an unload are tested
// on every platform, whichever loader unmaps what. Kind "lsc1" is the set's; "lsc2" is another.
// Records are told apart by their context. Each test is self-contained and builds its own images,
// except the last, which reads this program's own records of kind "lsc3", declared below.

#if objectFormat(MachO) || objectFormat(ELF) || objectFormat(Wasm) || objectFormat(COFF)
import Generators
import LinkerSets
@testable import LinkerSetsRuntime
import LinkerSetsTestSupport
import Sampling
import Testing

@Suite("LinkerSetSnapshot: changes between image lists")
struct LinkerSetChangesTests {
    @Test("Records of an image unloaded since a snapshot come back as removed, and the new snapshot leaves them out")
    func unloadedImage() throws {
        let literals: [LinkerSetRecord.Literal] = [
            (0x6C73_6331, 0, { outValue, type, _, _ in LinkerSetRecord.__store(1, into: outValue, ifAsked: type) }, 10, 0),
            (0x6C73_6331, 0, { outValue, type, _, _ in LinkerSetRecord.__store(2, into: outValue, ifAsked: type) }, 20, 0),
        ]
        let records = literals.withUnsafeBytes { LinkerSetSection.records(in: $0) }
        let kept = LinkerSetSection.LoadedImages.Image.Identity(address: 0x1000, instance: 1, name: "")
        let unloaded = LinkerSetSection.LoadedImages.Image.Identity(address: 0x2000, instance: 2, name: "")
        let snapshot = LinkerSetSnapshot<Int>(kind: LinkerSetKind(rawValue: 0x6C73_6331), loaded: .init(
            generation: .init(loads: 2, unloads: 0),
            images: [.init(identity: kept, records: [records[0]]), .init(identity: unloaded, records: [records[1]])]))
        let loaded = LinkerSetSection.LoadedImages(generation: .init(loads: 2, unloads: 1), images: [.init(identity: kept, records: nil)])
        let expectedRemoved: [UInt] = [20]
        let expectedRecords: [UInt] = [10]
        let expectedValues = [1]

        let actual = try #require(snapshot.changes(to: loaded))

        #expect(actual.removed.map(\.context) == expectedRemoved)
        #expect(actual.added.isEmpty)
        #expect(actual.addedValues.isEmpty)
        #expect(actual.snapshot.records.map(\.context) == expectedRecords)
        #expect(actual.snapshot.values == expectedValues)
        #expect(actual.snapshot.generation == loaded.generation)
    }

    @Test("An image mapped at an unloaded image's address, with another instance, is the old one removed and a new one added")
    func addressUsedAgain() throws {
        let literals: [LinkerSetRecord.Literal] = [
            (0x6C73_6331, 0, { outValue, type, _, _ in LinkerSetRecord.__store(1, into: outValue, ifAsked: type) }, 10, 0),
            (0x6C73_6331, 0, { outValue, type, _, _ in LinkerSetRecord.__store(2, into: outValue, ifAsked: type) }, 20, 0),
        ]
        let records = literals.withUnsafeBytes { LinkerSetSection.records(in: $0) }
        let old = LinkerSetSection.LoadedImages.Image.Identity(address: 0x1000, instance: 1, name: "")
        let new = LinkerSetSection.LoadedImages.Image.Identity(address: 0x1000, instance: 2, name: "")
        let snapshot = LinkerSetSnapshot<Int>(kind: LinkerSetKind(rawValue: 0x6C73_6331), loaded: .init(
            generation: .init(loads: 1, unloads: 0), images: [.init(identity: old, records: [records[0]])]))
        let loaded = LinkerSetSection.LoadedImages(generation: .init(loads: 2, unloads: 1), images: [.init(identity: new, records: [records[1]])])
        let expectedRemoved: [UInt] = [10]
        let expectedAdded: [UInt] = [20]
        let expectedValues = [2]

        let actual = try #require(snapshot.changes(to: loaded))

        #expect(actual.removed.map(\.context) == expectedRemoved)
        #expect(actual.added.map(\.context) == expectedAdded)
        #expect(actual.addedValues == expectedValues)
        #expect(actual.snapshot.values == expectedValues)
    }

    @Test("Images loaded since a snapshot take their places in the loader's order, and kept images keep their records unread")
    func loaderOrder() throws {
        let literals: [LinkerSetRecord.Literal] = [
            (0x6C73_6331, 0, { outValue, type, _, _ in LinkerSetRecord.__store(1, into: outValue, ifAsked: type) }, 10, 0),
            (0x6C73_6331, 0, { outValue, type, _, _ in LinkerSetRecord.__store(2, into: outValue, ifAsked: type) }, 20, 0),
            (0x6C73_6331, 0, { outValue, type, _, _ in LinkerSetRecord.__store(3, into: outValue, ifAsked: type) }, 30, 0),
        ]
        let records = literals.withUnsafeBytes { LinkerSetSection.records(in: $0) }
        let first = LinkerSetSection.LoadedImages.Image.Identity(address: 0x1000, instance: 1, name: "")
        let middle = LinkerSetSection.LoadedImages.Image.Identity(address: 0x2000, instance: 3, name: "")
        let last = LinkerSetSection.LoadedImages.Image.Identity(address: 0x3000, instance: 2, name: "")
        let snapshot = LinkerSetSnapshot<Int>(kind: LinkerSetKind(rawValue: 0x6C73_6331), loaded: .init(
            generation: .init(loads: 2, unloads: 0),
            images: [.init(identity: first, records: [records[0]]), .init(identity: last, records: [records[2]])]))
        let loaded = LinkerSetSection.LoadedImages(generation: .init(loads: 3, unloads: 0), images: [
            .init(identity: first, records: nil), .init(identity: middle, records: [records[1]]), .init(identity: last, records: nil),
        ])
        let expectedAdded: [UInt] = [20]
        let expectedRecords: [UInt] = [10, 20, 30]
        let expectedValues = [1, 2, 3]

        let actual = try #require(snapshot.changes(to: loaded))

        #expect(actual.added.map(\.context) == expectedAdded)
        #expect(actual.removed.isEmpty)
        #expect(actual.snapshot.records.map(\.context) == expectedRecords)
        #expect(actual.snapshot.values == expectedValues)
    }

    @Test("An added image's records of other kinds, empty slots and unknown layouts are left out")
    func addedKindOnly() throws {
        let literals: [LinkerSetRecord.Literal] = [
            (0x6C73_6331, 0, { outValue, type, _, _ in LinkerSetRecord.__store(1, into: outValue, ifAsked: type) }, 10, 0),
            (0x6C73_6332, 0, { outValue, type, _, _ in LinkerSetRecord.__store(2, into: outValue, ifAsked: type) }, 20, 0),
            (0, 0, { outValue, type, _, _ in LinkerSetRecord.__store(3, into: outValue, ifAsked: type) }, 30, 0),
            (0x6C73_6331, 1, { outValue, type, _, _ in LinkerSetRecord.__store(4, into: outValue, ifAsked: type) }, 40, 0),
            (0x6C73_6331, 0, { outValue, type, _, _ in LinkerSetRecord.__store("five", into: outValue, ifAsked: type) }, 50, 0),
        ]
        let records = literals.withUnsafeBytes { LinkerSetSection.records(in: $0) }
        let image = LinkerSetSection.LoadedImages.Image.Identity(address: 0x1000, instance: 1, name: "")
        let snapshot = LinkerSetSnapshot<Int>(kind: LinkerSetKind(rawValue: 0x6C73_6331), loaded: .init(generation: .init(loads: 0, unloads: 0), images: []))
        let loaded = LinkerSetSection.LoadedImages(generation: .init(loads: 1, unloads: 0), images: [.init(identity: image, records: records)])
        let expectedAdded: [UInt] = [10, 50]
        let expectedValues = [1]

        let actual = try #require(snapshot.changes(to: loaded))

        #expect(actual.added.map(\.context) == expectedAdded)
        #expect(actual.addedValues == expectedValues)
        #expect(actual.snapshot.records.map(\.context) == expectedAdded)
        #expect(actual.snapshot.values == expectedValues)
    }

    @Test("A snapshot of the empty-slot kind keeps no record, not even an empty slot's")
    func emptySlotKind() {
        let literals: [LinkerSetRecord.Literal] = [
            (0, 0, { outValue, type, _, _ in LinkerSetRecord.__store(1, into: outValue, ifAsked: type) }, 10, 0),
        ]
        let records = literals.withUnsafeBytes { LinkerSetSection.records(in: $0) }
        let image = LinkerSetSection.LoadedImages.Image.Identity(address: 0x1000, instance: 1, name: "")
        let loaded = LinkerSetSection.LoadedImages(generation: .init(loads: 1, unloads: 0), images: [.init(identity: image, records: records)])

        let actual = LinkerSetSnapshot<Int>(kind: .emptySlot, loaded: loaded)

        #expect(actual.records.isEmpty)
        #expect(actual.values.isEmpty)
    }

    @Test("A changed generation over the same images gives empty changes and a snapshot of the new generation")
    func sameImagesNewGeneration() throws {
        let literals: [LinkerSetRecord.Literal] = [
            (0x6C73_6331, 0, { outValue, type, _, _ in LinkerSetRecord.__store(1, into: outValue, ifAsked: type) }, 10, 0),
        ]
        let records = literals.withUnsafeBytes { LinkerSetSection.records(in: $0) }
        let image = LinkerSetSection.LoadedImages.Image.Identity(address: 0x1000, instance: 1, name: "")
        let snapshot = LinkerSetSnapshot<Int>(kind: LinkerSetKind(rawValue: 0x6C73_6331), loaded: .init(
            generation: .init(loads: 1, unloads: 0), images: [.init(identity: image, records: records)]))
        let loaded = LinkerSetSection.LoadedImages(generation: .init(loads: 2, unloads: 1), images: [.init(identity: image, records: nil)])
        let expectedRecords: [UInt] = [10]

        let actual = try #require(snapshot.changes(to: loaded))

        #expect(actual.added.isEmpty)
        #expect(actual.removed.isEmpty)
        #expect(actual.snapshot.records.map(\.context) == expectedRecords)
        #expect(actual.snapshot.generation == loaded.generation)
    }

    @Test("Without a generation (Windows), the same images in the same order give nil")
    func noGenerationSameImages() {
        let literals: [LinkerSetRecord.Literal] = [
            (0x6C73_6331, 0, { outValue, type, _, _ in LinkerSetRecord.__store(1, into: outValue, ifAsked: type) }, 10, 0),
        ]
        let records = literals.withUnsafeBytes { LinkerSetSection.records(in: $0) }
        let image = LinkerSetSection.LoadedImages.Image.Identity(address: 0x1000, instance: 1, name: "")
        let snapshot = LinkerSetSnapshot<Int>(kind: LinkerSetKind(rawValue: 0x6C73_6331), loaded: .init(
            generation: nil, images: [.init(identity: image, records: records)]))
        let loaded = LinkerSetSection.LoadedImages(generation: nil, images: [.init(identity: image, records: nil)])

        let actual = snapshot.changes(to: loaded)

        #expect(actual == nil)
    }

    @Test("Without a generation (Windows), an image gone since the snapshot gives its records as removed")
    func noGenerationImageGone() throws {
        let literals: [LinkerSetRecord.Literal] = [
            (0x6C73_6331, 0, { outValue, type, _, _ in LinkerSetRecord.__store(1, into: outValue, ifAsked: type) }, 10, 0),
        ]
        let records = literals.withUnsafeBytes { LinkerSetSection.records(in: $0) }
        let image = LinkerSetSection.LoadedImages.Image.Identity(address: 0x1000, instance: 1, name: "")
        let snapshot = LinkerSetSnapshot<Int>(kind: LinkerSetKind(rawValue: 0x6C73_6331), loaded: .init(
            generation: nil, images: [.init(identity: image, records: records)]))
        let loaded = LinkerSetSection.LoadedImages(generation: nil, images: [])
        let expectedRemoved: [UInt] = [10]

        let actual = try #require(snapshot.changes(to: loaded))

        #expect(actual.removed.map(\.context) == expectedRemoved)
        #expect(actual.snapshot.records.isEmpty)
    }

    @Test("Seeded image lists: the new snapshot holds what a full read of the images now mapped would, and added and removed are the differences", .tags(.randomized))
    func seededImageLists() throws {
        var generator = Xoshiro256StarStar(seed: 48)
        let kinds: [UInt32] = [0x6C73_6331, 0x6C73_6332]
        let literals: [LinkerSetRecord.Literal] = (0 ..< 64).map { index in
            (kinds[generator.integer(in: 0 ... 1)], 0, { _, _, _, _ in false }, UInt(index), 0)
        }
        let records = literals.withUnsafeBytes { LinkerSetSection.records(in: $0) }
        // Eight images, each holding the records from its start to the next image's.
        var starts = Set<Int>()
        while starts.count < 7 { starts.insert(generator.integer(in: 1 ... 63)) }
        let bounds = [0] + starts.sorted() + [64]
        let universe = (0 ..< 8).map { index in
            LinkerSetSection.LoadedImages.Image(
                identity: .init(address: UInt(index) * 0x1000, instance: UInt64(index), name: ""),
                records: Array(records[bounds[index] ..< bounds[index + 1]]))
        }
        for _ in 0 ..< 200 {
            let before = universe.filter { _ in generator.bernoulli(0.5) }
            let after = universe.filter { _ in generator.bernoulli(0.5) }
            let snapshot = LinkerSetSnapshot<Int>(kind: LinkerSetKind(rawValue: kinds[0]), loaded: .init(generation: .init(loads: 1, unloads: 0), images: before))
            let known = Set(before.map(\.identity))
            let loaded = LinkerSetSection.LoadedImages(generation: .init(loads: 2, unloads: 1), images: after.map { image in
                .init(identity: image.identity, records: known.contains(image.identity) ? nil : image.records)
            })
            let afterIdentities = Set(after.map(\.identity))
            let expectedRecords = after.flatMap { $0.records ?? [] }.filter { $0.kind.rawValue == kinds[0] }.map(\.context)
            let expectedAdded = after.filter { !known.contains($0.identity) }.flatMap { $0.records ?? [] }
                .filter { $0.kind.rawValue == kinds[0] }.map(\.context)
            let expectedRemoved = before.filter { !afterIdentities.contains($0.identity) }.flatMap { $0.records ?? [] }
                .filter { $0.kind.rawValue == kinds[0] }.map(\.context)

            let actual = try #require(snapshot.changes(to: loaded))

            #expect(actual.snapshot.records.map(\.context) == expectedRecords)
            #expect(actual.added.map(\.context) == expectedAdded)
            #expect(actual.removed.map(\.context) == expectedRemoved)
        }
    }

    @Test("A record of the set's kind with no accessor is left out of an added image")
    func addedWithoutAccessor() throws {
        let literals: [LinkerSetRecord.Literal] = [
            (0x6C73_6331, 0, { outValue, type, _, _ in LinkerSetRecord.__store(1, into: outValue, ifAsked: type) }, 10, 0),
            (0x6C73_6331, 0, { outValue, type, _, _ in LinkerSetRecord.__store(2, into: outValue, ifAsked: type) }, 20, 0),
        ]
        var bytes = literals.withUnsafeBytes { [UInt8]($0) }
        let accessor = MemoryLayout<LinkerSetRecord>.stride + MemoryLayout<LinkerSetRecord>.offset(of: \.accessor)!
        for offset in accessor ..< accessor + MemoryLayout<UnsafeRawPointer>.size {
            bytes[offset] = 0
        }
        let records = bytes.withUnsafeBytes { LinkerSetSection.records(in: $0) }
        let image = LinkerSetSection.LoadedImages.Image.Identity(address: 0x1000, instance: 1, name: "")
        let snapshot = LinkerSetSnapshot<Int>(kind: LinkerSetKind(rawValue: 0x6C73_6331), loaded: .init(generation: .init(loads: 0, unloads: 0), images: []))
        let loaded = LinkerSetSection.LoadedImages(generation: .init(loads: 1, unloads: 0), images: [.init(identity: image, records: records)])
        let expectedAdded: [UInt] = [10]

        let actual = try #require(snapshot.changes(to: loaded))

        #expect(actual.added.map(\.context) == expectedAdded)
        #expect(actual.snapshot.records.map(\.context) == expectedAdded)
    }

    // Only a loader that keeps a count of loads and unloads can disagree with a snapshot's count;
    // Windows (and bionic before Android 11) keeps none, and compares image lists instead.
    @Test("A snapshot whose count of loads differs from the loader's, over images still loaded, gives changes that add and remove nothing",
          .enabled(if: LinkerSetSection.generation != nil, "The loader keeps no count of loads"))
    func changedCountOverLoadedImages() throws {
        let sut = LinkerSet<Int>(kind: LinkerSetKind(rawValue: 0x6C73_6333))
        let taken = sut.snapshot
        let snapshot = LinkerSetSnapshot<Int>(kind: taken.kind, generation: .init(loads: .max, unloads: .max), images: taken.images)
        let expectedValues = [3, 4]

        let actual = try #require(sut.changes(since: snapshot))

        #expect(actual.added.isEmpty)
        #expect(actual.removed.isEmpty)
        #expect(actual.snapshot.values.sorted() == expectedValues)
        #expect(actual.snapshot.images.map(\.identity) == taken.images.map(\.identity))
    }

    @Test("Where the loader keeps no count of loads, a snapshot over the images still loaded gives no changes, whatever count it holds",
          .enabled(if: LinkerSetSection.generation == nil, "The loader keeps a count of loads"))
    func uncountedLoaderOverLoadedImages() {
        let sut = LinkerSet<Int>(kind: LinkerSetKind(rawValue: 0x6C73_6333))
        let taken = sut.snapshot
        let snapshot = LinkerSetSnapshot<Int>(kind: taken.kind, generation: .init(loads: .max, unloads: .max), images: taken.images)

        let actual = sut.changes(since: snapshot)

        #expect(actual == nil)
    }
}

private enum ChangesFixtures {
    @LinkerSetEntry(kind: 0x6C73_6333)
    static let third = 3

    @LinkerSetEntry(kind: 0x6C73_6333)
    static let fourth = 4
}
#endif
