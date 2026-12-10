import Foundation

/// Wall-clock anchor for TTFP measurements (all targets).
enum LaunchTimestamp {
    static let processStart = CFAbsoluteTimeGetCurrent()
}