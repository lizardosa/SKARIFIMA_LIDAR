import Foundation

// Exact schema matching SKARIFIMA_APP (v80, schemaVersion: 2)
// Critical rule: All LiDAR-derived measurements (measuredLength, clearHeight,
// floorLevel, sill, height) MUST be explicitly encoded as JSON `null`
// so they are never confused with real Leica DISTO D2 laser measurements.

struct SkarifimaProject: Codable, Identifiable {
    var id: String { projectId }
    let schemaVersion: Int
    let projectId: String
    var title: String
    var location: String
    var updatedAt: String
    var defaults: ProjectDefaults
    var rooms: [SkarifimaRoom]

    init(
        projectId: String = SkarifimaID.make("proj"),
        title: String,
        location: String = "Μήλος",
        updatedAt: String = ISO8601DateFormatter.skarifima.string(from: Date()),
        defaults: ProjectDefaults = ProjectDefaults(),
        rooms: [SkarifimaRoom]
    ) {
        self.schemaVersion = 2
        self.projectId = projectId
        self.title = title
        self.location = location
        self.updatedAt = updatedAt
        self.defaults = defaults
        self.rooms = rooms
    }
}

struct ProjectDefaults: Codable {
    var wallThickness: Double = 0.25
    var clearHeight: Double = 2.85
    var doorHeight: Double = 2.20
    var windowSill: Double = 0.90
    var windowHeight: Double = 1.30
}

struct SkarifimaRoom: Codable, Identifiable {
    let id: String
    var name: String
    var clearHeight: Double?
    var floorLevel: Double?
    var notes: String
    var vertices: [RoomVertex]
    var walls: [RoomWall]
    var openings: [RoomOpening]
    var diagonals: [RoomPlaceholderItem]
    var stairs: [RoomPlaceholderItem]
    var levels: [RoomPlaceholderItem]
    var fixtures: [RoomPlaceholderItem]

    enum CodingKeys: String, CodingKey {
        case id, name, clearHeight, floorLevel, notes
        case vertices, walls, openings, diagonals, stairs, levels, fixtures
    }

    init(
        id: String = SkarifimaID.make("room"),
        name: String,
        clearHeight: Double? = nil,
        floorLevel: Double? = nil,
        notes: String = "",
        vertices: [RoomVertex],
        walls: [RoomWall],
        openings: [RoomOpening]
    ) {
        self.id = id
        self.name = name
        self.clearHeight = clearHeight
        self.floorLevel = floorLevel
        self.notes = notes
        self.vertices = vertices
        self.walls = walls
        self.openings = openings
        self.diagonals = []
        self.stairs = []
        self.levels = []
        self.fixtures = []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        if let v = clearHeight { try c.encode(v, forKey: .clearHeight) } else { try c.encodeNil(forKey: .clearHeight) }
        if let v = floorLevel { try c.encode(v, forKey: .floorLevel) } else { try c.encodeNil(forKey: .floorLevel) }
        try c.encode(notes, forKey: .notes)
        try c.encode(vertices, forKey: .vertices)
        try c.encode(walls, forKey: .walls)
        try c.encode(openings, forKey: .openings)
        try c.encode(diagonals, forKey: .diagonals)
        try c.encode(stairs, forKey: .stairs)
        try c.encode(levels, forKey: .levels)
        try c.encode(fixtures, forKey: .fixtures)
    }
}

struct RoomVertex: Codable, Identifiable {
    let id: String
    var x: Double
    var y: Double
}

struct RoomWall: Codable, Identifiable {
    let id: String
    var from: String
    var to: String
    var thickness: Double
    var measuredLength: Double?
    var zeroEnd: String
    var chain: [RoomPlaceholderItem]
    var refJambs: [RoomPlaceholderItem]
    var pillars: [RoomPlaceholderItem]

    enum CodingKeys: String, CodingKey {
        case id, from, to, thickness, measuredLength, zeroEnd
        case chain, refJambs, pillars
    }

    init(
        id: String,
        from: String,
        to: String,
        thickness: Double = 0.25,
        measuredLength: Double? = nil,
        zeroEnd: String = "from"
    ) {
        self.id = id
        self.from = from
        self.to = to
        self.thickness = thickness
        self.measuredLength = measuredLength
        self.zeroEnd = zeroEnd
        self.chain = []
        self.refJambs = []
        self.pillars = []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(from, forKey: .from)
        try c.encode(to, forKey: .to)
        try c.encode(thickness, forKey: .thickness)
        if let v = measuredLength { try c.encode(v, forKey: .measuredLength) } else { try c.encodeNil(forKey: .measuredLength) }
        try c.encode(zeroEnd, forKey: .zeroEnd)
        try c.encode(chain, forKey: .chain)
        try c.encode(refJambs, forKey: .refJambs)
        try c.encode(pillars, forKey: .pillars)
    }
}

struct RoomOpening: Codable, Identifiable {
    let id: String
    var wallId: String
    var kind: String // "door" | "window"
    var startDist: Double
    var endDist: Double
    var swingSide: Int
    var hingeAt: String
    var sill: Double?
    var height: Double?

    enum CodingKeys: String, CodingKey {
        case id, wallId, kind, startDist, endDist, swingSide, hingeAt, sill, height
    }

    init(
        id: String,
        wallId: String,
        kind: String,
        startDist: Double,
        endDist: Double,
        swingSide: Int = -1,
        hingeAt: String = "start",
        sill: Double? = nil,
        height: Double? = nil
    ) {
        self.id = id
        self.wallId = wallId
        self.kind = kind
        self.startDist = startDist
        self.endDist = endDist
        self.swingSide = swingSide
        self.hingeAt = hingeAt
        self.sill = sill
        self.height = height
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(wallId, forKey: .wallId)
        try c.encode(kind, forKey: .kind)
        try c.encode(startDist, forKey: .startDist)
        try c.encode(endDist, forKey: .endDist)
        try c.encode(swingSide, forKey: .swingSide)
        try c.encode(hingeAt, forKey: .hingeAt)
        if let v = sill { try c.encode(v, forKey: .sill) } else { try c.encodeNil(forKey: .sill) }
        if let v = height { try c.encode(v, forKey: .height) } else { try c.encodeNil(forKey: .height) }
    }
}

// Empty placeholder arrays for future edits inside SKARIFIMA_APP.
struct RoomPlaceholderItem: Codable {}

enum SkarifimaID {
    static func make(_ prefix: String) -> String {
        let chars = "abcdefghijklmnopqrstuvwxyz0123456789"
        let suffix = String((0..<7).compactMap { _ in chars.randomElement() })
        return "\(prefix)_\(suffix)"
    }
}

extension ISO8601DateFormatter {
    static let skarifima: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
}

struct ScanRecord: Identifiable {
    let id: String
    let fileURL: URL
    let project: SkarifimaProject
    let createdAt: Date

    var wallCount: Int { project.rooms.reduce(0) { $0 + $1.walls.count } }
    var doorCount: Int { project.rooms.reduce(0) { $0 + $1.openings.filter { $0.kind == "door" }.count } }
    var windowCount: Int { project.rooms.reduce(0) { $0 + $1.openings.filter { $0.kind == "window" }.count } }
}
