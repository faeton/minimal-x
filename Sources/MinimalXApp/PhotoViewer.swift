import AppKit
import ImageIO
import MinimalXCore
import os
import OSLog
import QuickLookUI

/// A local cached image file shown in Quick Look.
private final class QuickLookPhotoItem: NSObject, QLPreviewItem, @unchecked Sendable {
    let sourceIndex: Int
    let previewItemURL: URL?
    let previewItemTitle: String?

    init(sourceIndex: Int, fileURL: URL, title: String?) {
        self.sourceIndex = sourceIndex
        self.previewItemURL = fileURL
        self.previewItemTitle = title
    }
}

/// Shows a post's photos in macOS's own Quick Look window (`QLPreviewPanel`), with no open animation.
///
/// - A click opens Quick Look at once. A photo already on disk shows sharp; any other shows a loading
///   picture (an animated spinner in the photo's shape, `XPhotoPlaceholder`) until its file arrives.
///   Every photo of a carousel is listed from the start.
/// - A short hover over a photo, and the press of a click, fetch its `large` size (up to 2048 px,
///   usually a few hundred KB) ahead, so the spinner is often never seen.
/// - The clicked photo loads first, then the others; then the original size of the opened photo
///   replaces the `large` one in place, but only when it really has more pixels.
///
/// Files are cached per size (`<id>-<size>.<ext>`) in a temporary folder, read-only, and removed on quit.
@MainActor
final class PhotoViewer: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = PhotoViewer()

    private static let logger = Logger(subsystem: "local.minimalx.app", category: "PhotoViewer")
    private nonisolated static let maxDownloadBytes = 40 * 1024 * 1024
    private static let maxCachedFiles = 60

    private let session: URLSession
    private let cacheDirectory: URL
    private var items: [QuickLookPhotoItem] = []
    /// The open post: each photo's file (a loading picture until the photo arrives) and title.
    private var files: [Int: URL] = [:]
    private var titles: [String] = []
    private var generation: UInt64 = 0
    private var showTask: Task<Void, Never>?
    /// Downloads in flight, by remote URL, shared by hover prefetch and clicks.
    private var downloads: [URL: Task<URL?, Never>] = [:]
    private var didWarmPanel = false

    private override init() {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCache = nil
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.httpMaximumConnectionsPerHost = 6
        self.session = URLSession(configuration: config)
        self.cacheDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("local.minimalx.quicklook", isDirectory: true)
        super.init()
    }

    // MARK: - Public

    /// Fetches a photo's `large` size ahead of a likely click (hover, or the press of a click).
    func prefetch(previewURL: URL) {
        warmPanel()
        guard let large = XMediaURL.large(previewURL), cachedFile(for: large) == nil else { return }
        _ = download(large, priority: URLSessionTask.highPriority)
    }

    /// Saves a photo at its original size (its `large` size when the original fails) to Downloads,
    /// under a name that does not replace another file. Returns the saved file.
    func saveToDownloads(_ previewURL: URL) async -> URL? {
        let candidates = [XMediaURL.fullSize(previewURL), XMediaURL.large(previewURL), previewURL].compactMap { $0 }
        var source: URL?
        for remote in candidates {
            if let file = await download(remote, priority: URLSessionTask.highPriority).value {
                source = file
                break
            }
        }
        guard let source,
              let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else {
            return nil
        }
        let name = XMediaURL.fileName(for: candidates[0])
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        let fm = FileManager.default
        var destination = downloads.appendingPathComponent(name)
        var copy = 2
        while fm.fileExists(atPath: destination.path) {
            destination = downloads.appendingPathComponent("\(base) \(copy).\(ext)")
            copy += 1
        }
        do {
            try fm.copyItem(at: source, to: destination)
            // The cached copy is read-only; the saved one belongs to the user.
            try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: destination.path)
        } catch {
            return nil
        }
        // Bounces the Downloads stack in the Dock, as Safari does.
        DistributedNotificationCenter.default().post(
            name: Notification.Name("com.apple.DownloadFileFinished"),
            object: destination.path
        )
        return destination
    }

    /// Opens the post's photos in Quick Look, starting at the clicked one.
    func show(_ request: XPhotoViewerRequest) {
        generation &+= 1
        let current = generation
        showTask?.cancel()
        warmPanel()

        let photos = request.photos
        let start = request.startIndex
        Self.logger.notice("Photo viewer opened (\(photos.count) photos)")
        titles = Self.titles(for: request)
        files = [:]
        var sharp: Set<Int> = []
        for (index, photo) in photos.enumerated() {
            if let file = bestCachedFile(for: photo) {
                files[index] = file
                sharp.insert(index)
            } else if let loading = loadingFile(for: photo) {
                files[index] = loading
            }
        }
        // Open now, so the click visibly lands; the files fill in below.
        present(Self.items(files, titles: titles), showing: start)
        let wasOpened = !items.isEmpty

        showTask = Task { @MainActor [weak self] in
            guard let self else { return }

            // 1. The clicked photo alone, so it has the whole connection; then the others together.
            if !sharp.contains(start) {
                let file = await self.sharpFile(for: photos[start], priority: URLSessionTask.highPriority)
                guard self.isCurrent(current) else { return }
                if let file {
                    sharp.insert(start)
                    self.files[start] = file
                    if wasOpened {
                        self.update(Self.items(self.files, titles: self.titles), refreshing: start)
                    } else {
                        self.present(Self.items(self.files, titles: self.titles), showing: start)
                    }
                } else {
                    Self.logger.error("Quick Look could not load photo \(start + 1) of \(photos.count)")
                }
            }
            let others = photos.indices.filter { !sharp.contains($0) && $0 != start }.map { index in
                Task { @MainActor [weak self] in
                    guard let self,
                          let file = await self.sharpFile(for: photos[index], priority: URLSessionTask.lowPriority),
                          self.generation == current else { return }
                    self.files[index] = file
                    self.update(Self.items(self.files, titles: self.titles), refreshing: index)
                }
            }
            for other in others { await other.value }

            // 2. The original size of the opened photo, when it is bigger than `large`.
            if self.isCurrent(current), sharp.contains(start), let shown = self.files[start],
               let original = await self.download(photos[start].fullURL, priority: URLSessionTask.defaultPriority).value,
               self.isCurrent(current),
               Self.pixelCount(original) > Self.pixelCount(shown) {
                self.files[start] = original
                self.update(Self.items(self.files, titles: self.titles), refreshing: start)
            }

            if self.isCurrent(current) {
                Self.pruneCache(in: self.cacheDirectory, maxFiles: Self.maxCachedFiles)
            }
        }
    }

    /// Hands this controller to Quick Look when the responder chain gives Minimal X control of the panel.
    func beginControl(of panel: QLPreviewPanel) {
        panel.animationBehavior = .none
        panel.dataSource = self
        panel.delegate = self
    }

    func endControl(of panel: QLPreviewPanel) {
        panel.dataSource = nil
        panel.delegate = nil
    }

    /// Closes Quick Look if open and removes the cached photo files.
    func clearCacheAndClose() {
        generation &+= 1
        showTask?.cancel()
        showTask = nil
        for task in downloads.values { task.cancel() }
        downloads.removeAll()
        items.removeAll()
        files.removeAll()
        if QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(), panel.isVisible {
            panel.orderOut(nil)
        }
        try? FileManager.default.removeItem(at: cacheDirectory)
    }

    // MARK: - Panel

    private func isCurrent(_ value: UInt64) -> Bool {
        !Task.isCancelled && generation == value
    }

    /// Creating the shared panel the first time takes a moment; do it before the first click.
    private func warmPanel() {
        guard !didWarmPanel else { return }
        didWarmPanel = true
        QLPreviewPanel.shared()?.animationBehavior = .none
        // Draw the loading pictures for the usual photo shapes now, so a click never waits for one.
        let directory = cacheDirectory
        let isDark = Self.isDarkAppearance
        Task.detached(priority: .utility) {
            for aspect in [4.0 / 3.0, 16.0 / 9.0, 1, 3.0 / 4.0] {
                let size = XPhotoPlaceholder.size(for: CGRect(x: 0, y: 0, width: 100 * aspect, height: 100))
                _ = Self.loadingFile(size: size, isDark: isDark, in: directory)
            }
        }
    }

    private func present(_ newItems: [QuickLookPhotoItem], showing sourceIndex: Int) {
        guard !newItems.isEmpty, let panel = QLPreviewPanel.shared() else { return }
        items = newItems
        beginControl(of: panel)
        panel.reloadData()
        panel.currentPreviewItemIndex = row(of: sourceIndex)
        panel.makeKeyAndOrderFront(nil)
    }

    /// Swaps in new files while the panel is open, keeping the photo on screen in place.
    private func update(_ newItems: [QuickLookPhotoItem], refreshing changedSource: Int) {
        guard QLPreviewPanel.sharedPreviewPanelExists(),
              let panel = QLPreviewPanel.shared(),
              panel.isVisible,
              panel.dataSource === self else {
            return
        }
        let shownSource = items.indices.contains(panel.currentPreviewItemIndex)
            ? items[panel.currentPreviewItemIndex].sourceIndex
            : changedSource
        items = newItems
        // Quick Look keeps the item objects it was given: reload so it asks for the new files.
        panel.reloadData()
        panel.currentPreviewItemIndex = row(of: shownSource)
        if shownSource == changedSource {
            panel.refreshCurrentPreviewItem()
        }
    }

    private func row(of sourceIndex: Int) -> Int {
        items.firstIndex { $0.sourceIndex == sourceIndex } ?? 0
    }

    // MARK: - QLPreviewPanelDataSource

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { items.count }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        let item: QuickLookPhotoItem? = MainActor.assumeIsolated {
            items.indices.contains(index) ? items[index] : nil
        }
        return item
    }

    // MARK: - Items

    private static func items(_ files: [Int: URL], titles: [String]) -> [QuickLookPhotoItem] {
        files.keys.sorted().map { index in
            QuickLookPhotoItem(sourceIndex: index, fileURL: files[index]!, title: titles[index])
        }
    }

    private static func titles(for request: XPhotoViewerRequest) -> [String] {
        let handle = request.postURL.path.split(separator: "/").first.map(String.init)
        let total = request.photos.count
        return request.photos.enumerated().map { index, photo in
            let position = total > 1 ? "\(index + 1) of \(total)" : nil
            if let alt = photo.altText, !alt.isEmpty {
                let text = alt.count > 90 ? String(alt.prefix(89)) + "…" : alt
                return [position, text].compactMap { $0 }.joined(separator: " — ")
            }
            let who = handle.map { "@\($0)" } ?? "Photo"
            return [who, position].compactMap { $0 }.joined(separator: " · ")
        }
    }

    // MARK: - Loading

    /// A photo's `large` size, else the timeline's own size when there is no `large` copy.
    private func sharpFile(for photo: XPhoto, priority: Float) async -> URL? {
        if let large = XMediaURL.large(photo.previewURL),
           let file = await download(large, priority: priority).value {
            return file
        }
        return await download(photo.previewURL, priority: priority).value
    }

    /// The loading picture for `photo`: made once per shape and appearance, then reused.
    private func loadingFile(for photo: XPhoto) -> URL? {
        Self.loadingFile(
            size: XPhotoPlaceholder.size(for: photo.pageRect),
            isDark: Self.isDarkAppearance,
            in: cacheDirectory
        )
    }

    private static var isDarkAppearance: Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    nonisolated private static let loadingFilePrefix = "loading-"

    nonisolated private static func loadingFile(size: CGSize, isDark: Bool, in directory: URL) -> URL? {
        let file = directory.appendingPathComponent(
            "\(loadingFilePrefix)\(Int(size.width))x\(Int(size.height))-\(isDark ? "dark" : "light").gif"
        )
        if isNonEmptyFile(file) { return file }
        guard let data = spinnerGIF(size: size, isDark: isDark) else { return nil }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path)
            return file
        } catch {
            return nil
        }
    }

    /// A looping GIF (Quick Look plays them) of a system-style spinner centered on a plain background.
    nonisolated static func spinnerGIF(size: CGSize, isDark: Bool) -> Data? {
        let frameCount = 12
        let width = Int(size.width), height = Int(size.height)
        let data = NSMutableData()
        guard width > 0, height > 0,
              let destination = CGImageDestinationCreateWithData(data, "com.compuserve.gif" as CFString, frameCount, nil) else {
            return nil
        }
        CGImageDestinationSetProperties(destination, [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0],
        ] as CFDictionary)
        let frameProperties = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: 1.0 / Double(frameCount),
                kCGImagePropertyGIFUnclampedDelayTime: 1.0 / Double(frameCount),
            ],
        ] as CFDictionary

        let background: CGFloat = isDark ? 0.11 : 0.95
        let ink: CGFloat = isDark ? 1 : 0
        let outer = max(18, CGFloat(max(width, height)) * 0.032)
        let inner = outer * 0.48
        let center = CGPoint(x: CGFloat(width) / 2, y: CGFloat(height) / 2)
        let space = CGColorSpaceCreateDeviceGray()
        for frame in 0..<frameCount {
            guard let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return nil }
            context.setFillColor(gray: background, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.setLineCap(.round)
            context.setLineWidth(outer * 0.2)
            for spoke in 0..<frameCount {
                // Spoke 0 points up; the brightest spoke moves clockwise, the ones behind it fade.
                let angle = CGFloat.pi / 2 - CGFloat(spoke) * 2 * .pi / CGFloat(frameCount)
                let age = (frame - spoke + frameCount) % frameCount
                let strength = 1 - CGFloat(age) / CGFloat(frameCount) * 0.8
                context.setStrokeColor(gray: background + (ink - background) * strength, alpha: 1)
                context.move(to: CGPoint(x: center.x + cos(angle) * inner, y: center.y + sin(angle) * inner))
                context.addLine(to: CGPoint(x: center.x + cos(angle) * outer, y: center.y + sin(angle) * outer))
                context.strokePath()
            }
            guard let image = context.makeImage() else { return nil }
            CGImageDestinationAddImage(destination, image, frameProperties)
        }
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    /// The sharpest copy of a photo already on disk: the original size, else `large`.
    private func bestCachedFile(for photo: XPhoto) -> URL? {
        [photo.fullURL, XMediaURL.large(photo.previewURL)]
            .compactMap { $0 }
            .lazy
            .compactMap { self.cachedFile(for: $0) }
            .first
    }

    private func cachedFile(for remote: URL) -> URL? {
        let file = cacheDirectory.appendingPathComponent(XMediaURL.cacheFileName(for: remote))
        return Self.isNonEmptyFile(file) ? file : nil
    }

    /// One download per remote URL at a time; a finished one is answered from disk.
    private func download(_ remote: URL, priority: Float) -> Task<URL?, Never> {
        if let file = cachedFile(for: remote) {
            return Task { file }
        }
        if let running = downloads[remote] {
            return running
        }
        let destination = cacheDirectory.appendingPathComponent(XMediaURL.cacheFileName(for: remote))
        let task = Task<URL?, Never> { [session, cacheDirectory] in
            await Self.fetch(remote, to: destination, in: cacheDirectory, priority: priority, session: session)
        }
        downloads[remote] = task
        Task { @MainActor [weak self] in
            _ = await task.value
            if self?.downloads[remote] == task {
                self?.downloads[remote] = nil
            }
        }
        return task
    }

    private nonisolated static func fetch(
        _ remote: URL,
        to destination: URL,
        in directory: URL,
        priority: Float,
        session: URLSession
    ) async -> URL? {
        guard XMediaURL.isPhoto(remote) else { return nil }
        var request = URLRequest(url: remote)
        request.httpShouldHandleCookies = false
        do {
            let (data, response) = try await data(for: request, priority: priority, session: session)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  !data.isEmpty,
                  data.count <= maxDownloadBytes,
                  isImage(data) else {
                return nil
            }
            let fm = FileManager.default
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: destination, options: .atomic)
            // Read-only: Quick Look then offers no editing tools for a file that is only a cached view.
            try? fm.setAttributes([.posixPermissions: 0o444], ofItemAtPath: destination.path)
            return destination
        } catch {
            return nil
        }
    }

    private nonisolated static func data(
        for request: URLRequest,
        priority: Float,
        session: URLSession
    ) async throws -> (Data, URLResponse) {
        let holder = OSAllocatedUnfairLock<URLSessionDataTask?>(initialState: nil)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let task = session.dataTask(with: request) { data, response, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else if let data, let response {
                        continuation.resume(returning: (data, response))
                    } else {
                        continuation.resume(throwing: URLError(.badServerResponse))
                    }
                }
                task.priority = priority
                holder.withLock { $0 = task }
                task.resume()
            }
        } onCancel: {
            holder.withLock { $0?.cancel() }
        }
    }

    private nonisolated static func isImage(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        return CGImageSourceGetType(source) != nil && CGImageSourceGetCount(source) > 0
    }

    private nonisolated static func pixelCount(_ file: URL) -> Int {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else {
            return 0
        }
        return width * height
    }

    private nonisolated static func isNonEmptyFile(_ url: URL) -> Bool {
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int ?? 0
        return size > 0
    }

    private nonisolated static func pruneCache(in directory: URL, maxFiles: Int) {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }
        // Loading pictures are few and reused, so they stay.
        let photos = urls.filter { !$0.lastPathComponent.hasPrefix(loadingFilePrefix) }
        guard photos.count > maxFiles else {
            return
        }
        func modified(_ url: URL) -> Date {
            (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        }
        for stale in photos.sorted(by: { modified($0) > modified($1) }).dropFirst(maxFiles) {
            try? fm.removeItem(at: stale)
        }
    }
}
