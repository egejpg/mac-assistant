import XCTest
@testable import AssistantCore

/// spec/exam-cases.json: gün farkı ve en yakın sınav. JS tarafı (preview/tests/exams.test.js) aynı dosyayı kullanır.
final class ExamTests: XCTestCase {
    private struct Spec: Decodable {
        struct Days: Decodable {
            var from: String
            var to: String
            var expect: Int?
            init(from decoder: Decoder) throws {
                var c = try decoder.unkeyedContainer()
                from = try c.decode(String.self)
                to = try c.decode(String.self)
                expect = try c.decodeIfPresent(Int.self)
            }
        }
        struct Next: Decodable {
            struct Result: Decodable, Equatable {
                var name: String
                var days: Int
            }
            var today: String
            var exams: [Exam]
            var expect: Result?
        }
        struct Add: Decodable {
            var key: String, n: Int, expect: String?
            init(from decoder: Decoder) throws {
                var c = try decoder.unkeyedContainer()
                key = try c.decode(String.self); n = try c.decode(Int.self); expect = try c.decodeIfPresent(String.self)
            }
        }
        var daysBetween: [Days]
        var nextExam: [Next]
        var addDays: [Add]
    }

    func testDaysBetween() throws {
        let spec = try Repo.decode(Spec.self, "spec/exam-cases.json")
        XCTAssertFalse(spec.daysBetween.isEmpty)
        for c in spec.daysBetween {
            XCTAssertEqual(ExamCalendar.daysBetween(c.from, c.to), c.expect, "\(c.from) → \(c.to)")
        }
    }

    func testAddDays() throws {
        let spec = try Repo.decode(Spec.self, "spec/exam-cases.json")
        for c in spec.addDays { XCTAssertEqual(ExamCalendar.addDays(c.key, c.n), c.expect, "\(c.key) + \(c.n)") }
    }

    func testNextExam() throws {
        let spec = try Repo.decode(Spec.self, "spec/exam-cases.json")
        for c in spec.nextExam {
            let got = ExamCalendar.nextExam(c.exams, today: c.today).map { Spec.Next.Result(name: $0.exam.name, days: $0.days) }
            XCTAssertEqual(got, c.expect, "\(c.today) \(c.exams)")
        }
    }

    func testEveryExamMessageHasText() throws {
        let messages = try Repo.decode(MessagesConfig.self, "config/messages.json")
        for ev in ["examCountdown", "examTomorrow", "examToday", "gapPaused"] {
            XCTAssertFalse(messages.events[ev, default: []].isEmpty, "mesaj yok: \(ev)")
        }
    }

    func testBehaviorHasExamWindow() throws {
        let behavior = try Repo.decode(BehaviorConfig.self, "config/behavior.json")
        XCTAssertEqual(behavior.exams?.remindWithinDays, 30)
    }
}
