// Two LinkerSets records of kind "unm1", each with a zero context and an accessor of its own, in a
// library without Swift code. The loader unmaps such a library once its last handle is closed,
// which it never does to one holding Swift code (dyld keeps it mapped; on Linux the Swift runtime
// keeps its metadata registered and a later cast crashes), so the dynamic tests can watch records
// leave. The layout is LinkerSetRecord's; in an ELF image each record is a note's descriptor
// (LinkerSetRecord.Note).

#include <stdbool.h>
#include <stdint.h>

typedef bool (*Accessor)(void *outValue, const void *type, const void *hint, uintptr_t reserved);

struct Record {
    uint32_t kind;
    uint32_t reserved1;
    Accessor accessor;
    uintptr_t context;
    uintptr_t reserved2;
};

// Neither accessor produces a value: the tests compare records and never ask for one.
static bool firstAccessor(void *outValue, const void *type, const void *hint, uintptr_t reserved) {
    (void)outValue; (void)type; (void)hint; (void)reserved;
    return false;
}

static bool secondAccessor(void *outValue, const void *type, const void *hint, uintptr_t reserved) {
    (void)outValue; (void)hint; (void)reserved;
    // A body unlike the first's, so no linker folds the two into one function.
    return type == (const void *)0x1;
}

#define KIND 0x756E6D31u

#if defined(__APPLE__)
__attribute__((used, section("__DATA_CONST,__linker_sets")))
static const struct Record records[] = {
    {KIND, 0, firstAccessor, 0, 0},
    {KIND, 0, secondAccessor, 0, 0},
};
#elif defined(__ELF__)
struct Note {
    uint32_t nameSize;
    uint32_t descriptorSize;
    uint32_t type;
    char name[12];
    struct Record record;
};

// A section whose name starts with ".note" is an SHT_NOTE section, which the linker covers with a
// PT_NOTE program header, as it does the Swift macros' records.
__attribute__((used, retain, aligned(8), section(".note.linker_sets")))
static const struct Note notes[] = {
    {11, sizeof(struct Record), 1, "LinkerSets", {KIND, 0, firstAccessor, 0, 0}},
    {11, sizeof(struct Record), 1, "LinkerSets", {KIND, 0, secondAccessor, 0, 0}},
};
#else
#error "The unmapped library is built on macOS and Linux alone"
#endif
