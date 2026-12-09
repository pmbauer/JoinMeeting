// active-meetings: prints the meetings that can be joined right now as JSON,
// for the Join Meeting LaunchBar action (default.js).
//
// A meeting can be joined when it has a video conference link and starts
// within the lead time (first argument, in minutes, default 10) or is in
// progress. All-day, canceled and declined events are skipped.
//
// It runs as a child process of LaunchBar and therefore uses LaunchBar's
// Calendars permission.
//
// Build (in this directory):
//   swiftc -O -o active-meetings active-meetings.swift

import EventKit
import Foundation

struct Meeting: Encodable {
    let title: String
    let start: Date
    let end: Date
    let service: String
    let url: String
}

struct Output: Encodable {
    var calendarAccess = false
    var meetings: [Meeting] = []
}

// Links end at whitespace, quotes or angle brackets, which delimit them in
// plain text and HTML notes. Patterns are matched case-insensitively.
let services: [(name: String, regex: NSRegularExpression)] = [
    ("Google Meet", #"https?://meet\.google\.com/[a-z]{3}-[a-z]{4}-[a-z]{3}(?![\w-])(?:\?[^\s<>"']*)?"#),
    ("Zoom", #"https?://(?:[\w-]+\.)*zoom(?:gov)?\.(?:us|com)/(?:j|s|w|my)/[^\s<>"']+"#),
    ("Zoom", #"zoommtg://[^\s<>"']+"#),
    ("Microsoft Teams", #"https?://(?:[\w-]+\.)?teams\.(?:microsoft\.com|microsoft\.us|live\.com)/(?:l/meetup-join|meet)/[^\s<>"']+"#),
    ("Webex", #"https?://[\w-]+\.webex\.com/(?:[\w-]+/j\.php\?|meet/|join/)[^\s<>"']+"#),
    ("Slack Huddle", #"https?://app\.slack\.com/huddle/[^\s<>"']+"#),
    ("Whereby", #"https?://(?:[\w-]+\.)?whereby\.com/[^\s<>"']+"#),
    ("Jitsi Meet", #"https?://meet\.jit\.si/[^\s<>"']+"#),
    ("Around", #"https?://(?:meet\.)?around\.co/[^\s<>"']+"#),
    ("Amazon Chime", #"https?://(?:app\.)?chime\.aws/[^\s<>"']+"#),
    ("GoTo Meeting", #"https?://(?:(?:global|app|meet)\.gotomeeting\.com|meet\.goto\.com)/[^\s<>"']+"#),
    ("FaceTime", #"https?://facetime\.apple\.com/join[^\s<>"']+"#),
].map { ($0.0, try! NSRegularExpression(pattern: $0.1, options: .caseInsensitive)) }

/// The first video conference link in `text`.
func conferenceLink(in text: String) -> (service: String, url: String)? {
    let whole = NSRange(text.startIndex..., in: text)
    let matches = services.compactMap { service in
        service.regex.firstMatch(in: text, range: whole).map { (name: service.name, range: $0.range) }
    }
    guard let first = matches.min(by: { $0.range.location < $1.range.location }),
          let range = Range(first.range, in: text)
    else { return nil }
    var url = text[range].replacingOccurrences(of: "&amp;", with: "&")
    while let last = url.last, ".,;:!?)]}*".contains(last) {
        url.removeLast()
    }
    return (first.name, url)
}

/// The video conference link of `event`, looked up in its URL, location and
/// notes, in that order.
func conferenceLink(for event: EKEvent) -> (service: String, url: String)? {
    for field in [event.url?.absoluteString, event.location, event.notes] {
        if let field, let link = conferenceLink(in: field) {
            return link
        }
    }
    return nil
}

func isDeclined(_ event: EKEvent) -> Bool {
    event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false
}

/// Drops repeats: the same meeting can appear in several calendars (e.g.
/// shared ones), sometimes with different query parameters on its link.
func deduplicated(_ meetings: [Meeting]) -> [Meeting] {
    var seen = Set<String>()
    return meetings.filter { meeting in
        let link = meeting.url.prefix { $0 != "?" && $0 != "#" }
        return seen.insert("\(meeting.start.timeIntervalSince1970) \(meeting.title) \(link)").inserted
    }
}

// MARK: - Main

let leadMinutes = CommandLine.arguments.dropFirst().first.flatMap { Double($0) } ?? 10
var output = Output()

if EKEventStore.authorizationStatus(for: .event) == .fullAccess {
    let store = EKEventStore()
    let now = Date()
    // Matches events overlapping [now, now + lead]: those starting within the
    // lead time and those in progress.
    let predicate = store.predicateForEvents(
        withStart: now, end: now.addingTimeInterval(leadMinutes * 60), calendars: nil)
    output.calendarAccess = true
    output.meetings = deduplicated(store.events(matching: predicate)
        .filter { !$0.isAllDay && $0.endDate > now && $0.status != .canceled && !isDeclined($0) }
        .sorted { $0.startDate < $1.startDate }
        .compactMap { event in
            conferenceLink(for: event).map {
                Meeting(title: event.title ?? "", start: event.startDate, end: event.endDate,
                        service: $0.service, url: $0.url)
            }
        })
}

let encoder = JSONEncoder()
encoder.dateEncodingStrategy = .millisecondsSince1970
FileHandle.standardOutput.write(try! encoder.encode(output))
