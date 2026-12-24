import Foundation
import Testing
@testable import VikunjaCore

@Suite("Vikunja Date & PatchField Coding")
struct VikunjaDateTests {
    @Test("Decodes Go zero-dates as nil while preserving valid timestamps")
    func zeroDatesDecodeAsNil() throws {
        let json = """
        {
          "id": 10,
          "title": "Sample",
          "description": "",
          "done": false,
          "done_at": "0001-01-01T00:00:00Z",
          "due_date": "2026-12-03T15:30:00.250Z",
          "start_date": "0001-01-01T00:00:00Z",
          "end_date": null,
          "reminders": null,
          "priority": 3,
          "labels": null,
          "project_id": 1
        }
        """
        let task = try JSONDecoder().decode(VikunjaTask.self, from: Data(json.utf8))
        #expect(task.id == 10)
        #expect(task.doneAt == nil)
        #expect(task.startDate == nil)
        #expect(task.endDate == nil)
        #expect(task.dueDate != nil)
        #expect(task.reminders.isEmpty)
        #expect(task.labels.isEmpty)
    }

    @Test("PatchField encodes unchanged as omitted, clear as JSON null, and value as ISO8601")
    func patchFieldTriStateEncoding() throws {
        let targetDate = Date(timeIntervalSince1970: 1_796_300_000)
        let payload = TaskUpdatePayload(
            title: .unchanged,
            done: .value(true),
            dueDate: .clear,
            priority: .value(4),
            reminders: .clear
        )
        let data = try payload.encodedData(clearDatesWithZeroString: false)
        let rawObject = try JSONSerialization.jsonObject(with: data) as? [String: Any]

        #expect(rawObject?["title"] == nil)
        #expect(rawObject?["done"] as? Bool == true)
        #expect(rawObject?["priority"] as? Int == 4)
        #expect(rawObject?["due_date"] is NSNull)
        #expect((rawObject?["reminders"] as? [Any])?.isEmpty == true)

        let zeroDateData = try payload.encodedData(clearDatesWithZeroString: true)
        let zeroDateObj = try JSONSerialization.jsonObject(with: zeroDateData) as? [String: Any]
        #expect(zeroDateObj?["due_date"] as? String == "0001-01-01T00:00:00Z")

        let withDate = TaskUpdatePayload(dueDate: .value(targetDate))
        let withDateData = try JSONEncoder().encode(withDate)
        let withDateObject = try JSONSerialization.jsonObject(with: withDateData) as? [String: Any]
        #expect(withDateObject?["due_date"] as? String == VikunjaDateCoding.formatISO8601(targetDate))
    }
}
