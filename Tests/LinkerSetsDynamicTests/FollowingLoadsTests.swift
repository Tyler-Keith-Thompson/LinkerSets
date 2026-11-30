// Following loads with LinkerSet.changes(since:): snapshots taken before a shared library the test
// program doesn't link is opened with dlopen (ExampleAddedPlugins, LOADED_SHARED_LIBRARIES in
// scripts/modules.py), and the changes after. Only this test opens that library, and it stays
// open, since closing it would unmap the records' accessors. Self-contained, apart from the
// lookup of the library's file below.

#if objectFormat(MachO) || objectFormat(ELF)
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Android)
import Android
#endif
import LinkerSets
import Testing

/// Records of this test program's own, kind "dyn7", which the library holds none of.
enum FollowingFixtures {
    @LinkerSetEntry(kind: 0x6479_6E37)
    static let first = 1

    @LinkerSetEntry(kind: 0x6479_6E37)
    static let second = 2
}

@Suite("Following loads with LinkerSet.changes(since:)")
struct FollowingLoadsTests {
    // One test, since the library can be opened for the first time only once in a process.
    @Test("A dlopen after a snapshot reports exactly that library's records of the set's kind as added, to sets of each kind, and none to a kind it holds none of")
    func loadAfterSnapshot() throws {
        let sut = LinkerSet<Int>(kind: LinkerSetKind(rawValue: 0x6479_6E35))
        let other = LinkerSet<Int>(kind: LinkerSetKind(rawValue: 0x6479_6E36))
        let program = LinkerSet<Int>(kind: LinkerSetKind(rawValue: 0x6479_6E37))
        let expected = [50, 60]
        let expectedOther = [70]
        let expectedProgram = [1, 2]
        let path = try #require(addedLibraryPath())
        let before = sut.snapshot
        let otherBefore = other.snapshot
        let programBefore = program.snapshot

        let handle = dlopen(path, RTLD_NOW)
        let error = handle == nil ? dlerror().map { String(cString: $0) } : nil
        let changes = sut.changes(since: before)
        let changesOther = other.changes(since: otherBefore)
        let changesAcross = sut.changes(since: otherBefore)
        let changesProgram = program.changes(since: programBefore)

        #expect(before.values.isEmpty)
        #expect(otherBefore.values.isEmpty)
        try #require(handle != nil, "dlopen(\(path)) failed: \(error ?? "no error given")")
        let actual = try #require(changes)
        let actualOther = try #require(changesOther)
        let actualAcross = try #require(changesAcross)
        let actualProgram = try #require(changesProgram)
        #expect(actual.addedValues.sorted() == expected)
        #expect(actual.added.allSatisfy { $0.kind.rawValue == 0x6479_6E35 })
        #expect(actual.removed.isEmpty)
        #expect(actual.snapshot.values.sorted() == expected)
        #expect(actualOther.addedValues == expectedOther)
        #expect(actualOther.snapshot.values == expectedOther)
        #expect(actualAcross.addedValues.sorted() == expected)
        #expect(actualAcross.snapshot.values.sorted() == expected)
        #expect(sut.values.sorted() == expected)
        #expect(actualProgram.added.isEmpty)
        #expect(actualProgram.removed.isEmpty)
        #expect(actualProgram.snapshot.values.sorted() == expectedProgram)
    }
}

/// Where the build put libExampleAddedPlugins: under Bazel, in the test's runfiles (the swift_test's
/// `data`); under SwiftPM, beside the test bundle (macOS) or binary (Linux), where it builds every
/// product. Fixture plumbing, not an assertion.
fileprivate func addedLibraryPath() -> String? {
    #if objectFormat(MachO)
    let file = "libExampleAddedPlugins.dylib"
    #else
    let file = "libExampleAddedPlugins.so"
    #endif
    if let runfiles = getenv("RUNFILES_DIR") ?? getenv("TEST_SRCDIR") {
        let workspace = getenv("TEST_WORKSPACE").map { String(cString: $0) } ?? "_main"
        return "\(String(cString: runfiles))/\(workspace)/Sources/ExampleAddedPlugins/\(file)"
    }
    #if objectFormat(MachO)
    // The image holding this code is the test bundle's binary, X.xctest/Contents/MacOS/X, which a
    // runner loads.
    var image = Dl_info()
    guard dladdr(#dsohandle, &image) != 0, let name = image.dli_fname else { return nil }
    let binary = String(cString: name)
    #else
    // The test binary is the program itself.
    var name = [CChar](repeating: 0, count: Int(PATH_MAX) + 1)
    let count = readlink("/proc/self/exe", &name, name.count - 1)
    guard count > 0 else { return nil }
    let binary = String(decoding: name.prefix(count).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    #endif
    var directory = binary.split(separator: "/", omittingEmptySubsequences: false).dropLast()
    if let bundle = directory.lastIndex(where: { $0.hasSuffix(".xctest") }) {
        directory = directory[..<bundle]
    }
    let path = (directory + [Substring(file)]).joined(separator: "/")
    #if objectFormat(MachO)
    // xcodebuild builds a dynamic product as a framework in PackageFrameworks, beside the bundle.
    if access(path, F_OK) != 0 {
        return (directory + ["PackageFrameworks", "ExampleAddedPlugins.framework", "ExampleAddedPlugins"]).joined(separator: "/")
    }
    #endif
    return path
}
#endif
