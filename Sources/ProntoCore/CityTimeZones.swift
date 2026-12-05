import Foundation

public enum CityTimeZones {
    public static let defaultFavorites: [FavoriteTimeZone] = [
        FavoriteTimeZone(cityName: "Local", identifier: TimeZone.current.identifier),
        FavoriteTimeZone(cityName: "Dubai", identifier: "Asia/Dubai"),
        FavoriteTimeZone(cityName: "Lisbon", identifier: "Europe/Lisbon"),
        FavoriteTimeZone(cityName: "London", identifier: "Europe/London"),
        FavoriteTimeZone(cityName: "New York", identifier: "America/New_York"),
        FavoriteTimeZone(cityName: "San Francisco", identifier: "America/Los_Angeles"),
        FavoriteTimeZone(cityName: "Tokyo", identifier: "Asia/Tokyo"),
        FavoriteTimeZone(cityName: "Bengaluru", identifier: "Asia/Kolkata")
    ]

    public static func search(_ query: String, limit: Int = 30) -> [FavoriteTimeZone] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let popularAliases: [(String, String)] = [
            ("Abu Dhabi", "Asia/Dubai"),
            ("Amsterdam", "Europe/Amsterdam"),
            ("Athens", "Europe/Athens"),
            ("Austin", "America/Chicago"),
            ("Bangkok", "Asia/Bangkok"),
            ("Barcelona", "Europe/Madrid"),
            ("Beijing", "Asia/Shanghai"),
            ("Bengaluru", "Asia/Kolkata"),
            ("Berlin", "Europe/Berlin"),
            ("Boston", "America/New_York"),
            ("Brussels", "Europe/Brussels"),
            ("Buenos Aires", "America/Argentina/Buenos_Aires"),
            ("Cairo", "Africa/Cairo"),
            ("Cape Town", "Africa/Johannesburg"),
            ("Chicago", "America/Chicago"),
            ("Copenhagen", "Europe/Copenhagen"),
            ("Delhi", "Asia/Kolkata"),
            ("Denver", "America/Denver"),
            ("Dubai", "Asia/Dubai"),
            ("Dublin", "Europe/Dublin"),
            ("Frankfurt", "Europe/Berlin"),
            ("Hong Kong", "Asia/Hong_Kong"),
            ("Istanbul", "Europe/Istanbul"),
            ("Jakarta", "Asia/Jakarta"),
            ("Lisbon", "Europe/Lisbon"),
            ("London", "Europe/London"),
            ("Los Angeles", "America/Los_Angeles"),
            ("Madrid", "Europe/Madrid"),
            ("Melbourne", "Australia/Melbourne"),
            ("Mexico City", "America/Mexico_City"),
            ("Miami", "America/New_York"),
            ("Milan", "Europe/Rome"),
            ("Montreal", "America/Toronto"),
            ("Mumbai", "Asia/Kolkata"),
            ("Munich", "Europe/Berlin"),
            ("New York", "America/New_York"),
            ("Osaka", "Asia/Tokyo"),
            ("Paris", "Europe/Paris"),
            ("Prague", "Europe/Prague"),
            ("Rio de Janeiro", "America/Sao_Paulo"),
            ("Rome", "Europe/Rome"),
            ("San Francisco", "America/Los_Angeles"),
            ("Sao Paulo", "America/Sao_Paulo"),
            ("Seattle", "America/Los_Angeles"),
            ("Seoul", "Asia/Seoul"),
            ("Shanghai", "Asia/Shanghai"),
            ("Singapore", "Asia/Singapore"),
            ("Stockholm", "Europe/Stockholm"),
            ("Sydney", "Australia/Sydney"),
            ("Taipei", "Asia/Taipei"),
            ("Tel Aviv", "Asia/Jerusalem"),
            ("Tokyo", "Asia/Tokyo"),
            ("Toronto", "America/Toronto"),
            ("Vancouver", "America/Vancouver"),
            ("Vienna", "Europe/Vienna"),
            ("Warsaw", "Europe/Warsaw"),
            ("Zurich", "Europe/Zurich")
        ]

        var results: [FavoriteTimeZone] = []
        var seen = Set<String>()

        for (city, id) in popularAliases {
            if q.isEmpty || city.lowercased().contains(q) || id.lowercased().contains(q) {
                results.append(FavoriteTimeZone(cityName: city, identifier: id))
                seen.insert("\(city)|\(id)")
            }
        }

        for id in TimeZone.knownTimeZoneIdentifiers {
            let city = id.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? id
            let key = "\(city)|\(id)"
            if !seen.contains(key) && (q.isEmpty || city.lowercased().contains(q) || id.lowercased().contains(q)) {
                results.append(FavoriteTimeZone(cityName: city, identifier: id))
                seen.insert(key)
            }
            if results.count >= limit { break }
        }

        return Array(results.prefix(limit))
    }

    public static func formattedOffset(for identifier: String, date: Date = Date()) -> String {
        guard let tz = TimeZone(identifier: identifier) else { return "" }
        let seconds = tz.secondsFromGMT(for: date)
        let hours = seconds / 3600
        let mins = abs(seconds % 3600) / 60
        let sign = hours >= 0 ? "+" : ""
        if mins == 0 {
            return "GMT\(sign)\(hours)"
        }
        return String(format: "GMT%@%d:%02d", sign, hours, mins)
    }
}
