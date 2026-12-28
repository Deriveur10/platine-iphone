import XCTest
@testable import HuaSideloadParsing

// Nuit d'essai de JoyoFit (AGPL-3.0, sleep_parsers.json, « one night ») : le resultat attendu vient du code de Gadgetbridge.
final class SommeilTests: XCTestCase {
    private func octets(_ hexa: String) -> [UInt8] {
        let c = Array(hexa)
        return stride(from: 0, to: c.count - 1, by: 2).compactMap { UInt8(String(c[$0...($0 + 1)]), radix: 16) }
    }

    private let nuit = [
        "000000f2000aae6d00010001a21587fadb5ddec24768d1c04b5338ef42613b1c6553f100655466300102008a000000487c455e47c73a1fb32ef2e55b",
        "83d0d0dd8181078213030429b95c760401030508000000006553f1828213030429b95af20401030508000000006553ed188213030429b95d95040103",
        "050800000000655466308213030429b95a64040103050800000000655465cc820f030429b95cda040101050400000001820f030429b95abd04010105",
        "0400000055820f030429b95ab004010105040000005b08070000010000008c0a000003000000b0040000020000002c01000004000000600900000100",
        "00005802000005000000b400000009000000a401000000000000d002000001000000",
    ].joined()

    func testNuitDetaillee() throws {
        let nuits = FichierSommeil.nuits(octets(nuit), heureDuCoucher: false)
        XCTAssertEqual(nuits.count, 1)
        let n = try XCTUnwrap(nuits.first)
        XCTAssertEqual(n.debut.timeIntervalSince1970, 1_700_000_100)
        XCTAssertEqual(n.score, 85)
        // 5 (sieste) compte comme leger et se colle au morceau d'avant ; 9 est inconnu.
        XCTAssertEqual(n.morceaux.map { [$0.phase?.rawValue ?? 0, $0.minutes] }, [[1, 30], [3, 45], [2, 20], [4, 5], [1, 50], [0, 3], [1, 12]])
        XCTAssertEqual(FichierSommeil.nuits(octets(nuit), heureDuCoucher: true).first?.debut.timeIntervalSince1970, 1_699_998_960)
    }

    func testFichiersAbimes() {
        let f = octets(nuit)
        for taille in 0..<f.count { _ = FichierSommeil.nuits(Array(f.prefix(taille)), heureDuCoucher: true) } // ne doit jamais planter
        XCTAssertTrue(FichierSommeil.nuits([], heureDuCoucher: false).isEmpty)
        XCTAssertTrue(FichierSommeil.nuits([UInt8](repeating: 0xFF, count: 300), heureDuCoucher: false).isEmpty)
    }

    func testPlages() {
        func petit(_ v: Int) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: v >> (8 * $0)) } }
        let f = petit(1_700_000_000) + petit(1_700_028_800) + [UInt8](repeating: 7, count: 8) + [1, 2, 3]
        XCTAssertEqual(FichierSommeil.plages(f).map(\.minutesDormies), [480])
        XCTAssertFalse(FichierSommeil.plages(f)[0].detaillee)
    }
}
