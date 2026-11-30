#if objectFormat(MachO)
import MachO
import Synchronization

extension LinkerSetSection {
    /// The section's segment and name in a Mach-O image: `@section("__DATA_CONST,__linker_sets")`.
    static let segmentName = "__DATA_CONST"
    static let sectionName = "__linker_sets"

    /// Every image dyld has mapped, in the order it added them, with the records of each one
    /// `known` doesn't hold, and dyld's count of loads and unloads.
    ///
    /// The records are copied out while no image can be unmapped: an image `dlclose`d during the
    /// walk is read whole or not at all.
    ///
    /// - Complexity: O(*m* + *n*), *m* the images and *n* the records of the images read.
    static func images(skipping known: Set<LoadedImages.Image.Identity>) -> LoadedImages {
        // The loader's image callbacks and getsectiondata are the documented way to find a
        // section in each loaded image, with no symbol lookup by name and no reading of Swift's
        // metadata. Walking _dyld_image_count's indices instead races a concurrent dlclose, which
        // can shift the indices or unmap a header while it's read.
        _ = observingImages
        return observedImages.withLock { observed in
            LoadedImages(generation: observed.generation, images: observed.identities.map { identity in
                // Can't trap: the callbacks store only the addresses of non-nil headers, never 0.
                LoadedImages.Image(identity: identity, records: known.contains(identity) ? nil : records(in: UnsafePointer(bitPattern: identity.address)!))
            })
        }
    }

    /// dyld's count of loads and unloads, kept by the image callbacks.
    ///
    /// - Complexity: O(1).
    static var generation: LoadedImages.Generation? {
        _ = observingImages
        return observedImages.withLock { $0.generation }
    }

    private static func records(in header: UnsafePointer<mach_header>) -> [LinkerSetRecord] {
        var size: UInt = 0
        #if _pointerBitWidth(_64)
        let image = UnsafeRawPointer(header).assumingMemoryBound(to: mach_header_64.self)
        #else
        let image = header
        #endif
        guard let start = getsectiondata(image, segmentName, sectionName, &size) else { return [] }
        return records(in: UnsafeRawBufferPointer(start: start, count: Int(size)))
    }
}

// The images dyld has mapped, in the order it added them, and its count of loads and unloads.
// Each image's identity is its header's address paired with the load count when it was added, so
// an image mapped at the address of one unloaded earlier is a new image. dyld calls the remove
// callback before it unmaps an image, and the callback waits for this lock, so a read holding it
// never sees an image go. A Mutex rather than an actor: dyld's callbacks are synchronous C
// functions, and a read copies a few records while it holds the lock.
private struct ObservedImages {
    var identities: [LinkerSetSection.LoadedImages.Image.Identity] = []
    var generation = LinkerSetSection.LoadedImages.Generation(loads: 0, unloads: 0)
}

private let observedImages = Mutex(ObservedImages())

// Registers the callbacks once, on the first read. Registering calls the add callback for every
// image already loaded, in load order, before it returns. dyld has no call to unregister them, and
// none is needed: they live as long as the process.
private let observingImages: Void = {
    _dyld_register_func_for_remove_image { header, _ in
        guard let header else { return }
        let address = UInt(bitPattern: header)
        observedImages.withLock { observed in
            observed.identities.removeAll { $0.address == address }
            observed.generation = .init(loads: observed.generation.loads, unloads: observed.generation.unloads &+ 1)
        }
    }
    _dyld_register_func_for_add_image { header, _ in
        guard let header else { return }
        let address = UInt(bitPattern: header)
        observedImages.withLock { observed in
            observed.generation = .init(loads: observed.generation.loads &+ 1, unloads: observed.generation.unloads)
            observed.identities.append(.init(address: address, instance: observed.generation.loads, name: ""))
        }
    }
}()
#endif
