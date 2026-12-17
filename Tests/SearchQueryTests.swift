import Foundation
import Testing
@testable import EveryEarthquake

private func items(_ query: QuakeQuery) -> [String: String] {
    Dictionary(uniqueKeysWithValues: query.queryItems.map { ($0.name, $0.value ?? "") })
}

private func zone(_ id: String) -> TimeZone { TimeZone(identifier: id)! }

/// The custom range "Apr 1 – 30, 1906" without depending on the formatter's spacing around the dash.
private func plain(_ text: String) -> String {
    text.replacingOccurrences(of: "\u{2009}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
}

@Suite struct SearchOriginQueryTests {
    let phoenix = AlertPlace(name: "Phoenix, AZ", latitude: 33.45, longitude: -112.07)

    @Test func placeSendsPointRadiusAndUnits() {
        let request = SearchRequest(origin: .place(phoenix), radius: 500, units: .miles)
        let sent = items(request.query(start: 0))
        #expect(sent["latitude"] == "33.45")
        #expect(sent["longitude"] == "-112.07")
        #expect(sent["radius"] == "500.0")
        #expect(sent["units"] == "miles")
        #expect(sent["count"] == "100")
    }

    @Test func anywhereSendsNoPointOrRadius() {
        let request = SearchRequest(origin: .anywhere, radius: 250, units: .kilometers)
        let query = request.query(start: 300)
        #expect(query.radius == nil && query.latitude == nil && query.longitude == nil && query.units == nil)
        let sent = items(query)
        for name in ["latitude", "longitude", "radius", "units"] { #expect(sent[name] == nil) }
        #expect(sent["count"] == "100")
        #expect(sent["start"] == "300")
    }

    @Test func originTitles() {
        #expect(SearchOrigin.place(phoenix).title == "Phoenix, AZ")
        #expect(SearchOrigin.anywhere.title == "Worldwide")
        #expect(SearchOrigin.anywhere.isAnywhere)
        #expect(SearchOrigin.place(phoenix).place == phoenix)
    }
}

@Suite struct SearchWindowQueryTests {
    let phoenix = AlertPlace(name: "Phoenix, AZ", latitude: 33.45, longitude: -112.07)

    @Test func presetsSendAnInterval() {
        for (window, interval) in [(SearchWindow.week, "P7D"), (.month, "P30D"), (.year, "P365D")] {
            let sent = items(SearchRequest(origin: .anywhere, window: window).query(start: 0))
            #expect(sent["interval"] == interval)
            #expect(sent["startDate"] == nil && sent["endDate"] == nil)
        }
    }

    @Test func allTimeSendsNoTimeFilter() {
        let sent = items(SearchRequest(origin: .anywhere, window: .allTime).query(start: 0))
        #expect(sent["interval"] == nil)
        #expect(sent["startDate"] == nil)
        #expect(sent["endDate"] == nil)
    }

    @Test func customSendsWholeDaysInThePersonsZone() {
        let today = SearchDay(year: 2026, month: 12, day: 17)
        let range = SearchDateRange(from: SearchDay(year: 1906, month: 4, day: 1), to: SearchDay(year: 1906, month: 4, day: 30), today: today)
        let request = SearchRequest(origin: .place(phoenix), window: .custom(range), zone: zone("America/Los_Angeles"))
        let sent = items(request.query(start: 0))
        // Midnight and the last second in Pacific Standard Time, sent as the same instants in UTC.
        #expect(sent["startDate"] == "1906-04-01T08:00:00+00:00")
        #expect(sent["endDate"] == "1906-05-01T07:59:59+00:00")
        #expect(sent["interval"] == nil)
    }

    @Test func customDatesFollowDaylightTimeAndPositiveOffsets() {
        let today = SearchDay(year: 2026, month: 12, day: 17)
        let july = SearchDateRange(from: SearchDay(year: 2026, month: 7, day: 4), to: SearchDay(year: 2026, month: 7, day: 4), today: today)
        #expect(july.startDate(zone: zone("America/Los_Angeles")) == "2026-07-04T07:00:00+00:00")
        #expect(july.endDate(zone: zone("America/Los_Angeles")) == "2026-07-05T06:59:59+00:00")
        #expect(july.startDate(zone: zone("Asia/Kolkata")) == "2026-07-03T18:30:00+00:00")
        #expect(july.startDate(zone: zone("UTC")) == "2026-07-04T00:00:00+00:00")
        #expect(july.endDate(zone: zone("UTC")) == "2026-07-04T23:59:59+00:00")
    }

    @Test func daylightChangesAtMidnightKeepWholeDays() {
        let today = SearchDay(year: 2026, month: 12, day: 17)
        let santiago = zone("America/Santiago")
        // Daylight time starts at midnight on Sept 6, so the day begins at 01:00 (−3), 04:00 UTC, and the day before
        // ends just before it.
        let springForward = SearchDateRange(from: SearchDay(year: 2026, month: 9, day: 6), to: SearchDay(year: 2026, month: 9, day: 6), today: today)
        #expect(springForward.startDate(zone: santiago) == "2026-09-06T04:00:00+00:00")
        let eve = SearchDateRange(from: SearchDay(year: 2026, month: 9, day: 5), to: SearchDay(year: 2026, month: 9, day: 5), today: today)
        #expect(eve.endDate(zone: santiago) == "2026-09-06T03:59:59+00:00")
        // Daylight time ends at midnight on Apr 5, so Apr 4 repeats its last hour and runs to 04:00 UTC.
        let fallBack = SearchDateRange(from: SearchDay(year: 2026, month: 4, day: 4), to: SearchDay(year: 2026, month: 4, day: 4), today: today)
        #expect(fallBack.startDate(zone: santiago) == "2026-04-04T03:00:00+00:00")
        #expect(fallBack.endDate(zone: santiago) == "2026-04-05T03:59:59+00:00")
    }

    @Test func localMeanTimeKeepsItsSeconds() {
        let today = SearchDay(year: 2026, month: 12, day: 17)
        let range = SearchDateRange(from: SearchDay(year: 1567, month: 1, day: 1), to: SearchDay(year: 1567, month: 12, day: 31), today: today)
        // Los Angeles kept local mean time, −7:52:58, before standard time in 1883. Jan 1, 1567 is a Julian day, and
        // the API reads dates as proleptic Gregorian, ten days later.
        #expect(range.startDate(zone: zone("America/Los_Angeles")) == "1567-01-11T07:52:58+00:00")
    }

    @Test func julianDaysAreSentAsTheSameInstantsInGregorian() {
        let today = SearchDay(year: 2026, month: 12, day: 17)
        let march = SearchDateRange(from: SearchDay(year: 1580, month: 3, day: 1), to: SearchDay(year: 1580, month: 3, day: 10), today: today)
        #expect(march.startDate(zone: zone("UTC")) == "1580-03-11T00:00:00+00:00")
        #expect(march.endDate(zone: zone("UTC")) == "1580-03-20T23:59:59+00:00")
        // The calendar reform: Julian Oct 4, 1582 was followed by Gregorian Oct 15.
        let reform = SearchDateRange(from: SearchDay(year: 1582, month: 10, day: 4), to: SearchDay(year: 1582, month: 10, day: 15), today: today)
        #expect(reform.startDate(zone: zone("UTC")) == "1582-10-14T00:00:00+00:00")
        #expect(reform.endDate(zone: zone("UTC")) == "1582-10-15T23:59:59+00:00")
    }

    @Test func apiDateTimeIsProlepticGregorianUTC() {
        #expect(APIDateTime.string(Date(timeIntervalSince1970: 0)) == "1970-01-01T00:00:00+00:00")
        #expect(APIDateTime.string(Date(timeIntervalSince1970: 1_797_400_000.75)) == "2026-12-16T05:46:40+00:00")
        #expect(APIDateTime.string(Date(timeIntervalSince1970: -1)) == "1969-12-31T23:59:59+00:00")
        let leapDay = APIDateTime.civil(daysSince1970: 11_016)
        #expect(leapDay.year == 2000 && leapDay.month == 2 && leapDay.day == 29)
        let reform = APIDateTime.civil(daysSince1970: -141_427)
        #expect(reform.year == 1582 && reform.month == 10 && reform.day == 15)
    }

    @Test func dateSheetOpensOnTheActiveSpan() {
        var calendar = QuakeFormat.gregorian
        calendar.timeZone = zone("UTC")
        let now = Date(timeIntervalSince1970: 1_797_487_200) // 2026-12-17T06:00:00Z
        let today = SearchDay(year: 2026, month: 12, day: 17)
        #expect(SearchWindow.week.dateSheetRange(now: now, calendar: calendar).from == SearchDay(year: 2026, month: 12, day: 10))
        #expect(SearchWindow.month.dateSheetRange(now: now, calendar: calendar).from == SearchDay(year: 2026, month: 11, day: 17))
        #expect(SearchWindow.year.dateSheetRange(now: now, calendar: calendar).from == SearchDay(year: 2025, month: 12, day: 17))
        #expect(SearchWindow.allTime.dateSheetRange(now: now, calendar: calendar).from == SearchDay(year: 2026, month: 11, day: 17))
        for window in SearchWindow.presets {
            #expect(window.dateSheetRange(now: now, calendar: calendar).to == today)
        }
        let april = SearchDateRange(from: SearchDay(year: 1906, month: 4, day: 1), to: SearchDay(year: 1906, month: 4, day: 30), today: today)
        #expect(SearchWindow.custom(april).dateSheetRange(now: now, calendar: calendar) == april)
    }

    @Test func earliestDayReachesWellBeforeTheOldestRecord() {
        let today = SearchDay(year: 2026, month: 12, day: 17)
        let range = SearchDateRange(from: SearchDateRange.earliest, to: today, today: today)
        // The oldest USGS record is from the 1500s; the picker must not stop there.
        #expect(range.from.year <= 1000)
        // In every zone, from the far east to the far west, the first instant is a real year the server reads.
        for id in ["Pacific/Kiritimati", "Asia/Tokyo", "UTC", "America/Los_Angeles", "Pacific/Pago_Pago"] {
            let start = range.startDate(zone: zone(id))
            #expect(start.hasPrefix("1000-") || start.hasPrefix("0999-"), "\(id): \(start)")
        }
    }

    @Test func rangeIsOrderedAndClamped() {
        let today = SearchDay(year: 2026, month: 12, day: 17)
        let reversed = SearchDateRange(from: SearchDay(year: 1906, month: 4, day: 30), to: SearchDay(year: 1906, month: 4, day: 1), today: today)
        #expect(reversed.from == SearchDay(year: 1906, month: 4, day: 1))
        #expect(reversed.to == SearchDay(year: 1906, month: 4, day: 30))
        let wide = SearchDateRange(from: SearchDay(year: 900, month: 1, day: 1), to: SearchDay(year: 2030, month: 1, day: 1), today: today)
        #expect(wide.from == SearchDateRange.earliest)
        #expect(wide.to == today)
    }

    @Test func pickedDatesBecomeDaysInTheCalendarsZone() {
        var calendar = QuakeFormat.gregorian
        calendar.timeZone = zone("America/Phoenix")
        let from = Date(timeIntervalSince1970: 1_797_400_000) // 2026-12-16T05:46:40Z, Dec 15 in Phoenix
        let to = Date(timeIntervalSince1970: 1_797_487_200)   // 2026-12-17T06:00:00Z, Dec 16 in Phoenix
        let range = SearchDateRange(from: from, to: to, now: to, calendar: calendar)
        #expect(range.from == SearchDay(year: 2026, month: 12, day: 15))
        #expect(range.to == SearchDay(year: 2026, month: 12, day: 16))
    }

    @Test func customRangeTextIsCompact() {
        let en = Locale(identifier: "en_US")
        let la = zone("America/Los_Angeles")
        let today = SearchDay(year: 2026, month: 12, day: 17)
        let april = SearchDateRange(from: SearchDay(year: 1906, month: 4, day: 1), to: SearchDay(year: 1906, month: 4, day: 30), today: today)
        #expect(plain(april.text(locale: en, zone: la)) == "Apr 1 – 30, 1906")
        let quake = SearchDateRange(from: SearchDay(year: 1906, month: 4, day: 18), to: SearchDay(year: 1906, month: 4, day: 18), today: today)
        #expect(plain(quake.text(locale: en, zone: la)) == "Apr 18, 1906")
        #expect(plain(SearchWindow.custom(quake).phrase(locale: en, zone: la)) == "on Apr 18, 1906")
        #expect(plain(SearchWindow.custom(april).phrase(locale: en, zone: la)) == "from Apr 1 – 30, 1906")
        #expect(plain(SearchWindow.custom(april).title(locale: en, zone: la)) == "Apr 1 – 30, 1906")
    }

    @Test func presetTitles() {
        #expect(SearchWindow.presets.map { $0.title() } == ["Week", "Month", "Year", "All Time"])
        #expect(SearchWindow.allTime.accessibilityName() == "All time")
        #expect(SearchWindow.allTime.phrase() == "since records began")
    }
}

@Suite struct SearchTypeAndSortQueryTests {
    @Test func eventTypesMapToTheAPIsType() {
        let expected: [(SearchEventType, String)] = [(.earthquakes, "earthquake"), (.all, "all"), (.others, "notEarthquake")]
        for (type, value) in expected {
            #expect(items(SearchRequest(origin: .anywhere, eventType: type).query(start: 0))["type"] == value)
        }
        #expect(SearchRequest(origin: .anywhere).eventType == .earthquakes)
        #expect(SearchEventType.allCases.map(\.title) == ["Earthquakes", "Earthquakes and other events", "Other events only"])
    }

    @Test func everySortMapsToOrderByAndOrder() {
        let expected: [(QuakeSort, String, String?)] = [
            (.time, "time", nil), (.oldest, "time", "ASC"), (.magnitude, "magnitude", nil), (.felt, "felt", nil),
            (.significance, "sig", nil), (.shaking, "mmi", nil), (.feltIntensity, "cdi DESC,felt", nil),
        ]
        #expect(expected.map(\.0) == QuakeSort.allCases)
        for (sort, orderBy, order) in expected {
            let sent = items(SearchRequest(origin: .anywhere, sort: sort).query(start: 0))
            #expect(sent["orderBy"] == orderBy)
            #expect(sent["order"] == order)
        }
        #expect(SearchRequest(origin: .anywhere).sort == .time)
    }
}

@Suite struct SearchPagingTests {
    private func page(_ count: Int, from first: Int = 0) -> [Quake] {
        (first..<(first + count)).map { Quake(id: "q\($0)", magnitude: 2, time: Int64($0), latitude: 0, longitude: 0) }
    }

    @Test func pagesAreAHundredEverywhere() {
        let place = AlertPlace(name: "Tokyo", latitude: 35.68, longitude: 139.69)
        #expect(items(SearchRequest(origin: .place(place)).query(start: 0))["count"] == "100")
        #expect(items(SearchRequest(origin: .anywhere).query(start: 0))["count"] == "100")
    }

    @Test func pagingStopsAtTheAPIsLargestStart() {
        var results = SearchResults()
        for index in 0...(SearchRequest.maxStart / SearchRequest.pageSize) {
            #expect(results.hasMore || index == 0)
            results.append(page: page(SearchRequest.pageSize, from: index * SearchRequest.pageSize))
        }
        // The last page fetched started at 100,000, the largest start the API takes.
        #expect(results.nextStart == SearchRequest.maxStart + SearchRequest.pageSize)
        #expect(!results.hasMore)
        #expect(results.reachedLimit)
    }

    @Test func shortPageIsTheEndNotTheLimit() {
        var results = SearchResults()
        results.append(page: page(40))
        #expect(!results.hasMore)
        #expect(!results.reachedLimit)
    }

    @Test func plusIsEncodedInTheURL() throws {
        let base = try #require(URL(string: "https://example.com/"))
        let url = APIClient.url(baseURL: base, path: "earthquakes", query: [
            URLQueryItem(name: "startDate", value: "2026-07-04T00:00:00+05:30"),
            URLQueryItem(name: "orderBy", value: "cdi DESC,felt"),
        ])
        #expect(url.absoluteString.contains("startDate=2026-07-04T00:00:00%2B05:30"))
        #expect(!url.absoluteString.contains("+"))
        let read = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        #expect(read?.first { $0.name == "startDate" }?.value == "2026-07-04T00:00:00+05:30")
        #expect(read?.first { $0.name == "orderBy" }?.value == "cdi DESC,felt")
    }
}

@Suite struct SearchSummaryTests {
    let en = Locale(identifier: "en_US")
    let phoenix = AlertPlace(name: "Phoenix, AZ", latitude: 33.45, longitude: -112.07)

    @Test func worldwideAllTimeStrongestFirst() {
        let request = SearchRequest(origin: .anywhere, window: .allTime, sort: .magnitude)
        // The title already says Worldwide, so the line under it doesn't repeat it.
        #expect(request.summary(count: 100, hasMore: true, locale: en) == "100+ quakes since records began · Strongest first")
        #expect(request.heading(locale: en) == "Quakes since records began · Strongest first")
        // Nothing left to widen, so no advice.
        #expect(request.emptyText(locale: en) == "USGS recorded no quakes worldwide since records began.")
    }

    @Test func eventTypesNameWhatWasCounted() {
        let all = SearchRequest(origin: .place(phoenix), window: .week, eventType: .all)
        #expect(all.summary(count: 1, hasMore: false, locale: en) == "1 event within 100 mi in the last week")
        #expect(all.summary(count: 12, hasMore: false, locale: en) == "12 events within 100 mi in the last week")
        let others = SearchRequest(origin: .place(phoenix), window: .year, minMagnitude: 2.5, eventType: .others, units: .kilometers)
        #expect(others.summary(count: 3, hasMore: false, locale: en) == "3 other events of M2.5 or stronger within 100 km in the last year")
        #expect(others.heading(locale: en) == "Other events of M2.5 or stronger within 100 km in the last year")
        #expect(others.emptyText(locale: en) == "USGS recorded no other events of M2.5 or stronger within 100 km in the last year. Try including earthquakes, a wider radius, a longer time span, or a lower magnitude.")
    }

    @Test func emptyAdviceOffersOnlyWhatCouldFindMore() {
        let widest = SearchRequest(origin: .place(phoenix), radius: 500, window: .allTime, eventType: .others)
        #expect(widest.emptyText(locale: en) == "USGS recorded no other events within 500 mi since records began. Try including earthquakes.")
        let worldwide = SearchRequest(origin: .anywhere, window: .week, minMagnitude: 5)
        #expect(worldwide.emptyText(locale: en) == "USGS recorded no quakes of M5.0 or stronger worldwide in the last week. Try a longer time span or a lower magnitude.")
        let near = SearchRequest(origin: .place(phoenix), radius: 50, window: .allTime)
        #expect(near.emptyText(locale: en) == "USGS recorded no quakes within 50 mi since records began. Try a wider radius.")
    }

    @Test func filterNotesExplainOtherEventsAndIntensityOrders() {
        #expect(SearchRequest(origin: .anywhere).filterNote == nil)
        #expect(SearchRequest(origin: .anywhere, sort: .magnitude).filterNote == nil)
        #expect(SearchRequest(origin: .anywhere, eventType: .others).filterNote == FilterNotes.otherEvents)
        #expect(SearchRequest(origin: .anywhere, eventType: .all).filterNote == FilterNotes.otherEvents)
        #expect(SearchRequest(origin: .anywhere, sort: .shaking).filterNote == FilterNotes.intensityOrders)
        #expect(SearchRequest(origin: .anywhere, eventType: .all, sort: .feltIntensity).filterNote
                == "\(FilterNotes.otherEvents) \(FilterNotes.intensityOrders)")
    }

    @Test func customRangeAndOrderInTheSummary() {
        let today = SearchDay(year: 2026, month: 12, day: 17)
        let april = SearchDateRange(from: SearchDay(year: 1906, month: 4, day: 1), to: SearchDay(year: 1906, month: 4, day: 30), today: today)
        let request = SearchRequest(origin: .place(phoenix), radius: 250, window: .custom(april), sort: .oldest,
                                    zone: zone("America/Los_Angeles"))
        #expect(plain(request.summary(count: 2, hasMore: false, locale: en)) == "2 quakes within 250 mi from Apr 1 – 30, 1906 · Oldest first")
    }

    @Test func newestFirstIsLeftUnsaid() {
        let request = SearchRequest(origin: .anywhere, window: .month)
        #expect(request.summary(count: 1_500, hasMore: true, locale: en) == "1,500+ quakes in the last month")
    }
}
