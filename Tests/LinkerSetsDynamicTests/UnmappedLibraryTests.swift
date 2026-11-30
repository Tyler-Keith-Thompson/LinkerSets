// Records leaving with the library that held them: the library is Tests/UnmappedLibrary, written in
// C, which the loader unmaps at its last dlclose, as it never does a library holding Swift code
// (LOADED_FIXTURES in scripts/modules.py). Bazel builds it, on macOS and Linux; SwiftPM doesn't,
// so there the test is disabled. Self-contained, apart from the lookup of the library's file below.

#if canImport(Darwin) || os(Linux)
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import LinkerSets
@testable import LinkerSetsRuntime
import Testing

/// This program's own record of kind "unm1", whose context is zero like the library's two.
enum UnmappedFixtures {
    @LinkerSetEntry(kind: 0x756E_6D31)
    static let program = 1
}

// Serialized, so that only one test holds the library when the first test closes it.
@Suite("Records of a library the loader unmaps", .serialized, .timeLimit(.minutes(1)))
struct UnmappedLibraryTests {
    @Test("Each record removed with an unmapped library equals the record added when it was opened",
          .enabled(if: underBazel(), "Bazel builds the C library; SwiftPM doesn't"))
    func removedEqualsAdded() throws {
        let sut = LinkerSet<Int>(kind: LinkerSetKind(rawValue: 0x756E_6D31))
        let path = try #require(unmappedLibraryPath())
        let expectedCount = 2
        let before = sut.snapshot
        let handle = try #require(dlopen(path, RTLD_NOW), "dlopen(\(path)) failed")
        let loaded = try #require(sut.changes(since: before))
        let kept = Set(loaded.added)

        dlclose(handle)
        let actual = try #require(sut.changes(since: loaded.snapshot))

        #expect(loaded.added.count == expectedCount)
        #expect(actual.removed == loaded.added)
        #expect(Set(actual.removed) == kept)
        #expect(actual.added.isEmpty)
        #expect(actual.snapshot.records == before.records)
    }

    @Test("Records of one kind with a zero context in different images are not equal",
          .enabled(if: underBazel(), "Bazel builds the C library; SwiftPM doesn't"))
    func differentImages() throws {
        let sut = LinkerSet<Int>(kind: LinkerSetKind(rawValue: 0x756E_6D31))
        let path = try #require(unmappedLibraryPath())
        let expectedCount = 3
        let program = try #require(sut.records.first)
        let handle = try #require(dlopen(path, RTLD_NOW), "dlopen(\(path)) failed")
        defer { dlclose(handle) }

        let actual = sut.records

        #expect(actual.allSatisfy { $0.context == 0 })
        #expect(Set(actual).count == expectedCount)
        #expect(actual.filter { $0 == program }.count == 1)
    }
}

/// Whether Bazel runs the test, and so built the C library into its runfiles. Under SwiftPM the
/// tests are disabled; under Bazel a missing library fails them rather than skipping them.
fileprivate func underBazel() -> Bool {
    getenv("TEST_SRCDIR") != nil
}

/// The C library in the test's runfiles (the swift_test's `data`), or `nil` when it isn't there.
/// Fixture plumbing, not an assertion.
fileprivate func unmappedLibraryPath() -> String? {
    guard let runfiles = getenv("RUNFILES_DIR") ?? getenv("TEST_SRCDIR") else { return nil }
    let workspace = getenv("TEST_WORKSPACE").map { String(cString: $0) } ?? "_main"
    let path = "\(String(cString: runfiles))/\(workspace)/Tests/UnmappedLibrary/libUnmappedLibrary.so"
    return access(path, F_OK) == 0 ? path : nil
}
#endif
