/// One HEVC picture. It contains one horizontal strip of the display.
struct CodedPicture {
    enum ParameterSet: UInt8, CaseIterable { case video = 32, sequence = 33, picture = 34 }

    var strip = 0
    var order: UInt16 = 0
    var timestamp: UInt32 = 0
    var units: [[UInt8]] = []

    var isKeyFrame: Bool { strip == 0 && units.contains { (19...20).contains(Self.kind(of: $0[0])) } }

    var parameterSets: [[UInt8]] {
        ParameterSet.allCases.compactMap { set in units.first { Self.kind(of: $0[0]) == set.rawValue } }
    }

    var codedSize: Int { units.reduce(0) { $0 + $1.count } }

    var imageUnits: [[UInt8]] { units.filter { Self.kind(of: $0[0]) < ParameterSet.video.rawValue } }

    static func kind(of firstByte: UInt8) -> UInt8 { firstByte >> 1 & 0x3F }
}
