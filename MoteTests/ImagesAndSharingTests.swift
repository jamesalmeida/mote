import CoreImage
import ImageIO
import Testing
import UIKit
@testable import Mote

@Suite struct ImagePrepTests {
    private func picture(width: CGFloat, height: CGFloat) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).pngData { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    private func size(of data: Data) -> CGSize? {
        UIImage(data: data).map { CGSize(width: $0.size.width * $0.scale, height: $0.size.height * $0.scale) }
    }

    @Test func aLargePictureIsShrunkToTheLongestEdgeAndKeepsItsShape() throws {
        let jpeg = try #require(ImagePrep.jpeg(from: picture(width: 4_000, height: 3_000)))
        let result = try #require(size(of: jpeg))
        #expect(result.width == 1_568)
        #expect(abs(result.height - 1_176) <= 1)
        #expect(jpeg.prefix(2) == Data([0xFF, 0xD8]), "always a JPEG")
    }

    @Test func aSmallPictureIsNotBlownUp() throws {
        let jpeg = try #require(ImagePrep.jpeg(from: picture(width: 300, height: 200)))
        #expect(try #require(size(of: jpeg)) == CGSize(width: 300, height: 200))
    }

    @Test func somethingThatIsNotAPictureIsRefused() {
        #expect(ImagePrep.jpeg(from: Data("not an image".utf8)) == nil)
        #expect(ImagePrep.jpeg(from: Data()) == nil)
    }
}

@Suite struct ShareTextTests {
    @Test func whatWasSharedIsJoinedOnceEachAndClipped() {
        #expect(ShareText.joined([" https://example.com ", "", "A headline", "https://example.com"]) == "https://example.com\nA headline")
        #expect(ShareText.joined([String(repeating: "a", count: 9_000)]).count == ShareText.mostSharedCharacters)
        #expect(ShareText.joined([]) == "")
    }

    @Test func theNoteAndTheSharedTextAreToldApart() {
        #expect(ShareText.message(note: "", sharedText: "") == "", "pictures alone: the server explains")
        #expect(ShareText.message(note: " Summarize this ", sharedText: "") == "Summarize this")
        #expect(ShareText.message(note: "", sharedText: "https://example.com").hasSuffix("\n\nhttps://example.com"))
        let both = ShareText.message(note: "Is this any good?", sharedText: "https://example.com")
        #expect(both.hasPrefix("Is this any good?\n\n"))
        #expect(both.hasSuffix("https://example.com"))
    }
}

@MainActor
@Suite struct PhotoSourceTests {
    @Test func aButtonUsesTheSourceItNamesOrAsks() {
        #expect(CanvasView.photoSource(wanted: "camera", cameraAvailable: true) == .camera)
        #expect(CanvasView.photoSource(wanted: "library", cameraAvailable: true) == .library)
        #expect(CanvasView.photoSource(wanted: nil, cameraAvailable: true) == .ask)
        #expect(CanvasView.photoSource(wanted: "telescope", cameraAvailable: true) == .ask)
    }

    @Test func withoutACameraItIsAlwaysTheLibrary() {
        #expect(CanvasView.photoSource(wanted: "camera", cameraAvailable: false) == .library)
        #expect(CanvasView.photoSource(wanted: nil, cameraAvailable: false) == .library)
    }
}

@MainActor
@Suite struct ScreenSharingTests {
    @Test func aFrameIsOnlyUsedIfItWasUploadedForThisQuestion() {
        let asked = 1_800_000_000.0
        let mine = ScreenFrameStore.Record(id: "new", at: asked + 0.8)
        let leftover = ScreenFrameStore.Record(id: "old", at: asked - 30)
        #expect(ScreenFrameStore.fresh(mine, askedAt: asked) == mine)
        #expect(ScreenFrameStore.fresh(leftover, askedAt: asked) == nil, "a frame from an earlier question shows the wrong screen")
        #expect(ScreenFrameStore.fresh(nil, askedAt: asked) == nil)
    }

    @Test func aSidewaysScreenIsTurnedBackTheOppositeWayFromItsNote() {
        // Applying the note as written is what sent landscape screens out upside down.
        #expect(ScreenFrameTurn.upright(.left) == .right)
        #expect(ScreenFrameTurn.upright(.right) == .left)
        #expect(ScreenFrameTurn.upright(.up) == .up)
        #expect(ScreenFrameTurn.upright(.down) == .down)
    }

    @Test func turningASidewaysFrameMakesItLandscapeTheOtherWayUp() {
        // A tall frame with one corner marked: the fix and the old behaviour must land that corner at opposite ends.
        let tall = CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 2, height: 4))
        let marked = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 3, width: 1, height: 1)).composited(over: tall)
        let fixed = marked.oriented(ScreenFrameTurn.upright(.left))
        let before = marked.oriented(.left)
        #expect(fixed.extent.width == 4 && fixed.extent.height == 2)
        #expect(Self.brightCorner(of: fixed) != Self.brightCorner(of: before))
    }

    @Test func aFrameRecordFromAnOlderBuildStillReads() throws {
        let old = try JSONDecoder().decode(ScreenFrameStore.Record.self, from: Data(#"{"id":"a","at":12}"#.utf8))
        #expect(old.shape == nil)
    }

    /// Which corner of a small image is lit, as "left/right" and "top/bottom" of its extent.
    private static func brightCorner(of image: CIImage) -> String {
        let extent = image.extent
        let context = CIContext(options: [.workingColorSpace: NSNull()])
        var found = "none"
        for (name, x, y) in [
            ("bottom-left", extent.minX, extent.minY), ("bottom-right", extent.maxX - 1, extent.minY),
            ("top-left", extent.minX, extent.maxY - 1), ("top-right", extent.maxX - 1, extent.maxY - 1),
        ] {
            var pixel = [UInt8](repeating: 0, count: 4)
            context.render(image, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: x, y: y, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
            if pixel[0] > 127 { found = name }
        }
        return found
    }

    @Test func everyMessageBetweenTheAppAndTheExtensionHasItsOwnName() {
        let names = ScreenSignal.allCases.map(\.rawValue)
        #expect(Set(names).count == names.count)
        #expect(names.allSatisfy { $0.hasPrefix("com.gsv.mote.screen.") })
    }

    @Test func theBroadcastExtensionIsNamedAsTheProjectBuildsIt() {
        #expect(ScreenShare.extensionBundleID == "com.gsv.mote.screen")
    }
}

@Suite struct BreadcrumbTests {
    private func entry(_ text: String, _ offset: TimeInterval = 0) -> Breadcrumbs.Entry {
        .init(at: Date(timeIntervalSince1970: 1_800_000_000 + offset), text: text)
    }

    @Test func onlyTheMostRecentAreKept() {
        var entries: [Breadcrumbs.Entry] = []
        for index in 0..<(Breadcrumbs.most + 25) {
            entries = Breadcrumbs.appending(entry("step \(index)"), to: entries)
        }
        #expect(entries.count == Breadcrumbs.most)
        #expect(entries.first?.text == "step 25")
        #expect(entries.last?.text == "step \(Breadcrumbs.most + 24)")
    }

    @Test func theTranscriptIsOneTimedLinePerEventOldestFirst() {
        let lines = Breadcrumbs.transcript(of: [entry("heard: what is this", 0), entry("screen: picture arrived", 2)])
            .split(separator: "\n")
        #expect(lines.count == 2)
        #expect(lines[0].hasSuffix("heard: what is this"))
        #expect(lines[1].hasSuffix("screen: picture arrived"))
        #expect(Breadcrumbs.transcript(of: []) == "")
    }
}

@Suite struct AttachmentModelTests {
    @Test func aFieldWithAPhotoButtonAndAPhotoActionBothDecode() throws {
        let json = #"{"components":[{"key":"input","type":"textInput","slot":"bottom","order":0,"attach":true},{"key":"cam","type":"button","slot":"bottomTrailing","order":0,"icon":"photo","action":{"kind":"sendImage","text":"What is this?"}}],"settings":[]}"#
        let state = try JSONDecoder().decode(CanvasState.self, from: Data(json.utf8))
        #expect(state.components[0].attach == true)
        #expect(state.components[1].action?.kind == "sendImage")
        #expect(state.components[1].action?.text == "What is this?")
    }

    @Test func historyCarriesPictureAddressesWhenThereAreSome() throws {
        let json = #"[{"id":"a","role":"user","text":"","at":1,"model":null,"images":["https://x.convex.cloud/api/storage/1"]},{"id":"b","role":"assistant","text":"A boarding pass.","at":2,"model":"claude-opus-5-5"}]"#
        let messages = try JSONDecoder().decode([HistoryMessage].self, from: Data(json.utf8))
        #expect(messages[0].images == ["https://x.convex.cloud/api/storage/1"])
        #expect(messages[1].images == nil)
    }
}
