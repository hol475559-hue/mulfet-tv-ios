import UIKit

/// Spinner screen that tries each source in order; first captured stream wins and is handed to
/// the player.
final class LaunchViewController: UIViewController {

    private let request: PlayRequest
    private var extractor: EmbedExtractor?
    private var sourceIndex = 0
    private let status = UILabel()
    private let spinner = UIActivityIndicatorView(style: .large)

    private static let sources: [(String, String, Int, Int) -> String] = [
        { id, type, s, e in type == "movie"
            ? "https://vidsrc.xyz/embed/movie/\(id)"
            : "https://vidsrc.xyz/embed/tv/\(id)/\(s)-\(e)" },
        { id, type, s, e in type == "movie"
            ? "https://player.autoembed.cc/embed/movie/\(id)"
            : "https://player.autoembed.cc/embed/tv/\(id)/\(s)/\(e)" },
        { id, type, s, e in type == "movie"
            ? "https://www.2embed.cc/embed/\(id)"
            : "https://www.2embed.cc/embedtv/\(id)&s=\(s)&e=\(e)" },
    ]

    init(request: PlayRequest) {
        self.request = request
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.035, green: 0.035, blue: 0.043, alpha: 1)
        spinner.color = UIColor(red: 0.776, green: 0.992, blue: 0.153, alpha: 1)
        spinner.startAnimating()
        status.text = "… جاري تحميل \(request.title)"
        status.textColor = .white
        status.font = .systemFont(ofSize: 17)
        status.textAlignment = .center

        let stack = UIStackView(arrangedSubviews: [spinner, status])
        stack.axis = .vertical
        stack.spacing = 20
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])

        tryNext()
    }

    private func tryNext() {
        guard sourceIndex < Self.sources.count else { fail("ما وجدنا أي مصدر يعمل"); return }
        let url = Self.sources[sourceIndex](request.tmdbId, request.type, request.season, request.episode)
        sourceIndex += 1

        extractor?.destroy()
        let ex = EmbedExtractor()
        extractor = ex
        ex.extract(embedUrl: url,
                   onFound: { [weak self] stream in self?.open(stream) },
                   onFailed: { [weak self] in self?.tryNext() })
    }

    private func open(_ stream: EmbedExtractor.Stream) {
        let player = PlayerViewController(stream: stream, title: request.title, resumeKey: request.resumeKey)
        player.modalPresentationStyle = .fullScreen
        presentingViewController?.dismiss(animated: false) { [weak self] in
            self?.view.window?.rootViewController?.present(player, animated: true)
        }
    }

    private func fail(_ message: String) {
        spinner.stopAnimating()
        status.text = message
    }

    deinit { extractor?.destroy() }
}
