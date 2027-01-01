import AVFoundation

@main
struct GenerateMedia {
    static func main() async throws {
        try await VideoFixture.write(to: URL(fileURLWithPath: "hd.mp4"), width: 1920, height: 1080)
        try await VideoFixture.write(to: URL(fileURLWithPath: "4k.mov"), width: 3840, height: 2160,
                                     codec: .hevc, type: .mov)
        try await VideoFixture.write(to: URL(fileURLWithPath: "sample.m4v"), type: .m4v)
    }
}
