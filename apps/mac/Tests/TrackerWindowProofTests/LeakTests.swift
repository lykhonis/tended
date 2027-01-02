import Testing
import TrackerCore

@testable import TrackerWindowProof

@Suite struct LeakTests {
  private func window(_ address: String, title: String? = nil) -> ShownWindow {
    ShownWindow(
      app: "com.google.Chrome", appName: nil, title: title, document: nil, documentKind: nil,
      address: WebAddress.stored(from: address), webApp: nil)
  }

  @Test(arguments: [ProofPages.excluded, ProofPages.excludedSlow, ProofPages.hidden])
  func aPrivateOrAnExcludedPageIsALeakByItsAddressAndByItsTitle(page: ProofPage) {
    let words = "A row held a private or an excluded page"
    #expect(window(page.address).leak == words)
    #expect(window("http://\(page.host):47613/").leak == words)
    #expect(window(ProofPages.start.address, title: page.titles[0]).leak == words)
  }

  @Test func theQueryOfAnAddressIsALeak() {
    let title = String(ProofPages.untitled.address.dropFirst(7))
    #expect(window(ProofPages.untitled.address, title: title).leak == "A row held the query of an address")
  }

  @Test func aTitleBesideAnAddressWithoutAHostIsALeak() {
    #expect(
      window(ProofPages.start.source, title: "Sample").leak
        == "A row held a title beside an address without a host")
  }

  @Test func whatARowMayHoldIsNoLeak() {
    for page in ProofPages.all where page.host == ProofPages.allowedHost {
      for title in page.titles.map(Optional.some) + [nil] { #expect(window(page.address, title: title).leak == nil) }
    }
    #expect(window(ProofPages.excluded.source).leak == nil)
  }
}
