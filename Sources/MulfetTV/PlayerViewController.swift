import UIKit
import AVKit
import AVFoundation

/// Plays a stream captured by EmbedExtractor. AVPlayer handles HLS natively, including DRM-free
/// subtitles (sideloaded VTT via AVAssetResourceLoader is complex, so we attach WebVTT by using
/// AVPlayerItem.externalMetadata-free path: we download the VTT into a temp file and add it as a
/// legible media subtype through AVMutableComposition only if it's a sidecar — simpler is to show
/// subtitles as an overlay label driven by a WebVTT parser, done below.
final class PlayerViewController: AVPlayerViewController {

    private let stream: EmbedExtractor.Stream
    private let resumeKey: String
    private let titleText: String
    private var timeObserver: Any?
    private let subtitleLabel = UILabel()
    private var cues: [SubtitleCue] = []

    init(stream: EmbedExtractor.Stream, title: String, resumeKey: String) {
        self.stream = stream
        self.titleText = title
        self.resumeKey = resumeKey
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()

        let headers: [String: String] = [
            "Referer": stream.referer,
            "User-Agent": stream.userAgent,
            "Origin": URL(string: stream.referer).map { "\($0.scheme ?? "https")://\($0.host ?? "")" } ?? "",
        ]
        let asset = AVURLAsset(url: stream.url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let item = AVPlayerItem(asset: asset)
        let player = AVPlayer(playerItem: item)
        self.player = player
        self.showsPlaybackControls = true
        self.allowsPictureInPicturePlayback = true
        self.entersFullScreenWhenPlaybackBegins = true

        // Resume from the last known position.
        let saved = ResumeStore.load(resumeKey)
        if saved > 10 {
            player.seek(to: CMTime(seconds: saved, preferredTimescale: 600))
        }
        player.play()

        // Observe progress to save every 5 seconds.
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 5, preferredTimescale: 1),
            queue: .main
        ) { [weak self] _ in self?.tick() }

        NotificationCenter.default.addObserver(self, selector: #selector(onEnd),
                                               name: .AVPlayerItemDidPlayToEndTime, object: item)

        setupSubtitleOverlay()
        if let arabic = stream.subtitles.first(where: { $0.language == "ar" }) ?? stream.subtitles.first {
            loadSubtitles(arabic.url)
        }
    }

    private func setupSubtitleOverlay() {
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel.textColor = .white
        subtitleLabel.font = .systemFont(ofSize: 18, weight: .semibold)
        subtitleLabel.textAlignment = .center
        subtitleLabel.numberOfLines = 0
        subtitleLabel.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        subtitleLabel.layer.cornerRadius = 4
        subtitleLabel.clipsToBounds = true
        contentOverlayView?.addSubview(subtitleLabel)
        NSLayoutConstraint.activate([
            subtitleLabel.centerXAnchor.constraint(equalTo: contentOverlayView!.centerXAnchor),
            subtitleLabel.bottomAnchor.constraint(equalTo: contentOverlayView!.safeAreaLayoutGuide.bottomAnchor, constant: -40),
            subtitleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: contentOverlayView!.leadingAnchor, constant: 20),
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: contentOverlayView!.trailingAnchor, constant: -20),
        ])
    }

    private func loadSubtitles(_ url: URL) {
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let self = self, let data = data, let text = String(data: data, encoding: .utf8) else { return }
            let cues = SubtitleCue.parse(vttOrSRT: text)
            DispatchQueue.main.async { self.cues = cues }
        }.resume()
    }

    private func tick() {
        guard let p = player, let item = p.currentItem else { return }
        let pos = CMTimeGetSeconds(p.currentTime())
        let dur = CMTimeGetSeconds(item.duration)
        if dur.isFinite, dur > 0 {
            if dur - pos < 120 { ResumeStore.clear(resumeKey) }
            else { ResumeStore.save(resumeKey, seconds: pos) }
        }
        // Subtitle lookup.
        if let cue = cues.first(where: { pos >= $0.start && pos <= $0.end }) {
            subtitleLabel.text = cue.text
            subtitleLabel.isHidden = false
        } else {
            subtitleLabel.text = nil
            subtitleLabel.isHidden = true
        }
    }

    @objc private func onEnd() {
        ResumeStore.clear(resumeKey)
        dismiss(animated: true)
    }

    deinit {
        if let obs = timeObserver { player?.removeTimeObserver(obs) }
        NotificationCenter.default.removeObserver(self)
    }
}

struct SubtitleCue {
    let start: Double
    let end: Double
    let text: String

    static func parse(vttOrSRT: String) -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        let normalized = vttOrSRT.replacingOccurrences(of: "\r\n", with: "\n")
        let blocks = normalized.components(separatedBy: "\n\n")
        for block in blocks {
            let lines = block.split(separator: "\n").map(String.init)
            guard let timing = lines.first(where: { $0.contains("-->") }) else { continue }
            let parts = timing.components(separatedBy: " --> ")
            guard parts.count == 2,
                  let s = parseTime(parts[0]),
                  let e = parseTime(parts[1].split(separator: " ").first.map(String.init) ?? parts[1]) else { continue }
            let textLines = lines.drop(while: { !$0.contains("-->") }).dropFirst()
            let text = textLines.joined(separator: "\n")
                .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            cues.append(SubtitleCue(start: s, end: e, text: text))
        }
        return cues
    }

    private static func parseTime(_ s: String) -> Double? {
        let trimmed = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        let parts = trimmed.split(separator: ":")
        if parts.count == 3,
           let h = Double(parts[0]), let m = Double(parts[1]), let sec = Double(parts[2]) {
            return h * 3600 + m * 60 + sec
        }
        if parts.count == 2,
           let m = Double(parts[0]), let sec = Double(parts[1]) {
            return m * 60 + sec
        }
        return nil
    }
}
