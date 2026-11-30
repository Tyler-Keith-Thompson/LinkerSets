#if objectFormat(ELF)
// dl_iterate_phdr is documented in glibc and bionic (link.h). Swift's Glibc module
// doesn't export link.h, so it is declared here with `@_extern(c)` (the Extern experimental
// feature, EXPERIMENTAL_FEATURES in scripts/modules.py): an ordinary reference the linker
// resolves, not a lookup by name. The callback takes `dl_phdr_info` as a raw pointer, read at the
// offsets link.h documents, because a Swift struct can't cross a C function type.
@_extern(c, "dl_iterate_phdr")
private func dl_iterate_phdr(
    _ callback: @convention(c) (UnsafeMutableRawPointer?, Int, UnsafeMutableRawPointer?) -> Int32,
    _ context: UnsafeMutableRawPointer?
) -> Int32

extension LinkerSetSection {
    /// Every image the loader has mapped, in its order (the program, then its libraries, then
    /// each `dlopen`ed image as it was loaded), with the records of each one `known` doesn't hold,
    /// in the order the linker laid them out, and the loader's count of loads and unloads.
    ///
    /// Each image's records are the LinkerSets notes in its `PT_NOTE` segments; see
    /// ``LinkerSetRecord/Note``.
    ///
    /// - Complexity: O(*m* + *n*), *m* the images and *n* the size of the note segments read.
    static func images(skipping known: Set<LoadedImages.Image.Identity>) -> LoadedImages {
        var walk = ImageWalk(known: known)
        withUnsafeMutablePointer(to: &walk) { walk in
            // The loader holds its lock while it calls back, so the callback only copies records
            // out; no accessor runs until it returns.
            _ = dl_iterate_phdr({ pointer, size, context in
                guard let pointer, let context else { return 0 }
                let walk = context.assumingMemoryBound(to: ImageWalk.self)
                let info = UnsafeRawPointer(pointer)
                if walk.pointee.images.isEmpty {
                    walk.pointee.generation = ImageInfo.generation(of: info, size: size)
                }
                let identity = ImageInfo.identity(of: info)
                let records = walk.pointee.known.contains(identity)
                    ? nil
                    : ProgramHeader.notes(of: info).flatMap { LinkerSetSection.records(inNotes: $0) }
                walk.pointee.images.append(.init(identity: identity, records: records))
                return 0
            }, UnsafeMutableRawPointer(walk))
        }
        return LoadedImages(generation: walk.generation, images: walk.images)
    }

    /// The loader's count of loads and unloads (`dlpi_adds`, `dlpi_subs`), or `nil` from a loader
    /// whose `dl_phdr_info` doesn't hold them (bionic before Android 11).
    ///
    /// - Complexity: O(1): the walk stops at its first image.
    static var generation: LoadedImages.Generation? {
        var generation: LoadedImages.Generation?
        withUnsafeMutablePointer(to: &generation) { generation in
            _ = dl_iterate_phdr({ info, size, context in
                guard let info, let context else { return 1 }
                context.assumingMemoryBound(to: LoadedImages.Generation?.self).pointee = ImageInfo.generation(of: UnsafeRawPointer(info), size: size)
                // Nonzero stops the walk: every image's dl_phdr_info holds the same counts.
                return 1
            }, UnsafeMutableRawPointer(generation))
        }
        return generation
    }

    /// The records in a note segment's bytes: the descriptors of its LinkerSets notes whose size is
    /// a record's, in order. Other notes, and LinkerSets notes of another size (a layout this
    /// version doesn't know), are skipped; a note that runs past the segment ends the walk.
    ///
    /// - Parameter segment: The segment's bytes and its notes' alignment.
    /// - Complexity: O(*n*) in the segment's size.
    static func records(inNotes segment: NoteSegment) -> [LinkerSetRecord] {
        var records: [LinkerSetRecord] = []
        let bytes = segment.bytes
        var offset = 0
        while offset + 12 <= bytes.count {
            let remaining = UInt32(clamping: bytes.count - offset)
            let nameSize = bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
            let descriptorSize = bytes.loadUnaligned(fromByteOffset: offset + 4, as: UInt32.self)
            let type = bytes.loadUnaligned(fromByteOffset: offset + 8, as: UInt32.self)
            // Sizes are checked against what's left before they become Ints: a corrupt header's
            // could otherwise overflow a 32-bit Int.
            guard nameSize <= remaining, descriptorSize <= remaining else { break }
            let nameStart = offset + 12
            let descriptorStart = segment.aligned(nameStart + Int(nameSize))
            guard descriptorStart + Int(descriptorSize) <= bytes.count else { break }
            let name = UnsafeRawBufferPointer(rebasing: bytes[nameStart ..< nameStart + Int(nameSize)])
            if type == noteType, name.elementsEqual(noteName), Int(descriptorSize) == MemoryLayout<LinkerSetRecord>.stride {
                records.append(bytes.loadUnaligned(fromByteOffset: descriptorStart, as: LinkerSetRecord.self))
            }
            offset = segment.aligned(descriptorStart + Int(descriptorSize))
        }
        return records
    }

    /// The name of a LinkerSets note, with its terminating zero.
    static let noteName = Array("LinkerSets".utf8) + [0]
    /// The type of a LinkerSets note that holds a record.
    static let noteType: UInt32 = 1
}

/// A `PT_NOTE` segment's bytes in a loaded image, and the alignment its notes are padded to.
struct NoteSegment {
    let bytes: UnsafeRawBufferPointer
    let alignment: Int

    /// `offset` rounded up to the notes' alignment.
    func aligned(_ offset: Int) -> Int {
        (offset + alignment - 1) / alignment * alignment
    }
}

/// What a walk over the loader's images collects through `dl_iterate_phdr`'s context pointer.
private struct ImageWalk {
    let known: Set<LinkerSetSection.LoadedImages.Image.Identity>
    var images: [LinkerSetSection.LoadedImages.Image] = []
    var generation: LinkerSetSection.LoadedImages.Generation?
}

/// The fields of `dl_phdr_info` that identify an image and count the loader's loads and unloads.
private enum ImageInfo {
    // struct dl_phdr_info { ElfW(Addr) dlpi_addr; const char *dlpi_name;
    //                       const ElfW(Phdr) *dlpi_phdr; ElfW(Half) dlpi_phnum;
    //                       unsigned long long dlpi_adds; unsigned long long dlpi_subs; ... }
    // glibc, musl and bionic (from Android 11) document dlpi_adds and dlpi_subs after dlpi_phnum,
    // which an 8-byte boundary follows on every ABI they support (i386 aligns them to 4, but
    // dlpi_phnum ends at 14 there, so they still start at 16).
    private static let word = MemoryLayout<UInt>.size
    private static let addsOffset = (3 * word + 2 + 7) / 8 * 8

    /// The image's identity: its program headers' address, which no two mapped images share, its
    /// load bias, and its path, which tell it from a different library mapped there after it was
    /// unloaded. A library rebuilt in place and loaded again from the same path at the same address
    /// has the same identity, so it counts as the image it replaced.
    static func identity(of info: UnsafeRawPointer) -> LinkerSetSection.LoadedImages.Image.Identity {
        let bias = info.load(as: UInt.self)
        let name = info.load(fromByteOffset: word, as: UnsafePointer<CChar>?.self).map { String(cString: $0) } ?? ""
        let headers = info.load(fromByteOffset: 2 * word, as: UInt.self)
        return .init(address: headers, instance: UInt64(bias), name: name)
    }

    /// The counts `info` holds, or `nil` when `size`, the size the loader says its
    /// `dl_phdr_info` has, doesn't cover them.
    static func generation(of info: UnsafeRawPointer, size: Int) -> LinkerSetSection.LoadedImages.Generation? {
        guard size >= addsOffset + 16 else { return nil }
        return .init(loads: info.loadUnaligned(fromByteOffset: addsOffset, as: UInt64.self),
                     unloads: info.loadUnaligned(fromByteOffset: addsOffset + 8, as: UInt64.self))
    }
}

/// The fields of an ELF program header that locate a segment, read from `dl_phdr_info`.
private enum ProgramHeader {
    private static let noteSegmentType: UInt32 = 4  // PT_NOTE

    /// The note segments of the image `info` (a `struct dl_phdr_info *`) describes.
    static func notes(of info: UnsafeRawPointer) -> [NoteSegment] {
        // struct dl_phdr_info { ElfW(Addr) dlpi_addr; const char *dlpi_name;
        //                       const ElfW(Phdr) *dlpi_phdr; ElfW(Half) dlpi_phnum; ... }
        let word = MemoryLayout<UInt>.size
        let base = info.load(as: UInt.self)
        guard let headers = info.load(fromByteOffset: 2 * word, as: UnsafeRawPointer?.self) else { return [] }
        let count = Int(info.load(fromByteOffset: 3 * word, as: UInt16.self))
        return (0 ..< count).compactMap { index in
            let header = headers + index * headerSize
            guard header.loadUnaligned(as: UInt32.self) == noteSegmentType else { return nil }
            let fields = fields(of: header)
            guard fields.size > 0, let start = UnsafeRawPointer(bitPattern: base &+ fields.address) else { return nil }
            return NoteSegment(bytes: UnsafeRawBufferPointer(start: start, count: fields.size), alignment: fields.alignment == 8 ? 8 : 4)
        }
    }

    #if _pointerBitWidth(_64)
    // Elf64_Phdr: p_type, p_flags (UInt32 each), then p_offset, p_vaddr, p_paddr, p_filesz,
    // p_memsz, p_align (UInt64 each).
    private static let headerSize = 56

    private static func fields(of header: UnsafeRawPointer) -> (address: UInt, size: Int, alignment: UInt) {
        (UInt(header.loadUnaligned(fromByteOffset: 16, as: UInt64.self)),
         Int(clamping: header.loadUnaligned(fromByteOffset: 40, as: UInt64.self)),
         UInt(header.loadUnaligned(fromByteOffset: 48, as: UInt64.self)))
    }
    #else
    // Elf32_Phdr: p_type, p_offset, p_vaddr, p_paddr, p_filesz, p_memsz, p_flags, p_align (UInt32
    // each).
    private static let headerSize = 32

    private static func fields(of header: UnsafeRawPointer) -> (address: UInt, size: Int, alignment: UInt) {
        (UInt(header.loadUnaligned(fromByteOffset: 8, as: UInt32.self)),
         Int(clamping: header.loadUnaligned(fromByteOffset: 20, as: UInt32.self)),
         UInt(header.loadUnaligned(fromByteOffset: 28, as: UInt32.self)))
    }
    #endif
}
#endif
