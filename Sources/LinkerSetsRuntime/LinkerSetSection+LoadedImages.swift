#if objectFormat(MachO) || objectFormat(ELF) || objectFormat(Wasm) || objectFormat(COFF)
extension LinkerSetSection {
    /// The images the loader had mapped at one moment, in its order, with the records of each one
    /// the caller didn't already know, and the loader's count of loads and unloads at that moment.
    ///
    /// Each object format's reader builds it (`images(skipping:)`), and reports the count alone,
    /// without a walk, as `generation`.
    struct LoadedImages: Sendable {
        /// The loader's count of the images it has loaded and unloaded, or `nil` where it keeps
        /// none (Windows). Two equal generations mean no image came or went in between.
        let generation: Generation?
        /// Every mapped image, in the loader's order.
        let images: [Image]

        /// How many images the loader has loaded and unloaded since the process started.
        struct Generation: Hashable, Sendable {
            let loads: UInt64
            let unloads: UInt64
        }

        /// One mapped image.
        struct Image: Sendable {
            /// Which image this is, told apart from one mapped later at the same address (on ELF and
            /// Windows, unless the later one has the same path, or time stamp and size).
            let identity: Identity
            /// The image's records of every kind, in the order the linker laid them out, or `nil`
            /// when the caller knew the image already and asked for its records not to be read.
            let records: [LinkerSetRecord]?

            /// What tells one mapped image from every other the process has mapped: where it is
            /// mapped, what distinguishes it from an earlier image at that address (a load
            /// sequence number on Mach-O, the load bias on ELF, the PE header's time stamp and
            /// size on Windows), and its path where the loader gives one (ELF).
            struct Identity: Hashable, Sendable {
                let address: UInt
                let instance: UInt64
                let name: String
            }
        }
    }

    /// Every record in every image the loader has mapped, image by image in the loader's order,
    /// and within an image in the order the linker laid them out.
    static func records() -> [LinkerSetRecord] {
        images(skipping: []).images.flatMap { $0.records ?? [] }
    }
}
#endif
