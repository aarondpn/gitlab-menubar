import Foundation
import Testing
@testable import GitLabCore

@Suite("Connection check gate (when the token may be sent)")
struct ConnectionCheckGateTests {
    let company = URL(string: "https://gitlab.company.example")!
    let halfTyped = URL(string: "https://gitlab.com")!

    @Test func addressEditsNeverCheckAutomatically() {
        var gate = ConnectionCheckGate()
        // Typing the address with a token already pasted: every intermediate host is untrusted.
        #expect(!gate.allowsAutomaticCheck(after: .address, url: halfTyped, token: "glpat-x"))
        #expect(!gate.allowsAutomaticCheck(after: .address, url: company, token: "glpat-x"))
        gate.confirm(company)
        #expect(!gate.allowsAutomaticCheck(after: .address, url: company, token: "glpat-x"), "address edits always need an explicit check")
    }

    @Test func tokenEditsCheckOnlyForTheConfirmedAddress() {
        var gate = ConnectionCheckGate()
        #expect(!gate.allowsAutomaticCheck(after: .token, url: company, token: "glpat-x"), "nothing confirmed yet")
        gate.confirm(company)
        #expect(gate.allowsAutomaticCheck(after: .token, url: company, token: "glpat-y"))
        #expect(!gate.allowsAutomaticCheck(after: .token, url: halfTyped, token: "glpat-y"), "address changed since")
        #expect(!gate.allowsAutomaticCheck(after: .token, url: company, token: "   "))
        #expect(!gate.allowsAutomaticCheck(after: .token, url: nil, token: "glpat-y"))
    }

    @Test func editingStartsWithTheSavedAddressConfirmed() {
        let gate = ConnectionCheckGate(confirmedURL: company)
        #expect(gate.allowsAutomaticCheck(after: .token, url: company, token: "glpat-new"))
        #expect(!gate.allowsAutomaticCheck(after: .token, url: halfTyped, token: "glpat-new"))
    }
}
