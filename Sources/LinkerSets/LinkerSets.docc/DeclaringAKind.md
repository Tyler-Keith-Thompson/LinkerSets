# Declaring a kind

Pick the number that tags your declarations, and decide whether your users write it.

## Overview

A kind is a 32-bit number that every record carries. A ``/LinkerSetsRuntime/LinkerSet`` of a kind holds the records
declared with that kind and no others, so one program can hold your routes, another library's
analytics events and a third's migrations without any of them seeing the others.

### Choosing the number

Any number other than 0 works. 0 marks an empty slot, and the macros refuse it. The convention is
four ASCII letters that name the thing, read as one byte each: "rout" is `r` `o` `u` `t`, which is
`0x72` `0x6F` `0x75` `0x74`, so the kind is `0x726F_7574`. The letters make it unlikely that two
libraries pick the same number, and they stay readable in a hex dump of the binary. Swift computes
one for you:

```swift
let kind = "rout".utf8.reduce(0) { $0 << 8 | UInt32($1) }  // 0x726F_7574
```

Give the kind a name for the code that reads it:

```swift
extension LinkerSetKind {
    static let routes = LinkerSetKind(rawValue: 0x726F_7574)  // "rout"
}
```

A library that reads the set for its users keeps the name internal: the macro writes the kind as a
number, so its users' files never need it.

### When two libraries pick the same number

No compiler sees every module at once, so nothing can check that a kind is unique. If two libraries
choose the same number, their records land in the same set. A record still hands over its value
only when asked for its own type, so a set of a type your library owns (`Route`, not `String`)
holds only your declarations. Read your records as a type of your own, and a clash costs nothing
but the time to skip the other library's records.

Within a kind, records may share any value. To make two declarations of the same route or event
name fail to build, give each a unique key: <doc:UniqueKeys>.

### Writing the kind at each declaration

``LinkerSetEntry(kind:)`` takes the kind as an integer literal. It has to be a literal because the
macro writes it into the binary at compile time; a named constant isn't visible to the macro:

```swift
enum Routes {
    @LinkerSetEntry(kind: 0x726F_7574)  // "rout"
    static let home = Route(path: "/")
}
```

That suits a kind used in a few places. A typo in the number puts the declaration in the wrong
set without any error, though. A library can hide the number behind a macro of its own
(<doc:#Giving-your-users-a-macro>), or publish it and guard it
(<doc:#Publishing-the-number-to-your-users>).

### Giving your users a macro

A library that asks its users to register things gives them a macro with the kind built in, so
they write `@Route` and never see the number. The macro lives in a small compiler plugin built on
the LinkerSetsMacroSupport module, whose documentation walks through the plugin, the macro's
declaration and the package's targets. The plugin can also require a protocol of every type it
registers, so `@Event` on a type that isn't an event fails to compile where it's written.

A required protocol that refines `SendableMetatype` changes the types the macro marks in a module
built with default main-actor isolation (`-default-isolation MainActor`). Swift infers a type
nonisolated, members included, when the type is declared conforming to such a protocol or an
attached macro adds the conformance. A marked type's `static var` then fails to compile as
nonisolated global shared mutable state. Refine `SendableMetatype` only in a protocol that is
nonisolated anyway. A `@MainActor` protocol's existential metatype isn't `Sendable` without it,
so a type of it is stored by the macro's record, or by hand with `#linkerSetRecord(kind:storing:)`
(<doc:FindingRecords#Types-registered-by-hand>), never in a static let.

### Publishing the number to your users

A library that can't ship a compiler plugin has its users write ``LinkerSetEntry(kind:)`` with
its number, and nothing checks what they type. Document the number once, on the type your users
register, with its letters in a trailing comment. Users copy it from there, and a reviewer can
compare the letters with the hex at a glance:

```swift
/// A route the app serves.
///
/// Register one with `@LinkerSetEntry(kind: 0x726F_7574)  // "rout"` on a static property.
public struct Route: Sendable { … }
```

Read the set as that type, never as a type other libraries also use, as
<doc:#When-two-libraries-pick-the-same-number> explains. A user who types another library's number
then loses the route, but the other library's values never show up as routes.

Keep a test in the library that registers a record with the published number, written out as
users write it, and reads it back through the library's named kind:

```swift
enum ProbeRoutes {
    @LinkerSetEntry(kind: 0x726F_7574)  // "rout"
    static let probe = Route(path: "/probe")
}

@Test func `The published number registers into LinkerSetKind.routes`() {
    let expectedPath = "/probe"

    let actual = LinkerSet<Route>(kind: .routes).values

    #expect(actual.contains { $0.path == expectedPath })
}
```

If someone changes the constant in the library, or the documentation and the code drift apart, the
test fails before a user's routes go missing.
