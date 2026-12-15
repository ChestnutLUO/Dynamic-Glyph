import Foundation
import Testing

@Suite("Session log writer")
struct EvidenceWriterTests {
    private func rows(of writer: EvidenceWriter) throws -> [String] {
        try String(contentsOf: writer.directory.appendingPathComponent("frames.csv"), encoding: .utf8)
            .split(separator: "\n").map(String.init)
    }

    @Test("Rows follow the header, one line each")
    func writesRows() throws {
        let root = try TemporaryDirectory("evidence")
        let writer = try EvidenceWriter(in: root.url)
        #expect(writer.appendRow(["a", "1"]))
        #expect(writer.appendRow(["b", "2"]))
        writer.close()

        let lines = try rows(of: writer)
        #expect(lines.count == 3)
        #expect(lines[0].hasPrefix("wallClock,uptime,"))
        #expect(Array(lines.dropFirst()) == ["a,1", "b,2"])
        #expect(writer.failure == nil)
    }

    /// A TestFlight crash came from the row write raising an exception Swift
    /// cannot catch. Closing the file stands in for any write the system
    /// refuses, such as one on a full disk.
    @Test("A row the system refuses stops the log and is reported, and the app carries on")
    func refusedWriteStopsTheLog() throws {
        let root = try TemporaryDirectory("evidence")
        let writer = try EvidenceWriter(in: root.url)
        #expect(writer.appendRow(["a", "1"]))
        writer.close()

        #expect(!writer.appendRow(["b", "2"]))
        #expect(writer.failure != nil)
        // Later rows are refused at once, and the notes and a second close
        // are harmless.
        #expect(!writer.appendRow(["c", "3"]))
        writer.note("after the failure")
        writer.close()
        #expect(try rows(of: writer).last == "a,1")
    }
}
