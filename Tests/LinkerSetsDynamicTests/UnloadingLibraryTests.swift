// Reading records while another thread opens and closes a shared library again and again. On
// Apple platforms the library is ExampleUnloadedPlugins (LOADED_SHARED_LIBRARIES in
// scripts/modules.py), which dyld keeps mapped after dlclose since it holds Swift code. On Linux it
// is glibc's libanl, which holds no Swift code and which the loader does unmap: closing a Swift
// library there leaves its metadata registered with the Swift runtime, and the next dynamic cast
// crashes, whatever reads it. Android's bionic has no such library at hand, so it runs the
// dlopen tests in LoadedLibraryTests alone. The suite is serialized so that on Linux the test of
// changes(since:) is the only one holding libanl when it closes it. Self-contained, apart from the lookup of the library's
// file below.

#if canImport(Darwin) || os(Linux)
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import LinkerSets
@testable import LinkerSetsRuntime
import Testing

/// Records of this test program's own, kind "dyn4", which every read must find while the library
/// comes and goes.
enum UnloadingFixtures {
    @LinkerSetEntry(kind: 0x6479_6E34)
    static let first = 1

    @LinkerSetEntry(kind: 0x6479_6E34)
    static let second = 2
}

@Suite("Shared libraries closed with dlclose", .serialized, .timeLimit(.minutes(1)))
struct UnloadingLibraryTests {
    @Test("Reads while another thread opens and closes a library keep finding the program's own records")
    func readsWhileLoadingAndUnloading() async throws {
        let sut = LinkerSet<Int>(kind: LinkerSetKind(rawValue: 0x6479_6E34))
        let expectedCounts: Set<Int> = [2]
        let path = try #require(unloadedLibraryPath())
        let rounds = 100
        let reads = 2_000
        let loader = Task.detached {
            for _ in 0..<rounds {
                guard let handle = dlopen(path, RTLD_NOW) else { return false }
                dlclose(handle)
            }
            return true
        }
        var actualCounts: Set<Int> = []

        // Each side does a fixed amount of work rather than the reads lasting until the loader is
        // done: a read holds the loader's lock on Linux, which isn't fair, so back-to-back reads
        // could keep dlopen waiting for minutes.
        for _ in 0..<reads {
            actualCounts.insert(sut.records.count)
            sched_yield()
        }

        let opened = await loader.value
        #expect(opened, "dlopen(\(path)) failed")
        #expect(actualCounts == expectedCounts)
    }

    #if os(Linux)
    @Test("After a dlclose that unmaps a library, the next snapshot leaves the image out and keeps the program's records")
    func changesAfterUnloading() throws {
        let sut = LinkerSet<Int>(kind: LinkerSetKind(rawValue: 0x6479_6E34))
        let expected = [1, 2]
        let path = try #require(unloadedLibraryPath())
        let before = sut.snapshot
        let handle = try #require(dlopen(path, RTLD_NOW), "dlopen(\(path)) failed")
        let loaded = try #require(sut.changes(since: before))

        dlclose(handle)
        let actual = sut.changes(since: loaded.snapshot)

        let unloaded = try #require(actual)
        #expect(loaded.snapshot.images.contains { $0.identity.name.hasSuffix(path) })
        #expect(!unloaded.snapshot.images.contains { $0.identity.name.hasSuffix(path) })
        #expect(unloaded.removed.isEmpty)
        #expect(unloaded.added.isEmpty)
        #expect(unloaded.snapshot.values.sorted() == expected)
    }
    #endif
}

/// The library the test opens and closes: glibc's libanl on Linux, found by the loader's search;
/// on Apple platforms libExampleUnloadedPlugins, under Bazel in the test's runfiles (the
/// swift_test's `data`), under SwiftPM beside the test bundle. Fixture plumbing, not an assertion.
fileprivate func unloadedLibraryPath() -> String? {
    #if os(Linux)
    return "libanl.so.1"
    #else
    let file = "libExampleUnloadedPlugins.dylib"
    if let runfiles = getenv("RUNFILES_DIR") ?? getenv("TEST_SRCDIR") {
        let workspace = getenv("TEST_WORKSPACE").map { String(cString: $0) } ?? "_main"
        return "\(String(cString: runfiles))/\(workspace)/Sources/ExampleUnloadedPlugins/\(file)"
    }
    // The image holding this code is the test bundle's binary, X.xctest/Contents/MacOS/X, which a
    // runner loads.
    var image = Dl_info()
    guard dladdr(#dsohandle, &image) != 0, let name = image.dli_fname else { return nil }
    var directory = String(cString: name).split(separator: "/", omittingEmptySubsequences: false).dropLast()
    if let bundle = directory.lastIndex(where: { $0.hasSuffix(".xctest") }) {
        directory = directory[..<bundle]
    }
    let path = (directory + [Substring(file)]).joined(separator: "/")
    // xcodebuild builds a dynamic product as a framework in PackageFrameworks, beside the bundle.
    if access(path, F_OK) != 0 {
        return (directory + ["PackageFrameworks", "ExampleUnloadedPlugins.framework", "ExampleUnloadedPlugins"]).joined(separator: "/")
    }
    return path
    #endif
}
#endif
