import XCTest
@testable import RobotKit

final class NotionTests: XCTestCase {
    let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Toronto")!
        return c
    }()

    func json(_ s: String) -> JSONValue { try! JSONValue.parse(Data(s.utf8)) }

    let database = """
    {"object":"database","id":"db1","properties":{
      "Name":{"id":"title","type":"title","title":{}},
      "Done":{"id":"a","type":"checkbox","checkbox":{}},
      "Priority":{"id":"b","type":"select","select":{"options":[{"id":"1","name":"P1"},{"id":"2","name":"P2"},{"id":"3","name":"P3"}]}},
      "Due date":{"id":"c","type":"date","date":{}},
      "Created":{"id":"d","type":"date","date":{}},
      "Tags":{"id":"e","type":"multi_select","multi_select":{"options":[]}},
      "Notes":{"id":"f","type":"rich_text","rich_text":{}}
    }}
    """

    let statusDatabase = """
    {"properties":{
      "Task":{"type":"title","title":{}},
      "Status":{"type":"status","status":{
        "options":[{"id":"s1","name":"Not started"},{"id":"s2","name":"In progress"},{"id":"s3","name":"Done"}],
        "groups":[{"name":"To-do","option_ids":["s1"]},{"name":"In progress","option_ids":["s2"]},{"name":"Complete","option_ids":["s3"]}]
      }},
      "Importance":{"type":"select","select":{"options":[{"name":"Low"},{"name":"High"},{"name":"Medium"}]}}
    }}
    """

    func testSchemaParsing() {
        let props = NotionProperty.schema(fromDatabase: json(database))
        XCTAssertEqual(props.count, 7)
        XCTAssertEqual(props.first { $0.name == "Priority" }?.options, ["P1", "P2", "P3"])
    }

    func testAutoDetectCheckboxDatabase() {
        let m = NotionMapping.autoDetect(NotionProperty.schema(fromDatabase: json(database)))!
        XCTAssertEqual(m.title, "Name")
        XCTAssertEqual(m.done, "Done")
        XCTAssertEqual(m.doneKind, .checkbox)
        XCTAssertEqual(m.priority, "Priority")
        XCTAssertEqual(m.priorityOptions, ["high": "P1", "medium": "P2", "low": "P3"])
        XCTAssertEqual(m.due, "Due date", "prefers a property named like 'due' over other dates")
        XCTAssertEqual(m.tags, "Tags")
    }

    func testAutoDetectStatusDatabase() {
        let m = NotionMapping.autoDetect(NotionProperty.schema(fromDatabase: json(statusDatabase)))!
        XCTAssertEqual(m.title, "Task")
        XCTAssertEqual(m.done, "Status")
        XCTAssertEqual(m.doneKind, .status)
        XCTAssertEqual(m.doneValue, "Done")
        XCTAssertEqual(m.notDoneValue, "Not started")
        XCTAssertEqual(m.priority, "Importance")
        XCTAssertEqual(m.priorityOptions, ["high": "High", "medium": "Medium", "low": "Low"])
        XCTAssertNil(m.due)
    }

    func testNoTitleMeansNoMapping() {
        XCTAssertNil(NotionMapping.autoDetect([NotionProperty(name: "x", type: "checkbox")]))
    }

    func testDecodePage() {
        let m = NotionMapping.autoDetect(NotionProperty.schema(fromDatabase: json(database)))!
        let page = json("""
        {"id":"page1","last_edited_time":"2026-11-30T15:04:00.000Z","archived":false,"properties":{
          "Name":{"type":"title","title":[{"plain_text":"finish "},{"plain_text":"PA3"}]},
          "Done":{"type":"checkbox","checkbox":true},
          "Priority":{"type":"select","select":{"name":"P1"}},
          "Due date":{"type":"date","date":{"start":"2026-12-01T17:00:00.000-05:00","end":null}},
          "Tags":{"type":"multi_select","multi_select":[{"name":"school"}]}
        }}
        """)
        let r = m.decode(page: page, calendar: calendar)!
        XCTAssertEqual(r.pageID, "page1")
        XCTAssertEqual(r.title, "finish PA3")
        XCTAssertTrue(r.isDone)
        XCTAssertEqual(r.priority, .high)
        XCTAssertTrue(r.hasTime)
        XCTAssertEqual(r.due, calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 17)))
        XCTAssertEqual(r.tags, ["school"])
        XCTAssertFalse(r.archived)
    }

    func testDecodeAllDayAndEmpty() {
        let m = NotionMapping(title: "Name", due: "Due")
        let page = json("""
        {"id":"p","last_edited_time":"2026-11-30T15:04:00.000Z","properties":{
          "Name":{"title":[]},"Due":{"date":{"start":"2026-12-04"}}}}
        """)
        let r = m.decode(page: page, calendar: calendar)!
        XCTAssertEqual(r.title, "untitled")
        XCTAssertFalse(r.hasTime)
        XCTAssertEqual(r.due, calendar.date(from: DateComponents(year: 2026, month: 12, day: 4)))
    }

    func testEncodeRoundTrip() {
        let m = NotionMapping.autoDetect(NotionProperty.schema(fromDatabase: json(statusDatabase)))!
        let due = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 9, minute: 30))!
        let local = LocalTaskSnapshot(title: "email bob", isDone: true, priority: .medium, due: due, hasTime: true, tags: [])
        let props = m.encode(local, calendar: calendar)
        XCTAssertEqual(props["Status"]?["status"]?["name"]?.string, "Done")
        XCTAssertEqual(props["Importance"]?["select"]?["name"]?.string, "Medium")

        // Encode → wrap as a page → decode gives the same task back.
        let page = JSONValue.object(["id": .string("p"), "properties": props,
                                     "last_edited_time": .string("2026-11-30T15:04:00.000Z")])
        let back = m.decode(page: page, calendar: calendar)!
        XCTAssertEqual(back.isDone, true)
        XCTAssertEqual(back.priority, .medium)

        let notDone = m.encode(LocalTaskSnapshot(title: "x", isDone: false, priority: .none, due: nil, hasTime: false, tags: []),
                               calendar: calendar)
        XCTAssertEqual(notDone["Status"]?["status"]?["name"]?.string, "Not started")
        XCTAssertEqual(notDone["Importance"]?["select"], .null)
    }

    func testEncodeDates() {
        let d = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 17))!
        XCTAssertEqual(NotionDates.format(d, hasTime: false, calendar: calendar), "2026-12-01")
        XCTAssertEqual(NotionDates.format(d, hasTime: true, calendar: calendar), "2026-12-01T17:00:00-05:00")
    }

    func testConflictLastEditedWins() {
        let base = Date(timeIntervalSince1970: 1_800_000_000) // on a minute boundary
        XCTAssertEqual(ConflictResolver.resolve(localUpdatedAt: base, remoteEditedAt: base.addingTimeInterval(120)), .takeRemote)
        XCTAssertEqual(ConflictResolver.resolve(localUpdatedAt: base.addingTimeInterval(120), remoteEditedAt: base), .keepLocal)
        // Same minute: Notion rounds down, so local wins the tie.
        XCTAssertEqual(ConflictResolver.resolve(localUpdatedAt: base.addingTimeInterval(30), remoteEditedAt: base), .keepLocal)
    }

    func testJSONValueRoundTrip() throws {
        let v = json(#"{"a":[1,true,null,"x"],"b":{"c":2.5}}"#)
        XCTAssertEqual(try JSONValue.parse(v.data()), v)
    }
}
