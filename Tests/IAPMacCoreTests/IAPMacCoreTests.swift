#if canImport(XCTest)
import XCTest
@testable import IAPMacCore

final class IAPMacCoreTests: XCTestCase {
    func testTunnelConnectionValidationAndArguments() {
        let conn = TunnelConnection(
            name: "  Prod Bastion ",
            project: " my-project ",
            zone: " asia-northeast1-a ",
            instance: " bastion-01 ",
            remotePort: 22,
            localHost: "localhost",
            localPort: 2222
        )

        XCTAssertTrue(conn.isValid)
        XCTAssertEqual(conn.displayName, "Prod Bastion")
        XCTAssertEqual(
            conn.gcloudArguments(),
            [
                "compute",
                "start-iap-tunnel",
                "bastion-01",
                "22",
                "--project=my-project",
                "--zone=asia-northeast1-a",
                "--local-host-port=localhost:2222",
                "--quiet"
            ]
        )
    }

    func testTunnelOutputParserExtractsListeningPort() {
        XCTAssertNil(TunnelOutputParser.parseListeningPort(from: "Testing if tunnel connection works."))
        XCTAssertEqual(TunnelOutputParser.parseListeningPort(from: "Listening on port [10422]."), 10422)
        XCTAssertEqual(TunnelOutputParser.parseListeningPort(from: "Listening on port 3389."), 3389)
    }
}
#endif
