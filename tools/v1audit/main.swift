import Foundation
// Proves how v1 storage behaves across launches. Uses the untouched v1 Shared/*.swift files.
let d = Store.defaults
let lec = [Lecture(subject: "EMS 313", weekday: 1, startMinutes: 480, endMinutes: 540, room: "2114")]
let dl = [Deadline(title: "Mine", date: Date().addingTimeInterval(9e5))]
d.set(try! JSONEncoder().encode(lec), forKey: "lectures")
d.set(try! JSONEncoder().encode(dl), forKey: "deadlines")
let s = Store()   // = opening the app
print("AUDIT lectures stored before launch: 1, after launch: \(s.lectures.count)")
print("AUDIT deadlines after launch: \(s.deadlines.count)")
d.set(Data("{broken".utf8), forKey: "deadlines")
let s2 = Store()
print("AUDIT after unreadable data, deadlines on disk become: \(Store.loadSnapshot().deadlines.map(\.title)) mem=\(s2.deadlines.count)")
let f = DateFormatter(); f.locale = Locale(identifier: "ar_SA"); f.dateFormat = "EEEE d MMMM yyyy"
print("AUDIT ar_SA formatter calendar: \(f.calendar.identifier) -> \(f.string(from: Date(timeIntervalSince1970: 1_797_000_000)))")
