import AppKit
import CoreGraphics

enum ImagePrintLayout {
    /// Aspect-fit `imageSize` into `container` (the result is in the container's coordinate system).
    static func aspectFitRect(imageSize: NSSize, in container: CGRect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, container.width > 0, container.height > 0 else {
            return .zero
        }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        let x = container.minX + (container.width - w) / 2
        let y = container.minY + (container.height - h) / 2
        return CGRect(x: x, y: y, width: w, height: h)
    }
}

@MainActor
enum ImagePrinting {
    static func printImage(content: ImageContent, jobTitle: String?) {
        let view = ImagePrintView(content: content)
        let printInfo = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo.shared
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .fit
        printInfo.isHorizontallyCentered = true
        printInfo.isVerticallyCentered = true

        let operation = NSPrintOperation(view: view, printInfo: printInfo)
        if let jobTitle, !jobTitle.isEmpty {
            operation.jobTitle = jobTitle
        }
        operation.showsPrintPanel = true
        operation.showsProgressPanel = true
        operation.printPanel.options.insert([.showsPaperSize, .showsOrientation, .showsScaling])
        operation.run()
    }
}

@MainActor
final class ImagePrintView: NSView {
    private let content: ImageContent

    init(content: ImageContent) {
        self.content = content
        super.init(frame: NSRect(origin: .zero, size: content.size))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func knowsPageRange(_ range: NSRangePointer) -> Bool {
        range.pointee = NSRange(location: 1, length: 1)
        return true
    }

    override func rectForPage(_ page: Int) -> NSRect {
        guard let printInfo = NSPrintOperation.current?.printInfo else {
            return bounds
        }
        return NSRect(origin: .zero, size: printInfo.paperSize)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let printInfo = NSPrintOperation.current?.printInfo else { return }
        let printable = printInfo.imageablePageBounds
        let dest = ImagePrintLayout.aspectFitRect(imageSize: content.size, in: printable)
        switch content {
        case .bitmap(let image): NSGraphicsContext.current?.cgContext.draw(image, in: dest)
        case .svg(let image): image.draw(in: dest)
        }
    }
}