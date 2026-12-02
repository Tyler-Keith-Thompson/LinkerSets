// A client that wraps what its records store (`storedValue`): every record of the kind holds one
// wrapper type, made from the value the expansion would have stored. Each test is self-contained.

import LinkerSetsMacroSupport
import SwiftSyntaxMacroExpansion
import SwiftSyntaxMacrosGenericTestSupport
import Testing

/// `@Flow`: a record of kind `"flow"` that stores `FlowRegistration(value)`.
enum WrappingFlowMacro: LinkerSetMacro {
    static func kind(of attribute: AttributeSyntax) -> UInt32 { 0x666C_6F77 }  // "flow"

    static func storedValue(_ value: ExprSyntax, of declaration: some DeclSyntaxProtocol, attribute: AttributeSyntax) -> ExprSyntax {
        "FlowRegistration(\(value))"
    }
}

/// `@NamedFlow`: a record of kind `"flow"` that stores the declaration's name beside its value.
enum NamingFlowMacro: LinkerSetMacro {
    static func kind(of attribute: AttributeSyntax) -> UInt32 { 0x666C_6F77 }  // "flow"

    static func storedValue(_ value: ExprSyntax, of declaration: some DeclSyntaxProtocol, attribute: AttributeSyntax) -> ExprSyntax {
        let name = declaration.asProtocol(NamedDeclSyntax.self)?.name.text ?? ""
        return "FlowRegistration(name: \(literal: name), \(value))"
    }
}

/// `@StrictFlow`: refuses every declaration from `storedValue`.
enum RefusingFlowMacro: LinkerSetMacro {
    static func kind(of attribute: AttributeSyntax) -> UInt32 { 0x666C_6F77 }  // "flow"

    static func storedValue(_ value: ExprSyntax, of declaration: some DeclSyntaxProtocol, attribute: AttributeSyntax) throws -> ExprSyntax {
        throw NotAFlow()
    }
}

/// The error `RefusingFlowMacro` throws.
struct NotAFlow: Error, CustomStringConvertible {
    var description: String { "'@StrictFlow' needs a Flow" }
}

/// `@PlainFlow`: a record of kind `"flow"` with the default stored value.
enum PlainFlowMacro: LinkerSetMacro {
    static func kind(of attribute: AttributeSyntax) -> UInt32 { 0x666C_6F77 }  // "flow"
}

@Suite("A client's stored value: expansions")
struct StoredValueExpansionTests {
    @Test("A macro that doesn't wrap stores the declaration's own value")
    func defaultIsIdentity() throws {
        let value: ExprSyntax = "Flows.start as () -> Int"
        let declaration: DeclSyntax = "static func start() -> Int { 1 }"
        let attribute: AttributeSyntax = "@PlainFlow"
        let expected = "Flows.start as () -> Int"

        let actual = try PlainFlowMacro.storedValue(value, of: declaration, attribute: attribute).description

        #expect(actual == expected)
    }

    @Test("A type at file scope stores the wrapper around its metatype")
    func typeAtFileScope() {
        let source = """
            @Flow
            struct Checkout {}
            """
        let expected = """
            struct Checkout {}

            private enum __macro_local_15linkerSetRecordfMu_ {
                #linkerSetRecord(kind: 0x666C6F77, storing: FlowRegistration(Checkout.self as Any.Type))
            }
            """

        assertMacroExpansion(
            source,
            expandedSource: expected,
            macroSpecs: ["Flow": MacroSpec(type: WrappingFlowMacro.self)],
            failureHandler: { Issue.record("\($0.message)") }
        )
    }

    @Test("A global variable stores the wrapper around its value")
    func propertyAtFileScope() {
        let source = """
            @Flow
            let checkout = Flow<Cart, Receipt>()
            """
        let expected = """
            let checkout = Flow<Cart, Receipt>()

            private enum __macro_local_15linkerSetRecordfMu_ {
                #linkerSetRecord(kind: 0x666C6F77, storing: FlowRegistration(checkout))
            }
            """

        assertMacroExpansion(
            source,
            expandedSource: expected,
            macroSpecs: ["Flow": MacroSpec(type: WrappingFlowMacro.self)],
            failureHandler: { Issue.record("\($0.message)") }
        )
    }

    @Test("A free function stores the wrapper around its coerced value")
    func functionAtFileScope() {
        let source = """
            @Flow
            func checkout(cart: Cart) -> Receipt { Receipt() }
            """
        let expected = """
            func checkout(cart: Cart) -> Receipt { Receipt() }

            private enum __macro_local_15linkerSetRecordfMu_ {
                #linkerSetRecord(kind: 0x666C6F77, storing: FlowRegistration(checkout(cart:) as (Cart) -> Receipt))
            }
            """

        assertMacroExpansion(
            source,
            expandedSource: expected,
            macroSpecs: ["Flow": MacroSpec(type: WrappingFlowMacro.self)],
            failureHandler: { Issue.record("\($0.message)") }
        )
    }

    #if canImport(SwiftSyntax600)
    // Before swift-syntax 600 a macro can't see the type around a member, so a nested type's
    // record can't name it, and a member's record names its type `Self`.
    @Test("A nested type stores the wrapper around its metatype")
    func typeAsMember() {
        let source = """
            enum Flows {
                @Flow
                struct Checkout {}
            }
            """
        let expected = """
            enum Flows {
                struct Checkout {}

                #linkerSetRecord(kind: 0x666C6F77, storing: FlowRegistration(Flows.Checkout.self as Any.Type))
            }
            """

        assertMacroExpansion(
            source,
            expandedSource: expected,
            macroSpecs: ["Flow": MacroSpec(type: WrappingFlowMacro.self)],
            failureHandler: { Issue.record("\($0.message)") }
        )
    }

    @Test("A static property stores the wrapper around its value")
    func propertyAsMember() {
        let source = """
            enum Flows {
                @Flow
                static let checkout = Flow<Cart, Receipt>()
            }
            """
        let expected = """
            enum Flows {
                static let checkout = Flow<Cart, Receipt>()

                #linkerSetRecord(kind: 0x666C6F77, storing: FlowRegistration(Flows.checkout))
            }
            """

        assertMacroExpansion(
            source,
            expandedSource: expected,
            macroSpecs: ["Flow": MacroSpec(type: WrappingFlowMacro.self)],
            failureHandler: { Issue.record("\($0.message)") }
        )
    }

    @Test("A static function stores the wrapper around its coerced value")
    func functionAsMember() {
        let source = """
            enum Flows {
                @Flow
                static func checkout(cart: Cart) -> Receipt { Receipt() }
            }
            """
        let expected = """
            enum Flows {
                static func checkout(cart: Cart) -> Receipt { Receipt() }

                #linkerSetRecord(kind: 0x666C6F77, storing: FlowRegistration(Flows.checkout(cart:) as (Cart) -> Receipt))
            }
            """

        assertMacroExpansion(
            source,
            expandedSource: expected,
            macroSpecs: ["Flow": MacroSpec(type: WrappingFlowMacro.self)],
            failureHandler: { Issue.record("\($0.message)") }
        )
    }

    @Test("The stored value is given the declaration it's made for")
    func declarationPassed() {
        let source = """
            enum Flows {
                @NamedFlow
                struct Checkout {}
            }
            """
        let expected = """
            enum Flows {
                struct Checkout {}

                #linkerSetRecord(kind: 0x666C6F77, storing: FlowRegistration(name: "Checkout", Flows.Checkout.self as Any.Type))
            }
            """

        assertMacroExpansion(
            source,
            expandedSource: expected,
            macroSpecs: ["NamedFlow": MacroSpec(type: NamingFlowMacro.self)],
            failureHandler: { Issue.record("\($0.message)") }
        )
    }
    #endif

    @Test("An error thrown from storedValue fails the expansion at the attribute")
    func thrownErrorReported() {
        let source = """
            @StrictFlow
            let checkout = 1
            """
        let expected = """
            let checkout = 1
            """

        assertMacroExpansion(
            source,
            expandedSource: expected,
            diagnostics: [DiagnosticSpec(message: "'@StrictFlow' needs a Flow", line: 1, column: 1)],
            macroSpecs: ["StrictFlow": MacroSpec(type: RefusingFlowMacro.self)],
            failureHandler: { Issue.record("\($0.message)") }
        )
    }

    @Test("A declaration the library refuses is refused before the stored value is asked for")
    func refusalFirst() {
        let source = """
            @StrictFlow
            struct Box<T> {}
            """
        let expected = """
            struct Box<T> {}
            """

        assertMacroExpansion(
            source,
            expandedSource: expected,
            diagnostics: [DiagnosticSpec(message: "'@StrictFlow' cannot apply to a generic type: a record holds one concrete type", line: 2, column: 11)],
            macroSpecs: ["StrictFlow": MacroSpec(type: RefusingFlowMacro.self)],
            failureHandler: { Issue.record("\($0.message)") }
        )
    }
}
